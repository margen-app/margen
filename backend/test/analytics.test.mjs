import assert from 'node:assert/strict';
import test from 'node:test';
import { createHmac, generateKeyPairSync, randomUUID, sign as signWithKey } from 'node:crypto';
import { createMargenServer } from '../app.mjs';
import { createAnalyticsService } from '../analytics.mjs';
import { createMemoryStore, createPostgresStoreFromPool } from '../store.mjs';

const SECRET = 'test-supabase-jwt-secret-with-enough-length';
const ISSUER = 'https://test.supabase.co/auth/v1';
const USER_ID = '3f0b1a52-2a5e-4c5c-9a8e-52f3d1c0b111';

const ENV = {
  DEEPSEEK_API_KEY: 'test-key',
  DEEPSEEK_BASE_URL: 'https://llm.example/v1',
  DEEPSEEK_MODEL: 'deepseek-test',
  DEEPGRAM_API_KEY: 'deepgram-key',
  DEEPGRAM_VOICE_ES: 'voice-es',
  DEEPGRAM_VOICE_EN: 'voice-en',
  SUPABASE_URL: 'https://test.supabase.co',
  SUPABASE_JWT_SECRET: SECRET,
};

const POLICY = '2026-12-09';
const nowSeconds = () => Math.floor(Date.now() / 1000);

function encode(value) {
  return Buffer.from(JSON.stringify(value)).toString('base64url');
}

