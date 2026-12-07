// REVLINE subscription billing on XPay.
//
// Server-only RTDB paths (no client access needed; protect with rules):
//   platform/xpaySessions/{sessionId}          checkout record (tenant, plan, server-computed amounts, status)
//   platform/xpayOpenSessions/{mid}/{sid}      open checkouts per merchant (to supersede/expire)
//   platform/xpayEvents/{eventId}              processed webhook event ids (dedupe)
//   platform/coupons/{CODE}                    coupon configuration overrides (see logic.DEFAULT_COUPONS)
//   platform/couponUsage/{CODE}/uses           reserved + redeemed count (global limit)
//   platform/couponRedemptions/{CODE}/{mid}/{rid}  per-merchant reservation/redemption log
//
// Existing paths written on a VERIFIED payment (same shapes the app already uses):
//   merchants/{mid}/payments/{pid}, merchants/{mid}/subscription, merchants/{mid}/subscriptionEvents,
//   merchants/{mid}/counters/billing

import { HttpError } from './firebase.js';
import {
  DEFAULT_LOOKUP_KEYS,
  DEFAULT_YEARLY_LOOKUP_KEYS,
  PERIODS,
  PLAN_KEYS,
  amountTotalOf,
  buildQuote,
  creditFor,
  evaluateCoupon,
  isPaidLive,
  normalizeCode,
  normalizePeriod,
  readSubscription,
  resolveCoupon,
  safeKey,
  sessionStatus,
  subscriptionState,
  subscriptionUpdates,
} from './logic.js';

const CATALOG_TTL_MS = 5 * 60 * 1000;
const CLAIM_TTL_MS = 60 * 1000;
const SESSION_MINUTES = 30;
// One cache entry per billing period (monthly / yearly).
const catalogCache = {};
const catalogInflight = {}; // concurrent callers share one XPay lookup per period

/** Plan → XPay lookup key for [period]. Monthly: PLAN_LOOKUP_KEYS; yearly: PLAN_LOOKUP_KEYS_YEARLY. */
function lookupKeys(env, period = 'monthly') {
  const yearly = normalizePeriod(period) === 'yearly';
  const defaults = yearly ? DEFAULT_YEARLY_LOOKUP_KEYS : DEFAULT_LOOKUP_KEYS;
  const raw = yearly ? env.PLAN_LOOKUP_KEYS_YEARLY : env.PLAN_LOOKUP_KEYS;
  try {
    const o = raw ? JSON.parse(raw) : null;
    if (o && typeof o === 'object') return { ...defaults, ...o };
  } catch {
    // fall back to defaults
  }
  return { ...defaults };
}

const rid = () => {
  const b = new Uint8Array(12);
  crypto.getRandomValues(b);
  return [...b].map((x) => x.toString(16).padStart(2, '0')).join('');
};

export class Billing {
  constructor(env, db, xpay) {
    this.env = env;
    this.db = db;
    this.xpay = xpay; // null when XPay is not configured
  }

  get xpayReady() {
    return !!(this.xpay && this.env.XPAY_PUBLISHABLE_KEY);
  }

  // ───────────────────────── Catalog (prices by lookup key) ─────────────────────────
  /** Prices for every plan in [period] ('monthly' by default), read from XPay by lookup key. */
  async plans(period = 'monthly') {
    if (!this.xpayReady) return null;
    const per = normalizePeriod(period);
    const keys = lookupKeys(this.env, per);
    const cacheKey = JSON.stringify(keys);
    const cached = catalogCache[per];
    if (cached && cached.plans && cached.key === cacheKey && Date.now() - cached.at < CATALOG_TTL_MS) {
      return cached.plans;
    }
    if (catalogInflight[per]) return catalogInflight[per];
    catalogInflight[per] = this.fetchPlans(per, keys, cacheKey).finally(() => {
      delete catalogInflight[per];
    });
    return catalogInflight[per];
  }

