import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  addMonths,
  buildQuote,
  creditFor,
  evaluateCoupon,
  readSubscription,
  resolveCoupon,
  sessionStatus,
  subscriptionUpdates,
} from '../src/logic.js';
import { Billing } from '../src/billing.js';
import { computeSignature, verifyWebhookSignature } from '../src/xpay.js';

const DAY = 86400000;
const NOW = Date.UTC(2026, 11, 6, 12);

test('REVLINE500 applies 500 EGP once per merchant', () => {
  const c = resolveCoupon('revline500', null);
  const base = { plan: 'premium', currency: 'EGP', due: 350000, now: NOW, globalUses: 0, merchantUses: 0 };
  assert.deepEqual(evaluateCoupon(c, base), { ok: true, discount: 50000 });
  assert.equal(evaluateCoupon(c, { ...base, merchantUses: 1 }).code, 'coupon_already_used');
  const q = buildQuote({ unitAmount: 350000, discount: 50000 });
  assert.deepEqual(q, { price: 350000, credit: 0, due: 350000, discount: 50000, total: 300000 });
});

test('coupon config overrides: expiry, start, usage limit, plans, currency, minimum', () => {
  const base = { plan: 'premium', currency: 'EGP', due: 350000, now: NOW, globalUses: 0, merchantUses: 0 };
  assert.equal(evaluateCoupon(resolveCoupon('REVLINE500', { endsAt: NOW - 1 }), base).code, 'coupon_expired');
  assert.equal(evaluateCoupon(resolveCoupon('REVLINE500', { startsAt: NOW + 1 }), base).code, 'coupon_not_started');
  assert.equal(evaluateCoupon(resolveCoupon('REVLINE500', { active: false }), base).code, 'coupon_inactive');
  assert.equal(evaluateCoupon(resolveCoupon('REVLINE500', { maxRedemptions: 3 }), { ...base, globalUses: 3 }).code, 'coupon_limit_reached');
  assert.equal(evaluateCoupon(resolveCoupon('REVLINE500', { plans: 'enterprise' }), base).code, 'coupon_plan_ineligible');
  assert.equal(evaluateCoupon(resolveCoupon('REVLINE500', null), { ...base, currency: 'USD' }).code, 'coupon_currency');
  assert.equal(evaluateCoupon(resolveCoupon('REVLINE500', null), { ...base, due: 50500 }).code, 'coupon_amount_too_low');
  assert.equal(evaluateCoupon(resolveCoupon('REVLINE500', { firstPaymentOnly: true }), { ...base, hasPaidBefore: true }).code, 'coupon_first_payment_only');
  assert.equal(evaluateCoupon(resolveCoupon('NOPE', null), base).code, 'coupon_invalid');
});

test('quote never goes negative and credit is capped', () => {
  assert.deepEqual(buildQuote({ unitAmount: 200000, credit: 999999, discount: 50000 }), {
    price: 200000,
    credit: 200000,
    due: 0,
    discount: 0,
    total: 0,
  });
});

test('credit for unused time when switching plan (whole EGP, like the app)', () => {
  const sub = readSubscription({ plan: 'standard', active: true, period: 'monthly', startedAt: NOW - 15 * DAY, renewsAt: NOW + 15 * DAY });
  assert.equal(creditFor(sub, 'premium', 200000, NOW), 100000);
  assert.equal(creditFor(sub, 'standard', 200000, NOW), 0);
  assert.equal(creditFor(readSubscription({ plan: 'trial', trialEndsAt: NOW + DAY }), 'premium', 200000, NOW), 0);
});

test('addMonths clamps month ends', () => {
  const jan31 = new Date(2027, 0, 31, 10).getTime();
  assert.equal(new Date(addMonths(jan31, 1)).getDate(), 28);
});

