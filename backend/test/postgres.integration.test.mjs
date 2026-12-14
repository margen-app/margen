import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { createPostgresStoreFromPool } from '../store.mjs';

const connectionString = process.env.MARGEN_TEST_DATABASE_URL?.trim() || '';
const migration = await readFile(new URL('../migrations/001_analytics.sql', import.meta.url), 'utf8');
const activityMigration = await readFile(new URL('../migrations/003_activity_statistics.sql', import.meta.url), 'utf8');
const statusMigration = await readFile(
  new URL('../migrations/002_account_status.sql', import.meta.url),
  'utf8'
);

/// Optional integration check for a real PostgreSQL (Railway or local). It is
/// skipped when MARGEN_TEST_DATABASE_URL is not set, so the default suite stays
/// dependency-free and never needs credentials.
test('PostgreSQL schema enforces account dedupe, consent, and anonymous spend retention', {
  skip: connectionString ? false : 'Set MARGEN_TEST_DATABASE_URL to run against PostgreSQL.',
  timeout: 60_000,
}, async () => {
  const pg = await import('pg');
  const Pool = pg.default?.Pool ?? pg.Pool;
  const schema = `margen_test_${randomUUID().replace(/-/g, '').slice(0, 12)}`;
  const setup = new Pool({ connectionString, max: 1 });
  await setup.query(`create schema ${schema}`);
  const pool = new Pool({
    connectionString,
    max: 2,
    options: `-c search_path=${schema}`,
  });
  try {
    await pool.query(migration);
    await pool.query(statusMigration);
    await pool.query(activityMigration);

    const store = createPostgresStoreFromPool(pool);
    const userA = randomUUID();
    const userB = randomUUID();
    const eventId = randomUUID();

    await store.ensureAccount({ userId: userA, username: 'lectora' });
    await store.ensureAccount({ userId: userA, username: null });
    const account = await pool.query('select username from margen_accounts where user_id = $1', [userA]);
    assert.equal(account.rows[0].username, 'lectora');

    assert.equal(await store.getConsent(userA), null);

    // Initial opt-in with no row writes the first version.
    const initial = await store.compareAndSetConsent({
      userId: userA,
      username: 'lectora',
      granted: true,
      policyVersion: '2026-12-09',
    });
    assert.equal(initial.outcome, 'applied');
    const consent = initial.consent;
    assert.equal(consent.granted, true);
    assert.equal(consent.policyVersion, '2026-12-09');
    assert.match(consent.updatedAt, /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z$/);

    const firstGrant = async () => (await pool.query(
      'select first_grant_observed_at from analytics_consent where user_id = $1', [userA]
    )).rows[0].first_grant_observed_at;
    const initialGrantAt = await firstGrant();
    assert.ok(initialGrantAt instanceof Date);

    const help = await store.insertEvents({
      userId: userA,
      policyVersion: '2026-12-09',
      events: [{
        id: randomUUID(),
        type: 'help_shown',
        schemaVersion: 1,
        occurredAt: new Date().toISOString(),
        fields: { action: 'explica' },
      }],
    });
    assert.equal(help.inserted, 1);
    await pool.query("delete from analytics_events where event_type = 'help_shown'");

    // An idempotent grant retry keeps the observed version stable.
    const retriedGrant = await store.compareAndSetConsent({
      userId: userA,
      username: 'lectora',
      granted: true,
      policyVersion: '2026-12-09',
      expectedUpdatedAt: consent.updatedAt,
    });
    assert.equal(retriedGrant.outcome, 'unchanged');
    assert.equal(retriedGrant.consent.updatedAt, consent.updatedAt);

    // An explicit revoke always applies and advances the version...
    const revoked = await store.compareAndSetConsent({
      userId: userA,
      username: 'lectora',
      granted: false,
      policyVersion: '2026-12-09',
      expectedUpdatedAt: consent.updatedAt,
    });
    assert.equal(revoked.outcome, 'applied');
    assert.deepEqual(await firstGrant(), initialGrantAt);
    assert.equal(revoked.consent.granted, false);
    // These fixed-width UTC tokens preserve PostgreSQL microseconds.
    assert.ok(revoked.consent.updatedAt > consent.updatedAt);

    // ...even when it repeats an already-false state.
    const revokedAgain = await store.compareAndSetConsent({
      userId: userA,
      username: 'lectora',
      granted: false,
      policyVersion: '2026-12-09',
      expectedUpdatedAt: consent.updatedAt,
    });
    assert.equal(revokedAgain.outcome, 'applied');
    assert.ok(revokedAgain.consent.updatedAt > revoked.consent.updatedAt);

    // A stale grant that observed the pre-revocation row loses deterministically.
    const staleGrant = await store.compareAndSetConsent({
      userId: userA,
      username: 'lectora',
      granted: true,
      policyVersion: '2026-12-09',
      expectedUpdatedAt: consent.updatedAt,
    });
    assert.equal(staleGrant.outcome, 'conflict');
    assert.equal(staleGrant.consent.granted, false);
    assert.equal(staleGrant.consent.updatedAt, revokedAgain.consent.updatedAt);

    // A grant that adopts the current revoked row is accepted.
    const regranted = await store.compareAndSetConsent({
      userId: userA,
      username: 'lectora',
      granted: true,
      policyVersion: '2026-12-09',
      expectedUpdatedAt: revokedAgain.consent.updatedAt,
    });
    assert.equal(regranted.outcome, 'applied');
    assert.deepEqual(await firstGrant(), initialGrantAt);

    // A retry of the active grant is unchanged if it gets the lock first.
    // If the revocation gets there first, the retry must lose the version check.
    for (let attempt = 0; attempt < 10; attempt += 1) {
      const observed = (await store.getConsent(userA)).updatedAt;
      const [grantRace, revokeRace] = await Promise.all([
        store.compareAndSetConsent({
          userId: userA,
          username: 'lectora',
          granted: true,
          policyVersion: '2026-12-09',
          expectedUpdatedAt: observed,
        }),
        store.compareAndSetConsent({
          userId: userA,
          username: 'lectora',
          granted: false,
          policyVersion: '2026-12-09',
          expectedUpdatedAt: observed,
        }),
      ]);
      assert.equal(revokeRace.outcome, 'applied');
      assert.ok(revokeRace.consent.updatedAt > observed);
      if (grantRace.outcome === 'unchanged') {
        assert.equal(grantRace.consent.granted, true);
        assert.equal(grantRace.consent.updatedAt, observed);
      } else {
        assert.equal(grantRace.outcome, 'conflict');
        assert.deepEqual(grantRace.consent, revokeRace.consent);
      }
      const finalConsent = await store.getConsent(userA);
      assert.equal(finalConsent.granted, false, `race ${attempt}`);
      assert.deepEqual(finalConsent, revokeRace.consent, `race ${attempt}`);
      if (attempt < 9) {
        await store.compareAndSetConsent({
          userId: userA,
          username: 'lectora',
          granted: true,
          policyVersion: '2026-12-09',
          expectedUpdatedAt: finalConsent.updatedAt,
        });
      }
    }

    // The last race iteration leaves the account revoked; opt back in before
    // exercising the consent-gated write paths.
    const current = await store.getConsent(userA);
    const regrantedForWrites = await store.compareAndSetConsent({
      userId: userA,
      username: 'lectora',
      granted: true,
      policyVersion: '2026-12-09',
      expectedUpdatedAt: current.updatedAt,
    });
    assert.equal(regrantedForWrites.outcome, 'applied');

    const event = {
      id: eventId,
      type: 'app_active',
      occurredAt: new Date().toISOString(),
      schemaVersion: 1,
      fields: { localDate: '2026-12-09', timeZone: 'America/Lima' },
    };
    const insertedEvent = await store.insertEvents({
      userId: userA,
      username: 'lectora',
      events: [event],
      policyVersion: '2026-12-09',
    });
    assert.deepEqual(insertedEvent, { outcome: 'stored', inserted: 1 });
    const retriedEvent = await store.insertEvents({
      userId: userA,
      username: 'lectora',
      events: [event],
      policyVersion: '2026-12-09',
    });
    assert.deepEqual(retriedEvent, { outcome: 'stored', inserted: 0 });

    // A second account without consent writes no event.
    assert.deepEqual(
      await store.insertEvents({
        userId: userB,
        username: null,
        events: [event],
        policyVersion: '2026-12-09',
      }),
      { outcome: 'consent_required', inserted: 0 }
    );
    await store.compareAndSetConsent({
      userId: userB,
      granted: true,
      policyVersion: '2026-12-09',
    });
    assert.deepEqual(
      await store.insertEvents({
        userId: userB,
        username: null,
        events: [event],
        policyVersion: '2026-12-09',
      }),
      { outcome: 'stored', inserted: 1 }
    );

    assert.deepEqual(await store.insertProviderUsage({
      attemptId: randomUUID(),
      userId: userA,
      username: 'lectora',
      policyVersion: '2026-12-09',
      action: 'claro',
      provider: 'deepseek',
      model: 'deepseek-test',
      outcome: 'ok',
      latencyMs: 120,
      promptTokens: 10,
      completionTokens: 5,
      totalTokens: 15,
      usageKnown: true,
    }), { inserted: true, attributed: true });
    assert.deepEqual(await store.insertProviderUsage({
      attemptId: randomUUID(),
      userId: null,
      policyVersion: '2026-12-09',
      action: 'pista',
      provider: 'deepseek',
      model: 'deepseek-test',
      outcome: 'timeout',
      latencyMs: 25_000,
      usageKnown: false,
    }), { inserted: true, attributed: false });

    await pool.query('delete from margen_accounts where user_id = $1', [userA]);
    const events = await pool.query('select count(*)::int as count from analytics_events where user_id = $1', [userA]);
    const consentRows = await pool.query('select count(*)::int as count from analytics_consent where user_id = $1', [userA]);
    assert.equal(events.rows[0].count, 0);
    assert.equal(consentRows.rows[0].count, 0);
    const spend = await pool.query(
      'select count(*)::int as count from provider_usage where user_id is null and outcome = $1',
      ['timeout']
    );
    assert.ok(spend.rows[0].count >= 1);
  } finally {
    await pool.end().catch(() => {});
    await setup.query(`drop schema if exists ${schema} cascade`).catch(() => {});
    await setup.end().catch(() => {});
  }
});