  async fetchPlans(per, keys, cacheKey) {
    let products = [];
    try {
      products = await this.xpay.products();
    } catch {
      products = []; // names/descriptions are optional
    }
    const out = {};
    for (const plan of PLAN_KEYS) {
      const lookupKey = keys[plan];
      try {
        const price = lookupKey ? await this.xpay.priceByLookupKey(lookupKey) : null;
        if (!price) {
          out[plan] = { key: plan, period: per, lookupKey, available: false, error: 'price_not_found' };
          continue;
        }
        if (!Number.isInteger(price.unitAmount) || price.unitAmount <= 0 || price.type === 'CUSTOM') {
          out[plan] = { key: plan, period: per, lookupKey, available: false, error: 'price_invalid' };
          continue;
        }
        const product = products.find((p) => p && p.id === price.productId) || null;
        if (product && product.active === false) {
          out[plan] = { key: plan, period: per, lookupKey, available: false, error: 'product_inactive' };
          continue;
        }
        out[plan] = {
          key: plan,
          period: per,
          lookupKey,
          available: true,
          priceId: price.id,
          productId: price.productId || null,
          productName: (product && product.name) || null,
          productDescription: (product && product.description) || null,
          unitAmount: price.unitAmount,
          currency: String(price.currency || 'EGP').toUpperCase(),
          interval: per === 'yearly' ? 'year' : 'month',
        };
      } catch (e) {
        out[plan] = { key: plan, period: per, lookupKey, available: false, error: e.code || 'xpay_error' };
      }
    }
    // Only cache a fully successful lookup, so transient errors retry quickly.
    if (Object.values(out).every((p) => p.available || p.error === 'price_not_found' || p.error === 'product_inactive')) {
      catalogCache[per] = { at: Date.now(), key: cacheKey, plans: out };
    }
    return out;
  }

  // ───────────────────────── Payment-method registry ─────────────────────────
  /**
   * Single source of truth for the payment methods shown on the Subscriptions
   * page, in checkout and accepted by POST /checkout. Providers that are not
   * configured are not listed at all.
   */
  async methods() {
    const list = [];
    if (this.xpayReady) {
      // Yearly is offered online only when XPay has at least one yearly price.
      let yearly = null;
      try {
        yearly = await this.plans('yearly');
      } catch {
        yearly = null;
      }
      const periods = yearly && Object.values(yearly).some((p) => p && p.available) ? ['monthly', 'yearly'] : ['monthly'];
      // One entry per configured gateway. The exact methods XPay enables on the
      // account (cards, wallets, valU, kiosk…) are rendered live by XPay's
      // Payment Element inside checkout — REVLINE never lists them from memory.
      list.push({
        id: 'xpay',
        provider: 'xpay',
        type: '',
        label: 'Card & wallets',
        category: 'card',
        icon: null,
        status: 'available',
        activation: 'instant',
        periods,
        livemode: this.xpay.livemode,
      });
    }
    // Manual rails already supported by the app (InstaPay / bank transfer, reviewed by REVLINE).
    let billing = null;
    try {
      billing = await this.db.get('platform/billing');
    } catch {
      billing = null;
    }
    const b = billing || {};
    const has = (k) => typeof b[k] === 'string' && b[k].trim().length > 0;
    list.push({
      id: 'instapay',
      provider: 'manual',
      type: 'instapay',
      label: 'InstaPay',
      category: 'bank_transfer',
      status: has('instapayAddress') ? 'available' : 'unavailable',
      reason: has('instapayAddress') ? null : 'not_configured',
      activation: 'review',
      periods: ['monthly', 'yearly'],
    });
    list.push({
      id: 'bank',
      provider: 'manual',
      type: 'bank',
      label: 'Bank transfer',
      category: 'bank_transfer',
      status: has('bankAccount') ? 'available' : 'unavailable',
      reason: has('bankAccount') ? null : 'not_configured',
      activation: 'review',
      periods: ['monthly', 'yearly'],
    });
    return list;
  }