function sign(claims, { secret = SECRET, alg = 'HS256', header = {} } = {}) {
  const headerValue = encode({ alg, typ: 'JWT', ...header });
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

function identityToken(claims) {
  return sign(claims);
}

async function start(t, { fetchImpl = async () => new Response('{}'), env = ENV, store = createMemoryStore() } = {}) {
  const server = createMargenServer({ fetchImpl, env, analyticsStore: store, onStoreError: () => {} });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${server.address().port}`;
  t.after(() => new Promise((resolve) => server.close(resolve)));
  return { base, store };
}

function headers(token) {
  return {
    'content-type': 'application/json',
    ...(token ? { 'x-supabase-auth': `Bearer ${token}` } : {}),
  };
}

function post(base, path, body, token) {
  return fetch(base + path, {
    method: 'POST',
    headers: headers(token),
    body: JSON.stringify(body),
  });
}

function chatResponse(payload, { usage, finish = 'stop' } = {}) {
  const body = {
    choices: [{ message: { content: JSON.stringify(payload) }, finish_reason: finish }],
  };
  if (usage) body.usage = usage;
  return new Response(JSON.stringify(body), {
    status: 200,
    headers: { 'content-type': 'application/json' },
  });
}

function event(overrides = {}) {
  return {
    id: '0cbb6f53-5c8e-4a4e-9f3d-2f1b1f5f5a01',
    type: 'app_active',
    occurredAt: new Date().toISOString(),
    schemaVersion: 1,
    fields: { localDate: '2026-12-09', timeZone: 'America/Lima' },
    ...overrides,
  };
}

async function grantConsent(base, token = identityToken()) {
  const response = await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: POLICY,
  }, token);
  assert.equal(response.status, 200);
  return response.json();
}

test('analytics rejects missing, tampered, expired, and wrong-audience tokens', async (t) => {
  const { base } = await start(t);
  const valid = identityToken();

  const cases = [
    [undefined, 401],
    [valid.slice(0, -2) + 'aa', 401],
    [identityToken({ exp: nowSeconds() - 3_600 }), 401],
    [identityToken({ iss: 'https://other.example/auth/v1' }), 401],
    [identityToken({ aud: 'service_role' }), 401],
    [identityToken({ role: undefined }), 403],
    [identityToken({ role: 'service_role' }), 403],
    [`${encode({ alg: 'none', typ: 'JWT' })}.${encode({ sub: USER_ID })}.`, 401],
    [sign({}, { secret: 'a-different-secret-with-enough-length' }), 401],
  ];
  for (const [token, status] of cases) {
    const response = await post(base, '/v1/analytics/events', { events: [event()] }, token);
    assert.equal(response.status, status, `token ${String(token).slice(0, 20)}`);
  }
});

test('analytics requires explicit consent and stops after revoking it', async (t) => {
  const { base, store } = await start(t);
  const token = identityToken();

  const before = await post(base, '/v1/analytics/events', { events: [event()] }, token);
  assert.equal(before.status, 403);
  assert.equal((await before.json()).code, 'consent_required');
  assert.equal(store.events.size, 0);

  await grantConsent(base, token);
  const accepted = await post(base, '/v1/analytics/events', { events: [event()] }, token);
  assert.equal(accepted.status, 200);
  assert.deepEqual(await accepted.json(), { accepted: 1, inserted: 1 });

  const revoked = await post(base, '/v1/analytics/consent', {
    granted: false,
    policyVersion: POLICY,
  }, token);
  assert.equal(revoked.status, 200);
  assert.equal((await revoked.json()).analyticsConsent.granted, false);

  const after = await post(base, '/v1/analytics/events', { events: [event()] }, token);
  assert.equal(after.status, 403);
});

test('analytics stores whitelisted fields only and deduplicates retries per account', async (t) => {
  const { base, store } = await start(t);
  const token = identityToken();
  await grantConsent(base, token);

  const first = await post(base, '/v1/analytics/events', {
    events: [event({
      type: 'reading_interval',
      fields: {
        sessionId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
        format: 'epub',
        startedAt: new Date(Date.now() - 60_000).toISOString(),
        endedAt: new Date().toISOString(),
        seconds: 60,
      },
    })],
  }, token);
  assert.equal(first.status, 200);
  assert.equal((await first.json()).inserted, 1);

  const retry = await post(base, '/v1/analytics/events', {
    events: [event({
      type: 'reading_interval',
      fields: {
        sessionId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
        format: 'epub',
        startedAt: new Date(Date.now() - 60_000).toISOString(),
        endedAt: new Date().toISOString(),
        seconds: 60,
      },
    })],
  }, token);
  assert.equal(retry.status, 200);
  assert.deepEqual(await retry.json(), { accepted: 1, inserted: 0 });

  assert.equal(store.events.size, 1);
  const [stored] = [...store.events.values()];
  assert.deepEqual(Object.keys(stored.fields).sort(), ['endedAt', 'format', 'seconds', 'sessionId', 'startedAt']);
  assert.equal(stored.userId, USER_ID);
  assert.equal(stored.type, 'reading_interval');
});

test('analytics rejects identity in the body, unknown fields and free text', async (t) => {
  const { base, store } = await start(t);
  const token = identityToken();
  await grantConsent(base, token);

  const attempts = [
    [{ events: [event({ userId: USER_ID })] }, 400],
    [{ events: [event({ user_id: USER_ID })] }, 400],
    [{ events: [event({ fields: { localDate: '2026-12-09', timeZone: 'America/Lima', title: 'Don Quijote' } })] }, 400],
    [{ events: [event({ fields: { localDate: '2026-12-09', timeZone: 'America/Lima', paragraph: 'texto' } })] }, 400],
    [{ events: [event({ type: 'book_opened', fields: {} })] }, 400],
    [{ events: [event({ occurredAt: 'no-es-fecha' })] }, 400],
    [{ events: [event({ occurredAt: new Date(Date.now() - 40 * 24 * 3_600_000).toISOString() })] }, 400],
    [{ events: [event({ occurredAt: new Date(Date.now() + 10 * 60_000).toISOString() })] }, 400],
    [{ events: [event({ schemaVersion: 2 })] }, 400],
    [{ events: [event({ fields: { localDate: '09/12/2026', timeZone: 'America/Lima' } })] }, 400],
    [{ events: [event({ fields: { localDate: '2026-12-09', timeZone: 'http://tracker' } })] }, 400],
    [{ events: [event({ id: 'not-a-uuid' })] }, 400],
  ];
  for (const [body, status] of attempts) {
    const response = await post(base, '/v1/analytics/events', body, token);
    assert.equal(response.status, status, JSON.stringify(body).slice(0, 120));
  }

  const wrongDuration = await post(base, '/v1/analytics/events', {
    events: [event({
      type: 'reading_interval',
      fields: {
        sessionId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
        format: 'txt',
        startedAt: new Date(Date.now() - 10_000).toISOString(),
        endedAt: new Date().toISOString(),
        seconds: 3_600,
      },
    })],
  }, token);
  assert.equal(wrongDuration.status, 400);

  const duplicate = await post(base, '/v1/analytics/events', {
    events: [event(), event()],
  }, token);
  assert.equal(duplicate.status, 400);
  assert.equal(store.events.size, 0);
});

test('Repaso analytics accept aggregate counts without a review or source link', async (t) => {
  const { base, store } = await start(t);
  const token = identityToken();
  await grantConsent(base, token);

  const started = await post(base, '/v1/analytics/events', {
    events: [event({
      type: 'review_started',
      fields: { questionCount: 3 },
    })],
  }, token);
  assert.equal(started.status, 200);

  const linked = await post(base, '/v1/analytics/events', {
    events: [event({
      type: 'review_completed',
      fields: { attemptId: USER_ID, questionCount: 3, durationSeconds: 120 },
    })],
  }, token);
  assert.equal(linked.status, 400);

  const [stored] = [...store.events.values()];
  assert.deepEqual(stored.fields, { questionCount: 3 });
});

test('analytics links imports, reading, listening, and review without source content', async (t) => {
  const { base, store } = await start(t);
  const token = identityToken();
  const documentId = 'a'.repeat(64);
  const attemptId = 'b'.repeat(64);
  const startedAt = new Date(Date.now() - 60_000).toISOString();
  const endedAt = new Date().toISOString();
  const interval = { sessionId: USER_ID, format: 'epub', startedAt, endedAt, seconds: 60, documentId };
  const imported = { operationId: USER_ID, format: 'epub', origin: 'manual', result: 'completed', documentId };
  const events = [
    event({ type: 'import_finished', fields: imported }),
    event({ type: 'reading_interval', occurredAt: startedAt, fields: interval }),
    event({ type: 'listening_interval', occurredAt: startedAt, fields: { ...interval, voiceEngine: 'native' } }),
    event({ type: 'review_started', fields: { attemptId, questionCount: 3 } }),
    event({ type: 'review_completed', fields: { attemptId, questionCount: 3, durationSeconds: 60 } }),
    event({ type: 'help_shown', fields: { action: 'pista' } }),
  ].map(item => ({ ...item, id: randomUUID() }));
  assert.equal((await post(base, '/v1/analytics/events', { events }, token)).status, 403);
  await grantConsent(base, token);

  const first = await post(base, '/v1/analytics/events', { events }, token);
  assert.equal(first.status, 200);
  assert.deepEqual(await first.json(), { accepted: 6, inserted: 6 });
  const retry = await post(base, '/v1/analytics/events', { events }, token);
  assert.deepEqual(await retry.json(), { accepted: 6, inserted: 0 });

  const stored = [...store.events.values()];
  assert.deepEqual(stored.map(e => e.fields.documentId).filter(Boolean), Array(3).fill(documentId));
  assert.deepEqual(stored.map(e => e.fields.attemptId).filter(Boolean), Array(2).fill(attemptId));
  assert.deepEqual(stored.find(e => e.type === 'help_shown').fields, { action: 'pista' });

  for (const invalid of [
    event({ type: 'import_finished', fields: { ...imported, result: 'failed' } }),
    event({ type: 'reading_interval', fields: { ...interval, documentId: USER_ID } }),
    event({ type: 'review_started', fields: { attemptId, questionCount: 3, documentId } }),
    event({ type: 'help_shown', fields: { action: 'repaso' } }),
    event({ type: 'help_shown', fields: { action: 'claro', text: 'contenido' } }),
  ]) {
    assert.equal((await post(base, '/v1/analytics/events', { events: [invalid] }, token)).status, 400);
  }
});

test('analytics bounds batches, event names, and consent policy versions', async (t) => {
  const { base } = await start(t);
  const token = identityToken();

  const badPolicy = await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: '2020-01-01',
  }, token);
  assert.equal(badPolicy.status, 400);
  assert.equal((await badPolicy.json()).code, 'unsupported_policy');

  const extra = await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: POLICY,
    email: 'reader@example.com',
  }, token);
  assert.equal(extra.status, 400);

  await grantConsent(base, token);
  const batch = Array.from({ length: 51 }, (_, index) => event({
    id: `00000000-0000-4000-8000-${String(index).padStart(12, '0')}`,
  }));
  const tooMany = await post(base, '/v1/analytics/events', { events: batch }, token);
  assert.equal(tooMany.status, 413);

  const wrongMethod = await fetch(`${base}/v1/analytics/events`, { headers: headers(token) });
  assert.equal(wrongMethod.status, 405);
});

test('session route returns the account consent state from the verified token only', async (t) => {
  const { base } = await start(t);
  const token = identityToken({ user_metadata: { username: 'lectora' } });

  const response = await fetch(`${base}/v1/account/session`, { headers: headers(token) });
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.userId, USER_ID);
  assert.equal(body.analyticsConsent.granted, false);

  await grantConsent(base, token);
  const granted = await (await fetch(`${base}/v1/account/session`, { headers: headers(token) })).json();
  assert.deepEqual(granted.analyticsConsent.granted, true);
  assert.equal(granted.analyticsConsent.policyVersion, POLICY);
});

test('a stale opt-in cannot override a newer server revocation', async (t) => {
  const { base, store } = await start(t);
  const token = identityToken();

  // Device A opts in and observes the row it must base a later grant on.
  const granted = await (await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: POLICY,
  }, token)).json();
  assert.equal(granted.analyticsConsent.granted, true);
  const observed = granted.analyticsConsent.updatedAt;
  assert.ok(observed);

  // Device B revokes some time later.
  await new Promise((resolve) => setTimeout(resolve, 5));
  const revoked = await (await post(base, '/v1/analytics/consent', {
    granted: false,
    policyVersion: POLICY,
    expectedUpdatedAt: observed,
  }, token)).json();
  assert.equal(revoked.analyticsConsent.granted, false);

  // Device A reconnects with its stale opt-in: the revocation wins.
  const stale = await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: POLICY,
    expectedUpdatedAt: observed,
  }, token);
  assert.equal(stale.status, 409);
  const conflict = await stale.json();
  assert.equal(conflict.code, 'consent_conflict');
  assert.equal(conflict.analyticsConsent.granted, false);
  assert.equal(conflict.analyticsConsent.updatedAt, revoked.analyticsConsent.updatedAt);
  assert.equal((await store.getConsent(USER_ID)).granted, false);

  // A stale device also cannot upload after learning of the revocation.
  const refused = await post(base, '/v1/analytics/events', { events: [event()] }, token);
  assert.equal(refused.status, 403);
  assert.equal(store.events.size, 0);

  // Once it has adopted the server row, a new explicit opt-in is accepted.
  const confirmed = await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: POLICY,
    expectedUpdatedAt: conflict.analyticsConsent.updatedAt,
  }, token);
  assert.equal(confirmed.status, 200);
  assert.equal((await confirmed.json()).analyticsConsent.granted, true);
});

test('an explicit opt-out is accepted even with a stale observation', async (t) => {
  const { base, store } = await start(t);
  const token = identityToken();
  await grantConsent(base, token);

  const revoked = await post(base, '/v1/analytics/consent', {
    granted: false,
    policyVersion: POLICY,
    expectedUpdatedAt: '2000-01-01T00:00:00.000Z',
  }, token);
  assert.equal(revoked.status, 200);
  assert.equal((await revoked.json()).analyticsConsent.granted, false);
  assert.equal((await store.getConsent(USER_ID)).granted, false);
});

test('a repeated explicit opt-out advances the server consent version', async (t) => {
  const { base, store } = await start(t);
  const token = identityToken();

  const granted = await (await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: POLICY,
  }, token)).json();
  const observedWhileGranted = granted.analyticsConsent.updatedAt;

  const firstRevoke = await (await post(base, '/v1/analytics/consent', {
    granted: false,
    policyVersion: POLICY,
    expectedUpdatedAt: observedWhileGranted,
  }, token)).json();
  const firstVersion = firstRevoke.analyticsConsent.updatedAt;
  assert.equal(firstRevoke.analyticsConsent.granted, false);

  // Opting out again while already off must still move the version forward:
  // otherwise an older pending grant could still look current.
  const secondRevoke = await (await post(base, '/v1/analytics/consent', {
    granted: false,
    policyVersion: POLICY,
    expectedUpdatedAt: firstVersion,
  }, token)).json();
  const secondVersion = secondRevoke.analyticsConsent.updatedAt;
  assert.equal(secondRevoke.analyticsConsent.granted, false);
  assert.notEqual(secondVersion, firstVersion);
  assert.ok(new Date(secondVersion) > new Date(firstVersion));
  assert.equal((await store.getConsent(USER_ID)).updatedAt, secondVersion);

  const session = await (await fetch(`${base}/v1/account/session`, { headers: headers(token) })).json();
  assert.equal(session.analyticsConsent.updatedAt, secondVersion);

  // The pending grant that observed the row before the first opt-out loses.
  const stale = await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: POLICY,
    expectedUpdatedAt: observedWhileGranted,
  }, token);
  assert.equal(stale.status, 409);
  const conflict = await stale.json();
  assert.equal(conflict.code, 'consent_conflict');
  assert.equal(conflict.analyticsConsent.granted, false);
  assert.equal(conflict.analyticsConsent.updatedAt, secondVersion);

  // Once the device has adopted the newest row, a new opt-in is accepted.
  const confirmed = await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: POLICY,
    expectedUpdatedAt: secondVersion,
  }, token);
  assert.equal(confirmed.status, 200);
});

test('consent is decided and written in one atomic store call', async () => {
  const memory = createMemoryStore();
  const calls = { getConsent: 0, compareAndSetConsent: 0 };
  const store = {
    ...memory,
    async getConsent(userId) {
      calls.getConsent += 1;
      return memory.getConsent(userId);
    },
    async compareAndSetConsent(input) {
      calls.compareAndSetConsent += 1;
      return memory.compareAndSetConsent(input);
    },
  };
  const service = createAnalyticsService({ store });
  const identity = { userId: USER_ID, username: null };

  const initial = await service.recordConsent(identity, { granted: true, policyVersion: POLICY });
  assert.equal(initial.granted, true);
  // No separate read before the write: the race window is gone.
  assert.equal(calls.getConsent, 0);
  assert.equal(calls.compareAndSetConsent, 1);

  await service.recordConsent(identity, { granted: false, policyVersion: POLICY });
  assert.equal(calls.compareAndSetConsent, 2);
  assert.equal(calls.getConsent, 0);
});

test('a revoke that commits while a stale grant is in flight wins', async () => {
  const memory = createMemoryStore();
  const observed = (await memory.compareAndSetConsent({
    userId: USER_ID,
    granted: true,
    policyVersion: POLICY,
  })).consent.updatedAt;

  // Interleave exactly like the confirmed race: the grant carries the row it
  // observed, another device revokes before the grant reaches the store, and
  // the grant must then lose instead of overwriting the revocation.
  const racing = {
    ...memory,
    async compareAndSetConsent(input) {
      if (input.granted) {
        await memory.compareAndSetConsent({
          userId: input.userId,
          granted: false,
          policyVersion: input.policyVersion,
        });
      }
      return memory.compareAndSetConsent(input);
    },
  };
  const service = createAnalyticsService({ store: racing });

  await assert.rejects(
    () => service.recordConsent(
      { userId: USER_ID, username: null },
      { granted: true, policyVersion: POLICY, expectedUpdatedAt: observed }
    ),
    (error) => error.status === 409
      && error.code === 'consent_conflict'
      && error.analyticsConsent.granted === false
  );
  const finalConsent = await memory.getConsent(USER_ID);
  assert.equal(finalConsent.granted, false);
});

test('memory consent compare-and-set mirrors the PostgreSQL contract', async () => {
  const store = createMemoryStore();
  const userId = USER_ID;
  const grant = (expectedUpdatedAt, granted = true) => store.compareAndSetConsent({
    userId,
    granted,
    policyVersion: POLICY,
    expectedUpdatedAt,
  });

  // Initial opt-in with no row is always accepted, even with a stale token.
  const initial = await grant('2000-01-01T00:00:00.000Z');
  assert.equal(initial.outcome, 'applied');
  assert.equal(initial.consent.granted, true);
  const version = initial.consent.updatedAt;

  // An idempotent retry returns the same row and keeps its token current.
  const retry = await grant(version);
  assert.equal(retry.outcome, 'unchanged');
  assert.equal(retry.consent.updatedAt, version);

  // A revocation always applies, and repeating it keeps advancing the token.
  const revoke = await grant(version, false);
  assert.equal(revoke.outcome, 'applied');
  const revokedVersion = revoke.consent.updatedAt;
  assert.ok(new Date(revokedVersion) > new Date(version));
  const repeatedRevoke = await grant(revokedVersion, false);
  assert.equal(repeatedRevoke.outcome, 'applied');
  const repeatedVersion = repeatedRevoke.consent.updatedAt;
  assert.ok(new Date(repeatedVersion) > new Date(revokedVersion));

  // A stale grant loses and reports the row that won.
  const stale = await grant(version);
  assert.equal(stale.outcome, 'conflict');
  assert.deepEqual(stale.consent, {
    granted: false,
    policyVersion: POLICY,
    updatedAt: repeatedVersion,
  });

  // Adopting the winning row lets the reader opt in again.
  const adopted = await grant(repeatedVersion);
  assert.equal(adopted.outcome, 'applied');
  assert.equal(adopted.consent.granted, true);
});

test('provider usage records only reported tokens and keeps unknown usage unknown', async (t) => {
  const { base, store } = await start(t, {
    fetchImpl: async () => chatResponse(
      { text: 'Claro.' },
      { usage: { prompt_tokens: 11, completion_tokens: 7, total_tokens: 18 } }
    ),
  });

  const response = await post(base, '/v1/claro', { paragraph: 'Texto con 7 unidades.' });
  assert.equal(response.status, 200);

  assert.equal(store.providerUsage.length, 1);
  const [row] = store.providerUsage;
  assert.equal(row.action, 'claro');
  assert.equal(row.provider, 'deepseek');
  assert.equal(row.model, 'deepseek-test');
  assert.equal(row.outcome, 'ok');
  assert.equal(row.promptTokens, 11);
  assert.equal(row.completionTokens, 7);
  assert.equal(row.totalTokens, 18);
  assert.equal(row.usageKnown, true);
  assert.equal(row.userId, null, 'without a Supabase token the spend stays unassociated');
});

test('provider usage is attributed only to the verified Supabase identity', async (t) => {
  const { base, store } = await start(t, {
    fetchImpl: async () => chatResponse({ text: 'Claro.', hint: 'Pista.' }, {
      usage: { prompt_tokens: 4, completion_tokens: 2 },
    }),
  });
  const token = identityToken();
  // Per-account cost attribution uses the same statistics consent.
  await grantConsent(base, token);

  const response = await fetch(`${base}/v1/claro`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-supabase-auth': `Bearer ${token}`,
    },
    body: JSON.stringify({ paragraph: 'Texto con 4 unidades.' }),
  });
  assert.equal(response.status, 200);

  const [row] = store.providerUsage;
  assert.equal(row.userId, USER_ID);
  assert.equal(row.totalTokens, 6);

  // A stale token must not fail the reader: spend is simply unassociated.
  const stale = await fetch(`${base}/v1/pista`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-supabase-auth': 'Bearer not-a-jwt',
    },
    body: JSON.stringify({ paragraph: 'Texto con 4 unidades.' }),
  });
  assert.equal(stale.status, 200);
  assert.equal(store.providerUsage.length, 2);
  assert.equal(store.providerUsage[1].userId, null);
  assert.equal(store.providerUsage[1].usageKnown, true);
});

test('provider usage stays unassociated until statistics consent is granted', async (t) => {
  const { base, store } = await start(t, {
    fetchImpl: async () => chatResponse({ text: 'Claro.' }, {
      usage: { prompt_tokens: 4, completion_tokens: 2 },
    }),
  });
  const token = identityToken();
  const call = () => fetch(`${base}/v1/claro`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-supabase-auth': `Bearer ${token}`,
    },
    body: JSON.stringify({ paragraph: 'Texto con 4 unidades.' }),
  });

  assert.equal((await call()).status, 200);
  assert.equal(store.providerUsage[0].userId, null);
  assert.equal(store.providerUsage[0].usageKnown, true);

  await grantConsent(base, token);
  assert.equal((await call()).status, 200);
  assert.equal(store.providerUsage[1].userId, USER_ID);
});

test('a local opt-out signal suppresses attribution and cannot enable it', async (t) => {
  const { base, store } = await start(t, {
    fetchImpl: async () => chatResponse({ text: 'Claro.' }, {
      usage: { prompt_tokens: 4, completion_tokens: 2 },
    }),
  });
  const token = identityToken();
  await grantConsent(base, token);

  const call = (headers = {}) => fetch(`${base}/v1/claro`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-supabase-auth': `Bearer ${token}`,
      ...headers,
    },
    body: JSON.stringify({ paragraph: 'Texto con 4 unidades.' }),
  });

  // Server grant on and no client signal: attributed.
  assert.equal((await call()).status, 200);
  assert.equal(store.providerUsage[0].userId, USER_ID);

  // A local opt-out is restrictive even while the server still has the grant.
  assert.equal((await call({ 'x-margen-analytics-consent': 'denied' })).status, 200);
  assert.equal(store.providerUsage[1].userId, null);

  // A client assertion can never enable attribution on its own.
  const revoked = await post(base, '/v1/analytics/consent', {
    granted: false,
    policyVersion: POLICY,
  }, token);
  assert.equal(revoked.status, 200);
  assert.equal((await call({ 'x-margen-analytics-consent': 'granted' })).status, 200);
  assert.equal(store.providerUsage[2].userId, null);

  // It does not replace the verified identity either.
  const anonymous = await fetch(`${base}/v1/claro`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-margen-analytics-consent': 'granted',
    },
    body: JSON.stringify({ paragraph: 'Texto con 4 unidades.' }),
  });
  assert.equal(anonymous.status, 200);
  assert.equal(store.providerUsage[3].userId, null);
});

test('provider spend is recorded before Margen rejects the generated content', async (t) => {
  const { base, store } = await start(t, {
    fetchImpl: async () => chatResponse(
      { text: '' },
      { usage: { prompt_tokens: 30, completion_tokens: 2, total_tokens: 32 } }
    ),
  });
  const response = await post(base, '/v1/claro', { paragraph: 'Texto con 7 unidades.' });
  assert.equal(response.status, 502);

  assert.equal(store.providerUsage.length, 1);
  const [row] = store.providerUsage;
  assert.equal(row.outcome, 'rejected');
  assert.equal(row.totalTokens, 32);
  assert.equal(row.usageKnown, true);
});

test('provider failures, timeouts, and speech record unknown usage separately', async (t) => {
  const failures = [
    [async () => new Response('bad', { status: 500 }), 'provider_error'],
    [async () => { throw Object.assign(new Error('timeout'), { name: 'TimeoutError' }); }, 'timeout'],
  ];
  for (const [fetchImpl, outcome] of failures) {
    const { base, store } = await start(t, { fetchImpl });
    const response = await post(base, '/v1/claro', { paragraph: 'Texto.' });
    assert.ok(response.status === 502 || response.status === 504);
    assert.equal(store.providerUsage.length, 1);
    assert.equal(store.providerUsage[0].outcome, outcome);
    assert.equal(store.providerUsage[0].usageKnown, false);
    assert.equal(store.providerUsage[0].totalTokens, null);
  }

  const speech = await start(t, {
    fetchImpl: async () => new Response(Buffer.from('id3audio'), {
      status: 200,
      headers: { 'content-type': 'audio/mpeg' },
    }),
  });
  const response = await post(speech.base, '/v1/speech', { paragraph: 'Hola.', language: 'es' });
  assert.equal(response.status, 200);
  assert.equal(speech.store.providerUsage.length, 1);
  const [row] = speech.store.providerUsage;
  assert.equal(row.provider, 'deepgram');
  assert.equal(row.model, 'voice-es');
  assert.equal(row.usageKnown, false);
});

test('analytics is unavailable without a configured database rather than silently storing nothing', async (t) => {
  const server = createMargenServer({ env: ENV, analyticsStore: null, onStoreError: () => {} });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const base = `http://127.0.0.1:${server.address().port}`;

  const response = await post(base, '/v1/analytics/events', { events: [event()] }, identityToken());
  assert.equal(response.status, 503);
  assert.equal((await response.json()).code, 'analytics_not_configured');
});

