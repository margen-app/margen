import { createHmac, createPublicKey, timingSafeEqual, verify as verifySignature } from 'node:crypto';

const MAX_TOKEN_CHARS = 4_096;
const CLOCK_SKEW_SECONDS = 60;
const JWKS_TTL_MS = 5 * 60 * 1_000;
const JWKS_TIMEOUT_MS = 5_000;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const USERNAME = /^[\p{L}\p{N}][\p{L}\p{N}_.\- ]{1,31}$/u;

/// A verification problem that maps to a client-facing 401/403/503 without
/// carrying the token or any claim value into the message.
export class AuthError extends Error {
  constructor(status, message, code = 'unauthorized') {
    super(message);
    this.status = status;
    this.code = code;
  }
}

function decodeSegment(segment) {
  if (typeof segment !== 'string' || segment.length === 0) return null;
  try {
    const value = JSON.parse(Buffer.from(segment, 'base64url').toString('utf8'));
    return value !== null && typeof value === 'object' && !Array.isArray(value) ? value : null;
  } catch {
    return null;
  }
}

function isUuid(value) {
  return typeof value === 'string' && UUID.test(value);
}

function audienceIncludes(audience, expected) {
  if (typeof audience === 'string') return audience === expected;
  if (Array.isArray(audience)) return audience.includes(expected);
  return false;
}

function usernameFromClaims(claims) {
  // The app writes the optional display name to `user_metadata.username`
  // during sign-up. Supabase copies user metadata into the access token.
  const raw = claims?.user_metadata?.username;
  const value = typeof raw === 'string' ? raw.trim() : '';
  return USERNAME.test(value) ? value : null;
}