function delay(milliseconds) {
  return new Promise((resolve) => setTimeout(resolve, milliseconds));
}

/// Deterministic interleaving against a real PostgreSQL: a second connection
/// holds the consent row exactly like an in-flight revoke or insert, so the
/// other side must wait and then observe the committed state. No timing race is
/// left to chance; the only sleep is the assertion that a call is still blocked.
test('PostgreSQL consent gate serializes event inserts and usage attribution against revocation', {
  skip: connectionString ? false : 'Set MARGEN_TEST_DATABASE_URL to run against PostgreSQL.',
  timeout: 60_000,
}, async () => {
  const pg = await import('pg');
  const Pool = pg.default?.Pool ?? pg.Pool;
  const schema = `margen_gate_${randomUUID().replace(/-/g, '').slice(0, 12)}`;
  const setup = new Pool({ connectionString, max: 1 });
  await setup.query(`create schema ${schema}`);
  const pool = new Pool({
    connectionString,
    max: 6,
    options: `-c search_path=${schema}`,
  });
  const userId = randomUUID();
  const policyVersion = '2026-12-09';
  let store;
  // A grant after any consent row exists must adopt the row it observed; the
  // helper reads the current token first, like the app does.
  const regrant = async () => {
    const current = await store.getConsent(userId);
    return store.compareAndSetConsent({
      userId,
      username: 'lectora',
      granted: true,
      policyVersion,
      expectedUpdatedAt: current ? current.updatedAt : null,
    });
  };
  const revoke = (user = userId) => store.compareAndSetConsent({
    userId: user,
    granted: false,
    policyVersion,
  });
  const makeEvent = (id = randomUUID()) => ({
    id,
    type: 'app_active',
    occurredAt: new Date().toISOString(),
    schemaVersion: 1,
    fields: { localDate: '2026-12-09', timeZone: 'America/Lima' },
  });

  try {
    await pool.query(migration);
    await pool.query(statusMigration);
    await pool.query(activityMigration);
    store = createPostgresStoreFromPool(pool);
    assert.ok(store);

    assert.equal((await regrant()).outcome, 'applied');

    // 1. A revocation that already holds the row makes an event insert wait,
    //    then reject once the revocation commits. The event insert must not
    //    commit after the revoke; here it writes nothing at all.
    const revoker = await pool.connect();
    let pendingInsert;
    try {
      await revoker.query('begin');
      await revoker.query(
        'select user_id from analytics_consent where user_id = $1 for update',
        [userId]
      );
      const rejectedEvent = makeEvent();
      let insertSettled = false;
      pendingInsert = store.insertEvents({
        userId,
        username: 'lectora',
        events: [rejectedEvent],
        policyVersion,
      });
      pendingInsert.then(() => { insertSettled = true; }, () => { insertSettled = true; });
      await delay(150);
      assert.equal(insertSettled, false, 'the event insert waits for the consent row');
      await revoker.query(
        `update analytics_consent
            set granted = false, policy_version = $2, updated_at = clock_timestamp()
          where user_id = $1`,
        [userId, policyVersion]
      );
      await revoker.query('commit');
    } finally {
      revoker.release();
    }
    assert.deepEqual(await pendingInsert, { outcome: 'consent_required', inserted: 0 });
    const rejectedRows = await pool.query(
      'select count(*)::int as count from analytics_events where user_id = $1',
      [userId]
    );
    assert.equal(rejectedRows.rows[0].count, 0);
    await revoke(); // keep the row's version monotonic for the next step

    // 2. A revoke waits for an event transaction that already holds the share
    //    lock. The lock holder stands in for the insert's `for share` while the
    //    revoke is in flight, proving the revoke cannot commit mid-insert.
    const inFlightInsert = await pool.connect();
    let pendingRevoke;
    try {
      await inFlightInsert.query('begin');
      await inFlightInsert.query(
        'select user_id from analytics_consent where user_id = $1 for share',
        [userId]
      );
      let revokeSettled = false;
      pendingRevoke = revoke();
      pendingRevoke.then(() => { revokeSettled = true; }, () => { revokeSettled = true; });
      await delay(150);
      assert.equal(revokeSettled, false, 'the revocation waits for the in-flight insert lock');
      await inFlightInsert.query('commit');
    } finally {
      inFlightInsert.release();
    }
    assert.equal((await pendingRevoke).outcome, 'applied');

    // 3. A revocation committed after an insert preserves the committed row:
    //    the normal in-flight boundary, without retroactive deletion.
    assert.equal((await regrant()).outcome, 'applied');
    const keptEvent = makeEvent();
    assert.deepEqual(
      await store.insertEvents({
        userId,
        username: 'lectora',
        events: [keptEvent],
        policyVersion,
      }),
      { outcome: 'stored', inserted: 1 }
    );
    await revoke();
    const keptRows = await pool.query(
      'select count(*)::int as count from analytics_events where user_id = $1 and client_event_id = $2',
      [userId, keptEvent.id]
    );
    assert.equal(keptRows.rows[0].count, 1, 'an event that committed before the revoke stays');

    // 4. Provider usage attribution is decided under the same row lock. A
    //    revocation that commits while the insert waits leaves user_id NULL and
    //    still records the attempt.
    assert.equal((await regrant()).outcome, 'applied');
    const usageRevoker = await pool.connect();
    let pendingUsage;
    try {
      await usageRevoker.query('begin');
      await usageRevoker.query(
        'select user_id from analytics_consent where user_id = $1 for update',
        [userId]
      );
      const unassociatedAttempt = randomUUID();
      let usageSettled = false;
      pendingUsage = store.insertProviderUsage({
        attemptId: unassociatedAttempt,
        userId,
        username: 'lectora',
        policyVersion,
        action: 'claro',
        provider: 'deepseek',
        model: 'deepseek-test',
        outcome: 'ok',
        latencyMs: 90,
        promptTokens: 3,
        completionTokens: 1,
        totalTokens: 4,
        usageKnown: true,
      });
      pendingUsage.then(() => { usageSettled = true; }, () => { usageSettled = true; });
      await delay(150);
      assert.equal(usageSettled, false, 'the usage insert waits for the consent row');
      await usageRevoker.query(
        `update analytics_consent
            set granted = false, policy_version = $2, updated_at = clock_timestamp()
          where user_id = $1`,
        [userId, policyVersion]
      );
      await usageRevoker.query('commit');
      assert.deepEqual(await pendingUsage, { inserted: true, attributed: false });
      const unassociated = await pool.query(
        'select user_id, total_tokens from provider_usage where attempt_id = $1',
        [unassociatedAttempt]
      );
      assert.equal(unassociated.rows[0].user_id, null);
      assert.equal(unassociated.rows[0].total_tokens, 4);
    } finally {
      usageRevoker.release();
    }

    // 5. With the grant current, the same attempt is attributed.
    await revoke();
    assert.equal((await regrant()).outcome, 'applied');
    const attributedAttempt = randomUUID();
    assert.deepEqual(await store.insertProviderUsage({
      attemptId: attributedAttempt,
      userId,
      username: 'lectora',
      policyVersion,
      action: 'pista',
      provider: 'deepseek',
      model: 'deepseek-test',
      outcome: 'ok',
      latencyMs: 40,
      usageKnown: false,
    }), { inserted: true, attributed: true });
    const attributed = await pool.query(
      'select user_id from provider_usage where attempt_id = $1',
      [attributedAttempt]
    );
    assert.equal(attributed.rows[0].user_id, userId);

    // 6. A revocation after attribution committed keeps that row: the same
    //    in-flight boundary applies to usage.
    await revoke();
    const preserved = await pool.query(
      'select user_id from provider_usage where attempt_id = $1',
      [attributedAttempt]
    );
    assert.equal(preserved.rows[0].user_id, userId);
  } finally {
    await pool.end().catch(() => {});
    await setup.query(`drop schema if exists ${schema} cascade`).catch(() => {});
    await setup.end().catch(() => {});
  }
});

