import { createHash, timingSafeEqual } from 'node:crypto';
import { bearerToken, normalizeSupabaseURL } from './auth.mjs';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_REASON_CHARS = 200;
const MAX_ACTOR_CHARS = 100;
const SUPABASE_TIMEOUT_MS = 5_000;
/// 100 years: Supabase reads `ban_duration` as a Go duration, and `none` lifts
/// the ban. There is no unit for days.
const PERMANENT_BAN = '876000h';
const BAN_FIELDS = new Set(['reason', 'until', 'actor']);
const DELETE_FIELDS = new Set(['confirmUserId', 'reason', 'actor']);

/// A moderation problem that maps to a client-facing status without carrying
/// user content, tokens, or the operator's secret into the message.
export class AdminError extends Error {
  constructor(status, message, code = 'admin_error') {
    super(message);
    this.status = status;
    this.code = code;
  }
}

function isPlainObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function digest(value) {
  return createHash('sha256').update(String(value)).digest();
}

/// Constant-time comparison over fixed-size digests, so neither the content nor
/// the length of the provided token leaks through timing.
function sameSecret(provided, expected) {
  return timingSafeEqual(digest(provided), digest(expected));
}

function requireUserId(raw) {
  if (typeof raw !== 'string' || !UUID.test(raw)) {
    throw new AdminError(400, 'El identificador de la cuenta no es válido.', 'invalid_user_id');
  }
  return raw.toLowerCase();
}

function optionalText(value, maxLength, message) {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'string') throw new AdminError(400, message, 'invalid_request');
  const trimmed = value.trim();
  if (!trimmed) return null;
  if ([...trimmed].length > maxLength) throw new AdminError(413, message, 'invalid_request');
  return trimmed;
}

function rejectUnknownFields(input, allowed) {
  for (const key of Object.keys(input)) {
    if (!allowed.has(key)) {
      throw new AdminError(400, 'La solicitud contiene datos no permitidos.', 'invalid_request');
    }
  }
}

function validateBanInput(input) {
  const source = isPlainObject(input) ? input : {};
  rejectUnknownFields(source, BAN_FIELDS);
  const reason = optionalText(source.reason, MAX_REASON_CHARS, 'El motivo es demasiado largo.');
  const actor = optionalText(source.actor, MAX_ACTOR_CHARS, 'El operador no es válido.');
  let until = null;
  if (source.until !== undefined && source.until !== null) {
    if (typeof source.until !== 'string' || source.until.length > 64) {
      throw new AdminError(400, 'La fecha de fin del baneo no es válida.', 'invalid_request');
    }
    const parsed = new Date(source.until);
    if (Number.isNaN(parsed.getTime())) {
      throw new AdminError(400, 'La fecha de fin del baneo no es válida.', 'invalid_request');
    }
    until = parsed.toISOString();
  }
  return { reason, actor, until };
}

function validateUnbanInput(input) {
  const source = isPlainObject(input) ? input : {};
  rejectUnknownFields(source, new Set(['actor']));
  return { actor: optionalText(source.actor, MAX_ACTOR_CHARS, 'El operador no es válido.') };
}

function validateDeleteInput(input) {
  const source = isPlainObject(input) ? input : {};
  rejectUnknownFields(source, DELETE_FIELDS);
  if (typeof source.confirmUserId !== 'string' || !UUID.test(source.confirmUserId)) {
    throw new AdminError(400, 'Confirma la cuenta que vas a eliminar.', 'invalid_request');
  }
  return {
    confirmUserId: source.confirmUserId.toLowerCase(),
    reason: optionalText(source.reason, MAX_REASON_CHARS, 'El motivo es demasiado largo.'),
    actor: optionalText(source.actor, MAX_ACTOR_CHARS, 'El operador no es válido.'),
  };
}

function publicAccount(userId, state) {
  return {
    userId,
    status: state.state,
    bannedAt: state.bannedAt ?? null,
    banUntil: state.banUntil ?? null,
    reason: state.banReason ?? null,
  };
}