  async catalog(user) {
    const [plans, yearlyPlans, methods, rawSub] = await Promise.all([
      this.plans('monthly'),
      this.plans('yearly'),
      this.methods(),
      this.db.get(`merchants/${user.uid}/subscription`),
    ]);
    const sub = readSubscription(rawSub);
    return {
      providers: [
        {
          id: 'xpay',
          configured: this.xpayReady,
          livemode: this.xpayReady ? this.xpay.livemode : false,
          publishableKey: this.xpayReady ? this.env.XPAY_PUBLISHABLE_KEY : null,
        },
      ],
      currency: 'EGP',
      // `plans` stays the monthly list (unchanged shape); yearly prices are added alongside.
      plans: plans ? PLAN_KEYS.map((k) => plans[k]) : [],
      yearlyPlans: yearlyPlans ? PLAN_KEYS.map((k) => yearlyPlans[k]) : [],
      periods: PERIODS,
      methods,
      subscription: { plan: sub.plan, period: sub.period, state: subscriptionState(sub, Date.now()), provisional: sub.provisional },
    };
  }

  // ───────────────────────── Quote ─────────────────────────
  async loadCoupon(code) {
    const c = normalizeCode(code);
    if (!c) return null;
    let override = null;
    try {
      override = await this.db.get(`platform/coupons/${c}`);
    } catch {
      override = null;
    }
    return resolveCoupon(c, override && typeof override === 'object' ? override : null);
  }

  /**
   * Redeemed uses + reservations that cannot be superseded. A reservation held
   * by the merchant's own still-open checkout does not count: starting a new
   * checkout expires that session and releases it first.
   */
  async merchantCouponUses(code, mid) {
    const raw = (await this.db.get(`platform/couponRedemptions/${code}/${mid}`)) || {};
    let n = 0;
    for (const r of Object.values(raw)) {
      if (!r) continue;
      if (r.status === 'redeemed') n++;
      else if (r.status === 'reserved') {
        const s = r.sessionId ? await this.db.get(`platform/xpaySessions/${safeKey(r.sessionId)}/status`) : null;
        if (s !== 'open') n++;
      }
    }
    return n;
  }

  async hasPaidBefore(mid) {
    const pays = (await this.db.get(`merchants/${mid}/payments`)) || {};
    return Object.values(pays).some((p) => p && p.status === 'paid' && p.method !== 'credit');
  }

  /** Server-computed quote. `couponCode` is optional; amounts in piasters. */
  async quote(user, planKey, couponCode, period = 'monthly') {
    if (!PLAN_KEYS.includes(planKey)) throw new HttpError(400, 'invalid_plan');
    if (period != null && period !== '' && !PERIODS.includes(period)) throw new HttpError(400, 'invalid_period');
    const per = normalizePeriod(period);
    if (!this.xpayReady) throw new HttpError(503, 'payments_not_configured');
    const plans = await this.plans('monthly');
    const target = per === 'yearly' ? await this.plans('yearly') : plans;
    const p = target && target[planKey];
    if (!p || !p.available) throw new HttpError(409, p ? p.error || 'plan_unavailable' : 'plan_unavailable');

    const now = Date.now();
    const rawSub = await this.db.get(`merchants/${user.uid}/subscription`);
    const sub = readSubscription(rawSub);
    const curPlan = plans && plans[sub.plan];
    let curYearly = 0;
    if (sub.period === 'yearly' && isPaidLive(sub, now)) {
      const yp = await this.plans('yearly').catch(() => null);
      const y = yp && yp[sub.plan];
      curYearly = y && y.available ? y.unitAmount : 0;
    }
    const credit = creditFor(sub, planKey, curPlan && curPlan.available ? curPlan.unitAmount : 0, now, curYearly);
    let q = buildQuote({ unitAmount: p.unitAmount, credit });

    let coupon = null;
    let couponResult = null;
    const code = normalizeCode(couponCode);
    if (code) {
      coupon = await this.loadCoupon(code);
      const [merchantUses, usage, paidBefore] = await Promise.all([
        coupon ? this.merchantCouponUses(code, user.uid) : 0,
        coupon ? this.db.get(`platform/couponUsage/${code}/uses`) : 0,
        coupon && coupon.firstPaymentOnly ? this.hasPaidBefore(user.uid) : false,
      ]);
      couponResult = evaluateCoupon(coupon, {
        plan: planKey,
        period: per,
        currency: p.currency,
        due: q.due,
        now,
        globalUses: Number(usage) || 0,
        merchantUses,
        hasPaidBefore: paidBefore,
      });
      if (couponResult.ok) q = buildQuote({ unitAmount: p.unitAmount, credit, discount: couponResult.discount });
    }
    return {
      plan: p,
      period: per,
      sub,
      rawSub,
      quote: { ...q, currency: p.currency },
      coupon: code
        ? { code, valid: !!(couponResult && couponResult.ok), error: couponResult && !couponResult.ok ? couponResult.code : null, amountOff: couponResult && couponResult.ok ? couponResult.discount : 0 }
        : null,
      couponDef: coupon,
    };
  }