/// Moderation against a real PostgreSQL: the tombstone must outlive the account
/// row, the cascades must remove consent and events while keeping anonymous
/// spend, and a purge must serialize against an in-flight account write.
test('PostgreSQL moderation bans, deletes, and keeps a tombstone that blocks resurrection', {
  skip: connectionString ? false : 'Set MARGEN_TEST_DATABASE_URL to run against PostgreSQL.',
  timeout: 60_000,
}, async () => {
  const pg = await import('pg');
  const Pool = pg.default?.Pool ?? pg.Pool;
  const schema = `margen_admin_${randomUUID().replace(/-/g, '').slice(0, 12)}`;
  const setup = new Pool({ connectionString, max: 1 });
  await setup.query(`create schema ${schema}`);
  const pool = new Pool({
    connectionString,
    max: 4,
    options: `-c search_path=${schema}`,
  });
  const userId = randomUUID();
  const otherId = randomUUID();
  const attemptId = randomUUID();
  const policyVersion = '2026-12-09';

  try {
    await pool.query(migration);
    await pool.query(statusMigration);
    await pool.query(activityMigration);
    // The migration is additive and re-runnable: the server applies it on every
    // boot, and the version table only records it once.
    await pool.query(statusMigration);

    const store = createPostgresStoreFromPool(pool);
    assert.deepEqual(
      await store.getAccountState(userId),
      { state: 'absent', bannedAt: null, banUntil: null, banReason: null }
    );

    // A ban creates the row even for an account that never used the backend.
    const banned = await store.setAccountBan({
      userId,
      reason: 'Abuso de /v1/claro',
      until: null,
    });
    assert.equal(banned.state, 'banned');
    assert.equal(banned.changed, true);
    assert.ok(banned.bannedAt);
    assert.equal(banned.banUntil, null);
    assert.equal(banned.banReason, 'Abuso de /v1/claro');

    const repeated = await store.setAccountBan({ userId, reason: 'otra vez' });
    assert.equal(repeated.changed, false, 'a repeated ban is a retry, not a new ban');
    assert.equal(repeated.bannedAt, banned.bannedAt, 'the first ban time sticks');

    // A temporary ban whose instant is in the past is still recorded, and the
    // timestamp is returned in the same opaque microsecond format as consent.
    const temporary = await store.setAccountBan({
      userId,
      until: new Date(Date.now() - 60_000).toISOString(),
    });
    assert.ok(temporary.banUntil);
    assert.match(temporary.banUntil, /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z$/);

    const cleared = await store.clearAccountBan({ userId });
    assert.equal(cleared.changed, true);
    assert.equal(cleared.state, 'active');

    // Seed the data that a deletion must purge.
    await store.compareAndSetConsent({
      userId,
      username: 'lectora',
      granted: true,
      policyVersion,
    });
    assert.deepEqual(await store.insertEvents({
      userId,
      username: 'lectora',
      events: [{
        id: randomUUID(),
        type: 'app_active',
        occurredAt: new Date().toISOString(),
        schemaVersion: 1,
        fields: { localDate: '2026-12-09', timeZone: 'America/Lima' },
      }],
      policyVersion,
    }), { outcome: 'stored', inserted: 1 });
    await store.insertProviderUsage({
      attemptId,
      userId,
      username: 'lectora',
      policyVersion,
      action: 'claro',
      provider: 'deepseek',
      model: 'deepseek-test',
      outcome: 'ok',
      latencyMs: 80,
      totalTokens: 5,
      usageKnown: true,
    });

    // Step 1 of the saga: the tombstone and the revoked state commit together.
    const begun = await store.beginAccountDeletion({ userId });
    assert.equal(begun.created, true);
    assert.equal(begun.alreadyPurged, false);
    assert.equal((await store.getAccountState(userId)).state, 'deleted');

    await store.markSupabaseDeleted({ userId });
    const removed = await store.purgeAccountData({ userId });
    assert.deepEqual(removed, { account: true, consent: 1, events: 1, usageUnassociated: 1 });

    // The row is gone, the tombstone is not, and the token gate still sees it.
    const accountRows = await pool.query(
      'select count(*)::int as count from margen_accounts where user_id = $1',
      [userId]
    );
    assert.equal(accountRows.rows[0].count, 0);
    assert.equal((await store.getAccountState(userId)).state, 'deleted');

    const consentRows = await pool.query(
      'select count(*)::int as count from analytics_consent where user_id = $1',
      [userId]
    );
    const eventRows = await pool.query(
      'select count(*)::int as count from analytics_events where user_id = $1',
      [userId]
    );
    assert.equal(consentRows.rows[0].count, 0);
    assert.equal(eventRows.rows[0].count, 0);

    // Spend survives without the account link: only anonymous totals remain.
    const spend = await pool.query(
      'select user_id, total_tokens from provider_usage where attempt_id = $1',
      [attemptId]
    );
    assert.equal(spend.rows[0].user_id, null);
    assert.equal(spend.rows[0].total_tokens, 5);

    // A retry resumes idempotently from the recorded tombstone.
    const retried = await store.beginAccountDeletion({ userId });
    assert.equal(retried.created, false);
    assert.equal(retried.alreadyPurged, true);
    assert.ok(retried.tombstone.supabaseDeletedAt);
    assert.ok(retried.tombstone.dataPurgedAt);

    assert.equal((await store.listAccountDeletions({ state: 'pending' })).length, 0);
    assert.equal((await store.listAccountDeletions({ state: 'all' })).length, 1);

    // The audit trail survives the account it describes.
    await store.recordAdminAction({
      targetUserId: userId,
      action: 'delete',
      reason: 'Solicitud del usuario',
      actor: 'ana@equipo',
      outcome: 'applied',
    });
    const actions = await pool.query(
      'select action, actor, outcome from margen_admin_actions where target_user_id = $1',
      [userId]
    );
    assert.equal(actions.rowCount, 1);
    assert.equal(actions.rows[0].actor, 'ana@equipo');

    // A purge waits for an account row held by an in-flight write, then removes
    // it. No event can commit into a deleted account.
    await store.ensureAccount({ userId: otherId, username: 'otro' });
    await store.beginAccountDeletion({ userId: otherId });
    const inFlight = await pool.connect();
    let purge;
    try {
      await inFlight.query('begin');
      await inFlight.query(
        'select user_id from margen_accounts where user_id = $1 for update',
        [otherId]
      );
      let settled = false;
      purge = store.purgeAccountData({ userId: otherId });
      purge.then(() => { settled = true; }, () => { settled = true; });
      await delay(150);
      assert.equal(settled, false, 'the purge waits for the in-flight account lock');
      await inFlight.query('commit');
    } finally {
      inFlight.release();
    }
    assert.equal((await purge).account, true);
    assert.equal((await store.getAccountState(otherId)).state, 'deleted');
  } finally {
    await pool.end().catch(() => {});
    await setup.query(`drop schema if exists ${schema} cascade`).catch(() => {});
    await setup.end().catch(() => {});
  }
});

