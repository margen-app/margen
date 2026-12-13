import { randomUUID } from 'node:crypto';

/// Consent is decided and written by one store call, `compareAndSetConsent`.
/// It returns `{ outcome, consent }` where `outcome` is:
/// - `applied`: the row was written, `consent` is the new row.
/// - `unchanged`: the grant already matches, `consent` is the existing row.
/// - `conflict`: a grant lost the compare-and-set, `consent` is the current
///   row (or `null` when no row exists) so the app can adopt it.
/// A revocation never conflicts and always advances `updatedAt`, so a later
/// stale grant can never look current again.

/// Consent is also the gate for every consent-dependent write. Both stores read
/// the current row and write the rows in one step that is serialized against
/// `compareAndSetConsent`, so a revocation can never commit between a check and
/// its write:
/// - `insertEvents` returns `{ outcome, inserted }` with `outcome` `stored` or
///   `consent_required`; a rejected batch writes nothing.
/// - `insertProviderUsage` always stores the attempt but returns
///   `{ inserted, attributed }`; the row keeps `user_id` only when this call
///   observed a granted consent for the current policy. The attempt itself is
///   never dropped because consent was off.
/// If a write linearizes first, a revocation waits for it and the committed row
/// (event or attribution) stays; that is the normal in-flight boundary.

function consentAllows(record, policyVersion) {
  return Boolean(record && record.granted && record.policyVersion === policyVersion);
}

function consentRowAllows(row, policyVersion) {
  return Boolean(row && row.granted && row.policy_version === policyVersion);
}