test('verified payment extends same plan, restarts on plan change, clears provisional', () => {
  const same = subscriptionUpdates({ plan: 'premium', active: true, startedAt: NOW - 10 * DAY, renewsAt: NOW + 20 * DAY }, 'premium', NOW);
  assert.equal(same.period.extending, true);
  assert.equal(same.updates.renewsAt, addMonths(NOW + 20 * DAY, 1));
  assert.equal(same.updates.provisional, false);
  assert.equal(same.updates.previous, null);

  const fromTrial = subscriptionUpdates({ plan: 'trial', trialEndsAt: NOW + DAY }, 'standard', NOW);
  assert.equal(fromTrial.updates.plan, 'standard');
  assert.equal(fromTrial.updates.startedAt, NOW);
  assert.equal(fromTrial.updates.renewsAt, addMonths(NOW, 1));

  const expired = subscriptionUpdates({ plan: 'premium', active: true, renewsAt: NOW - DAY }, 'premium', NOW);
  assert.equal(expired.period.extending, false);
  assert.equal(expired.updates.renewsAt, addMonths(NOW, 1));
});

test('card payment during a manual review is kept whichever way the review ends', () => {
  const raw = {
    plan: 'enterprise',
    active: true,
    renewsAt: NOW + 30 * DAY,
    provisional: true,
    provisionalPaymentId: 'p1',
    previous: { plan: 'trial', active: true, trialEndsAt: NOW - DAY },
  };
  const r = subscriptionUpdates(raw, 'premium', NOW);
  assert.equal(r.updates.provisional, undefined); // provisional flags untouched
  assert.equal(r.updates.previous.plan, 'premium');
  assert.equal(r.updates.previous.renewsAt, addMonths(NOW, 1));
});

test('session status mapping (REST and SDK shapes)', () => {
  assert.equal(sessionStatus({ status: 'complete', paymentStatus: 'paid' }), 'paid');
  assert.equal(sessionStatus({ status: { type: 'complete', paymentStatus: 'paid' } }), 'paid');
  assert.equal(sessionStatus({ status: 'complete', paymentStatus: 'unpaid' }), 'processing');
  assert.equal(sessionStatus({ status: 'expired' }), 'expired');
  assert.equal(sessionStatus({ status: 'open', paymentStatus: 'unpaid' }), 'open');
  assert.equal(sessionStatus(null), 'open');
});

test('webhook signature: valid, tampered, stale, wrong secret', async () => {
  const secret = 'whsec_test';
  const body = '{"id":"evt_1","type":"checkout.session.completed"}';
  const t = 1765000000;
  const sig = await computeSignature(secret, t, body);
  const header = `t=${t},v1=${sig}`;
  assert.equal(await verifyWebhookSignature(secret, header, body, t + 10), true);
  assert.equal(await verifyWebhookSignature(secret, header, body + ' ', t + 10), false);
  assert.equal(await verifyWebhookSignature(secret, header, body, t + 301), false);
  assert.equal(await verifyWebhookSignature('whsec_other', header, body, t + 10), false);
  assert.equal(await verifyWebhookSignature(secret, '', body, t), false);
});