test('asymmetric Supabase tokens verified through the project JWKS are accepted', async (t) => {
  const { publicKey, privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' });
  const jwk = publicKey.export({ format: 'jwk' });
  const key = { ...jwk, kid: 'margen-test-key', alg: 'ES256', use: 'sig' };

  function es256Token(claims, { kid = 'margen-test-key', tamper = false } = {}) {
    const header = encode({ alg: 'ES256', typ: 'JWT', kid });
    const payload = encode({
      sub: USER_ID,
      role: 'authenticated',
      aud: 'authenticated',
      iss: ISSUER,
      iat: nowSeconds() - 30,
      exp: nowSeconds() + 3_600,
      ...claims,
    });
    const input = `${header}.${payload}`;
    const signature = signWithKey('sha256', Buffer.from(input), {
      key: privateKey,
      dsaEncoding: 'ieee-p1363',
    }).toString('base64url');
    return `${input}.${tamper ? signature.slice(0, -2) + 'aa' : signature}`;
  }

  const { base, store } = await start(t, {
    env: { ...ENV, SUPABASE_JWT_SECRET: undefined },
    fetchImpl: async (url) => {
      if (String(url).endsWith('/auth/v1/.well-known/jwks.json')) {
        return new Response(JSON.stringify({ keys: [key] }), {
          status: 200,
          headers: { 'content-type': 'application/json' },
        });
      }
      return new Response('{}', { status: 404 });
    },
  });

  const accepted = await post(base, '/v1/analytics/consent', {
    granted: true,
    policyVersion: POLICY,
  }, es256Token({}));
  assert.equal(accepted.status, 200);

  const tampered = await post(base, '/v1/analytics/events', { events: [event()] }, es256Token({}, { tamper: true }));
  assert.equal(tampered.status, 401);

  const unknownKey = await post(base, '/v1/analytics/events', { events: [event()] }, es256Token({}, { kid: 'other-key' }));
  assert.equal(unknownKey.status, 401);

  const ingested = await post(base, '/v1/analytics/events', { events: [event()] }, es256Token({}));
  assert.equal(ingested.status, 200);
  assert.equal(store.events.size, 1);
});

test('analytics rate limiting returns 429 after the configured batch budget', async () => {
  const store = createMemoryStore();
  const service = createAnalyticsService({ store, maxBatchesPerMinute: 1 });
  const identity = { userId: USER_ID, username: null };
  await service.recordConsent(identity, { granted: true, policyVersion: POLICY });
  const body = { events: [event()] };
  await service.ingest(identity, body);
  await assert.rejects(
    () => service.ingest(identity, {
      events: [event({ id: '00000000-0000-4000-8000-000000000002' })],
    }),
    (error) => error.status === 429 && error.code === 'rate_limited'
  );
});

test('event ingestion and provider attribution decide consent inside the store write', async () => {
  const memory = createMemoryStore();
  const calls = { getConsent: 0 };
  const store = {
    ...memory,
    async getConsent(userId) {
      calls.getConsent += 1;
      return memory.getConsent(userId);
    },
  };
  const service = createAnalyticsService({ store });
  const identity = { userId: USER_ID, username: 'lectora' };

  await assert.rejects(
    () => service.ingest(identity, { events: [event()] }),
    (error) => error.status === 403 && error.code === 'consent_required'
  );
  assert.equal(memory.events.size, 0);

  await service.recordConsent(identity, { granted: true, policyVersion: POLICY });
  assert.deepEqual(
    await service.ingest(identity, { events: [event()] }),
    { accepted: 1, inserted: 1 }
  );

  // Neither the rejected nor the accepted batch may read consent separately:
  // the store decides and writes in one step, so there is no gap to race.
  assert.equal(calls.getConsent, 0, 'ingest must not read consent before writing');

  const usage = await service.recordProviderUsage({
    attemptId: 'bbbbbbbb-cccc-4ddd-8eee-ffffffffffff',
    userId: identity.userId,
    username: identity.username,
    action: 'claro',
    provider: 'deepseek',
    model: 'deepseek-test',
    outcome: 'ok',
    latencyMs: 10,
    usageKnown: false,
  });
  assert.deepEqual(usage, { inserted: true, attributed: true });
  assert.equal(calls.getConsent, 0, 'usage attribution must not read consent separately');
  assert.equal(memory.providerUsage[0].userId, USER_ID);
});

test('a revoke that commits before an event insert wins and writes no event', async () => {
  const memory = createMemoryStore();
  await memory.compareAndSetConsent({
    userId: USER_ID,
    granted: true,
    policyVersion: POLICY,
  });

  // Deterministic interleaving: the revocation is committed after the caller
  // decided to send the batch but before the store's write. A prior JS read
  // would now be stale; the in-transaction gate rejects the batch.
  const racing = {
    ...memory,
    async insertEvents(input) {
      await memory.compareAndSetConsent({
        userId: input.userId,
        granted: false,
        policyVersion: POLICY,
      });
      return memory.insertEvents(input);
    },
  };
  const service = createAnalyticsService({ store: racing });
  const identity = { userId: USER_ID, username: 'lectora' };

  await assert.rejects(
    () => service.ingest(identity, { events: [event()] }),
    (error) => error.status === 403 && error.code === 'consent_required'
  );
  assert.equal(memory.events.size, 0);
  assert.equal((await memory.getConsent(USER_ID)).granted, false);
});

test('a revoke that commits before provider usage insertion leaves the attempt unassociated', async () => {
  const memory = createMemoryStore();
  await memory.compareAndSetConsent({
    userId: USER_ID,
    granted: true,
    policyVersion: POLICY,
  });

  const racing = {
    ...memory,
    async insertProviderUsage(record) {
      await memory.compareAndSetConsent({
        userId: record.userId,
        granted: false,
        policyVersion: POLICY,
      });
      return memory.insertProviderUsage(record);
    },
  };
  const service = createAnalyticsService({ store: racing });
  const result = await service.recordProviderUsage({
    attemptId: 'cccccccc-dddd-4eee-8fff-000000000001',
    userId: USER_ID,
    username: 'lectora',
    action: 'claro',
    provider: 'deepseek',
    model: 'deepseek-test',
    outcome: 'ok',
    latencyMs: 15,
    promptTokens: 2,
    completionTokens: 1,
    totalTokens: 3,
    usageKnown: true,
  });

  // The attempt is always kept, but it is not attributed after the revoke.
  assert.deepEqual(result, { inserted: true, attributed: false });
  assert.equal(memory.providerUsage.length, 1);
  assert.equal(memory.providerUsage[0].userId, null);
  assert.equal(memory.providerUsage[0].username, null);
  assert.equal(memory.providerUsage[0].totalTokens, 3);
});

test('memory store gates events and usage attribution on the current consent and policy', async () => {
  const store = createMemoryStore();
  const first = event();
  const write = (policyVersion = POLICY, user = USER_ID) => store.insertEvents({
    userId: user,
    username: 'lectora',
    events: [first],
    policyVersion,
  });

  assert.deepEqual(await write(), { outcome: 'consent_required', inserted: 0 });
  assert.equal(store.events.size, 0);

  await store.compareAndSetConsent({ userId: USER_ID, granted: true, policyVersion: POLICY });
  assert.deepEqual(await write(), { outcome: 'stored', inserted: 1 });
  // A batch for a policy version the server no longer accepts writes nothing.
  const other = event({ id: '00000000-0000-4000-8000-000000000003' });
  assert.deepEqual(
    await store.insertEvents({
      userId: USER_ID,
      username: 'lectora',
      events: [other],
      policyVersion: '2020-01-01',
    }),
    { outcome: 'consent_required', inserted: 0 }
  );
  assert.equal(store.events.size, 1);

  // After a revoke, even a fresh event is refused, while the committed one stays.
  const revoked = await store.compareAndSetConsent({
    userId: USER_ID,
    granted: false,
    policyVersion: POLICY,
  });
  assert.deepEqual(
    await store.insertEvents({
      userId: USER_ID,
      username: 'lectora',
      events: [event({ id: '00000000-0000-4000-8000-000000000004' })],
      policyVersion: POLICY,
    }),
    { outcome: 'consent_required', inserted: 0 }
  );
  assert.equal(store.events.size, 1);

  const usage = {
    attemptId: 'dddddddd-eeee-4fff-8000-000000000001',
    userId: USER_ID,
    username: 'lectora',
    action: 'claro',
    provider: 'deepseek',
    model: 'deepseek-test',
    outcome: 'ok',
    latencyMs: 5,
    usageKnown: false,
  };
  assert.deepEqual(
    await store.insertProviderUsage({ ...usage, policyVersion: POLICY }),
    { inserted: true, attributed: false }
  );
  assert.equal(store.providerUsage[0].userId, null);
  assert.equal(store.providerUsage[0].username, null);
  assert.deepEqual(
    await store.insertProviderUsage({ ...usage, policyVersion: POLICY }),
    { inserted: false, attributed: false }
  );
  assert.equal(store.providerUsage.length, 1);

  // With consent current the same attempt is attributed, and a later revoke
  // does not rewrite the already-committed row.
  await store.compareAndSetConsent({
    userId: USER_ID,
    granted: true,
    policyVersion: POLICY,
    expectedUpdatedAt: revoked.consent.updatedAt,
  });
  assert.deepEqual(
    await store.insertProviderUsage({
      ...usage,
      attemptId: 'dddddddd-eeee-4fff-8000-000000000002',
      policyVersion: POLICY,
    }),
    { inserted: true, attributed: true }
  );
  assert.equal(store.providerUsage[1].userId, USER_ID);
  await store.compareAndSetConsent({ userId: USER_ID, granted: false, policyVersion: POLICY });
  assert.equal(store.providerUsage[1].userId, USER_ID);
});

test('a revocation racing a provider request keeps the reader response and stores unassociated spend', async (t) => {
  const memory = createMemoryStore();
  await memory.compareAndSetConsent({ userId: USER_ID, granted: true, policyVersion: POLICY });
  const racing = {
    ...memory,
    async insertProviderUsage(record) {
      // The opt-out commits after the request started but before the row that
      // carries its attribution is written.
      await memory.compareAndSetConsent({
        userId: USER_ID,
        granted: false,
        policyVersion: POLICY,
      });
      return memory.insertProviderUsage(record);
    },
  };
  const { base, store } = await start(t, {
    store: racing,
    fetchImpl: async () => chatResponse({ text: 'Claro.' }, {
      usage: { prompt_tokens: 3, completion_tokens: 1 },
    }),
  });

  const response = await fetch(`${base}/v1/claro`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-supabase-auth': `Bearer ${identityToken()}`,
    },
    body: JSON.stringify({ paragraph: 'Texto con 3 unidades.' }),
  });

  // Analytics failure never fails the reader; the spend is kept, unassociated.
  assert.equal(response.status, 200);
  assert.equal((await response.json()).text, 'Claro.');
  assert.equal(store.providerUsage.length, 1);
  assert.equal(store.providerUsage[0].userId, null);
  assert.equal(store.providerUsage[0].totalTokens, 4);
  assert.equal((await memory.getConsent(USER_ID)).granted, false);
});

