// Firebase access from the Worker without Cloud Functions:
//  * Verifies Firebase Auth ID tokens (RS256) against Google's public JWKs.
//  * Talks to the Realtime Database REST API with a service-account OAuth
//    token (bypasses security rules — server-only paths stay private).

const enc = new TextEncoder();

function b64urlToBytes(s) {
  const b64 = s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4);
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function bytesToB64url(bytes) {
  let bin = '';
  const arr = new Uint8Array(bytes);
  for (let i = 0; i < arr.length; i++) bin += String.fromCharCode(arr[i]);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

const jsonB64 = (o) => bytesToB64url(enc.encode(JSON.stringify(o)));

export class HttpError extends Error {
  constructor(status, code, message) {
    super(message || code);
    this.status = status;
    this.code = code;
  }
}

// ───────────────────────── ID token verification ─────────────────────────
const JWK_URL = 'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';
let jwkCache = { keys: null, exp: 0 };

async function googleKeys() {
  const now = Date.now();
  if (jwkCache.keys && now < jwkCache.exp) return jwkCache.keys;
  const res = await fetch(JWK_URL);
  if (!res.ok) throw new HttpError(503, 'auth_keys_unavailable');
  const body = await res.json();
  const maxAge = Number((res.headers.get('cache-control') || '').match(/max-age=(\d+)/)?.[1] || 3600);
  jwkCache = { keys: body.keys || [], exp: now + Math.min(maxAge, 21600) * 1000 };
  return jwkCache.keys;
}

/** Returns the verified token payload ({ uid, email, ... }) or throws 401. */
export async function verifyIdToken(token, projectId) {
  if (!token) throw new HttpError(401, 'unauthenticated');
  const parts = token.split('.');
  if (parts.length !== 3) throw new HttpError(401, 'invalid_token');
  let header, payload;
  try {
    header = JSON.parse(new TextDecoder().decode(b64urlToBytes(parts[0])));
    payload = JSON.parse(new TextDecoder().decode(b64urlToBytes(parts[1])));
  } catch {
    throw new HttpError(401, 'invalid_token');
  }
  if (header.alg !== 'RS256' || !header.kid) throw new HttpError(401, 'invalid_token');
  const keys = await googleKeys();
  const jwk = keys.find((k) => k.kid === header.kid);
  if (!jwk) throw new HttpError(401, 'invalid_token');
  const key = await crypto.subtle.importKey('jwk', jwk, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify']);
  const ok = await crypto.subtle.verify(
    'RSASSA-PKCS1-v1_5',
    key,
    b64urlToBytes(parts[2]),
    enc.encode(`${parts[0]}.${parts[1]}`),
  );
  if (!ok) throw new HttpError(401, 'invalid_token');
  const now = Math.floor(Date.now() / 1000);
  if (payload.aud !== projectId) throw new HttpError(401, 'invalid_token');
  if (payload.iss !== `https://securetoken.google.com/${projectId}`) throw new HttpError(401, 'invalid_token');
  if (!payload.sub || typeof payload.sub !== 'string') throw new HttpError(401, 'invalid_token');
  if (!(payload.exp > now - 30)) throw new HttpError(401, 'token_expired');
  if (payload.iat && payload.iat > now + 300) throw new HttpError(401, 'invalid_token');
  return { uid: payload.sub, email: payload.email || '', name: payload.name || '' };
}

// ───────────────────────── Service account token ─────────────────────────
let saToken = { value: null, exp: 0 };

function pemToPkcs8(pem) {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, '');
  return b64urlToBytes(body.replace(/\+/g, '-').replace(/\//g, '_'));
}

async function accessToken(env) {
  const now = Math.floor(Date.now() / 1000);
  if (saToken.value && now < saToken.exp - 120) return saToken.value;
  let sa;
  try {
    sa = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT || '');
  } catch {
    throw new HttpError(503, 'server_not_configured', 'FIREBASE_SERVICE_ACCOUNT secret is missing or invalid');
  }
  const tokenUri = sa.token_uri || 'https://oauth2.googleapis.com/token';
  const claim = {
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.database https://www.googleapis.com/auth/userinfo.email',
    aud: tokenUri,
    iat: now,
    exp: now + 3600,
  };
  const unsigned = `${jsonB64({ alg: 'RS256', typ: 'JWT' })}.${jsonB64(claim)}`;
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToPkcs8(sa.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, enc.encode(unsigned));
  const res = await fetch(tokenUri, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: `grant_type=${encodeURIComponent('urn:ietf:params:oauth:grant-type:jwt-bearer')}&assertion=${unsigned}.${bytesToB64url(sig)}`,
  });
  if (!res.ok) throw new HttpError(503, 'firebase_auth_failed');
  const body = await res.json();
  saToken = { value: body.access_token, exp: now + (Number(body.expires_in) || 3600) };
  return saToken.value;
}

// ───────────────────────── Realtime Database REST ─────────────────────────
export class Rtdb {
  constructor(env) {
    this.env = env;
    this.base = String(env.FIREBASE_DB_URL || '').replace(/\/+$/, '');
    if (!this.base) throw new HttpError(503, 'server_not_configured', 'FIREBASE_DB_URL is not set');
  }

  url(path) {
    const clean = String(path || '')
      .split('/')
      .filter(Boolean)
      .map(encodeURIComponent)
      .join('/');
    return `${this.base}/${clean}.json`;
  }

  async req(method, path, body, headers = {}) {
    const token = await accessToken(this.env);
    const res = await fetch(this.url(path), {
      method,
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json', ...headers },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return res;
  }

  async get(path) {
    const res = await this.req('GET', path);
    if (!res.ok) throw new HttpError(502, 'database_error');
    return res.json();
  }

  /** GET with ETag for compare-and-set. */
  async getWithEtag(path) {
    const res = await this.req('GET', path, undefined, { 'X-Firebase-ETag': 'true' });
    if (!res.ok) throw new HttpError(502, 'database_error');
    return { value: await res.json(), etag: res.headers.get('ETag') };
  }

  /** PUT only if the value still matches [etag]. Returns false on conflict. */
  async putIfMatch(path, value, etag) {
    const res = await this.req('PUT', path, value, { 'if-match': etag });
    if (res.status === 412) return false;
    if (!res.ok) throw new HttpError(502, 'database_error');
    return true;
  }

  async set(path, value) {
    const res = await this.req('PUT', path, value);
    if (!res.ok) throw new HttpError(502, 'database_error');
  }

  /** Atomic multi-path update (all paths apply or none). */
  async update(path, updates) {
    const res = await this.req('PATCH', path, updates);
    if (!res.ok) throw new HttpError(502, 'database_error');
  }

  /**
   * Optimistic transaction: [fn] receives the current value and returns the
   * new one (or `undefined` to abort). Retries on concurrent modification.
   */
  async transaction(path, fn, attempts = 8) {
    for (let i = 0; i < attempts; i++) {
      const { value, etag } = await this.getWithEtag(path);
      const next = fn(value);
      if (next === undefined) return { committed: false, value };
      if (await this.putIfMatch(path, next, etag)) return { committed: true, value: next };
    }
    throw new HttpError(409, 'database_busy');
  }
}