  publicQuote(r) {
    return {
      plan: {
        key: r.plan.key,
        name: r.plan.productName,
        description: r.plan.productDescription,
        lookupKey: r.plan.lookupKey,
        interval: r.period === 'yearly' ? 'year' : 'month',
        period: r.period || 'monthly',
      },
      quote: r.quote,
      coupon: r.coupon,
    };
  }

  // ───────────────────────── Coupon reservation ─────────────────────────
  async reserveCoupon(code, def, mid, reservationId) {
    const merchantPath = `platform/couponRedemptions/${code}/${mid}`;
    const now = Date.now();
    const res = await this.db.transaction(merchantPath, (cur) => {
      const entries = cur && typeof cur === 'object' ? cur : {};
      const active = Object.values(entries).filter((r) => r && (r.status === 'reserved' || r.status === 'redeemed')).length;
      if (active >= def.perMerchantLimit) return undefined;
      return { ...entries, [reservationId]: { status: 'reserved', at: now, sessionId: '' } };
    });
    if (!res.committed) throw new HttpError(409, 'coupon_already_used');
    const g = await this.db.transaction(`platform/couponUsage/${code}/uses`, (cur) => {
      const n = Number(cur) || 0;
      if (def.maxRedemptions > 0 && n >= def.maxRedemptions) return undefined;
      return n + 1;
    });
    if (!g.committed) {
      await this.db.set(`${merchantPath}/${reservationId}/status`, 'released');
      throw new HttpError(409, 'coupon_limit_reached');
    }
  }

  /** Releases a reservation exactly once (reserved → released) and frees the global slot. */
  async releaseCoupon(code, mid, reservationId) {
    if (!code || !reservationId) return;
    const path = `platform/couponRedemptions/${code}/${mid}/${reservationId}`;
    const res = await this.db.transaction(path, (cur) => {
      if (!cur || cur.status !== 'reserved') return undefined;
      return { ...cur, status: 'released', releasedAt: Date.now() };
    });
    if (!res.committed) return;
    await this.db.transaction(`platform/couponUsage/${code}/uses`, (cur) => Math.max(0, (Number(cur) || 0) - 1));
  }

  // ───────────────────────── Checkout ─────────────────────────
  async supersedeOpenSessions(mid) {
    const open = (await this.db.get(`platform/xpayOpenSessions/${mid}`)) || {};
    for (const key of Object.keys(open)) {
      const known = await this.db.get(`platform/xpaySessions/${key}`);
      const sid = (known && known.sessionId) || key;
      const rec = await this.sync(sid);
      if (!rec) {
        await this.db.set(`platform/xpayOpenSessions/${mid}/${key}`, null);
        continue;
      }
      if (rec && (rec.status === 'open' || rec.status === 'processing')) {
        if (rec.status === 'processing') {
          // An async payment (e.g. kiosk) is in flight — do not start a second one.
          throw new HttpError(409, 'payment_in_progress');
        }
        await this.cancelSession(sid, rec, 'superseded');
      }
    }
  }

