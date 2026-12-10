import assert from 'node:assert/strict';
import test from 'node:test';
import { createHmac } from 'node:crypto';
import { createMargenServer } from '../app.mjs';
import { createMemoryStore } from '../store.mjs';

const SECRET = 'test-supabase-jwt-secret-with-enough-length';
const ISSUER = 'https://test.supabase.co/auth/v1';
const ADMIN_TOKEN = 'admin-token-with-at-least-32-bytes-of-entropy';
const USER_ID = '3f0b1a52-2a5e-4c5c-9a8e-52f3d1c0b111';
const OTHER_ID = '9d2c8b41-7f3a-4e6b-8c1d-0a5e2f7b4c33';

const ENV = {
  DEEPSEEK_API_KEY: 'test-key',
  DEEPSEEK_BASE_URL: 'https://llm.example/v1',
  DEEPSEEK_MODEL: 'deepseek-test',
  DEEPGRAM_API_KEY: 'deepgram-key',
  DEEPGRAM_VOICE_ES: 'voice-es',
  DEEPGRAM_VOICE_EN: 'voice-en',
  SUPABASE_URL: 'https://test.supabase.co',
  SUPABASE_JWT_SECRET: SECRET,
  MARGEN_ADMIN_TOKEN: ADMIN_TOKEN,
  SUPABASE_SERVICE_ROLE_KEY: 'service-role-key',
};

const POLICY = '2026-12-09';
const nowSeconds = () => Math.floor(Date.now() / 1000);

function encode(value) {
  return Buffer.from(JSON.stringify(value)).toString('base64url');
}

function sign(claims, { secret = SECRET, header = {} } = {}) {
  const headerValue = encode({ alg: 'HS256', typ: 'JWT', ...header });
  const payload = encode({
    sub: USER_ID,
    role: 'authenticated',
    aud: 'authenticated',
    iss: ISSUER,
    iat: nowSeconds() - 30,
    exp: nowSeconds() + 3_600,
    ...claims,
  });
  const input = `${headerValue}.${payload}`;
  const signature = createHmac('sha256', secret).update(input).digest('base64url');
  return `${input}.${signature}`;
}

function token(userId = USER_ID) {
  return sign({ sub: userId });
}

/// Stands in for both the chat-completions provider and the Supabase admin API.
/// `failAuth` flips at runtime so the same server can survive an outage and be
/// retried, like the dashboard retries a 202.
function supabaseStub({ failAuth = false, missingUser = null } = {}) {
  const state = { failAuth, authCalls: [], chatCalls: 0, missingUser };
  const fetchImpl = async (url, init = {}) => {
    const href = String(url);
    if (href.startsWith('https://test.supabase.co/auth/v1/admin')) {
      if (state.failAuth) throw new Error('network down');
      state.authCalls.push({
        url: href,
        method: init.method,
        body: init.body ? JSON.parse(init.body) : null,
      });
      if (state.missingUser && href.endsWith(`/${state.missingUser}`)) {
        return new Response(null, { status: 404 });
      }
      return new Response(null, { status: 200 });
    }
    state.chatCalls += 1;
    return new Response(JSON.stringify({
      choices: [{ message: { content: JSON.stringify({ text: 'ok' }) }, finish_reason: 'stop' }],
    }), { status: 200, headers: { 'content-type': 'application/json' } });
  };
  return { state, fetchImpl };
}