/// The tombstone must also stop the store itself, not just the request gate:
/// a write that was already in flight when the deletion committed must not
/// recreate the account row.
test('PostgreSQL never recreates a tombstoned account from a late write', {
  skip: connectionString ? false : 'Set MARGEN_TEST_DATABASE_URL to run against PostgreSQL.',
  timeout: 60_000,
}, async () => {
  const pg = await import('pg');
  const Pool = pg.default?.Pool ?? pg.Pool;
  const schema = `margen_tomb_${randomUUID().replace(/-/g, '').slice(0, 12)}`;
  const setup = new Pool({ connectionString, max: 1 });
  await setup.query(`create schema ${schema}`);
  const pool = new Pool({ connectionString, max: 2, options: `-c search_path=${schema}` });
  const userId = randomUUID();
  try {
    await pool.query(migration);
    await pool.query(statusMigration);
    await pool.query(activityMigration);
    const store = createPostgresStoreFromPool(pool);

    await store.beginAccountDeletion({ userId });
    await store.purgeAccountData({ userId });

    await store.ensureAccount({ userId, username: 'lectora' });
    const rows = await pool.query(
      'select count(*)::int as count from margen_accounts where user_id = $1',
      [userId]
    );
    assert.equal(rows.rows[0].count, 0);

    assert.equal(
      (await store.compareAndSetConsent({ userId, granted: true, policyVersion: '2026-12-09' })).outcome,
      'conflict'
    );
    assert.equal(
      (await store.insertEvents({ userId, events: [], policyVersion: '2026-12-09' })).outcome,
      'consent_required'
    );
    assert.equal((await store.setAccountBan({ userId })).blocked, true);
    assert.equal((await store.getAccountState(userId)).state, 'deleted');
  } finally {
    await pool.end().catch(() => {});
    await setup.query(`drop schema if exists ${schema} cascade`).catch(() => {});
    await setup.end().catch(() => {});
  }
});
