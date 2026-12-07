// Pure billing logic (no I/O) — shared by the Worker and its unit tests.
//
// All money inside this module is in PIASTERS (integer, 1 EGP = 100 piasters),
// which is the unit XPay uses for `unitAmount` / `amountTotal`.

export const PLAN_KEYS = ['standard', 'premium', 'enterprise'];

/** REVLINE plan → XPay price lookup key (overridable with the PLAN_LOOKUP_KEYS var). */
export const DEFAULT_LOOKUP_KEYS = {
  standard: 'standard_monthly',
  premium: 'premium_monthly',
  enterprise: 'enterprise_monthly',
};

/** Billing periods sold online. Monthly is the original (default) period. */
export const PERIODS = ['monthly', 'yearly'];

/** REVLINE plan → XPay yearly price lookup key (overridable with the PLAN_LOOKUP_KEYS_YEARLY var). */
export const DEFAULT_YEARLY_LOOKUP_KEYS = {
  standard: 'standard_yearly',
  premium: 'premium_yearly',
  enterprise: 'enterprise_yearly',
};

/** Unknown / missing period → 'monthly', so existing callers keep their behaviour. */
export function normalizePeriod(p) {
  return p === 'yearly' ? 'yearly' : 'monthly';
}

/** Calendar months bought by one payment for [period] (same rule as SubscriptionActions.submitPayment). */
export function periodMonths(period) {
  return normalizePeriod(period) === 'yearly' ? 12 : 1;
}

/**
 * Built-in coupon definitions. The live definition is read from RTDB
 * `platform/coupons/{CODE}` and overrides these field by field, so validity,
 * limits and eligibility can be changed without redeploying the Worker.
 */
export const DEFAULT_COUPONS = {
  REVLINE500: {
    code: 'REVLINE500',
    active: true,
    amountOffEgp: 500,
    currency: 'EGP',
    startsAt: 0, // ms epoch, 0 = no start limit
    endsAt: 0, // ms epoch, 0 = no expiry
    maxRedemptions: 0, // total across all merchants, 0 = unlimited
    perMerchantLimit: 1, // redemptions per merchant
    plans: ['standard', 'premium', 'enterprise'],
    periods: ['monthly', 'yearly'], // billing periods the coupon applies to
    firstPaymentOnly: false, // true = only merchants with no previous paid subscription payment
    minPayableEgp: 10, // amount left to pay after the discount must be at least this
  },
  REVLINE2000: {
    code: 'REVLINE2000',
    active: true,
    amountOffEgp: 2000,
    currency: 'EGP',
    startsAt: 0,
    endsAt: 0,
    maxRedemptions: 0,
    perMerchantLimit: 1,
    plans: ['standard', 'premium', 'enterprise'],
    periods: ['yearly'], // yearly plans only
    firstPaymentOnly: false,
    minPayableEgp: 10,
  },
};

export function normalizeCode(code) {
  return String(code ?? '')
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9_-]/g, '');
}

/** Merges the RTDB override (may be null) over the built-in definition. */
export function resolveCoupon(code, override) {
  const c = normalizeCode(code);
  const base = DEFAULT_COUPONS[c] || null;
  if (!base && !override) return null;
  const merged = { ...(base || {}), ...(override || {}), code: c };
  merged.amountOffEgp = Number(merged.amountOffEgp) || 0;
  merged.maxRedemptions = Math.max(0, Number(merged.maxRedemptions) || 0);
  merged.perMerchantLimit = Math.max(1, Number(merged.perMerchantLimit) || 1);
  merged.minPayableEgp = Math.max(1, Number(merged.minPayableEgp) || 1);
  merged.startsAt = Number(merged.startsAt) || 0;
  merged.endsAt = Number(merged.endsAt) || 0;
  merged.active = merged.active !== false;
  merged.firstPaymentOnly = merged.firstPaymentOnly === true;
  merged.currency = String(merged.currency || 'EGP').toUpperCase();
  let plans = merged.plans;
  if (typeof plans === 'string') plans = plans.split(',');
  if (plans && typeof plans === 'object' && !Array.isArray(plans)) plans = Object.values(plans);
  merged.plans = Array.isArray(plans) && plans.length ? plans.map((p) => String(p).trim()).filter(Boolean) : [...PLAN_KEYS];
  // Missing periods = every period (coupons created before yearly billing keep working everywhere).
  let periods = merged.periods;
  if (typeof periods === 'string') periods = periods.split(',');
  if (periods && typeof periods === 'object' && !Array.isArray(periods)) periods = Object.values(periods);
  periods = Array.isArray(periods) ? periods.map((p) => String(p).trim().toLowerCase()).filter((p) => PERIODS.includes(p)) : [];
  merged.periods = periods.length ? periods : [...PERIODS];
  return merged;
}