test('an event batch loses to a revocation that commits before the store write', async (t) => {
  const memory = createMemoryStore();
  await memory.compareAndSetConsent({ userId: USER_ID, granted: true, policyVersion: POLICY });
  const racing = {
    ...memory,
    async insertEvents(input) {
      await memory.compareAndSetConsent({
        userId: input.userId,
        granted: false,
        policyVersion: POLICY,
      });
      return memory.insertEvents(input);
    },
  };
  const { base, store } = await start(t, { store: racing });

  const response = await post(base, '/v1/analytics/events', { events: [event()] }, identityToken());
  assert.equal(response.status, 403);
  assert.equal((await response.json()).code, 'consent_required');
  assert.equal(store.events.size, 0);
});

test('a storage failure while recording provider usage still returns the reader response', async (t) => {
  const memory = createMemoryStore();
  const failing = {
    ...memory,
    async insertProviderUsage() {
      throw new Error('database unavailable');
    },
  };
  const { base } = await start(t, {
    store: failing,
    fetchImpl: async () => chatResponse({ text: 'Claro.' }, {
      usage: { prompt_tokens: 3, completion_tokens: 1 },
    }),
  });

  const response = await fetch(`${base}/v1/claro`, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      'x-supabase-auth': `Bearer ${identityToken()}`,
    },
    body: JSON.stringify({ paragraph: 'Texto con 3 unidades.' }),
  });
  assert.equal(response.status, 200);
  assert.equal((await response.json()).text, 'Claro.');
});