  resolveMethod(methods, methodId) {
    // Generic id = every method XPay enables on the account (the Payment Element offers the choice).
    if (methodId === 'xpay' && this.xpayReady) {
      return { id: 'xpay', provider: 'xpay', type: '', status: 'available' };
    }
    const m = methods.find((x) => x.id === methodId && x.provider === 'xpay' && x.status === 'available');
    if (!m) throw new HttpError(400, 'method_unavailable');
    return m;
  }

  returnUrl() {
    const base = String(this.env.APP_URL || '').replace(/\/+$/, '');
    if (!/^https:\/\//.test(base) && !/^http:\/\/localhost(:\d+)?/.test(base)) {
      throw new HttpError(503, 'server_not_configured', 'APP_URL is not set');
    }
    // Query before the hash so the session id survives hash routing.
    return `${base}/?xpay_session={CHECKOUT_SESSION_ID}#/app/subscription/payment`;
  }

  async createCheckout(user, body) {
    const planKey = String(body.plan || '');
    const methods = await this.methods();
    const method = this.resolveMethod(methods, String(body.method || ''));

    const rawSub0 = await this.db.get(`merchants/${user.uid}/subscription`);
    if (readSubscription(rawSub0).provisional) throw new HttpError(409, 'manual_payment_under_review');

    // Validate first (no side effects), then supersede the merchant's open checkouts.
    const period = body.period == null || body.period === '' ? 'monthly' : String(body.period);
    const pre = await this.quote(user, planKey, body.coupon, period);
    if (pre.coupon && !pre.coupon.valid) throw new HttpError(409, pre.coupon.error || 'coupon_invalid');
    if (pre.quote.total <= 0) throw new HttpError(409, 'no_payment_due');

    await this.supersedeOpenSessions(user.uid);

    // Re-quote after superseding so limits reflect released reservations.
    const r = await this.quote(user, planKey, body.coupon, period);
    if (r.coupon && !r.coupon.valid) throw new HttpError(409, r.coupon.error || 'coupon_invalid');
    if (r.quote.total <= 0) throw new HttpError(409, 'no_payment_due');

    const reservationId = rid();
    const code = r.coupon && r.coupon.valid ? r.coupon.code : '';
    if (code) await this.reserveCoupon(code, r.couponDef, user.uid, reservationId);

    const plainPrice = r.quote.credit === 0 && r.quote.discount === 0;
    const lineItem = plainPrice
      ? { price: r.plan.priceId, quantity: 1 }
      : {
          quantity: 1,
          priceData: {
            currency: r.quote.currency,
            unitAmount: r.quote.total,
            productData: { name: `${r.plan.productName || `Revline ${planKey}${r.period === 'yearly' ? ' (yearly)' : ''}`}${code ? ` · ${code}` : ''}` },
          },
        };
    const req = {
      uiMode: 'custom',
      mode: 'payment',
      lineItems: [lineItem],
      afterCompletion: { type: 'redirect', redirect: { url: this.returnUrl() } },
      expiresAfterMinutes: SESSION_MINUTES,
      locale: body.locale === 'ar' ? 'ar' : 'en',
      metadata: { revline_mid: user.uid, revline_plan: planKey, revline_period: r.period, revline_coupon: code || '' },
    };
    if (method.type) req.paymentMethodTypes = [method.type];

    let session;
    try {
      session = await this.xpay.createCheckoutSession(req, `revline_${reservationId}`);
    } catch (e) {
      if (code) await this.releaseCoupon(code, user.uid, reservationId).catch(() => {});
      throw e;
    }
    const amount = amountTotalOf(session);
    if (!session.id || !session.clientSecret || (amount !== null && amount !== r.quote.total)) {
      await this.xpay.expireCheckoutSession(session.id);
      if (code) await this.releaseCoupon(code, user.uid, reservationId).catch(() => {});
      throw new HttpError(502, 'xpay_amount_mismatch');
    }

    const now = Date.now();
    const sid = session.id;
    const record = {
      sessionId: sid,
      mid: user.uid,
      plan: planKey,
      period: r.period,
      lookupKey: r.plan.lookupKey,
      priceId: r.plan.priceId,
      productName: r.plan.productName || '',
      price: r.quote.price,
      credit: r.quote.credit,
      discount: r.quote.discount,
      amount: r.quote.total,
      currency: r.quote.currency,
      coupon: code,
      couponReservation: code ? reservationId : '',
      method: method.id,
      methodType: method.type || '',
      livemode: session.livemode === true,
      status: 'open',
      createdAt: now,
      expiresAt: session.expiresAt ? Date.parse(session.expiresAt) || 0 : now + SESSION_MINUTES * 60000,
    };
    const updates = {
      [`platform/xpaySessions/${safeKey(sid)}`]: record,
      [`platform/xpayOpenSessions/${user.uid}/${safeKey(sid)}`]: now,
    };
    if (code) updates[`platform/couponRedemptions/${code}/${user.uid}/${reservationId}/sessionId`] = sid;
    await this.db.update('', updates);

    return {
      sessionId: sid,
      clientSecret: session.clientSecret,
      publishableKey: this.env.XPAY_PUBLISHABLE_KEY,
      livemode: record.livemode,
      expiresAt: record.expiresAt,
      method: method.id,
      ...this.publicQuote(r),
    };
  }