/// In-memory store with the same contract as the PostgreSQL store. It keeps
/// the backend testable without a database and mirrors the durable rules:
/// atomic consent compare-and-set, consent-gated event writes, provider usage
/// attribution decided in the same step as insertion, event deduplication per
/// account, and provider usage rows that accept unknown token counts.
export function createMemoryStore() {
  const accounts = new Map();
  const consent = new Map();
  const events = new Map();
  const providerUsage = [];
  // Moderation state. The tombstone outlives the account row so a still-valid
  // access token cannot recreate the account after deletion.
  const tombstones = new Map();
  const adminActions = [];
  // Consent versions must move forward even for two writes in the same
  // millisecond, so an explicit revocation always invalidates older tokens.
  let lastConsentUpdatedAt = 0;

  function ensureAccountSync({ userId, username = null }) {
    // A tombstoned account is never recreated, whatever token still arrives.
    if (tombstones.has(userId)) return null;
    const existing = accounts.get(userId);
    if (existing) {
      if (username) existing.username = username;
      existing.lastSeenAt = new Date().toISOString();
      return existing;
    }
    const account = {
      userId,
      username: username ?? null,
      createdAt: new Date().toISOString(),
      lastSeenAt: new Date().toISOString(),
      status: 'active',
      bannedAt: null,
      banUntil: null,
      banReason: null,
    };
    accounts.set(userId, account);
    return account;
  }

  function nextUpdatedAt(current) {
    const previous = current ? Date.parse(current.updatedAt) : 0;
    const stamp = Math.max(Date.now(), previous + 1, lastConsentUpdatedAt + 1);
    lastConsentUpdatedAt = stamp;
    return new Date(stamp).toISOString();
  }

  return {
    kind: 'memory',
    accounts,
    events,
    providerUsage,
    tombstones,
    adminActions,
    async ensureAccount(input) {
      return ensureAccountSync(input);
    },
    async getConsent(userId) {
      return consent.get(userId) ?? null;
    },
    /// One atomic decision and write, mirroring the PostgreSQL statement. There
    /// is no read-then-write gap: the current row is read and replaced in the
    /// same synchronous step, so concurrent grants and revocations serialize.
    async compareAndSetConsent({
      userId,
      username = null,
      granted,
      policyVersion,
      expectedUpdatedAt = null,
    }) {
      // A deleted account has no consent row and must not get one back.
      if (tombstones.has(userId)) return { outcome: 'conflict', consent: null };
      ensureAccountSync({ userId, username });
      const current = consent.get(userId) ?? null;
      // Repeating the grant already in force is a harmless retry. The row and
      // its token stay stable so a client retry does not invalidate itself.
      if (granted && current && current.granted && current.policyVersion === policyVersion) {
        return { outcome: 'unchanged', consent: current };
      }
      // Re-enabling must be based on the row the device observed. If another
      // device revoked it since then, the revocation wins and the stale grant
      // returns the current row instead of overwriting it. A revocation is
      // always accepted, and the first grant (no row) is always accepted.
      if (granted && current && !current.granted) {
        if (!expectedUpdatedAt || expectedUpdatedAt !== current.updatedAt) {
          return { outcome: 'conflict', consent: current };
        }
      }
      const record = {
        granted,
        policyVersion,
        updatedAt: nextUpdatedAt(current),
      };
      consent.set(userId, record);
      return { outcome: 'applied', consent: record };
    },
    async insertEvents({ userId, username = null, events: list, policyVersion }) {
      if (tombstones.has(userId)) return { outcome: 'consent_required', inserted: 0 };
      // The consent read and the event writes happen in one synchronous step,
      // mirroring the PostgreSQL transaction that holds the consent row. There
      // is no await between them, so a revocation cannot slip in between.
      if (!consentAllows(consent.get(userId), policyVersion)) {
        return { outcome: 'consent_required', inserted: 0 };
      }
      ensureAccountSync({ userId, username });
      const keyed = list ?? [];
      let inserted = 0;
      for (const event of keyed) {
        const key = `${userId}:${event.id}`;
        if (events.has(key)) continue;
        events.set(key, { ...event, userId, receivedAt: new Date().toISOString() });
        inserted += 1;
      }
      return { outcome: 'stored', inserted };
    },
    async insertProviderUsage({ policyVersion, ...record }) {
      const attemptId = record.attemptId;
      if (providerUsage.some((row) => row.attemptId === attemptId)) {
        return { inserted: false, attributed: false };
      }
      // The account link is recorded before the consent decision, matching the
      // PostgreSQL lock order (account row, then consent row). Only the usage
      // row's `user_id` depends on consent.
      if (record.userId) ensureAccountSync({ userId: record.userId, username: record.username ?? null });
      // Attribution is decided here, in the same synchronous step as the push,
      // so a revocation that already committed leaves the row unassociated.
      // The attempt is stored either way: analytics failure never drops spend.
      let userId = null;
      if (record.userId && consentAllows(consent.get(record.userId), policyVersion)) {
        userId = record.userId;
      }
      providerUsage.push({
        ...record,
        userId,
        username: userId ? record.username ?? null : null,
      });
      return { inserted: true, attributed: userId !== null };
    },
    async getAccountState(userId) {
      const tombstone = tombstones.get(userId);
      if (tombstone) {
        return { state: 'deleted', bannedAt: null, banUntil: null, banReason: null };
      }
      const account = accounts.get(userId);
      if (!account) return { state: 'absent', bannedAt: null, banUntil: null, banReason: null };
      return {
        state: account.status,
        bannedAt: account.bannedAt,
        banUntil: account.banUntil,
        banReason: account.banReason,
      };
    },
    async setAccountBan({ userId, username = null, reason = null, until = null }) {
      if (tombstones.has(userId)) return { state: 'deleted', changed: false, blocked: true };
      ensureAccountSync({ userId, username });
      const account = accounts.get(userId);
      // The first ban time sticks; repeating the ban is a harmless retry.
      const changed = account.status !== 'banned';
      if (changed) account.bannedAt = new Date().toISOString();
      account.status = 'banned';
      account.banUntil = until;
      account.banReason = reason;
      return {
        state: account.status,
        bannedAt: account.bannedAt,
        banUntil: account.banUntil,
        banReason: account.banReason,
        changed,
      };
    },
    async clearAccountBan({ userId }) {
      const account = accounts.get(userId);
      if (!account) return { state: 'absent', changed: false };
      const changed = account.status === 'banned';
      if (changed) {
        account.status = 'active';
        account.bannedAt = null;
        account.banUntil = null;
        account.banReason = null;
      }
      return { state: account.status, changed };
    },
    async beginAccountDeletion({ userId }) {
      let tombstone = tombstones.get(userId);
      const created = !tombstone;
      if (!tombstone) {
        tombstone = {
          userId,
          deletedAt: new Date().toISOString(),
          purgeAfter: new Date(Date.now() + 30 * 24 * 60 * 60 * 1_000).toISOString(),
          supabaseDeletedAt: null,
          dataPurgedAt: null,
        };
        tombstones.set(userId, tombstone);
      }
      const account = accounts.get(userId);
      if (account) {
        account.status = 'deleted';
        account.bannedAt = null;
        account.banUntil = null;
        account.banReason = null;
      }
      return { tombstone: { ...tombstone }, alreadyPurged: Boolean(tombstone.dataPurgedAt), created };
    },
    async markSupabaseDeleted({ userId }) {
      const tombstone = tombstones.get(userId);
      if (tombstone && !tombstone.supabaseDeletedAt) {
        tombstone.supabaseDeletedAt = new Date().toISOString();
      }
    },
    async purgeAccountData({ userId }) {
      const hadAccount = accounts.delete(userId);
      const hadConsent = consent.delete(userId);
      let eventsRemoved = 0;
      for (const [key, record] of events) {
        if (record.userId === userId) {
          events.delete(key);
          eventsRemoved += 1;
        }
      }
      let usageUnassociated = 0;
      for (const row of providerUsage) {
        if (row.userId === userId) {
          row.userId = null;
          row.username = null;
          usageUnassociated += 1;
        }
      }
      const tombstone = tombstones.get(userId);
      if (tombstone) tombstone.dataPurgedAt = new Date().toISOString();
      return {
        account: hadAccount,
        consent: hadConsent ? 1 : 0,
        events: eventsRemoved,
        usageUnassociated,
      };
    },
    async listAccountDeletions({ state = 'pending', limit = 50 } = {}) {
      return [...tombstones.values()]
        .filter((tombstone) => state !== 'pending' || !tombstone.dataPurgedAt)
        .sort((a, b) => b.deletedAt.localeCompare(a.deletedAt))
        .slice(0, limit)
        .map((tombstone) => ({ ...tombstone }));
    },
    async recordAdminAction({ targetUserId, action, reason = null, actor = null, outcome }) {
      adminActions.push({
        targetUserId,
        action,
        reason,
        actor,
        outcome,
        createdAt: new Date().toISOString(),
      });
      return { recorded: true };
    },
    async close() {},
  };
}

