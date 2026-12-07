// REVLINE Payments Worker — secure server side for XPay subscription billing.
//
//   GET  /v1/health                         liveness (no secrets)
//   GET  /v1/billing/catalog                plans (XPay prices by lookup key), payment methods, provider info
//   POST /v1/billing/quote                  { plan, period?, coupon? } -> server-computed amounts (period: monthly | yearly, default monthly)
//   POST /v1/billing/checkout               { plan, period?, method, coupon? } -> XPay checkout session (clientSecret)
//   GET  /v1/billing/checkout/:sessionId    verified status (re-read from XPay, fulfils idempotently)
//   POST /v1/billing/checkout/:sessionId/cancel
//   POST /v1/webhooks/xpay                  signed XPay events
//
// Every /v1/billing route requires `Authorization: Bearer <Firebase ID token>`;
// the merchant id is ALWAYS the verified token uid, never a request field.

import { Billing } from './billing.js';
import { HttpError, Rtdb, verifyIdToken } from './firebase.js';
import { XPay, verifyWebhookSignature } from './xpay.js';

function allowedOrigin(env, origin) {
  if (!origin) return null;
  const list = String(env.ALLOWED_ORIGINS || '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  for (const o of list) {
    if (o === origin) return origin;
    if (o.endsWith(':*')) {
      const prefix = o.slice(0, -1); // "http://localhost:"
      if (origin.startsWith(prefix) && /^\d+$/.test(origin.slice(prefix.length))) return origin;
    }
  }
  return null;
}

function cors(env, req) {
  const origin = allowedOrigin(env, req.headers.get('Origin'));
  if (!origin) return {};
  return {
    'Access-Control-Allow-Origin': origin,
    'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    'Access-Control-Allow-Headers': 'Authorization,Content-Type',
    'Access-Control-Max-Age': '600',
    Vary: 'Origin',
  };
}

function json(data, status, headers) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', ...headers },
  });
}

async function readJson(req) {
  const text = await req.text();
  if (text.length > 8192) throw new HttpError(413, 'payload_too_large');
  if (!text) return {};
  try {
    const v = JSON.parse(text);
    return v && typeof v === 'object' ? v : {};
  } catch {
    throw new HttpError(400, 'invalid_json');
  }
}

function makeBilling(env) {
  const db = new Rtdb(env);
  let xpay = null;
  try {
    xpay = new XPay(env);
  } catch {
    xpay = null; // listed as not configured
  }
  return new Billing(env, db, xpay);
}

async function authUser(env, req) {
  const h = req.headers.get('Authorization') || '';
  const token = h.startsWith('Bearer ') ? h.slice(7).trim() : '';
  return verifyIdToken(token, env.FIREBASE_PROJECT_ID);
}

async function handleWebhook(env, req) {
  if (!env.XPAY_WEBHOOK_SECRET) {
    // Refuse (XPay retries) until the signing secret is configured.
    return json({ error: { code: 'webhook_not_configured' } }, 503, {});
  }
  const raw = await req.text();
  if (raw.length > 262144) return json({ error: { code: 'payload_too_large' } }, 413, {});
  const ok = await verifyWebhookSignature(env.XPAY_WEBHOOK_SECRET, req.headers.get('XPay-Signature'), raw);
  if (!ok) return json({ error: { code: 'invalid_signature' } }, 401, {});
  let event;
  try {
    event = JSON.parse(raw);
  } catch {
    return json({ error: { code: 'invalid_json' } }, 400, {});
  }
  const billing = makeBilling(env);
  if (!billing.xpay) return json({ error: { code: 'payments_not_configured' } }, 503, {});
  const result = await billing.handleEvent(event);
  return json({ received: true, ...result }, 200, {});
}

async function route(env, req, url) {
  const path = url.pathname.replace(/\/+$/, '');
  const method = req.method;

  if (path === '/v1/health' && method === 'GET') {
    return { body: { ok: true, xpay: !!(env.XPAY_SECRET_KEY && env.XPAY_PUBLISHABLE_KEY), webhook: !!env.XPAY_WEBHOOK_SECRET } };
  }

  if (!path.startsWith('/v1/billing/')) throw new HttpError(404, 'not_found');
  const user = await authUser(env, req);
  const billing = makeBilling(env);

  if (path === '/v1/billing/catalog' && method === 'GET') {
    return { body: await billing.catalog(user) };
  }
  if (path === '/v1/billing/quote' && method === 'POST') {
    const body = await readJson(req);
    const r = await billing.quote(user, String(body.plan || ''), body.coupon, body.period == null || body.period === '' ? 'monthly' : String(body.period));
    return { body: billing.publicQuote(r) };
  }
  if (path === '/v1/billing/checkout' && method === 'POST') {
    const body = await readJson(req);
    return { body: await billing.createCheckout(user, body) };
  }
  const m = path.match(/^\/v1\/billing\/checkout\/(cs_[A-Za-z0-9_]{6,200})(\/cancel)?$/);
  if (m) {
    if (!billing.xpay) throw new HttpError(503, 'payments_not_configured');
    if (!m[2] && method === 'GET') return { body: await billing.statusForUser(user, m[1]) };
    if (m[2] && method === 'POST') return { body: await billing.cancelForUser(user, m[1]) };
  }
  throw new HttpError(404, 'not_found');
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    const headers = cors(env, req);

    if (url.pathname === '/v1/webhooks/xpay') {
      if (req.method !== 'POST') return json({ error: { code: 'method_not_allowed' } }, 405, {});
      try {
        return await handleWebhook(env, req);
      } catch (e) {
        console.error('webhook_error', e && e.code ? e.code : 'unexpected');
        return json({ error: { code: 'webhook_processing_failed' } }, 500, {});
      }
    }

    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers });
    if (req.headers.get('Origin') && !headers['Access-Control-Allow-Origin']) {
      return json({ error: { code: 'origin_not_allowed' } }, 403, {});
    }

    try {
      const { body } = await route(env, req, url);
      return json(body, 200, headers);
    } catch (e) {
      if (e instanceof HttpError) {
        if (e.status >= 500) console.error('billing_error', e.code, e.requestId || '');
        return json({ error: { code: e.code } }, e.status, headers);
      }
      console.error('billing_error', 'unexpected');
      return json({ error: { code: 'internal_error' } }, 500, headers);
    }
  },
};