  async cancelSession(sid, rec, reason = 'cancelled') {
    await this.xpay.expireCheckoutSession(sid);
    // The session may have been paid in the meantime — re-verify before cancelling.
    const fresh = await this.sync(sid);
    if (fresh && fresh.status === 'paid') return fresh;
    const key = safeKey(sid);
    await this.db.update('', {
      [`platform/xpaySessions/${key}/status`]: fresh && fresh.status === 'expired' ? 'expired' : 'cancelled',
      [`platform/xpaySessions/${key}/closedReason`]: reason,
      [`platform/xpaySessions/${key}/closedAt`]: Date.now(),
      [`platform/xpayOpenSessions/${rec.mid}/${key}`]: null,
    });
    await this.releaseCoupon(rec.coupon, rec.mid, rec.couponReservation).catch(() => {});
    return { ...rec, status: fresh && fresh.status === 'expired' ? 'expired' : 'cancelled' };
  }

  async cancelForUser(user, sid) {
    const rec = await this.db.get(`platform/xpaySessions/${safeKey(sid)}`);
    if (!rec || rec.mid !== user.uid) throw new HttpError(404, 'checkout_not_found');
    if (rec.status === 'paid') return this.publicStatus(rec);
    if (rec.status !== 'open') return this.publicStatus(rec);
    return this.publicStatus(await this.cancelSession(sid, rec, 'cancelled_by_merchant'));
  }