function sslForConnectionString(connectionString, override) {
  if (override === 'disable') return false;
  if (override === 'require') return { rejectUnauthorized: false };
  let host = '';
  try {
    host = new URL(connectionString).hostname;
  } catch {
    return false;
  }
  if (host === 'localhost' || host === '127.0.0.1' || host.endsWith('.railway.internal')) {
    // Railway private networking does not use TLS between services.
    return false;
  }
  return { rejectUnauthorized: false };
}

/// Opens the Railway PostgreSQL store. `pg` is loaded only when a database is
/// configured, so the provider routes and the deterministic test suite still
/// run without a database installed.
export async function createPostgresStore({ env = process.env } = {}) {
  const connectionString = env.DATABASE_URL?.trim() || '';
  if (!connectionString) return null;
  let pg;
  try {
    pg = await import('pg');
  } catch {
    throw new Error('Instala la dependencia "pg" para usar DATABASE_URL.');
  }
  const Pool = pg.default?.Pool ?? pg.Pool;
  const pool = new Pool({
    connectionString,
    max: Number(env.DATABASE_POOL_SIZE || 5),
    connectionTimeoutMillis: 3_000,
    idleTimeoutMillis: 30_000,
    query_timeout: 5_000,
    ssl: sslForConnectionString(connectionString, env.DATABASE_SSL),
    application_name: 'margen-backend',
  });
  // A dropped idle connection must not take the REST process down.
  pool.on('error', () => {});
  return createPostgresStoreFromPool(pool);
}