/// Moderation logic. The backend is the authority for bans and deletions
/// because tokens are verified locally; Supabase Auth is updated afterwards so
/// credentials stop refreshing, but a Supabase outage never reopens access.
export function createAdminService({
  store,
  env = process.env,
  fetchImpl = globalThis.fetch,
  now = () => new Date(),
  log = () => {},
} = {}) {
  if (!store) throw new Error('A store is required for moderation.');

  const adminToken = env.MARGEN_ADMIN_TOKEN?.trim() || '';
  const supabaseURL = normalizeSupabaseURL(env.SUPABASE_URL);
  const serviceKey = env.SUPABASE_SERVICE_ROLE_KEY?.trim() ||
    env.SUPABASE_SECRET_KEY?.trim() ||
    '';
  const supabaseConfigured = Boolean(supabaseURL && serviceKey);
  const configured = Boolean(adminToken);

  async function supabaseRequest(method, path, body) {
    let response;
    try {
      response = await fetchImpl(`${supabaseURL}/auth/v1/admin${path}`, {
        method,
        headers: {
          apikey: serviceKey,
          Authorization: `Bearer ${serviceKey}`,
          'Content-Type': 'application/json',
        },
        body: body === undefined ? undefined : JSON.stringify(body),
        signal: AbortSignal.timeout(SUPABASE_TIMEOUT_MS),
        redirect: 'error',
      });
    } catch {
      throw new AdminError(503, 'No se pudo hablar con Supabase Auth.', 'auth_unavailable');
    }
    // A missing user is not a transport failure; each caller decides what it
    // means. Everything else outside 2xx is a real rejection.
    if (!response.ok && response.status !== 404) {
      await response.body?.cancel?.().catch?.(() => {});
      throw new AdminError(502, 'Supabase Auth rechazó la operación.', 'auth_rejected');
    }
    await response.body?.cancel?.().catch?.(() => {});
    return response.status;
  }

  function banDurationFor(until) {
    if (!until) return PERMANENT_BAN;
    const seconds = Math.ceil((Date.parse(until) - now().getTime()) / 1_000);
    return `${Math.max(1, seconds)}s`;
  }

  async function recordAction({ targetUserId, action, reason, actor, outcome }) {
    try {
      await store.recordAdminAction({ targetUserId, action, reason, actor, outcome });
    } catch (error) {
      // The moderation change already happened; a missing audit row must not
      // turn it into a failed request. Only the error class is logged.
      log(error);
    }
  }

  /// Runs on every authenticated request. A ban or deletion therefore takes
  /// effect on the next call instead of when the access token expires.
  ///
  /// If the state read fails, `required` decides the policy. Consent and
  /// account routes cannot work without the database anyway, so they fail
  /// closed. Provider routes are optional-identity and analytics failures never
  /// fail the reader, so they keep working: a database outage must not take the
  /// reader's AI down with it. The bypass lasts only as long as the outage.
  async function assertActive(identity, { required = false } = {}) {
    if (!identity?.userId) return;
    let state;
    try {
      state = await store.getAccountState(identity.userId);
    } catch (error) {
      log(error);
      if (required) {
        throw new AdminError(
          503,
          'No se pudo comprobar la cuenta ahora mismo.',
          'moderation_unavailable'
        );
      }
      return;
    }
    if (state.state === 'deleted') {
      throw new AdminError(
        401,
        'Esta cuenta ya no existe. Inicia sesión de nuevo.',
        'account_deleted'
      );
    }
    // An expired temporary ban is over without a background job.
    const banned = state.state === 'banned' &&
      (!state.banUntil || Date.parse(state.banUntil) > now().getTime());
    if (banned) {
      throw new AdminError(403, 'Esta cuenta está suspendida.', 'account_banned');
    }
    // `absent` is allowed: the first authenticated action creates the row.
  }

  function requireAdmin(request) {
    if (!configured) {
      throw new AdminError(
        503,
        'Configura el panel de administración en el servidor.',
        'admin_not_configured'
      );
    }
    const provided = bearerToken(request, 'authorization');
    if (!provided || !sameSecret(provided, adminToken)) {
      throw new AdminError(401, 'No autorizado.', 'admin_unauthorized');
    }
  }

  async function ban({ userId, input }) {
    const target = requireUserId(userId);
    const { reason, actor, until } = validateBanInput(input);
    const state = await store.getAccountState(target);
    if (state.state === 'deleted') {
      throw new AdminError(409, 'La cuenta ya está eliminada.', 'account_deleted');
    }

    const result = await store.setAccountBan({ userId: target, reason, until });
    // The store closes the race with a concurrent deletion: a ban can never
    // recreate a tombstoned account.
    if (result.blocked) {
      throw new AdminError(409, 'La cuenta ya está eliminada.', 'account_deleted');
    }

    // The local ban already holds. Supabase only stops sign-in and refresh, so
    // a failure here is reported but never rolls the ban back.
    const duration = banDurationFor(until);
    let supabase;
    try {
      const status = await supabaseRequest('PUT', `/users/${target}`, { ban_duration: duration });
      supabase = status === 404
        ? { banned: false, error: 'user_absent' }
        : { banned: true, banDuration: duration };
    } catch (error) {
      supabase = { banned: false, error: error.code ?? 'auth_unavailable' };
      log(error);
    }

    await recordAction({
      targetUserId: target,
      action: 'ban',
      reason,
      actor,
      outcome: result.changed ? 'applied' : 'unchanged',
    });

    return {
      status: 200,
      body: {
        account: publicAccount(target, {
          state: result.state,
          bannedAt: result.bannedAt,
          banUntil: result.banUntil,
          banReason: result.banReason,
        }),
        supabase,
      },
    };
  }

  async function unban({ userId, input }) {
    const target = requireUserId(userId);
    const { actor } = validateUnbanInput(input);
    const state = await store.getAccountState(target);
    if (state.state === 'deleted') {
      throw new AdminError(409, 'La cuenta ya está eliminada.', 'account_deleted');
    }

    const result = await store.clearAccountBan({ userId: target });

    let supabase;
    try {
      const status = await supabaseRequest('PUT', `/users/${target}`, { ban_duration: 'none' });
      supabase = status === 404
        ? { banned: false, error: 'user_absent' }
        : { banned: false };
    } catch (error) {
      supabase = { banned: true, error: error.code ?? 'auth_unavailable' };
      log(error);
    }

    await recordAction({
      targetUserId: target,
      action: 'unban',
      actor,
      outcome: result.changed ? 'applied' : 'unchanged',
    });

    return {
      status: 200,
      body: {
        account: publicAccount(target, { state: result.state }),
        supabase,
      },
    };
  }

  /// Deletion is a saga: tombstone first (access dies at commit), then Supabase
  /// Auth, then the data purge. A failure after the tombstone returns 202 and a
  /// retry resumes, because the access is already revoked.
  async function remove({ userId, input }) {
    const target = requireUserId(userId);
    const { confirmUserId, reason, actor } = validateDeleteInput(input);
    if (confirmUserId !== target) {
      throw new AdminError(
        400,
        'La confirmación no coincide con la cuenta.',
        'confirm_mismatch'
      );
    }
    // Fail closed: without the admin API the credentials would stay alive while
    // the data disappears, and a valid token could sign back in.
    if (!supabaseConfigured) {
      throw new AdminError(
        503,
        'Configura la clave de servicio de Supabase en el servidor.',
        'auth_admin_not_configured'
      );
    }

    const begun = await store.beginAccountDeletion({ userId: target });
    const retry = !begun.created;
    const audit = retry ? 'delete_retry' : 'delete';

    if (begun.alreadyPurged) {
      return {
        status: 200,
        body: {
          userId: target,
          state: 'deleted',
          supabase: begun.tombstone.supabaseDeletedAt ? 'deleted' : 'already_absent',
          removed: { account: false, consent: 0, events: 0, usageUnassociated: 0 },
        },
      };
    }

    let supabaseState = begun.tombstone.supabaseDeletedAt ? 'deleted' : null;
    if (!supabaseState) {
      try {
        const status = await supabaseRequest('DELETE', `/users/${target}`, {
          should_soft_delete: false,
        });
        supabaseState = status === 404 ? 'already_absent' : 'deleted';
      } catch (error) {
        log(error);
        await recordAction({
          targetUserId: target,
          action: audit,
          reason,
          actor,
          outcome: 'pending',
        });
        return {
          status: 202,
          body: {
            userId: target,
            state: 'access_revoked_pending_auth_deletion',
            supabase: { error: error.code ?? 'auth_unavailable' },
            retryable: true,
          },
        };
      }
      await store.markSupabaseDeleted({ userId: target });
    }

    const removed = await store.purgeAccountData({ userId: target });
    await recordAction({
      targetUserId: target,
      action: audit,
      reason,
      actor,
      outcome: 'applied',
    });

    return {
      status: 200,
      body: { userId: target, state: 'deleted', supabase: supabaseState, removed },
    };
  }

  async function account({ userId }) {
    const target = requireUserId(userId);
    const state = await store.getAccountState(target);
    if (state.state === 'absent') {
      throw new AdminError(404, 'No existe una cuenta con ese identificador.', 'account_not_found');
    }
    return {
      status: 200,
      body: { account: publicAccount(target, state) },
    };
  }

  async function pendingDeletions({ state = 'pending' } = {}) {
    if (state !== 'pending' && state !== 'all') {
      throw new AdminError(400, 'El filtro no es válido.', 'invalid_request');
    }
    const deletions = await store.listAccountDeletions({ state, limit: 200 });
    return { status: 200, body: { deletions } };
  }

  return {
    configured,
    supabaseConfigured,
    requireAdmin,
    assertActive,
    ban,
    unban,
    remove,
    account,
    pendingDeletions,
  };
}