  // ───────────────────────── Verification & fulfillment ─────────────────────────
  /**
   * Re-reads the session from XPay (the only trusted source) and moves the
   * REVLINE record forward. Safe to call any number of times.
   */
  async sync(sid) {
    const key = safeKey(sid);
    const rec = await this.db.get(`platform/xpaySessions/${key}`);
    if (!rec) return null;
    if (rec.status === 'paid' || rec.status === 'review') return rec;

    const session = await this.xpay.retrieveCheckoutSession(sid);
    const amount = amountTotalOf(session);
    const consistent =
      session.id === sid &&
      (amount === null || amount === rec.amount) &&
      String(session.currency || rec.currency).toUpperCase() === rec.currency &&
      (session.livemode === undefined || session.livemode === rec.livemode);

    const st = sessionStatus(session);
    if (st === 'paid') {
      if (!consistent) {
        // Paid, but not what REVLINE asked for: never activate automatically.
        await this.db.update(`platform/xpaySessions/${key}`, { status: 'review', reviewReason: 'amount_or_mode_mismatch', updatedAt: Date.now() });
        return { ...rec, status: 'review' };
      }
      return this.fulfill(sid, rec, session);
    }
    if (st === 'expired') {
      if (rec.status !== 'expired' && rec.status !== 'cancelled') {
        await this.db.update('', {
          [`platform/xpaySessions/${key}/status`]: 'expired',
          [`platform/xpaySessions/${key}/closedAt`]: Date.now(),
          [`platform/xpayOpenSessions/${rec.mid}/${key}`]: null,
        });
        await this.releaseCoupon(rec.coupon, rec.mid, rec.couponReservation).catch(() => {});
      }
      return { ...rec, status: rec.status === 'cancelled' ? 'cancelled' : 'expired' };
    }
    if (st === 'processing' && rec.status !== 'processing' && rec.status !== 'failed') {
      await this.db.update(`platform/xpaySessions/${key}`, { status: 'processing', updatedAt: Date.now() });
      return { ...rec, status: 'processing' };
    }
    return rec;
  }

  async fulfill(sid, rec, session) {
    const key = safeKey(sid);
    const now = Date.now();
    const claim = await this.db.transaction(`platform/xpaySessions/${key}/fulfillment`, (cur) => {
      if (cur && cur.done) return undefined;
      if (cur && cur.claimedAt && now - cur.claimedAt < CLAIM_TTL_MS) return undefined;
      return { claimedAt: now, attempt: ((cur && cur.attempt) || 0) + 1 };
    });
    if (!claim.committed) {
      const latest = await this.db.get(`platform/xpaySessions/${key}`);
      return latest && latest.status === 'paid' ? latest : { ...(latest || rec), status: 'processing' };
    }

    const mid = rec.mid;
    const counter = await this.db.transaction(`merchants/${mid}/counters/billing`, (c) => (Number(c) || 0) + 1);
    const n = Number(counter.value) || Math.floor(now / 1000) % 100000;
    const invoice = `SUB-${String(n).padStart(4, '0')}`;

    const rawSub = await this.db.get(`merchants/${mid}/subscription`);
    const recPeriod = normalizePeriod(rec.period); // records created before yearly support are monthly
    const { updates: subU, period } = subscriptionUpdates(rawSub, rec.plan, now, recPeriod);
    const pid = `xpay_${key}`;
    const pi = session.paymentIntentId || (session.paymentIntent && (session.paymentIntent.id || session.paymentIntent));
    const reference = typeof pi === 'string' && pi ? pi : sid;
    const payment = {
      invoice,
      plan: rec.plan,
      period: recPeriod,
      amount: rec.amount / 100,
      credit: rec.credit / 100,
      method: rec.methodType || 'card',
      reference: typeof reference === 'string' ? reference : sid,
      sender: '',
      status: 'paid',
      createdAt: rec.createdAt || now,
      verifiedAt: now,
      periodStart: period.periodStart,
      periodEnd: period.periodEnd,
      note: '',
      provider: 'xpay',
      sessionId: sid,
      currency: rec.currency,
      originalAmount: rec.price / 100,
      discount: rec.discount / 100,
      coupon: rec.coupon || '',
      livemode: rec.livemode === true,
    };

    const u = {
      [`merchants/${mid}/payments/${pid}`]: payment,
      [`merchants/${mid}/subscriptionEvents/${pid}`]: {
        type: 'payment',
        provider: 'xpay',
        plan: rec.plan,
        period: recPeriod,
        amount: rec.amount / 100,
        currency: rec.currency,
        coupon: rec.coupon || '',
        at: now,
      },
      [`platform/xpaySessions/${key}/status`]: 'paid',
      [`platform/xpaySessions/${key}/paidAt`]: now,
      [`platform/xpaySessions/${key}/paymentId`]: pid,
      [`platform/xpaySessions/${key}/invoice`]: invoice,
      [`platform/xpaySessions/${key}/periodStart`]: period.periodStart,
      [`platform/xpaySessions/${key}/periodEnd`]: period.periodEnd,
      [`platform/xpaySessions/${key}/fulfillment`]: { done: true, at: now },
      [`platform/xpayOpenSessions/${mid}/${key}`]: null,
    };
    for (const [k, v] of Object.entries(subU)) u[`merchants/${mid}/subscription/${k}`] = v;
    if (rec.coupon && rec.couponReservation) {
      const cp = `platform/couponRedemptions/${rec.coupon}/${mid}/${rec.couponReservation}`;
      u[`${cp}/status`] = 'redeemed';
      u[`${cp}/redeemedAt`] = now;
      u[`${cp}/paymentId`] = pid;
      u[`${cp}/amountOff`] = rec.discount / 100;
    }
    await this.db.update('', u);
    return { ...rec, status: 'paid', paidAt: now, paymentId: pid, invoice, periodStart: period.periodStart, periodEnd: period.periodEnd };
  }