async function start(t, {
  env = ENV,
  stub = supabaseStub(),
  store = createMemoryStore(),
} = {}) {
  const server = createMargenServer({
    fetchImpl: stub.fetchImpl,
    env,
    analyticsStore: store,
    onStoreError: () => {},
    onAdminError: () => {},
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${server.address().port}`;
  t.after(() => new Promise((resolve) => server.close(resolve)));
  return { base, store, stub };
}

function adminPost(base, path, body, adminToken = ADMIN_TOKEN) {
  const headers = { 'content-type': 'application/json' };
  if (adminToken) headers.authorization = `Bearer ${adminToken}`;
  return fetch(base + path, {
    method: 'POST',
    headers,
    body: JSON.stringify(body ?? {}),
  });
}

function session(base, accessToken) {
  return fetch(base + `${'/v1/account/session'}`, {
    headers: accessToken ? { 'x-supabase-auth': `Bearer ${accessToken}` } : {},
  });
}

function claro(base, accessToken) {
  return fetch(`${base}/v1/claro`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      ...(accessToken ? { 'x-supabase-auth': `Bearer ${accessToken}` } : {}),
    },
    body: JSON.stringify({ paragraph: 'Una oración para reescribir.' }),
  });
}

async function currentState(store, userId = USER_ID) {
  return store.getAccountState(userId);
}

test('moderation routes require their own secret and fail closed', async (t) => {
  // No admin token configured: every admin route answers 503 and nothing else
  // is reachable through it.
  const unconfigured = await start(t, { env: { ...ENV, MARGEN_ADMIN_TOKEN: '' } });
  const off = await adminPost(unconfigured.base, `/v1/admin/accounts/${USER_ID}/ban`, {});
  assert.equal(off.status, 503);
  assert.equal((await off.json()).code, 'admin_not_configured');

  const { base } = await start(t);

  const anonymous = await fetch(`${base}/v1/admin/accounts/${USER_ID}/ban`, { method: 'POST' });
  assert.equal(anonymous.status, 401);
  assert.equal((await anonymous.json()).code, 'admin_unauthorized');

  // A wrong token and an unknown account look identical: the route never says
  // whether a user exists before the caller is authorized.
  const wrong = await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, {}, 'wrong-token');
  assert.equal(wrong.status, 401);
  assert.equal((await wrong.json()).code, 'admin_unauthorized');

  // Unknown admin subpaths are checked for the token first, so probing the
  // route table reveals nothing either.
  const unknown = await fetch(`${base}/v1/admin/whatever`);
  assert.equal(unknown.status, 401);
});

test('the app token cannot reach the admin routes', async (t) => {
  const appToken = 'app-token-shipped-in-the-build';
  const { base } = await start(t, { env: { ...ENV, MARGEN_API_TOKEN: appToken } });

  const withAppToken = await fetch(`${base}/v1/admin/accounts/${USER_ID}/ban`, {
    method: 'POST',
    headers: { authorization: `Bearer ${appToken}`, 'content-type': 'application/json' },
    body: '{}',
  });
  assert.equal(withAppToken.status, 401);
  assert.equal((await withAppToken.json()).code, 'admin_unauthorized');

  // The admin token is not accepted on the reader routes either.
  const adminOnProvider = await fetch(`${base}/v1/claro`, {
    method: 'POST',
    headers: { authorization: `Bearer ${ADMIN_TOKEN}`, 'content-type': 'application/json' },
    body: JSON.stringify({ paragraph: 'Hola.' }),
  });
  assert.equal(adminOnProvider.status, 401);

  // And the app token still works for what it is for.
  const normal = await fetch(`${base}/v1/claro`, {
    method: 'POST',
    headers: { authorization: `Bearer ${appToken}`, 'content-type': 'application/json' },
    body: JSON.stringify({ paragraph: 'Hola.' }),
  });
  assert.equal(normal.status, 200);
});

test('a ban blocks every account-bound route on the next request', async (t) => {
  const { base, store, stub } = await start(t);
  const accessToken = token();
  const otherToken = token(OTHER_ID);

  assert.equal((await session(base, accessToken)).status, 200);

  const banned = await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, {
    reason: 'Abuso de /v1/claro',
    actor: 'ana@equipo',
  });
  assert.equal(banned.status, 200);
  const bannedBody = await banned.json();
  assert.equal(bannedBody.account.status, 'banned');
  assert.equal(bannedBody.account.reason, 'Abuso de /v1/claro');
  assert.equal(bannedBody.supabase.banned, true);
  assert.equal(bannedBody.supabase.banDuration, '876000h');

  // Session, analytics, and provider routes all refuse the same account.
  const sessionResponse = await session(base, accessToken);
  assert.equal(sessionResponse.status, 403);
  assert.equal((await sessionResponse.json()).code, 'account_banned');

  const consent = await fetch(`${base}/v1/analytics/consent`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-supabase-auth': `Bearer ${accessToken}` },
    body: JSON.stringify({ granted: true, policyVersion: POLICY }),
  });
  assert.equal(consent.status, 403);
  assert.equal((await consent.json()).code, 'account_banned');

  // The provider is never reached and no spend is recorded.
  const provider = await claro(base, accessToken);
  assert.equal(provider.status, 403);
  assert.equal(stub.state.chatCalls, 0);
  assert.equal(store.providerUsage.length, 0);

  // A guest keeps working: the account is optional by design, so a ban targets
  // account-bound access, not local reading.
  assert.equal((await claro(base, null)).status, 200);

  // Another account is untouched.
  assert.equal((await session(base, otherToken)).status, 200);
});

test('banning is idempotent and keeps the first timestamp', async (t) => {
  const { base, store } = await start(t);
  const path = `/v1/admin/accounts/${USER_ID}/ban`;

  const first = await (await adminPost(base, path, { reason: 'primero' })).json();
  const second = await (await adminPost(base, path, { reason: 'segundo' })).json();

  assert.equal(second.account.bannedAt, first.account.bannedAt);
  assert.equal(second.account.reason, 'segundo');
  const outcomes = store.adminActions.map((action) => action.outcome);
  assert.deepEqual(outcomes, ['applied', 'unchanged']);
});

test('a temporary ban ends by itself', async (t) => {
  const { base } = await start(t);
  const accessToken = token();

  const response = await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, {
    until: new Date(Date.now() - 60_000).toISOString(),
  });
  assert.equal(response.status, 200);
  assert.equal((await session(base, accessToken)).status, 200);
});

test('unban restores access and lifts the Supabase ban', async (t) => {
  const { base, stub } = await start(t);
  const accessToken = token();

  await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, {});
  assert.equal((await session(base, accessToken)).status, 403);

  const unbanned = await adminPost(base, `/v1/admin/accounts/${USER_ID}/unban`, {});
  assert.equal(unbanned.status, 200);
  assert.equal((await unbanned.json()).account.status, 'active');
  assert.equal((await session(base, accessToken)).status, 200);

  const lift = stub.state.authCalls.at(-1);
  assert.equal(lift.body.ban_duration, 'none');
});

test('banning an account with no prior activity is durable', async (t) => {
  const fresh = '11111111-2222-4333-8444-555555555555';
  const { base, store } = await start(t);

  assert.equal((await currentState(store, fresh)).state, 'absent');
  const response = await adminPost(base, `/v1/admin/accounts/${fresh}/ban`, {});
  assert.equal(response.status, 200);
  assert.equal((await currentState(store, fresh)).state, 'banned');
  assert.equal((await session(base, token(fresh))).status, 403);
});

test('a Supabase failure during a ban never reopens access', async (t) => {
  const stub = supabaseStub({ failAuth: true });
  const { base } = await start(t, { stub });
  const accessToken = token();

  const response = await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, {});
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.supabase.banned, false);
  assert.equal(body.supabase.error, 'auth_unavailable');
  // The backend is the authority: the account is banned anyway.
  assert.equal((await session(base, accessToken)).status, 403);
});

test('deletion requires the exact confirmation', async (t) => {
  const { base, store } = await start(t);

  const mismatch = await adminPost(base, `/v1/admin/accounts/${USER_ID}/delete`, {
    confirmUserId: OTHER_ID,
  });
  assert.equal(mismatch.status, 400);
  assert.equal((await mismatch.json()).code, 'confirm_mismatch');

  const malformed = await adminPost(base, `/v1/admin/accounts/${USER_ID}/delete`, {
    confirmUserId: 'not-a-uuid',
  });
  assert.equal(malformed.status, 400);

  assert.equal((await currentState(store)).state, 'absent');
  assert.equal(store.tombstones.size, 0);
});

test('deletion revokes access, then purges the data and keeps anonymous spend', async (t) => {
  const { base, store } = await start(t);
  const accessToken = token();

  await store.compareAndSetConsent({
    userId: USER_ID,
    username: 'lectora',
    granted: true,
    policyVersion: POLICY,
  });
  await store.insertEvents({
    userId: USER_ID,
    username: 'lectora',
    events: [{
      id: '0cbb6f53-5c8e-4a4e-9f3d-2f1b1f5f5a01',
      type: 'app_active',
      occurredAt: new Date().toISOString(),
      schemaVersion: 1,
      fields: { localDate: '2026-12-09', timeZone: 'America/Lima' },
    }],
    policyVersion: POLICY,
  });
  await store.insertProviderUsage({
    attemptId: '2cbb6f53-5c8e-4a4e-9f3d-2f1b1f5f5a02',
    userId: USER_ID,
    username: 'lectora',
    policyVersion: POLICY,
    action: 'claro',
    provider: 'deepseek',
    model: 'deepseek-test',
    outcome: 'ok',
    latencyMs: 90,
    totalTokens: 12,
    usageKnown: true,
  });

  const deleted = await adminPost(base, `/v1/admin/accounts/${USER_ID}/delete`, {
    confirmUserId: USER_ID,
    reason: 'Solicitud del usuario',
  });
  assert.equal(deleted.status, 200);
  const body = await deleted.json();
  assert.equal(body.state, 'deleted');
  assert.equal(body.supabase, 'deleted');
  assert.deepEqual(body.removed, { account: true, consent: 1, events: 1, usageUnassociated: 1 });

  // Consent and events are gone; the spend row survives without the link.
  assert.equal(store.events.size, 0);
  assert.equal(store.accounts.has(USER_ID), false);
  assert.equal(store.providerUsage.length, 1);
  assert.equal(store.providerUsage[0].userId, null);
  assert.equal(store.providerUsage[0].totalTokens, 12);

  // The tombstone outlives the row, so the still-valid token cannot recreate
  // the account and is refused as a dead credential.
  assert.equal(store.tombstones.has(USER_ID), true);
  const afterDelete = await session(base, accessToken);
  assert.equal(afterDelete.status, 401);
  assert.equal((await afterDelete.json()).code, 'account_deleted');
  assert.equal(store.accounts.has(USER_ID), false);

  const audit = store.adminActions.at(-1);
  assert.equal(audit.action, 'delete');
  assert.equal(audit.outcome, 'applied');
});

test('deleting twice is idempotent', async (t) => {
  const { base } = await start(t);
  const path = `/v1/admin/accounts/${USER_ID}/delete`;
  const body = { confirmUserId: USER_ID };

  assert.equal((await adminPost(base, path, body)).status, 200);
  const second = await adminPost(base, path, body);
  assert.equal(second.status, 200);
  const payload = await second.json();
  assert.equal(payload.state, 'deleted');
  assert.deepEqual(payload.removed, { account: false, consent: 0, events: 0, usageUnassociated: 0 });
});

test('a deletion that cannot reach Supabase returns 202 and can be retried', async (t) => {
  const stub = supabaseStub({ failAuth: true });
  const { base, store } = await start(t, { stub });
  const accessToken = token();
  const path = `/v1/admin/accounts/${USER_ID}/delete`;
  const body = { confirmUserId: USER_ID };

  const pending = await adminPost(base, path, body);
  assert.equal(pending.status, 202);
  const pendingBody = await pending.json();
  assert.equal(pendingBody.state, 'access_revoked_pending_auth_deletion');
  assert.equal(pendingBody.retryable, true);
  // Access is already gone even though the auth record still exists.
  assert.equal((await session(base, accessToken)).status, 401);
  assert.equal(store.tombstones.get(USER_ID).supabaseDeletedAt, null);

  // The dashboard retries once Supabase is back.
  stub.state.failAuth = false;
  const retried = await adminPost(base, path, body);
  assert.equal(retried.status, 200);
  const payload = await retried.json();
  assert.equal(payload.supabase, 'deleted');
  assert.ok(store.tombstones.get(USER_ID).dataPurgedAt);

  // The failing first attempt is a `delete` that ended pending; the retry is
  // recorded as a retry, so the audit trail shows the interrupted attempt.
  const actions = store.adminActions.filter((action) => action.action.startsWith('delete'));
  assert.deepEqual(actions.map((action) => action.action), ['delete', 'delete_retry']);
  assert.equal(actions[0].outcome, 'pending');
  assert.equal(actions[1].outcome, 'applied');
});

test('deletion fails closed without a Supabase service key', async (t) => {
  const { base, store } = await start(t, {
    env: { ...ENV, SUPABASE_SERVICE_ROLE_KEY: '' },
  });
  const accessToken = token();

  const response = await adminPost(base, `/v1/admin/accounts/${USER_ID}/delete`, {
    confirmUserId: USER_ID,
  });
  assert.equal(response.status, 503);
  assert.equal((await response.json()).code, 'auth_admin_not_configured');

  // Nothing was revoked or purged: credentials and data stay consistent.
  assert.equal(store.tombstones.size, 0);
  assert.equal((await session(base, accessToken)).status, 200);
});

test('a deleted account cannot be banned', async (t) => {
  const { base } = await start(t);
  await adminPost(base, `/v1/admin/accounts/${USER_ID}/delete`, { confirmUserId: USER_ID });

  const response = await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, {});
  assert.equal(response.status, 409);
  assert.equal((await response.json()).code, 'account_deleted');
});

test('deleting an identity with no Margen rows succeeds with zero counts', async (t) => {
  const absent = '22222222-3333-4444-8555-666666666666';
  const { base, store } = await start(t, {
    stub: supabaseStub({ missingUser: absent }),
  });

  const response = await adminPost(base, `/v1/admin/accounts/${absent}/delete`, {
    confirmUserId: absent,
  });
  assert.equal(response.status, 200);
  const body = await response.json();
  // Supabase already had no such user: a retry-friendly success, not an error.
  assert.equal(body.supabase, 'already_absent');
  assert.deepEqual(body.removed, { account: false, consent: 0, events: 0, usageUnassociated: 0 });
  assert.equal(store.tombstones.has(absent), true);
});

test('the admin read routes report state and pending deletions', async (t) => {
  const { base } = await start(t);

  const missing = await fetch(`${base}/v1/admin/accounts/${USER_ID}`, {
    headers: { authorization: `Bearer ${ADMIN_TOKEN}` },
  });
  assert.equal(missing.status, 404);

  await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, {});
  const account = await fetch(`${base}/v1/admin/accounts/${USER_ID}`, {
    headers: { authorization: `Bearer ${ADMIN_TOKEN}` },
  });
  assert.equal(account.status, 200);
  assert.equal((await account.json()).account.status, 'banned');

  const stub = supabaseStub({ failAuth: true });
  const other = await start(t, { stub });
  await adminPost(other.base, `/v1/admin/accounts/${OTHER_ID}/delete`, {
    confirmUserId: OTHER_ID,
  });
  const pending = await fetch(`${other.base}/v1/admin/deletions?state=pending`, {
    headers: { authorization: `Bearer ${ADMIN_TOKEN}` },
  });
  assert.equal(pending.status, 200);
  const list = await pending.json();
  assert.equal(list.deletions.length, 1);
  assert.equal(list.deletions[0].userId, OTHER_ID);
  assert.equal(list.deletions[0].dataPurgedAt, null);
});

test('moderation input is validated without touching the store', async (t) => {
  const { base, store } = await start(t);

  const badId = await adminPost(base, '/v1/admin/accounts/not-a-uuid/ban', {});
  assert.equal(badId.status, 400);
  assert.equal((await badId.json()).code, 'invalid_user_id');

  const extra = await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, { userId: OTHER_ID });
  assert.equal(extra.status, 400);

  const badUntil = await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, { until: 'mañana' });
  assert.equal(badUntil.status, 400);

  const longReason = await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, {
    reason: 'x'.repeat(201),
  });
  assert.equal(longReason.status, 413);

  assert.equal(store.adminActions.length, 0);
  assert.equal(store.accounts.size, 0);
});

test('an unban without a body is accepted', async (t) => {
  const { base } = await start(t);
  await adminPost(base, `/v1/admin/accounts/${USER_ID}/ban`, {});

  const response = await fetch(`${base}/v1/admin/accounts/${USER_ID}/unban`, {
    method: 'POST',
    headers: { authorization: `Bearer ${ADMIN_TOKEN}` },
  });
  assert.equal(response.status, 200);
});
test('a deleted account is never recreated by a late write', async (t) => {
  const { base, store } = await start(t);
  await adminPost(base, `/v1/admin/accounts/${USER_ID}/delete`, { confirmUserId: USER_ID });

  // A request that passed the gate just before the deletion committed can still
  // reach the store. The tombstone makes the account row impossible to restore,
  // so an in-flight write cannot undo the deletion.
  await store.ensureAccount({ userId: USER_ID, username: 'lectora' });
  assert.equal(store.accounts.has(USER_ID), false);

  const consent = await store.compareAndSetConsent({
    userId: USER_ID,
    granted: true,
    policyVersion: POLICY,
  });
  assert.equal(consent.outcome, 'conflict');
  assert.equal(consent.consent, null);

  const events = await store.insertEvents({
    userId: USER_ID,
    events: [],
    policyVersion: POLICY,
  });
  assert.equal(events.outcome, 'consent_required');

  const ban = await store.setAccountBan({ userId: USER_ID });
  assert.equal(ban.blocked, true);
  assert.equal(store.accounts.has(USER_ID), false);

  // The token of the deleted account is still refused, not silently guest-ed.
  const retry = await claro(base, token());
  assert.equal(retry.status, 401);
  assert.equal((await retry.json()).code, 'account_deleted');
});

test('a database outage does not take the reader down with it', async (t) => {
  const { base, store } = await start(t);
  store.getAccountState = async () => {
    throw new Error('database down');
  };

  // Provider routes are optional-identity: the reader keeps the help they asked
  // for, and the usage write that fails is already tolerated.
  const provider = await claro(base, token());
  assert.equal(provider.status, 200);

  // Routes that cannot work without the database fail closed instead of
  // letting an unverified account through.
  const sessionResponse = await session(base, token());
  assert.equal(sessionResponse.status, 503);
  assert.equal((await sessionResponse.json()).code, 'moderation_unavailable');

  const consent = await fetch(`${base}/v1/analytics/consent`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-supabase-auth': `Bearer ${token()}` },
    body: JSON.stringify({ granted: true, policyVersion: POLICY }),
  });
  assert.equal(consent.status, 503);
});