/**
 * Decides whether a coupon may be applied. Returns `{ ok: true, discount }`
 * (discount in piasters) or `{ ok: false, code }` with a stable error code.
 *
 * @param coupon      resolved coupon (resolveCoupon) or null
 * @param ctx.plan    target plan key
 * @param ctx.period  target billing period ('monthly' when omitted)
 * @param ctx.currency checkout currency
 * @param ctx.due     amount due before the coupon (piasters)
 * @param ctx.now     ms epoch
 * @param ctx.globalUses   reserved + redeemed uses across all merchants
 * @param ctx.merchantUses reserved + redeemed uses by this merchant (excluding releasable ones)
 * @param ctx.hasPaidBefore merchant already has a paid subscription payment
 */
export function evaluateCoupon(coupon, ctx) {
  if (!coupon) return { ok: false, code: 'coupon_invalid' };
  if (!coupon.active || coupon.amountOffEgp <= 0) return { ok: false, code: 'coupon_inactive' };
  if (coupon.startsAt && ctx.now < coupon.startsAt) return { ok: false, code: 'coupon_not_started' };
  if (coupon.endsAt && ctx.now > coupon.endsAt) return { ok: false, code: 'coupon_expired' };
  if (coupon.currency !== String(ctx.currency || '').toUpperCase()) return { ok: false, code: 'coupon_currency' };
  if (!coupon.plans.includes(ctx.plan)) return { ok: false, code: 'coupon_plan_ineligible' };
  if (!coupon.periods.includes(normalizePeriod(ctx.period))) return { ok: false, code: 'coupon_period_ineligible' };
  if (coupon.firstPaymentOnly && ctx.hasPaidBefore) return { ok: false, code: 'coupon_first_payment_only' };
  if ((ctx.merchantUses || 0) >= coupon.perMerchantLimit) return { ok: false, code: 'coupon_already_used' };
  if (coupon.maxRedemptions > 0 && (ctx.globalUses || 0) >= coupon.maxRedemptions) {
    return { ok: false, code: 'coupon_limit_reached' };
  }
  const discount = Math.round(coupon.amountOffEgp * 100);
  if (ctx.due - discount < Math.round(coupon.minPayableEgp * 100)) {
    return { ok: false, code: 'coupon_amount_too_low' };
  }
  return { ok: true, discount };
}

/** Adds calendar months, clamping the day (31 Jan + 1 month = 28/29 Feb). Mirrors SubscriptionActions.addMonths. */
export function addMonths(ms, n) {
  const d = new Date(ms);
  const y = d.getFullYear() + Math.floor((d.getMonth() + n) / 12);
  const m = (((d.getMonth() + n) % 12) + 12) % 12;
  const last = new Date(y, m + 1, 0).getDate();
  return new Date(y, m, Math.min(d.getDate(), last), d.getHours(), d.getMinutes(), d.getSeconds()).getTime();
}

const normMs = (v) => {
  const n = Number(v) || 0;
  return n > 0 && n < 100000000000 ? n * 1000 : n;
};

/** Subset of AppSubscription.fromMap / .state, kept identical to the Dart model. */
export function readSubscription(raw) {
  const m = raw && typeof raw === 'object' ? raw : {};
  const plan = m.plan ? String(m.plan) : 'trial';
  return {
    plan,
    active: Object.prototype.hasOwnProperty.call(m, 'active') ? m.active === true : true,
    period: m.period === 'yearly' ? 'yearly' : 'monthly',
    trialEndsAt: Number(m.trialEndsAt) || 0,
    startedAt: Number(m.startedAt) || 0,
    renewsAt: Number(m.renewsAt) || 0,
    cancelAt: Number(m.cancelAt) || 0,
    provisional: m.provisional === true,
    provisionalPaymentId: m.provisionalPaymentId ? String(m.provisionalPaymentId) : '',
    previous: m.previous && typeof m.previous === 'object' ? m.previous : null,
    get isTrial() {
      return !this.plan || this.plan === 'trial';
    },
    get periodEnd() {
      return normMs(this.renewsAt);
    },
    get periodStart() {
      return normMs(this.startedAt);
    },
  };
}

export function subscriptionState(sub, now) {
  if (sub.isTrial) {
    const end = normMs(sub.trialEndsAt);
    return end > 0 && now > end ? 'trial_expired' : 'trial';
  }
  const end = sub.periodEnd;
  if (end > 0 && now > end) return 'expired';
  if (!sub.active) return 'inactive';
  if (sub.cancelAt > 0) return 'cancelling';
  if (sub.provisional) return 'verifying';
  return 'active';
}

export function isPaidLive(sub, now) {
  return ['active', 'verifying', 'cancelling'].includes(subscriptionState(sub, now));
}