  publicStatus(rec) {
    return {
      sessionId: rec.sessionId || null,
      status: rec.status,
      plan: rec.plan,
      period: normalizePeriod(rec.period),
      productName: rec.productName || null,
      amount: rec.amount,
      price: rec.price,
      credit: rec.credit,
      discount: rec.discount,
      currency: rec.currency,
      coupon: rec.coupon || null,
      method: rec.method || null,
      livemode: rec.livemode === true,
      createdAt: rec.createdAt || 0,
      paidAt: rec.paidAt || 0,
      paymentId: rec.paymentId || null,
      invoice: rec.invoice || null,
      periodStart: rec.periodStart || 0,
      periodEnd: rec.periodEnd || 0,
    };
  }

  async statusForUser(user, sid) {
    const key = safeKey(sid);
    const rec0 = await this.db.get(`platform/xpaySessions/${key}`);
    if (!rec0 || rec0.mid !== user.uid) throw new HttpError(404, 'checkout_not_found');
    const rec = (await this.sync(sid)) || rec0;
    return { ...this.publicStatus(rec), sessionId: sid };
  }

  // ───────────────────────── Webhook ─────────────────────────
  async handleEvent(event) {
    const eventKey = safeKey(String(event.id || ''));
    if (eventKey) {
      const seen = await this.db.get(`platform/xpayEvents/${eventKey}`);
      if (seen) return { duplicate: true };
    }
    const obj = (event.data && event.data.object) || {};
    const sid = typeof obj.id === 'string' && obj.id.startsWith('cs_') ? obj.id : typeof obj.checkoutSession === 'string' ? obj.checkoutSession : null;
    let outcome = 'ignored';
    if (sid) {
      const rec = await this.db.get(`platform/xpaySessions/${safeKey(sid)}`);
      if (rec) {
        if (event.type === 'checkout.session.async_payment_failed') {
          const fresh = await this.sync(sid);
          if (fresh && fresh.status !== 'paid') {
            await this.db.update('', {
              [`platform/xpaySessions/${safeKey(sid)}/status`]: 'failed',
              [`platform/xpaySessions/${safeKey(sid)}/closedAt`]: Date.now(),
              [`platform/xpayOpenSessions/${rec.mid}/${safeKey(sid)}`]: null,
            });
            await this.releaseCoupon(rec.coupon, rec.mid, rec.couponReservation).catch(() => {});
          }
          outcome = 'failed';
        } else {
          const fresh = await this.sync(sid);
          outcome = fresh ? fresh.status : 'unknown';
        }
      }
    }
    if (eventKey) {
      await this.db.set(`platform/xpayEvents/${eventKey}`, { type: String(event.type || ''), at: Date.now(), outcome });
    }
    return { outcome };
  }
}