/// Scripted `pg.Pool` stand-in: it answers only the statements the PostgreSQL
/// adapter issues and records their order. This checks the transaction contract
/// (the row lock and the write in one transaction) deterministically without a
/// database; the optional integration test exercises the same SQL on real
/// PostgreSQL.
function scriptedPool({ consent }) {
  const queries = [];
  function run(text, params) {
    queries.push({ text, params });
    const sql = text.replace(/\s+/g, ' ').trim().toLowerCase();
    if (sql === 'begin' || sql === 'commit' || sql === 'rollback') return { rows: [], rowCount: 0 };
    if (sql.startsWith('insert into margen_accounts')) return { rows: [], rowCount: 1 };
    if (sql.startsWith('select granted, policy_version') && sql.includes('for share')) {
      return { rows: consent ? [consent] : [], rowCount: consent ? 1 : 0 };
    }
    if (sql.startsWith('insert into analytics_events')) return { rows: [{ id: 1 }], rowCount: 1 };
    if (sql.startsWith('insert into provider_usage')) return { rows: [{ id: 1 }], rowCount: 1 };
    throw new Error(`unexpected query: ${text}`);
  }
  return {
    queries,
    async connect() {
      return { query: async (text, params) => run(text, params), release() {} };
    },
    async query(text, params) {
      return run(text, params);
    },
  };
}