/**
 * Unused value of the current paid period, credited when switching plans —
 * same rule as `_creditFor` in subscription_page.dart, using the XPay price of
 * the current plan. Returns piasters (floored to whole EGP like the app).
 * For a yearly subscription the real XPay yearly price is used when known,
 * otherwise the app's rule (10 × monthly).
 */
export function creditFor(sub, targetPlan, currentPlanMonthlyPiasters, now, currentPlanYearlyPiasters = 0) {
  if (!isPaidLive(sub, now) || sub.plan === targetPlan) return 0;
  if (!currentPlanMonthlyPiasters) return 0;
  const end = sub.periodEnd;
  if (end <= now) return 0;
  const yearly = sub.period === 'yearly';
  const start = sub.periodStart;
  const total = start > 0 && end > start ? end - start : (yearly ? 365 : 30) * 86400000;
  const remaining = Math.min(Math.max(end - now, 0), total);
  const price = yearly ? currentPlanYearlyPiasters || currentPlanMonthlyPiasters * 10 : currentPlanMonthlyPiasters;
  return Math.floor((price * remaining) / total / 100) * 100;
}

/** Full server-side quote. Never trusts any client amount. */
export function buildQuote({ unitAmount, credit = 0, discount = 0 }) {
  const price = Math.max(0, Math.round(unitAmount));
  const appliedCredit = Math.min(Math.max(0, Math.round(credit)), price);
  const due = price - appliedCredit;
  const appliedDiscount = Math.min(Math.max(0, Math.round(discount)), due);
  return { price, credit: appliedCredit, due, discount: appliedDiscount, total: due - appliedDiscount };
}

/**
 * Next subscription values after a verified payment for [plan] and [period]
 * (monthly = 1 month, yearly = 12 months). Same-plan live subscriptions are
 * extended from their current end; otherwise a new period starts now
 * (matches SubscriptionActions.submitPayment).
 */
export function nextPeriod(base, plan, now, period = 'monthly') {
  const months = periodMonths(period);
  const live = isPaidLive(base, now) && !base.isTrial;
  const extending = live && base.plan === plan && base.periodEnd > now;
  const start = extending ? base.periodEnd : now;
  const end = addMonths(start, months);
  return {
    plan,
    active: true,
    period: normalizePeriod(period),
    trialEndsAt: Number(base.trialEndsAt) || 0,
    startedAt: extending ? base.periodStart || now : now,
    renewsAt: end,
    periodStart: start,
    periodEnd: end,
    extending,
  };
}

/**
 * RTDB multi-path update for the subscription node after a verified payment.
 * If a manual (InstaPay/bank) payment is still under review the visible state
 * AND the rollback snapshot (`previous`) both receive the paid period, so the
 * card payment survives whichever way the manual review ends.
 */
export function subscriptionUpdates(rawSub, plan, now, period = 'monthly') {
  const cur = readSubscription(rawSub);
  const visible = nextPeriod(cur, plan, now, period);
  const u = {
    plan: visible.plan,
    active: true,
    period: visible.period,
    startedAt: visible.startedAt,
    renewsAt: visible.renewsAt,
    cancelAt: 0,
    cancelledAt: 0,
    cancelReason: '',
    updatedAt: now,
  };
  if (cur.provisional && cur.previous) {
    const prev = nextPeriod(readSubscription(cur.previous), plan, now, period);
    u.previous = {
      plan: prev.plan,
      active: true,
      period: prev.period,
      trialEndsAt: prev.trialEndsAt,
      startedAt: prev.startedAt,
      renewsAt: prev.renewsAt,
    };
  } else {
    u.provisional = false;
    u.provisionalPaymentId = '';
    u.previous = null;
  }
  return { updates: u, period: visible };
}

/** XPay session → normalized status. Handles both the REST (flat) and SDK (object) shapes. */
export function sessionStatus(session) {
  const s = session || {};
  const type = typeof s.status === 'string' ? s.status : s.status && s.status.type;
  const pay = s.paymentStatus || (s.status && typeof s.status === 'object' ? s.status.paymentStatus : undefined);
  if (type === 'complete' && (pay === 'paid' || pay === 'no_payment_required')) return 'paid';
  if (type === 'complete') return 'processing';
  if (type === 'expired') return 'expired';
  return 'open';
}

export function amountTotalOf(session) {
  const s = session || {};
  if (Number.isFinite(s.amountTotal)) return s.amountTotal;
  if (s.total && Number.isFinite(s.total.minorUnitsAmount)) return s.total.minorUnitsAmount;
  return null;
}

/** RTDB keys cannot contain . # $ [ ] / */
export function safeKey(s) {
  return String(s).replace(/[.#$[\]/]/g, '_');
}
