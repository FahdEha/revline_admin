// XPay API client (server side only — uses the secret key).
// Docs: https://docs.xpay.app/integrate/checkout-session/overview

import { HttpError } from './firebase.js';

const enc = new TextEncoder();

export class XPay {
  constructor(env) {
    this.key = env.XPAY_SECRET_KEY || '';
    this.base = String(env.XPAY_API_BASE || 'https://api.xpay.app').replace(/\/+$/, '');
    if (!this.key) throw new HttpError(503, 'payments_not_configured', 'XPAY_SECRET_KEY secret is not set');
  }

  get livemode() {
    return this.key.startsWith('sk_live_');
  }

  async call(method, path, body, idempotencyKey) {
    const headers = { Authorization: `Bearer ${this.key}`, Accept: 'application/json' };
    if (body !== undefined) headers['Content-Type'] = 'application/json';
    if (idempotencyKey) headers['Idempotency-Key'] = idempotencyKey;
    let res;
    try {
      res = await fetch(`${this.base}${path}`, {
        method,
        headers,
        body: body === undefined ? undefined : JSON.stringify(body),
      });
    } catch {
      throw new HttpError(502, 'xpay_unreachable');
    }
    const text = await res.text();
    let data = null;
    try {
      data = text ? JSON.parse(text) : null;
    } catch {
      // Non-JSON (e.g. edge firewall page) — never log the body.
    }
    if (!res.ok || !data) {
      const err = (data && data.error) || {};
      const e = new HttpError(
        res.status === 404 ? 404 : res.status === 429 ? 429 : 502,
        err.code ? `xpay_${err.code}` : `xpay_http_${res.status}`,
        err.message || 'XPay request failed',
      );
      e.xpayType = err.type || null;
      e.xpayParam = err.param || null;
      e.requestId = (data && data.request_id) || null;
      throw e;
    }
    return data;
  }

  /** One price by lookup key, or null if none / inactive. */
  async priceByLookupKey(lookupKey) {
    const data = await this.call('GET', `/prices?lookupKeys=${encodeURIComponent(lookupKey)}`);
    const list = Array.isArray(data.data) ? data.data : [];
    return list.find((p) => p && p.lookupKey === lookupKey && p.active !== false) || null;
  }

  /** All products of the account (used for names/descriptions of the looked-up prices). */
  async products() {
    const data = await this.call('GET', '/products');
    return Array.isArray(data.data) ? data.data : [];
  }

  createCheckoutSession(body, idempotencyKey) {
    return this.call('POST', '/checkout/sessions', body, idempotencyKey);
  }

  retrieveCheckoutSession(id) {
    return this.call('GET', `/checkout/sessions/${encodeURIComponent(id)}`);
  }

  async expireCheckoutSession(id) {
    try {
      return await this.call('POST', `/checkout/sessions/${encodeURIComponent(id)}/expire`, {});
    } catch (e) {
      // Already complete/expired sessions reject expiry — that is fine.
      if (e instanceof HttpError) return null;
      throw e;
    }
  }
}

// ───────────────────────── Webhook signature ─────────────────────────
// Header: `XPay-Signature: t=<unix seconds>,v1=<hex HMAC-SHA256(secret, "<t>.<raw body>")>`

function hex(buf) {
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function timingSafeEqualHex(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export function parseSignatureHeader(header) {
  const out = { t: null, v1: [] };
  for (const part of String(header || '').split(',')) {
    const i = part.indexOf('=');
    if (i < 0) continue;
    const k = part.slice(0, i).trim();
    const v = part.slice(i + 1).trim();
    if (k === 't') out.t = v;
    else if (k === 'v1') out.v1.push(v.toLowerCase());
  }
  return out;
}

export async function computeSignature(secret, timestamp, rawBody) {
  const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return hex(await crypto.subtle.sign('HMAC', key, enc.encode(`${timestamp}.${rawBody}`)));
}

/** true when the signature is valid and within [toleranceSec] of [nowSec]. */
export async function verifyWebhookSignature(secret, header, rawBody, nowSec = Math.floor(Date.now() / 1000), toleranceSec = 300) {
  if (!secret || !header) return false;
  const { t, v1 } = parseSignatureHeader(header);
  if (!t || !/^\d+$/.test(t) || v1.length === 0) return false;
  if (Math.abs(nowSec - Number(t)) > toleranceSec) return false;
  const expected = await computeSignature(secret, t, rawBody);
  return v1.some((sig) => timingSafeEqualHex(sig, expected));
}