/// `updated_at` is rendered with microsecond precision and returned as an
/// opaque token. The app echoes that exact token as `expectedUpdatedAt`, so the
/// compare-and-set compares instants, not truncated milliseconds.
const CONSENT_COLUMNS = `granted, policy_version,
       to_char(updated_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as updated_at_token`;

function consentFromRow(row) {
  if (!row) return null;
  return {
    granted: row.granted,
    policyVersion: row.policy_version,
    updatedAt: row.updated_at_token,
  };
}

/// The moderation columns, rendered with the same opaque microsecond format as
/// the consent token so a client sees one timestamp style everywhere.
const ACCOUNT_STATE_COLUMNS = `status,
       to_char(banned_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as banned_at,
       to_char(ban_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as ban_until,
       ban_reason`;

function accountStateFromRow(row) {
  if (!row || !row.status) {
    return { state: 'absent', bannedAt: null, banUntil: null, banReason: null };
  }
  return {
    state: row.status,
    bannedAt: row.banned_at ?? null,
    banUntil: row.ban_until ?? null,
    banReason: row.ban_reason ?? null,
  };
}

const TOMBSTONE_COLUMNS = `user_id,
       to_char(deleted_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as deleted_at,
       to_char(purge_after at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as purge_after,
       to_char(supabase_deleted_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as supabase_deleted_at,
       to_char(data_purged_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as data_purged_at`;

function tombstoneFromRow(row) {
  return {
    userId: row.user_id,
    deletedAt: row.deleted_at,
    purgeAfter: row.purge_after,
    supabaseDeletedAt: row.supabase_deleted_at ?? null,
    dataPurgedAt: row.data_purged_at ?? null,
  };
}

/// One statement decides and writes consent while holding the row:
/// - a revocation always updates, and `greatest(clock_timestamp(),
///   updated_at + 1 microsecond)` guarantees the version advances even when
///   the state was already false or two writes share a timestamp;
/// - a grant updates when the row is already granted (it cannot resurrect
///   anything) or when the observed token is still the current row;
/// - otherwise the statement matches no row, the transaction reads the current
///   row, and the caller turns that into `consent_conflict`.
const CONSENT_CAS_SQL = `
  insert into analytics_consent (user_id, granted, policy_version, updated_at, first_grant_observed_at)
  values ($1, $2, $3, clock_timestamp(), case when $2 then clock_timestamp() end)
  on conflict (user_id) do update
    set granted = excluded.granted,
        policy_version = excluded.policy_version,
        first_grant_observed_at = coalesce(analytics_consent.first_grant_observed_at, excluded.first_grant_observed_at),
        updated_at = greatest(
          clock_timestamp(),
          analytics_consent.updated_at + interval '1 microsecond'
        )
    where excluded.granted = false
       or (analytics_consent.granted = true
           and analytics_consent.policy_version is distinct from excluded.policy_version)
       or (analytics_consent.granted = false
           and $4::timestamptz is not null
           and analytics_consent.updated_at = $4::timestamptz)
  returning ${CONSENT_COLUMNS}`;

