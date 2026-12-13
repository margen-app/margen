const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ACTIVITY_REFERENCE = /^[0-9a-f]{64}$/;
const LOCAL_DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME_ZONE = /^[A-Za-z][A-Za-z0-9_+-]{0,30}(\/[A-Za-z0-9_+-]{1,40}){0,2}$/;

export const SCHEMA_VERSION = 1;
export const MAX_EVENTS_PER_BATCH = 50;
export const MAX_EVENT_AGE_MS = 30 * 24 * 60 * 60 * 1_000;
export const MAX_FUTURE_SKEW_MS = 5 * 60 * 1_000;
export const MAX_INTERVAL_SECONDS = 6 * 60 * 60;
export const MAX_INTERVAL_SPREAD_SECONDS = 120;
export const MAX_FIELDS_BYTES = 1_024;
export const ANALYTICS_POLICY_VERSION = '2026-12-09';

const FORMATS = ['txt', 'epub', 'pdf'];
const IMPORT_ORIGINS = ['manual', 'bundled_example'];
const IMPORT_RESULTS = ['completed', 'failed', 'cancelled'];
const VOICE_ENGINES = ['native', 'deepgram'];
const HELP_ACTIONS = ['pista', 'claro', 'explica'];

/// Every accepted event and its exact field set. The server rejects unknown
/// event names, unknown fields, and free-form strings, so no imported text,
/// title, path, question, answer, explanation, or score can travel through
/// this endpoint even if a client tries.
const EVENT_SCHEMA = {
  app_active: {
    required: { localDate: 'localDate', timeZone: 'timeZone' },
  },
  import_finished: {
    optional: { documentId: 'activityReference' },
    required: {
      operationId: 'uuid',
      format: 'format',
      origin: 'origin',
      result: 'importResult',
    },
  },
  reading_interval: {
    optional: { documentId: 'activityReference' },
    required: {
      sessionId: 'uuid',
      format: 'format',
      startedAt: 'timestamp',
      endedAt: 'timestamp',
      seconds: 'duration',
    },
  },
  listening_interval: {
    optional: { documentId: 'activityReference' },
    required: {
      sessionId: 'uuid',
      format: 'format',
      voiceEngine: 'voiceEngine',
      startedAt: 'timestamp',
      endedAt: 'timestamp',
      seconds: 'duration',
    },
  },
  review_started: {
    optional: { attemptId: 'activityReference' },
    required: { questionCount: 'smallCount' },
  },
  review_completed: {
    optional: { attemptId: 'activityReference' },
    required: {
      questionCount: 'smallCount',
      durationSeconds: 'duration',
    },
  },
  help_shown: {
    required: { action: 'helpAction' },
  },
};

const FIELD_VALIDATORS = {
  uuid(value) {
    return typeof value === 'string' && UUID.test(value) ? value.toLowerCase() : null;
  },
  activityReference(value) {
    return typeof value === 'string' && ACTIVITY_REFERENCE.test(value) ? value : null;
  },
  helpAction(value) {
    return HELP_ACTIONS.includes(value) ? value : null;
  },
  format(value) {
    return FORMATS.includes(value) ? value : null;
  },
  origin(value) {
    return IMPORT_ORIGINS.includes(value) ? value : null;
  },
  importResult(value) {
    return IMPORT_RESULTS.includes(value) ? value : null;
  },
  voiceEngine(value) {
    return VOICE_ENGINES.includes(value) ? value : null;
  },
  localDate(value) {
    if (typeof value !== 'string' || !LOCAL_DATE.test(value)) return null;
    const parsed = new Date(`${value}T00:00:00Z`);
    if (Number.isNaN(parsed.getTime()) || !parsed.toISOString().startsWith(value)) return null;
    return value;
  },
  timeZone(value) {
    if (typeof value !== 'string' || value.length > 64 || !TIME_ZONE.test(value)) return null;
    return value;
  },
  timestamp(value) {
    if (typeof value !== 'string' || value.length > 32) return null;
    const parsed = new Date(value);
    if (Number.isNaN(parsed.getTime())) return null;
    return parsed;
  },
  duration(value) {
    return Number.isInteger(value) && value >= 0 && value <= MAX_INTERVAL_SECONDS ? value : null;
  },
  smallCount(value) {
    return Number.isInteger(value) && value >= 1 && value <= 20 ? value : null;
  },
};