function queryIndex(queries, prefix) {
  return queries.findIndex(({ text }) =>
    text.replace(/\s+/g, ' ').trim().toLowerCase().startsWith(prefix));
}

function normalizedQuery(queries, prefix) {
  return queries.find(({ text }) =>
    text.replace(/\s+/g, ' ').trim().toLowerCase().startsWith(prefix));
}

test('PostgreSQL adapter locks consent and writes in the same transaction', async () => {
  const granted = { granted: true, policy_version: POLICY, updated_at_token: '2026-12-09T00:00:00.000001Z' };
  const revoked = { granted: false, policy_version: POLICY, updated_at_token: '2026-12-09T00:00:00.000002Z' };

  // Granted: the share lock is taken before the event insert, all inside one
  // transaction that commits after the write.
  const grantedPool = scriptedPool({ consent: granted });
  const grantedStore = createPostgresStoreFromPool(grantedPool);
  assert.deepEqual(
    await grantedStore.insertEvents({
      userId: USER_ID,
      username: 'lectora',
      events: [event()],
      policyVersion: POLICY,
    }),
    { outcome: 'stored', inserted: 1 }
  );
  const beginAt = queryIndex(grantedPool.queries, 'begin');
  const lockAt = queryIndex(grantedPool.queries, 'select granted, policy_version');
  const insertAt = queryIndex(grantedPool.queries, 'insert into analytics_events');
  const commitAt = queryIndex(grantedPool.queries, 'commit');
  assert.ok(beginAt >= 0 && lockAt > beginAt, 'consent is read inside the transaction');
  assert.match(grantedPool.queries[lockAt].text, /for share/i, 'the consent row is locked');
  assert.ok(insertAt > lockAt, 'the lock is taken before any event write');
  assert.ok(commitAt > insertAt, 'the write commits');

  // Revoked: the same transaction rolls back before any event insert.
  const revokedPool = scriptedPool({ consent: revoked });
  const revokedStore = createPostgresStoreFromPool(revokedPool);
  assert.deepEqual(
    await revokedStore.insertEvents({
      userId: USER_ID,
      username: 'lectora',
      events: [event()],
      policyVersion: POLICY,
    }),
    { outcome: 'consent_required', inserted: 0 }
  );
  assert.equal(queryIndex(revokedPool.queries, 'insert into analytics_events'), -1);
  assert.ok(queryIndex(revokedPool.queries, 'rollback') > queryIndex(revokedPool.queries, 'select granted'));

  // No consent row at all fails closed.
  const missingPool = scriptedPool({ consent: null });
  const missingStore = createPostgresStoreFromPool(missingPool);
  assert.deepEqual(
    await missingStore.insertEvents({
      userId: USER_ID,
      username: 'lectora',
      events: [event()],
      policyVersion: POLICY,
    }),
    { outcome: 'consent_required', inserted: 0 }
  );
  assert.equal(queryIndex(missingPool.queries, 'insert into analytics_events'), -1);

  const usage = {
    attemptId: 'eeeeeeee-ffff-4000-8000-000000000001',
    userId: USER_ID,
    username: 'lectora',
    action: 'claro',
    provider: 'deepseek',
    model: 'deepseek-test',
    outcome: 'ok',
    latencyMs: 10,
    promptTokens: 2,
    completionTokens: 1,
    totalTokens: 3,
    usageKnown: true,
  };

  // Revoked: the row is still written, with user_id NULL.
  const anonymousPool = scriptedPool({ consent: revoked });
  const anonymousStore = createPostgresStoreFromPool(anonymousPool);
  assert.deepEqual(
    await anonymousStore.insertProviderUsage({ ...usage, policyVersion: POLICY }),
    { inserted: true, attributed: false }
  );
  const anonymousWrite = normalizedQuery(anonymousPool.queries, 'insert into provider_usage');
  assert.equal(anonymousWrite.params[1], null);
  assert.ok(
    queryIndex(anonymousPool.queries, 'select granted') < queryIndex(anonymousPool.queries, 'insert into provider_usage'),
    'attribution is decided before the usage write'
  );

  // Granted: the same write carries the verified account.
  const attributedPool = scriptedPool({ consent: granted });
  const attributedStore = createPostgresStoreFromPool(attributedPool);
  assert.deepEqual(
    await attributedStore.insertProviderUsage({ ...usage, policyVersion: POLICY }),
    { inserted: true, attributed: true }
  );
  const attributedWrite = normalizedQuery(attributedPool.queries, 'insert into provider_usage');
  assert.equal(attributedWrite.params[1], USER_ID);

  // Anonymous candidates never touch consent.
  const noIdentityPool = scriptedPool({ consent: granted });
  const noIdentityStore = createPostgresStoreFromPool(noIdentityPool);
  assert.deepEqual(
    await noIdentityStore.insertProviderUsage({ ...usage, userId: null, username: null, policyVersion: POLICY }),
    { inserted: true, attributed: false }
  );
  assert.equal(queryIndex(noIdentityPool.queries, 'select granted'), -1);
  assert.equal(normalizedQuery(noIdentityPool.queries, 'insert into provider_usage').params[1], null);
});