export function createPostgresStoreFromPool(pool) {
  async function ensureAccount(query, { userId, username = null }) {
    // A tombstoned account is never recreated: a token issued before the
    // deletion may still be in flight, but it must not bring the row back.
    await query(
      `insert into margen_accounts (user_id, username)
       select $1, $2
        where not exists (
          select 1 from margen_account_tombstones where user_id = $1
        )
       on conflict (user_id) do update
         set username = coalesce(excluded.username, margen_accounts.username),
             last_seen_at = now()`,
      [userId, username]
    );
  }

  return {
    kind: 'postgres',
    pool,
    async ensureAccount(input) {
      await ensureAccount((sql, params) => pool.query(sql, params), input);
    },
    async getConsent(userId) {
      const result = await pool.query(
        `select ${CONSENT_COLUMNS}
           from analytics_consent
          where user_id = $1`,
        [userId]
      );
      return consentFromRow(result.rows[0]);
    },
    /// The decision lives in `CONSENT_CAS_SQL`; Node never reads the row and
    /// then writes it in a separate step. The transaction only wraps the
    /// statement with the fallback read used to report the winning row.
    async compareAndSetConsent({
      userId,
      username = null,
      granted,
      policyVersion,
      expectedUpdatedAt = null,
    }) {
      const client = await pool.connect();
      try {
        await client.query('begin');
        await ensureAccount((sql, params) => client.query(sql, params), { userId, username });
        const tombstone = await client.query(
          'select 1 from margen_account_tombstones where user_id = $1',
          [userId]
        );
        if (tombstone.rowCount > 0) {
          await client.query('commit');
          return { outcome: 'conflict', consent: null };
        }
        const result = await client.query(CONSENT_CAS_SQL, [
          userId,
          granted,
          policyVersion,
          expectedUpdatedAt,
        ]);
        if (result.rows[0]) {
          await client.query('commit');
          return { outcome: 'applied', consent: consentFromRow(result.rows[0]) };
        }
        // The conditional update did not match: report the row that won so the
        // caller can emit a deterministic conflict with the current state.
        const current = await client.query(
          `select ${CONSENT_COLUMNS}
             from analytics_consent
            where user_id = $1`,
          [userId]
        );
        await client.query('commit');
        const consent = consentFromRow(current.rows[0]);
        if (consent && consent.granted === granted && consent.policyVersion === policyVersion) {
          return { outcome: 'unchanged', consent };
        }
        return { outcome: 'conflict', consent };
      } catch (error) {
        await client.query('rollback').catch(() => {});
        throw error;
      } finally {
        client.release();
      }
    },
    async insertEvents({ userId, username = null, events, policyVersion }) {
      const client = await pool.connect();
      try {
        await client.query('begin');
        // Same lock order as compareAndSetConsent: account row, then consent
        // row. `for share` conflicts with the revocation update, so both sides
        // serialize. If a revocation already committed, this select returns the
        // revoked row (PostgreSQL re-reads the locked row at the latest
        // version), nothing is written, and the caller reports consent_required.
        await ensureAccount((sql, params) => client.query(sql, params), { userId, username });
        const consent = await client.query(
          `select granted, policy_version
             from analytics_consent
            where user_id = $1
            for share`,
          [userId]
        );
        if (!consentRowAllows(consent.rows[0], policyVersion)) {
          await client.query('rollback');
          return { outcome: 'consent_required', inserted: 0 };
        }
        let inserted = 0;
        for (const event of events ?? []) {
          const result = await client.query(
            `insert into analytics_events
               (user_id, client_event_id, event_type, schema_version, occurred_at, fields)
             values ($1, $2, $3, $4, $5, $6)
             on conflict (user_id, client_event_id) do nothing
             returning id`,
            [
              userId,
              event.id,
              event.type,
              event.schemaVersion,
              event.occurredAt,
              JSON.stringify(event.fields),
            ]
          );
          inserted += result.rowCount ?? 0;
        }
        await client.query('commit');
        return { outcome: 'stored', inserted };
      } catch (error) {
        await client.query('rollback').catch(() => {});
        throw error;
      } finally {
        client.release();
      }
    },
    async insertProviderUsage({ policyVersion, ...record }) {
      const client = await pool.connect();
      try {
        await client.query('begin');
        // The attempt is always stored. Only its account link depends on
        // consent, decided here under the same row lock as an event insert, so
        // a revocation cannot commit between the check and this insert.
        let attributedUserId = null;
        if (record.userId) {
          await ensureAccount((sql, params) => client.query(sql, params), {
            userId: record.userId,
            username: record.username ?? null,
          });
          const consent = await client.query(
            `select granted, policy_version
               from analytics_consent
              where user_id = $1
              for share`,
            [record.userId]
          );
          if (consentRowAllows(consent.rows[0], policyVersion)) {
            attributedUserId = record.userId;
          }
        }
        const result = await client.query(
          `insert into provider_usage
             (attempt_id, user_id, action, provider, model, outcome, latency_ms,
              prompt_tokens, completion_tokens, total_tokens, usage_known)
           values ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
           on conflict (attempt_id) do nothing
           returning id`,
          [
            record.attemptId,
            attributedUserId,
            record.action,
            record.provider,
            record.model,
            record.outcome,
            record.latencyMs,
            record.promptTokens ?? null,
            record.completionTokens ?? null,
            record.totalTokens ?? null,
            Boolean(record.usageKnown),
          ]
        );
        await client.query('commit');
        const inserted = (result.rowCount ?? 0) > 0;
        return { inserted, attributed: inserted && attributedUserId !== null };
      } catch (error) {
        await client.query('rollback').catch(() => {});
        throw error;
      } finally {
        client.release();
      }
    },
    async getAccountState(userId) {
      // One round trip that always returns a row: the tombstone wins over the
      // account row, and an absent account is still a valid state (the first
      // authenticated action creates it).
      const result = await pool.query(
        `select (t.user_id is not null) as tombstoned,
                a.status,
                to_char(a.banned_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as banned_at,
                to_char(a.ban_until at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') as ban_until,
                a.ban_reason
           from (select $1::uuid as user_id) probe
           left join margen_account_tombstones t on t.user_id = probe.user_id
           left join margen_accounts a on a.user_id = probe.user_id`,
        [userId]
      );
      const row = result.rows[0];
      if (row?.tombstoned) {
        return { state: 'deleted', bannedAt: null, banUntil: null, banReason: null };
      }
      return accountStateFromRow(row);
    },
    async setAccountBan({ userId, username = null, reason = null, until = null }) {
      const client = await pool.connect();
      try {
        await client.query('begin');
        await ensureAccount((sql, params) => client.query(sql, params), { userId, username });
        // Lock the row before reading its previous status so two admins banning
        // at once agree on `changed` and keep the first `banned_at`.
        const tombstone = await client.query(
          'select 1 from margen_account_tombstones where user_id = $1',
          [userId]
        );
        if (tombstone.rowCount > 0) {
          await client.query('commit');
          return { state: 'deleted', changed: false, blocked: true };
        }
        const previous = await client.query(
          'select status from margen_accounts where user_id = $1 for update',
          [userId]
        );
        const changed = previous.rows[0]?.status !== 'banned';
        const result = await client.query(
          `update margen_accounts
              set status = 'banned',
                  banned_at = coalesce(banned_at, now()),
                  ban_until = $2::timestamptz,
                  ban_reason = coalesce($3, ban_reason)
            where user_id = $1
            returning ${ACCOUNT_STATE_COLUMNS}`,
          [userId, until, reason]
        );
        await client.query('commit');
        return { ...accountStateFromRow(result.rows[0]), changed };
      } catch (error) {
        await client.query('rollback').catch(() => {});
        throw error;
      } finally {
        client.release();
      }
    },
    async clearAccountBan({ userId }) {
      const client = await pool.connect();
      try {
        await client.query('begin');
        const current = await client.query(
          'select status from margen_accounts where user_id = $1 for update',
          [userId]
        );
        if (!current.rows[0]) {
          await client.query('commit');
          return { state: 'absent', changed: false };
        }
        if (current.rows[0].status !== 'banned') {
          const row = await client.query(
            `select ${ACCOUNT_STATE_COLUMNS} from margen_accounts where user_id = $1`,
            [userId]
          );
          await client.query('commit');
          return { ...accountStateFromRow(row.rows[0]), changed: false };
        }
        const result = await client.query(
          `update margen_accounts
              set status = 'active', banned_at = null, ban_until = null, ban_reason = null
            where user_id = $1
            returning ${ACCOUNT_STATE_COLUMNS}`,
          [userId]
        );
        await client.query('commit');
        return { ...accountStateFromRow(result.rows[0]), changed: true };
      } catch (error) {
        await client.query('rollback').catch(() => {});
        throw error;
      } finally {
        client.release();
      }
    },
    async beginAccountDeletion({ userId }) {
      const client = await pool.connect();
      try {
        await client.query('begin');
        // The tombstone is written before anything else, so access is revoked
        // the moment this commits. A retry resumes from whatever state it finds.
        const insert = await client.query(
          `insert into margen_account_tombstones (user_id)
           values ($1)
           on conflict (user_id) do nothing
           returning user_id`,
          [userId]
        );
        const created = (insert.rowCount ?? 0) > 0;
        const inserted = await client.query(
          `select ${TOMBSTONE_COLUMNS}
             from margen_account_tombstones
            where user_id = $1
            for update`,
          [userId]
        );
        await client.query(
          `update margen_accounts
              set status = 'deleted', banned_at = null, ban_until = null, ban_reason = null
            where user_id = $1`,
          [userId]
        );
        await client.query('commit');
        const tombstone = tombstoneFromRow(inserted.rows[0]);
        return { tombstone, alreadyPurged: Boolean(tombstone.dataPurgedAt), created };
      } catch (error) {
        await client.query('rollback').catch(() => {});
        throw error;
      } finally {
        client.release();
      }
    },
    async markSupabaseDeleted({ userId }) {
      await pool.query(
        `update margen_account_tombstones
            set supabase_deleted_at = coalesce(supabase_deleted_at, now())
          where user_id = $1`,
        [userId]
      );
    },
    async purgeAccountData({ userId }) {
      const client = await pool.connect();
      try {
        await client.query('begin');
        // The cascades remove consent and events and null provider_usage.user_id.
        // Counts are read first because the delete does not report them.
        const counts = await client.query(
          `select (select count(*)::int from analytics_consent where user_id = $1) as consent,
                  (select count(*)::int from analytics_events where user_id = $1) as events,
                  (select count(*)::int from provider_usage where user_id = $1) as usage`,
          [userId]
        );
        const removed = await client.query(
          'delete from margen_accounts where user_id = $1 returning user_id',
          [userId]
        );
        await client.query(
          `update margen_account_tombstones
              set data_purged_at = coalesce(data_purged_at, now())
            where user_id = $1`,
          [userId]
        );
        await client.query('commit');
        return {
          account: (removed.rowCount ?? 0) > 0,
          consent: counts.rows[0].consent,
          events: counts.rows[0].events,
          usageUnassociated: counts.rows[0].usage,
        };
      } catch (error) {
        await client.query('rollback').catch(() => {});
        throw error;
      } finally {
        client.release();
      }
    },
    async listAccountDeletions({ state = 'pending', limit = 50 } = {}) {
      const result = await pool.query(
        `select ${TOMBSTONE_COLUMNS}
           from margen_account_tombstones
          where ($1::text <> 'pending' or data_purged_at is null)
          order by deleted_at desc
          limit $2`,
        [state, limit]
      );
      return result.rows.map(tombstoneFromRow);
    },
    async recordAdminAction({ targetUserId, action, reason = null, actor = null, outcome }) {
      await pool.query(
        `insert into margen_admin_actions (target_user_id, action, reason, actor, outcome)
         values ($1, $2, $3, $4, $5)`,
        [targetUserId, action, reason, actor, outcome]
      );
      return { recorded: true };
    },
    async close() {
      await pool.end();
    },
  };
}

export function newAttemptId() {
  return randomUUID();
}