export class AnalyticsError extends Error {
  constructor(status, message, code) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

function isPlainObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function reject(status, message, code = 'invalid_event') {
  return new AnalyticsError(status, message, code);
}

/// Validates one event envelope. The event body may never carry an identity:
/// the account comes only from the verified access token.
function validateEvent(input, { now }) {
  if (!isPlainObject(input)) throw reject(400, 'El evento no es válido.');
  const allowedEnvelope = new Set(['id', 'type', 'occurredAt', 'schemaVersion', 'fields']);
  for (const key of Object.keys(input)) {
    if (!allowedEnvelope.has(key)) throw reject(400, 'El evento no es válido.');
  }
  const id = FIELD_VALIDATORS.uuid(input.id);
  if (!id) throw reject(400, 'El evento no tiene un identificador válido.');
  if (typeof input.type !== 'string' || !Object.hasOwn(EVENT_SCHEMA, input.type)) {
    throw reject(400, 'El evento no es válido.');
  }
  if (input.schemaVersion !== SCHEMA_VERSION) {
    throw reject(400, 'La versión del evento no es compatible.', 'unsupported_schema');
  }
  const occurredAt = FIELD_VALIDATORS.timestamp(input.occurredAt);
  if (!occurredAt) throw reject(400, 'El evento no tiene una hora válida.');
  const occurredMs = occurredAt.getTime();
  if (occurredMs > now.getTime() + MAX_FUTURE_SKEW_MS) {
    throw reject(400, 'La hora del evento está adelantada.');
  }
  if (occurredMs < now.getTime() - MAX_EVENT_AGE_MS) {
    throw reject(400, 'El evento es demasiado antiguo.');
  }

  const schema = EVENT_SCHEMA[input.type];
  if (!isPlainObject(input.fields)) throw reject(400, 'El evento no es válido.');
  const fieldTypes = { ...schema.required, ...schema.optional };
  const fields = {};
  for (const [name, raw] of Object.entries(input.fields)) {
    if (!Object.hasOwn(fieldTypes, name)) throw reject(400, 'El evento contiene datos no permitidos.');
    const validator = FIELD_VALIDATORS[fieldTypes[name]];
    const value = validator(raw);
    if (value === null) throw reject(400, 'El evento contiene datos no válidos.');
    fields[name] = value;
  }
  for (const name of Object.keys(schema.required)) {
    if (!Object.hasOwn(fields, name)) throw reject(400, 'El evento está incompleto.');
  }

  if (input.type === 'import_finished' && fields.documentId && fields.result !== 'completed') {
    throw reject(400, 'Solo una importación completada puede incluir un documento.');
  }

  if (Object.hasOwn(fields, 'startedAt') && Object.hasOwn(fields, 'endedAt')) {
    const started = fields.startedAt;
    const ended = fields.endedAt;
    const spread = (ended.getTime() - started.getTime()) / 1_000;
    if (spread < 0 || spread > MAX_INTERVAL_SECONDS) {
      throw reject(400, 'El intervalo no es válido.');
    }
    if (Math.abs(spread - fields.seconds) > MAX_INTERVAL_SPREAD_SECONDS) {
      throw reject(400, 'La duración del intervalo no coincide.');
    }
    if (ended.getTime() > now.getTime() + MAX_FUTURE_SKEW_MS) {
      throw reject(400, 'El intervalo está adelantado.');
    }
    fields.startedAt = started.toISOString();
    fields.endedAt = ended.toISOString();
  }
  if (Buffer.byteLength(JSON.stringify(fields), 'utf8') > MAX_FIELDS_BYTES) {
    throw reject(413, 'El evento es demasiado grande.');
  }

  return {
    id,
    type: input.type,
    occurredAt: occurredAt.toISOString(),
    schemaVersion: SCHEMA_VERSION,
    fields,
  };
}

function validateBatch(input, { now }) {
  if (!isPlainObject(input)) throw reject(400, 'La solicitud debe ser un objeto JSON.');
  for (const key of Object.keys(input)) {
    if (key !== 'events') throw reject(400, 'La solicitud contiene datos no permitidos.');
  }
  if (!Array.isArray(input.events) || input.events.length === 0) {
    throw reject(400, 'Envía al menos un evento.');
  }
  if (input.events.length > MAX_EVENTS_PER_BATCH) {
    throw reject(413, 'El lote tiene demasiados eventos.');
  }
  const events = [];
  const ids = new Set();
  for (const raw of input.events) {
    const event = validateEvent(raw, { now });
    if (ids.has(event.id)) throw reject(400, 'El lote repite un evento.');
    ids.add(event.id);
    events.push(event);
  }
  return events;
}

function validateConsent(input) {
  if (!isPlainObject(input)) throw reject(400, 'La solicitud debe ser un objeto JSON.');
  for (const key of Object.keys(input)) {
    if (key !== 'granted' && key !== 'policyVersion' && key !== 'expectedUpdatedAt') {
      throw reject(400, 'La solicitud contiene datos no permitidos.');
    }
  }
  if (typeof input.granted !== 'boolean') throw reject(400, 'Indica si el envío está activo.');
  if (input.policyVersion !== ANALYTICS_POLICY_VERSION) {
    throw reject(400, 'La versión del aviso de estadísticas no es compatible.', 'unsupported_policy');
  }
  let expectedUpdatedAt = null;
  if (input.expectedUpdatedAt !== undefined && input.expectedUpdatedAt !== null) {
    if (typeof input.expectedUpdatedAt !== 'string' || input.expectedUpdatedAt.length > 64) {
      throw reject(400, 'La solicitud contiene datos no permitidos.');
    }
    const parsed = new Date(input.expectedUpdatedAt);
    if (Number.isNaN(parsed.getTime())) {
      throw reject(400, 'La solicitud contiene datos no permitidos.');
    }
    expectedUpdatedAt = input.expectedUpdatedAt;
  }
  return { granted: input.granted, policyVersion: input.policyVersion, expectedUpdatedAt };
}

/// A cross-device conflict: the account row changed since the device observed
/// it and the newer change was a revocation. The current state travels with the
/// error so the client can adopt it instead of retrying a stale grant. The
/// store may report no row at all; the client reads that as "off".
function consentConflict(current) {
  const error = new AnalyticsError(
    409,
    'El permiso cambió en otro dispositivo. Revisa el estado actual.',
    'consent_conflict'
  );
  error.analyticsConsent = {
    granted: current ? current.granted : false,
    policyVersion: current ? current.policyVersion : null,
    updatedAt: current ? current.updatedAt : null,
  };
  return error;
}

export function createAnalyticsService({
  store,
  now = () => new Date(),
  maxBatchesPerMinute = 30,
} = {}) {
  if (!store) throw new Error('An analytics store is required.');

  // In-memory limiter: enough for a single Railway instance. The batch row
  // uniqueness rule below is the durable guard when requests are retried.
  const buckets = new Map();
  function checkRate(userId) {
    const timestamp = now().getTime();
    const bucket = buckets.get(userId);
    if (!bucket || timestamp - bucket.startedAt >= 60_000) {
      buckets.set(userId, { startedAt: timestamp, count: 1 });
      pruneBuckets(timestamp);
      return;
    }
    bucket.count += 1;
    if (bucket.count > maxBatchesPerMinute) {
      throw new AnalyticsError(429, 'Demasiados envíos seguidos. Inténtalo más tarde.', 'rate_limited');
    }
  }

  function pruneBuckets(timestamp) {
    if (buckets.size <= 10_000) return;
    for (const [key, bucket] of buckets) {
      if (timestamp - bucket.startedAt >= 60_000) buckets.delete(key);
    }
  }

  async function consentFor(userId) {
    return store.getConsent(userId);
  }

  async function recordConsent(identity, input) {
    const { granted, policyVersion, expectedUpdatedAt } = validateConsent(input);
    // The store makes the decision and the write in one atomic step. Re-enabling
    // consent is only applied if the account row this device observed is still
    // current, so a stale opt-in can never resurrect a revocation. A revocation
    // is always accepted, so an explicit opt-out is never lost.
    const { outcome, consent } = await store.compareAndSetConsent({
      userId: identity.userId,
      username: identity.username,
      granted,
      policyVersion,
      expectedUpdatedAt,
    });
    if (outcome === 'conflict') throw consentConflict(consent);
    return consent;
  }

  async function ingest(identity, input) {
    checkRate(identity.userId);
    const events = validateBatch(input, { now: now() });
    // The store checks the account's current consent and writes the events in
    // one transaction serialized against a revocation. There is deliberately no
    // separate consent read here: a read-then-write gap is exactly what could
    // let a concurrent opt-out commit before the insert.
    const result = await store.insertEvents({
      userId: identity.userId,
      username: identity.username,
      events,
      policyVersion: ANALYTICS_POLICY_VERSION,
      receivedAt: now().toISOString(),
    });
    if (result.outcome === 'consent_required') {
      throw new AnalyticsError(403, 'Activa el envío de estadísticas antes de enviar actividad.', 'consent_required');
    }
    return { accepted: events.length, inserted: result.inserted };
  }

  /// Records one provider attempt. The store decides attribution inside the
  /// transaction that inserts the row: the attempt is always kept, and it keeps
  /// the account link only while the current consent is granted. A storage
  /// error propagates to the caller, which records it without failing the
  /// reader's request.
  async function recordProviderUsage(record) {
    return store.insertProviderUsage({
      ...record,
      policyVersion: ANALYTICS_POLICY_VERSION,
    });
  }

  async function session(identity) {
    const consent = await consentFor(identity.userId);
    return {
      userId: identity.userId,
      username: identity.username,
      analyticsConsent: consent
        ? { granted: consent.granted, policyVersion: consent.policyVersion, updatedAt: consent.updatedAt }
        : { granted: false, policyVersion: null, updatedAt: null },
    };
  }

  return { recordConsent, ingest, session, consentFor, recordProviderUsage };
}

export const analyticsSchema = {
  eventTypes: Object.keys(EVENT_SCHEMA),
  schemaVersion: SCHEMA_VERSION,
  policyVersion: ANALYTICS_POLICY_VERSION,
  maxEventsPerBatch: MAX_EVENTS_PER_BATCH,
};