/// Verifies Supabase access tokens locally. Supabase projects use either the
/// legacy HS256 JWT secret or asymmetric signing keys published through the
/// project's JWKS endpoint; both are supported, and the signing algorithm is
/// taken from the token header instead of a client-supplied value only after
/// the allowlist check.
export function createSupabaseAuth({
  env = process.env,
  fetchImpl = globalThis.fetch,
  now = () => Date.now(),
} = {}) {
  const supabaseURL = normalizeSupabaseURL(env.SUPABASE_URL);
  const jwtSecret = env.SUPABASE_JWT_SECRET?.trim() || '';
  const jwksURL = env.SUPABASE_JWKS_URL?.trim() ||
    (supabaseURL ? `${supabaseURL}/auth/v1/.well-known/jwks.json` : '');
  const issuer = env.SUPABASE_JWT_ISSUER?.trim() ||
    (supabaseURL ? `${supabaseURL}/auth/v1` : '');
  const configured = Boolean(jwtSecret || jwksURL);

  let jwksCache = null;
  let jwksFetchedAt = 0;
  let jwksRequest = null;

  async function loadJWKS() {
    const fresh = jwksCache && now() - jwksFetchedAt < JWKS_TTL_MS;
    if (fresh) return jwksCache;
    if (jwksRequest) return jwksRequest;
    jwksRequest = (async () => {
      let response;
      try {
        response = await fetchImpl(jwksURL, {
          method: 'GET',
          headers: { accept: 'application/json' },
          signal: AbortSignal.timeout(JWKS_TIMEOUT_MS),
          redirect: 'error',
        });
      } catch {
        throw new AuthError(503, 'No se pudo comprobar la sesión ahora mismo.', 'auth_unavailable');
      }
      if (!response.ok) {
        await response.body?.cancel?.().catch?.(() => {});
        throw new AuthError(503, 'No se pudo comprobar la sesión ahora mismo.', 'auth_unavailable');
      }
      let body;
      try {
        body = await response.json();
      } catch {
        throw new AuthError(503, 'No se pudo comprobar la sesión ahora mismo.', 'auth_unavailable');
      }
      const keys = Array.isArray(body?.keys) ? body.keys : [];
      const map = new Map();
      for (const key of keys) {
        if (!key || typeof key !== 'object') continue;
        if (typeof key.kid !== 'string') continue;
        if (key.use && key.use !== 'sig') continue;
        if (key.kty !== 'RSA' && key.kty !== 'EC') continue;
        map.set(key.kid, key);
      }
      if (map.size === 0) {
        throw new AuthError(503, 'No se pudo comprobar la sesión ahora mismo.', 'auth_unavailable');
      }
      jwksCache = map;
      jwksFetchedAt = now();
      return map;
    })().finally(() => { jwksRequest = null; });
    return jwksRequest;
  }

  function verifyWithSecret(signingInput, signature, algorithm) {
    const digest = algorithm === 'HS384' ? 'sha384' : algorithm === 'HS512' ? 'sha512' : 'sha256';
    const expected = createHmac(digest, jwtSecret).update(signingInput).digest();
    if (signature.length !== expected.length) {
      throw new AuthError(401, 'Inicia sesión de nuevo.');
    }
    if (!timingSafeEqual(signature, expected)) {
      throw new AuthError(401, 'Inicia sesión de nuevo.');
    }
  }

  async function verifyWithJWKS(header, signingInput, signature) {
    const keys = await loadJWKS();
    const candidates = header.kid
      ? [keys.get(header.kid)].filter(Boolean)
      : [...keys.values()];
    for (const jwk of candidates) {
      if (jwk.alg && jwk.alg !== header.alg) continue;
      let key;
      try {
        key = createPublicKey({ key: jwk, format: 'jwk' });
      } catch {
        continue;
      }
      try {
        if (header.alg === 'ES256') {
          if (verifySignature('sha256', signingInput, { key, dsaEncoding: 'ieee-p1363' }, signature)) {
            return;
          }
        } else if (header.alg === 'RS256') {
          if (verifySignature('RSA-SHA256', signingInput, key, signature)) {
            return;
          }
        } else if (header.alg === 'PS256') {
          if (verifySignature('sha256', signingInput, {
            key,
            padding: 6, // RSA_PKCS1_PSS_PADDING
            saltLength: 32,
          }, signature)) {
            return;
          }
        }
      } catch {
        // Try the next key; a malformed signature is a rejection, not a crash.
      }
    }
    throw new AuthError(401, 'Inicia sesión de nuevo.');
  }

  async function verify(token) {
    if (!configured) {
      throw new AuthError(503, 'Configura Supabase Auth en el servidor.', 'auth_not_configured');
    }
    if (typeof token !== 'string' || token.length === 0 || token.length > MAX_TOKEN_CHARS) {
      throw new AuthError(401, 'Falta la sesión o no es válida.');
    }
    const parts = token.split('.');
    if (parts.length !== 3) throw new AuthError(401, 'La sesión no es válida.');
    const header = decodeSegment(parts[0]);
    const claims = decodeSegment(parts[1]);
    if (!header || !claims) throw new AuthError(401, 'La sesión no es válida.');

    if (header.typ && header.typ !== 'JWT') throw new AuthError(401, 'La sesión no es válida.');
    const algorithm = header.alg;
    if (!['HS256', 'HS384', 'HS512', 'RS256', 'PS256', 'ES256'].includes(algorithm)) {
      throw new AuthError(401, 'La sesión no es válida.');
    }
    if (header.crit !== undefined) throw new AuthError(401, 'La sesión no es válida.');

    const signature = Buffer.from(parts[2], 'base64url');
    if (signature.length === 0) throw new AuthError(401, 'La sesión no es válida.');
    const signingInput = Buffer.from(`${parts[0]}.${parts[1]}`, 'utf8');

    if (algorithm.startsWith('HS')) {
      if (!jwtSecret) {
        throw new AuthError(503, 'Configura la clave JWT de Supabase en el servidor.', 'auth_not_configured');
      }
      verifyWithSecret(signingInput, signature, algorithm);
    } else {
      if (!jwksURL) {
        throw new AuthError(503, 'Configura las claves públicas de Supabase en el servidor.', 'auth_not_configured');
      }
      await verifyWithJWKS(header, signingInput, signature);
    }

    const seconds = Math.floor(now() / 1_000);
    if (typeof claims.exp !== 'number' || !Number.isFinite(claims.exp)) {
      throw new AuthError(401, 'La sesión no es válida.');
    }
    if (claims.exp + CLOCK_SKEW_SECONDS < seconds) {
      throw new AuthError(401, 'La sesión venció. Inicia sesión de nuevo.');
    }
    if (typeof claims.nbf === 'number' && claims.nbf > seconds + CLOCK_SKEW_SECONDS) {
      throw new AuthError(401, 'La sesión no es válida.');
    }
    if (typeof claims.iat === 'number' && claims.iat > seconds + CLOCK_SKEW_SECONDS) {
      throw new AuthError(401, 'La sesión no es válida.');
    }
    if (issuer && claims.iss !== issuer) {
      throw new AuthError(401, 'La sesión no es válida.');
    }
    if (!audienceIncludes(claims.aud, 'authenticated')) {
      throw new AuthError(401, 'La sesión no es válida.');
    }
    if (claims.role !== 'authenticated') {
      throw new AuthError(403, 'Esta sesión no puede enviar datos.');
    }
    if (!isUuid(claims.sub)) {
      throw new AuthError(401, 'La sesión no es válida.');
    }

    return {
      userId: claims.sub.toLowerCase(),
      username: usernameFromClaims(claims),
      email: typeof claims.email === 'string' ? claims.email : null,
    };
  }

  return { configured, verify };
}

export function normalizeSupabaseURL(value) {
  const raw = typeof value === 'string' ? value.trim() : '';
  if (!raw) return '';
  let url;
  try {
    url = new URL(raw);
  } catch {
    throw new Error('SUPABASE_URL must be a valid URL.');
  }
  if (url.protocol !== 'https:' || url.username || url.password || url.search || url.hash) {
    throw new Error('SUPABASE_URL must be an HTTPS project URL.');
  }
  return url.origin;
}

/// Reads `Authorization: Bearer …` or a dedicated identity header. The
/// analytics routes use the Authorization header; the existing provider
/// routes keep using it for MARGEN_API_TOKEN and put the Supabase token in
/// `X-Supabase-Auth` so the two tokens never collide.
export function bearerToken(request, headerName = 'authorization') {
  const header = String(request.headers[headerName] || '').trim();
  if (!header) return '';
  const match = /^Bearer\s+(.+)$/i.exec(header);
  return match ? match[1].trim() : '';
}