// ───────────────────────── In-memory RTDB + XPay fakes for flow tests ─────────────────────────
class MemDb {
  constructor(data = {}) {
    this.data = structuredClone(data);
    this.writes = 0;
  }
  #split(p) {
    return String(p).split('/').filter(Boolean);
  }
  #get(p) {
    let cur = this.data;
    for (const k of this.#split(p)) {
      if (cur == null || typeof cur !== 'object') return null;
      cur = cur[k];
    }
    return cur === undefined ? null : structuredClone(cur);
  }
  #set(p, v) {
    const keys = this.#split(p);
    if (!keys.length) {
      this.data = v;
      return;
    }
    let cur = this.data;
    for (const k of keys.slice(0, -1)) {
      if (cur[k] == null || typeof cur[k] !== 'object') cur[k] = {};
      cur = cur[k];
    }
    const last = keys[keys.length - 1];
    if (v === null || v === undefined) delete cur[last];
    else cur[last] = structuredClone(v);
  }
  async get(p) {
    return this.#get(p);
  }
  async set(p, v) {
    this.writes++;
    this.#set(p, v);
  }
  async update(p, u) {
    this.writes++;
    for (const [k, v] of Object.entries(u)) this.#set(`${p}/${k}`, v);
  }
  async transaction(p, fn) {
    const next = fn(this.#get(p));
    if (next === undefined) return { committed: false, value: this.#get(p) };
    this.#set(p, next);
    return { committed: true, value: next };
  }
}

class FakeXPay {
  constructor() {
    this.sessions = {};
    this.n = 0;
    this.livemode = false;
    this.yearly = { standard_yearly: 2000000, premium_yearly: 3500000, enterprise_yearly: 5000000 };
    this.priceCalls = 0;
  }
  async products() {
    return [{ id: 'prod_p', name: 'Revline Premium', active: true }];
  }
  async priceByLookupKey(k) {
    this.priceCalls++;
    const amounts = { standard_monthly: 200000, premium_monthly: 350000, enterprise_monthly: 500000, ...this.yearly };
    if (!amounts[k]) return null;
    return { id: `price_${k}`, lookupKey: k, unitAmount: amounts[k], currency: 'EGP', type: 'ONE_TIME', active: true, productId: k === 'premium_monthly' ? 'prod_p' : null };
  }
  async createCheckoutSession(body) {
    const id = `cs_test_${++this.n}abcdef`;
    const li = body.lineItems[0];
    const amountTotal = li.priceData ? li.priceData.unitAmount : (await this.priceByLookupKey(li.price.replace('price_', ''))).unitAmount;
    this.sessions[id] = { id, clientSecret: `${id}_secret_x`, status: 'open', paymentStatus: 'unpaid', amountTotal, currency: 'EGP', livemode: false, paymentMethods: [{ type: 'card', displayName: 'Card', category: 'card' }], body };
    return structuredClone(this.sessions[id]);
  }
  async retrieveCheckoutSession(id) {
    return structuredClone(this.sessions[id]);
  }
  async expireCheckoutSession(id) {
    if (this.sessions[id] && this.sessions[id].status === 'open') this.sessions[id].status = 'expired';
  }
  pay(id) {
    this.sessions[id].status = 'complete';
    this.sessions[id].paymentStatus = 'paid';
  }
}

const ENV = { XPAY_PUBLISHABLE_KEY: 'pk_test_x', APP_URL: 'https://revline.web.app/console' };
const USER = { uid: 'mid1', email: 'a@b.c' };

function setup(sub = { plan: 'trial', trialEndsAt: Date.now() + DAY }) {
  const db = new MemDb({ merchants: { mid1: { subscription: sub } } });
  const xpay = new FakeXPay();
  return { db, xpay, billing: new Billing(ENV, db, xpay) };
}

test('checkout with REVLINE500: server amount, session amount, single activation, single redemption', async () => {
  const { db, xpay, billing } = setup();
  const out = await billing.createCheckout(USER, { plan: 'premium', method: 'xpay', coupon: 'revline500', amount: 1 });
  assert.equal(out.quote.total, 300000);
  assert.equal(xpay.sessions[out.sessionId].amountTotal, 300000);
  assert.match(xpay.sessions[out.sessionId].body.afterCompletion.redirect.url, /\?xpay_session=\{CHECKOUT_SESSION_ID\}#\/app\/subscription\/payment$/);

  // Not paid yet → nothing activated.
  assert.equal((await billing.statusForUser(USER, out.sessionId)).status, 'open');
  assert.equal((await db.get('merchants/mid1/subscription')).plan, 'trial');

  xpay.pay(out.sessionId);
  const s1 = await billing.statusForUser(USER, out.sessionId);
  const renews1 = (await db.get('merchants/mid1/subscription')).renewsAt;
  // Refresh + webhook replay must not extend twice.
  await billing.statusForUser(USER, out.sessionId);
  await billing.handleEvent({ id: 'evt_1', type: 'checkout.session.completed', data: { object: { id: out.sessionId } } });
  await billing.handleEvent({ id: 'evt_1', type: 'checkout.session.completed', data: { object: { id: out.sessionId } } });
  const sub = await db.get('merchants/mid1/subscription');
  assert.equal(s1.status, 'paid');
  assert.equal(sub.plan, 'premium');
  assert.equal(sub.renewsAt, renews1);
  assert.equal(Object.keys(await db.get('merchants/mid1/payments')).length, 1);
  const pay = Object.values(await db.get('merchants/mid1/payments'))[0];
  assert.equal(pay.amount, 3000);
  assert.equal(pay.discount, 500);
  assert.equal(pay.status, 'paid');
  assert.equal(await db.get('platform/couponUsage/REVLINE500/uses'), 1);

  // Coupon cannot be used again by the same merchant.
  await assert.rejects(billing.createCheckout(USER, { plan: 'premium', method: 'xpay', coupon: 'REVLINE500' }), { code: 'coupon_already_used' });
});

test('another merchant cannot read a session; superseded session releases the coupon', async () => {
  const { db, xpay, billing } = setup();
  const a = await billing.createCheckout(USER, { plan: 'premium', method: 'xpay', coupon: 'REVLINE500' });
  await assert.rejects(billing.statusForUser({ uid: 'other' }, a.sessionId), { code: 'checkout_not_found' });
  const b = await billing.createCheckout(USER, { plan: 'premium', method: 'xpay', coupon: 'REVLINE500' });
  assert.equal(xpay.sessions[a.sessionId].status, 'expired');
  assert.equal((await db.get(`platform/xpaySessions/${a.sessionId}`)).status, 'expired');
  assert.equal(await db.get('platform/couponUsage/REVLINE500/uses'), 1);
  assert.equal(b.quote.discount, 50000);
});

test('tampered amount at XPay is never activated', async () => {
  const { db, xpay, billing } = setup();
  const out = await billing.createCheckout(USER, { plan: 'premium', method: 'xpay' });
  xpay.sessions[out.sessionId].amountTotal = 100;
  xpay.pay(out.sessionId);
  assert.equal((await billing.statusForUser(USER, out.sessionId)).status, 'review');
  assert.equal((await db.get('merchants/mid1/subscription')).plan, 'trial');
});

test('manual payment under review blocks a second (card) checkout; unknown method rejected', async () => {
  const { billing } = setup({ plan: 'premium', active: true, renewsAt: NOW + DAY * 30, provisional: true });
  await assert.rejects(billing.createCheckout(USER, { plan: 'premium', method: 'xpay' }), { code: 'manual_payment_under_review' });
  await assert.rejects(billing.createCheckout(USER, { plan: 'premium', method: 'paymob' }), { code: 'method_unavailable' });
});

// ───────────────────────── Yearly subscriptions ─────────────────────────
test('yearly period: 12 months for a new subscription, extends the same plan, monthly unchanged', () => {
  const fresh = subscriptionUpdates({ plan: 'trial', trialEndsAt: NOW + DAY }, 'standard', NOW, 'yearly');
  assert.equal(fresh.updates.period, 'yearly');
  assert.equal(fresh.updates.startedAt, NOW);
  assert.equal(fresh.updates.renewsAt, addMonths(NOW, 12));
  assert.equal(new Date(fresh.updates.renewsAt).getFullYear(), new Date(NOW).getFullYear() + 1);

  const ext = subscriptionUpdates({ plan: 'premium', active: true, period: 'monthly', startedAt: NOW - 10 * DAY, renewsAt: NOW + 20 * DAY }, 'premium', NOW, 'yearly');
  assert.equal(ext.period.extending, true);
  assert.equal(ext.updates.renewsAt, addMonths(NOW + 20 * DAY, 12));
  assert.equal(ext.updates.startedAt, NOW - 10 * DAY);

  const sw = subscriptionUpdates({ plan: 'standard', active: true, renewsAt: NOW + 20 * DAY }, 'enterprise', NOW, 'yearly');
  assert.equal(sw.period.extending, false);
  assert.equal(sw.updates.renewsAt, addMonths(NOW, 12));

  // Default (no period) and explicit monthly are both the original 1-month rule.
  const m = subscriptionUpdates({ plan: 'trial' }, 'standard', NOW);
  assert.equal(m.updates.period, 'monthly');
  assert.equal(m.updates.renewsAt, addMonths(NOW, 1));
  assert.deepEqual(subscriptionUpdates({ plan: 'trial' }, 'standard', NOW, 'monthly'), m);

  // 29 Feb + 12 months clamps to 28 Feb.
  const leap = new Date(2028, 1, 29, 10).getTime();
  assert.equal(new Date(addMonths(leap, 12)).getDate(), 28);
});

test('credit for a yearly subscription uses the real yearly price when known', () => {
  const sub = readSubscription({ plan: 'standard', active: true, period: 'yearly', startedAt: NOW - 100 * DAY, renewsAt: NOW + 100 * DAY });
  assert.equal(creditFor(sub, 'premium', 200000, NOW, 1800000), 900000);
  assert.equal(creditFor(sub, 'premium', 200000, NOW), 1000000); // fallback: app rule 10 × monthly
});

test('catalog lists all six prices; yearly offered by the XPay method', async () => {
  const { billing } = setup();
  const c = await billing.catalog(USER);
  assert.deepEqual(c.plans.map((p) => [p.key, p.lookupKey, p.unitAmount, p.period]), [
    ['standard', 'standard_monthly', 200000, 'monthly'],
    ['premium', 'premium_monthly', 350000, 'monthly'],
    ['enterprise', 'enterprise_monthly', 500000, 'monthly'],
  ]);
  assert.deepEqual(c.yearlyPlans.map((p) => [p.key, p.lookupKey, p.unitAmount, p.period, p.interval]), [
    ['standard', 'standard_yearly', 2000000, 'yearly', 'year'],
    ['premium', 'premium_yearly', 3500000, 'yearly', 'year'],
    ['enterprise', 'enterprise_yearly', 5000000, 'yearly', 'year'],
  ]);
  assert.deepEqual(c.methods.find((m) => m.id === 'xpay').periods, ['monthly', 'yearly']);
});

test('yearly checkout: XPay yearly price, 12-month activation exactly once, consistent payment record', async () => {
  const { db, xpay, billing } = setup();
  const out = await billing.createCheckout(USER, { plan: 'standard', period: 'yearly', method: 'xpay' });
  assert.equal(out.quote.total, 2000000);
  assert.equal(out.plan.period, 'yearly');
  assert.equal(out.plan.interval, 'year');
  assert.deepEqual(xpay.sessions[out.sessionId].body.lineItems[0], { price: 'price_standard_yearly', quantity: 1 });
  assert.equal(xpay.sessions[out.sessionId].body.metadata.revline_period, 'yearly');
  assert.equal((await db.get(`platform/xpaySessions/${out.sessionId}`)).period, 'yearly');

  xpay.pay(out.sessionId);
  const s1 = await billing.statusForUser(USER, out.sessionId);
  await billing.handleEvent({ id: 'evt_y', type: 'checkout.session.completed', data: { object: { id: out.sessionId } } });
  await billing.handleEvent({ id: 'evt_y', type: 'checkout.session.completed', data: { object: { id: out.sessionId } } });
  await billing.statusForUser(USER, out.sessionId);

  const sub = await db.get('merchants/mid1/subscription');
  assert.equal(s1.status, 'paid');
  assert.equal(s1.period, 'yearly');
  assert.equal(sub.plan, 'standard');
  assert.equal(sub.period, 'yearly');
  assert.equal(sub.renewsAt, addMonths(sub.startedAt, 12));
  assert.equal(s1.periodEnd, sub.renewsAt);
  const pays = Object.values(await db.get('merchants/mid1/payments'));
  assert.equal(pays.length, 1);
  assert.equal(pays[0].period, 'yearly');
  assert.equal(pays[0].amount, 20000);
  assert.equal(pays[0].periodEnd, addMonths(pays[0].periodStart, 12));
  assert.equal(Object.values(await db.get('merchants/mid1/subscriptionEvents'))[0].period, 'yearly');
});

test('yearly with REVLINE500 and renewal of an active monthly plan extends from its end', async () => {
  const end = Date.now() + 10 * DAY;
  const { db, xpay, billing } = setup({ plan: 'premium', active: true, period: 'monthly', startedAt: Date.now() - 20 * DAY, renewsAt: end });
  const out = await billing.createCheckout(USER, { plan: 'premium', period: 'yearly', method: 'xpay', coupon: 'REVLINE500' });
  assert.equal(out.quote.total, 3500000 - 50000);
  xpay.pay(out.sessionId);
  await billing.statusForUser(USER, out.sessionId);
  const sub = await db.get('merchants/mid1/subscription');
  assert.equal(sub.period, 'yearly');
  assert.equal(sub.renewsAt, addMonths(end, 12));
});

test('monthly checkout is unchanged; old records without a period stay monthly', async () => {
  const { db, xpay, billing } = setup();
  const out = await billing.createCheckout(USER, { plan: 'premium', method: 'xpay' });
  assert.equal(out.quote.total, 350000);
  assert.equal(out.plan.interval, 'month');
  assert.deepEqual(xpay.sessions[out.sessionId].body.lineItems[0], { price: 'price_premium_monthly', quantity: 1 });
  // Simulate a session created by the previous Worker version (no period field).
  await db.set(`platform/xpaySessions/${out.sessionId}/period`, null);
  xpay.pay(out.sessionId);
  const st = await billing.statusForUser(USER, out.sessionId);
  const sub = await db.get('merchants/mid1/subscription');
  assert.equal(st.period, 'monthly');
  assert.equal(sub.period, 'monthly');
  assert.equal(sub.renewsAt, addMonths(sub.startedAt, 1));
  assert.equal(Object.values(await db.get('merchants/mid1/payments'))[0].period, 'monthly');
});

test('invalid period rejected; missing yearly prices keep yearly off without breaking monthly', async () => {
  const { billing } = setup();
  await assert.rejects(billing.createCheckout(USER, { plan: 'premium', period: 'weekly', method: 'xpay' }), { code: 'invalid_period' });

  const env2 = { ...ENV, PLAN_LOOKUP_KEYS_YEARLY: '{"standard":"nope_1","premium":"nope_2","enterprise":"nope_3"}' };
  const db2 = new MemDb({ merchants: { mid1: { subscription: { plan: 'trial' } } } });
  const b2 = new Billing(env2, db2, new FakeXPay());
  const c = await b2.catalog(USER);
  assert.ok(c.yearlyPlans.every((p) => !p.available && p.error === 'price_not_found'));
  assert.deepEqual(c.methods.find((m) => m.id === 'xpay').periods, ['monthly']);
  await assert.rejects(b2.createCheckout(USER, { plan: 'standard', period: 'yearly', method: 'xpay' }), { code: 'price_not_found' });
  const ok = await b2.createCheckout(USER, { plan: 'standard', method: 'xpay' });
  assert.equal(ok.quote.total, 200000);
});

test('concurrent catalog reads share one XPay price lookup per period', async () => {
  const env3 = { ...ENV, PLAN_LOOKUP_KEYS: '{"standard":"standard_monthly","premium":"premium_monthly","enterprise":"enterprise_monthly","x":"1"}', PLAN_LOOKUP_KEYS_YEARLY: '{"x":"2"}' };
  const xp = new FakeXPay();
  const b3 = new Billing(env3, new MemDb({ merchants: { mid1: { subscription: { plan: 'trial' } } } }), xp);
  await Promise.all([b3.catalog(USER), b3.catalog(USER)]);
  assert.equal(xp.priceCalls, 6);
});

// ───────────────────────── Period-restricted coupons (REVLINE2000) ─────────────────────────
test('REVLINE2000: 2000 EGP off yearly plans only, once per merchant; REVLINE500 still on both periods', () => {
  const c = resolveCoupon('revline2000', null);
  assert.deepEqual(c.periods, ['yearly']);
  const y = { plan: 'standard', period: 'yearly', currency: 'EGP', due: 2000000, now: NOW, globalUses: 0, merchantUses: 0 };
  assert.deepEqual(evaluateCoupon(c, y), { ok: true, discount: 200000 });
  assert.equal(evaluateCoupon(c, { ...y, period: 'monthly', due: 200000 }).code, 'coupon_period_ineligible');
  assert.equal(evaluateCoupon(c, { ...y, period: undefined }).code, 'coupon_period_ineligible'); // no period = monthly
  assert.equal(evaluateCoupon(c, { ...y, merchantUses: 1 }).code, 'coupon_already_used');

  const r500 = resolveCoupon('REVLINE500', null);
  assert.deepEqual(r500.periods, ['monthly', 'yearly']);
  assert.equal(evaluateCoupon(r500, { ...y, plan: 'premium', period: 'monthly', due: 350000 }).ok, true);
  assert.equal(evaluateCoupon(r500, { ...y, plan: 'premium', due: 3500000 }).ok, true);

  // RTDB-only coupons: periods optional (= all), string or array accepted, unknown values ignored.
  const custom = { active: true, amountOffEgp: 100, plans: ['premium'], perMerchantLimit: 1 };
  assert.deepEqual(resolveCoupon('NEW100', custom).periods, ['monthly', 'yearly']);
  assert.deepEqual(resolveCoupon('NEW100', { ...custom, periods: 'Yearly' }).periods, ['yearly']);
  assert.deepEqual(resolveCoupon('NEW100', { ...custom, periods: { 0: 'monthly' } }).periods, ['monthly']);
  assert.deepEqual(resolveCoupon('NEW100', { ...custom, periods: ['weekly'] }).periods, ['monthly', 'yearly']);
  // Override can widen or narrow the built-in definition without redeploying.
  assert.deepEqual(resolveCoupon('REVLINE2000', { periods: ['monthly', 'yearly'] }).periods, ['monthly', 'yearly']);
});

test('REVLINE2000 checkout: yearly gets 2000 EGP off and redeems once; monthly is refused', async () => {
  const { db, xpay, billing } = setup();
  const q = await billing.quote(USER, 'premium', 'REVLINE2000', 'monthly');
  assert.deepEqual(q.coupon, { code: 'REVLINE2000', valid: false, error: 'coupon_period_ineligible', amountOff: 0 });
  assert.equal(q.quote.total, 350000);
  await assert.rejects(billing.createCheckout(USER, { plan: 'premium', method: 'xpay', coupon: 'REVLINE2000' }), { code: 'coupon_period_ineligible' });
  assert.equal(await db.get('platform/couponUsage/REVLINE2000/uses'), null); // nothing reserved

  const out = await billing.createCheckout(USER, { plan: 'premium', period: 'yearly', method: 'xpay', coupon: 'revline2000' });
  assert.equal(out.quote.total, 3500000 - 200000);
  assert.equal(xpay.sessions[out.sessionId].amountTotal, 3300000);
  xpay.pay(out.sessionId);
  await billing.statusForUser(USER, out.sessionId);
  await billing.handleEvent({ id: 'evt_c2k', type: 'checkout.session.completed', data: { object: { id: out.sessionId } } });
  const pay = Object.values(await db.get('merchants/mid1/payments'))[0];
  assert.equal(pay.coupon, 'REVLINE2000');
  assert.equal(pay.discount, 2000);
  assert.equal(pay.amount, 33000);
  assert.equal(pay.period, 'yearly');
  assert.equal(await db.get('platform/couponUsage/REVLINE2000/uses'), 1);
  await assert.rejects(billing.createCheckout(USER, { plan: 'enterprise', period: 'yearly', method: 'xpay', coupon: 'REVLINE2000' }), { code: 'coupon_already_used' });
});
