// lib/features/subscription/billing/billing_api.dart
//
// Client for the REVLINE Payments Worker (backend/xpay_worker). The Worker is
// the only place that knows the XPay secret key, computes amounts, validates
// coupons and verifies payments. This client never sends amounts, prices,
// discounts or merchant ids — only the plan, method and coupon code; the
// merchant is identified by the Firebase ID token.

import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../data/models/model1.dart';
import '../../../providers/provider1.dart';

/// Build-time override: `flutter build web --dart-define=REVLINE_PAYMENTS_API=https://…`.
/// Otherwise the URL is read from RTDB `platform/billing/paymentsApiUrl`.
const String kPaymentsApiOverride = String.fromEnvironment('REVLINE_PAYMENTS_API');

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
String _str(Object? v) => v == null ? '' : '$v';
Map<String, dynamic> _map(Object? v) => v is Map ? v.map((k, val) => MapEntry('$k', val)) : const {};
List<dynamic> _list(Object? v) => v is List ? v : const [];

// ───────────────────────── Errors ─────────────────────────
class BillingException implements Exception {
  const BillingException(this.code, [this.status = 0]);
  final String code;
  final int status;

  /// English source strings (translated by the app's dictionary at render time).
  String get message => switch (code) {
        'coupon_invalid' => 'This coupon code is not valid.',
        'coupon_inactive' => 'This coupon is no longer active.',
        'coupon_expired' => 'This coupon has expired.',
        'coupon_not_started' => 'This coupon is not active yet.',
        'coupon_already_used' => 'You have already used this coupon.',
        'coupon_limit_reached' => 'This coupon has reached its usage limit.',
        'coupon_plan_ineligible' => 'This coupon does not apply to the selected plan.',
        'coupon_period_ineligible' => 'This coupon does not apply to this billing period.',
        'coupon_first_payment_only' => 'This coupon is only valid on your first subscription payment.',
        'coupon_amount_too_low' => 'The amount due is too low for this coupon.',
        'coupon_currency' => 'This coupon cannot be used with this currency.',
        'manual_payment_under_review' =>
          'A bank or InstaPay payment is still under review. You can pay by card once it is confirmed.',
        'payment_in_progress' => 'A payment for your subscription is still being processed. Please wait for it to finish.',
        'no_payment_due' => 'Your unused credit covers this plan — nothing to pay by card.',
        'method_unavailable' => 'This payment method is not available right now.',
        'payments_not_configured' || 'server_not_configured' => 'Online payments are not available right now.',
        'price_not_found' || 'plan_unavailable' || 'price_invalid' || 'product_inactive' =>
          'This plan cannot be purchased online right now.',
        'checkout_not_found' => 'We could not find this payment.',
        'unauthenticated' || 'invalid_token' || 'token_expired' => 'Your session expired. Please sign in again.',
        'network' => 'Could not reach the payment service. Check your connection and try again.',
        'xpay_rate_limit' || 'xpay_http_429' => 'The payment service is busy. Please try again in a moment.',
        _ => 'Something went wrong with the payment service. Please try again.',
      };

  bool get isCoupon => code.startsWith('coupon_');

  @override
  String toString() => message;
}

// ───────────────────────── Models ─────────────────────────
/// One payment method from the server registry (single source of truth).
class BillingMethod {
  const BillingMethod({
    required this.id,
    required this.provider,
    required this.type,
    required this.label,
    required this.category,
    required this.available,
    required this.reason,
    required this.instant,
    required this.periods,
    this.livemode = true,
  });

  final String id; // 'xpay' · 'instapay' · 'bank' …
  final String provider; // 'xpay' · 'manual' · (future providers)
  final String type;
  final String label;
  final String category;
  final bool available;
  final String reason;
  final bool instant; // activates after verified payment vs. manual review
  final List<String> periods; // monthly / yearly
  final bool livemode;

  bool get online => provider != 'manual';
  bool supports(bool yearly) => periods.contains(yearly ? 'yearly' : 'monthly');

  factory BillingMethod.fromJson(Map<String, dynamic> j) => BillingMethod(
        id: _str(j['id']),
        provider: _str(j['provider']),
        type: _str(j['type']),
        label: _str(j['label']),
        category: _str(j['category']),
        available: j['status'] == 'available',
        reason: _str(j['reason']),
        instant: j['activation'] == 'instant',
        periods: [for (final p in _list(j['periods'])) '$p'],
        livemode: j['livemode'] != false,
      );
}

class BillingPlanPrice {
  const BillingPlanPrice({
    required this.key,
    this.period = 'monthly',
    required this.available,
    required this.unitAmount,
    required this.currency,
    required this.productName,
    required this.productDescription,
    required this.error,
  });

  final String key;
  final String period; // monthly · yearly
  final bool available;
  final int unitAmount; // piasters
  final String currency;
  final String productName;
  final String productDescription;
  final String error;

  double get amount => unitAmount / 100;

  factory BillingPlanPrice.fromJson(Map<String, dynamic> j) => BillingPlanPrice(
        key: _str(j['key']),
        period: j['period'] == 'yearly' ? 'yearly' : 'monthly',
        available: j['available'] == true,
        unitAmount: _int(j['unitAmount']),
        currency: _str(j['currency']).isEmpty ? 'EGP' : _str(j['currency']),
        productName: _str(j['productName']),
        productDescription: _str(j['productDescription']),
        error: _str(j['error']),
      );
}

class BillingCatalog {
  const BillingCatalog({
    required this.xpayConfigured,
    required this.livemode,
    required this.plans,
    required this.methods,
    this.yearlyPlans = const {},
  });

  final bool xpayConfigured;
  final bool livemode;
  final Map<String, BillingPlanPrice> plans; // monthly prices
  final Map<String, BillingPlanPrice> yearlyPlans; // yearly prices (empty on older Workers)
  final List<BillingMethod> methods;

  factory BillingCatalog.fromJson(Map<String, dynamic> j) {
    final provider = _list(j['providers']).map(_map).firstWhere((p) => p['id'] == 'xpay', orElse: () => const {});
    final plans = <String, BillingPlanPrice>{};
    for (final p in _list(j['plans'])) {
      final pp = BillingPlanPrice.fromJson(_map(p));
      plans[pp.key] = pp;
    }
    final yearlyPlans = <String, BillingPlanPrice>{};
    for (final p in _list(j['yearlyPlans'])) {
      final pp = BillingPlanPrice.fromJson({..._map(p), 'period': 'yearly'});
      yearlyPlans[pp.key] = pp;
    }
    return BillingCatalog(
      xpayConfigured: provider['configured'] == true,
      livemode: provider['livemode'] == true,
      plans: plans,
      yearlyPlans: yearlyPlans,
      methods: [for (final m in _list(j['methods'])) BillingMethod.fromJson(_map(m))],
    );
  }
}

class BillingQuote {
  const BillingQuote({
    required this.price,
    required this.credit,
    required this.due,
    required this.discount,
    required this.total,
    required this.currency,
  });

  final int price, credit, due, discount, total; // piasters
  final String currency;

  factory BillingQuote.fromJson(Map<String, dynamic> j) => BillingQuote(
        price: _int(j['price']),
        credit: _int(j['credit']),
        due: _int(j['due']),
        discount: _int(j['discount']),
        total: _int(j['total']),
        currency: _str(j['currency']).isEmpty ? 'EGP' : _str(j['currency']),
      );
}

class CouponResult {
  const CouponResult({required this.code, required this.valid, required this.error, required this.amountOff});
  final String code;
  final bool valid;
  final String error;
  final int amountOff;

  static CouponResult? fromJson(Object? raw) {
    final j = _map(raw);
    if (j.isEmpty) return null;
    return CouponResult(code: _str(j['code']), valid: j['valid'] == true, error: _str(j['error']), amountOff: _int(j['amountOff']));
  }
}

class QuoteResult {
  const QuoteResult({
    required this.planName,
    required this.planDescription,
    required this.quote,
    required this.coupon,
    this.period = 'monthly',
  });
  final String planName;
  final String period; // monthly · yearly
  final String planDescription;
  final BillingQuote quote;
  final CouponResult? coupon;

  factory QuoteResult.fromJson(Map<String, dynamic> j) {
    final plan = _map(j['plan']);
    return QuoteResult(
      planName: _str(plan['name']),
      planDescription: _str(plan['description']),
      period: plan['period'] == 'yearly' ? 'yearly' : 'monthly',
      quote: BillingQuote.fromJson(_map(j['quote'])),
      coupon: CouponResult.fromJson(j['coupon']),
    );
  }
}

class CheckoutStart {
  const CheckoutStart({
    required this.sessionId,
    required this.clientSecret,
    required this.publishableKey,
    required this.livemode,
    required this.expiresAt,
    required this.method,
    required this.result,
  });

  final String sessionId;
  final String clientSecret;
  final String publishableKey;
  final bool livemode;
  final int expiresAt;
  final String method;
  final QuoteResult result;

  factory CheckoutStart.fromJson(Map<String, dynamic> j) => CheckoutStart(
        sessionId: _str(j['sessionId']),
        clientSecret: _str(j['clientSecret']),
        publishableKey: _str(j['publishableKey']),
        livemode: j['livemode'] == true,
        expiresAt: _int(j['expiresAt']),
        method: _str(j['method']),
        result: QuoteResult.fromJson(j),
      );
}

/// Server-verified state of a checkout.
/// status: open · processing · paid · expired · cancelled · failed · review
class CheckoutStatus {
  const CheckoutStatus({
    required this.sessionId,
    required this.status,
    required this.plan,
    this.period = 'monthly',
    required this.productName,
    required this.amount,
    required this.price,
    required this.credit,
    required this.discount,
    required this.currency,
    required this.coupon,
    required this.livemode,
    required this.paidAt,
    required this.paymentId,
    required this.invoice,
    required this.periodStart,
    required this.periodEnd,
  });

  final String sessionId;
  final String status;
  final String plan;
  final String period; // monthly · yearly
  final String productName;
  final int amount, price, credit, discount; // piasters
  final String currency;
  final String coupon;
  final bool livemode;
  final int paidAt;
  final String paymentId;
  final String invoice;
  final int periodStart;
  final int periodEnd;

  bool get isPaid => status == 'paid';
  bool get isFinal => const ['paid', 'expired', 'cancelled', 'failed', 'review'].contains(status);

  factory CheckoutStatus.fromJson(Map<String, dynamic> j) => CheckoutStatus(
        sessionId: _str(j['sessionId']),
        status: _str(j['status']).isEmpty ? 'open' : _str(j['status']),
        plan: _str(j['plan']),
        period: j['period'] == 'yearly' ? 'yearly' : 'monthly',
        productName: _str(j['productName']),
        amount: _int(j['amount']),
        price: _int(j['price']),
        credit: _int(j['credit']),
        discount: _int(j['discount']),
        currency: _str(j['currency']).isEmpty ? 'EGP' : _str(j['currency']),
        coupon: _str(j['coupon']),
        livemode: j['livemode'] == true,
        paidAt: _int(j['paidAt']),
        paymentId: _str(j['paymentId']),
        invoice: _str(j['invoice']),
        periodStart: _int(j['periodStart']),
        periodEnd: _int(j['periodEnd']),
      );
}

// ───────────────────────── HTTP client ─────────────────────────
class BillingApi {
  BillingApi(String baseUrl) : base = baseUrl.replaceAll(RegExp(r'/+$'), '');
  final String base;

  Future<Map<String, dynamic>> _send(String method, String path, [Map<String, Object?>? body]) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw const BillingException('unauthenticated', 401);
    String? token;
    try {
      token = await user.getIdToken();
    } catch (_) {
      throw const BillingException('unauthenticated', 401);
    }
    final uri = Uri.parse('$base$path');
    final headers = {'Authorization': 'Bearer $token', if (body != null) 'Content-Type': 'application/json'};
    http.Response res;
    try {
      res = await (method == 'GET'
              ? http.get(uri, headers: headers)
              : http.post(uri, headers: headers, body: jsonEncode(body ?? const {})))
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const BillingException('network');
    } catch (_) {
      throw const BillingException('network');
    }
    Map<String, dynamic> data;
    try {
      data = _map(jsonDecode(res.body));
    } catch (_) {
      throw BillingException('bad_response', res.statusCode);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw BillingException(_str(_map(data['error'])['code']).isEmpty ? 'http_${res.statusCode}' : _str(_map(data['error'])['code']), res.statusCode);
    }
    return data;
  }

  Future<BillingCatalog> catalog() async => BillingCatalog.fromJson(await _send('GET', '/v1/billing/catalog'));

  /// [period] 'monthly' (default, sent as before) or 'yearly'.
  Future<QuoteResult> quote({required String plan, String coupon = '', String period = 'monthly'}) async =>
      QuoteResult.fromJson(await _send('POST', '/v1/billing/quote', {
        'plan': plan,
        if (period == 'yearly') 'period': 'yearly',
        if (coupon.isNotEmpty) 'coupon': coupon,
      }));

  Future<CheckoutStart> startCheckout({
    required String plan,
    required String method,
    String coupon = '',
    String locale = 'en',
    String period = 'monthly',
  }) async =>
      CheckoutStart.fromJson(await _send('POST', '/v1/billing/checkout', {
        'plan': plan,
        if (period == 'yearly') 'period': 'yearly',
        'method': method,
        'locale': locale,
        if (coupon.isNotEmpty) 'coupon': coupon,
      }));

  Future<CheckoutStatus> status(String sessionId) async =>
      CheckoutStatus.fromJson(await _send('GET', '/v1/billing/checkout/${Uri.encodeComponent(sessionId)}'));

  Future<CheckoutStatus> cancel(String sessionId) async =>
      CheckoutStatus.fromJson(await _send('POST', '/v1/billing/checkout/${Uri.encodeComponent(sessionId)}/cancel', const {}));
}

// ───────────────────────── Providers ─────────────────────────
final paymentsApiUrlProvider = Provider<String>((ref) {
  if (kPaymentsApiOverride.trim().isNotEmpty) return kPaymentsApiOverride.trim();
  return ref.watch(billingConfigProvider).asData?.value.paymentsApiUrl ?? '';
});

/// Null when the payments Worker is not configured for this deployment.
final billingApiProvider = Provider<BillingApi?>((ref) {
  final url = ref.watch(paymentsApiUrlProvider);
  final ok = Uri.tryParse(url)?.hasScheme ?? false;
  return ok ? BillingApi(url) : null;
});

/// The payments Worker client once its address has loaded from the database.
/// A page opened directly (such as XPay's redirect back) asks before that has
/// happened, and an unlistened stream never loads, so this listens while it
/// waits. Null when no address arrives within [timeout].
Future<BillingApi?> waitForBillingApi(ProviderContainer container, {Duration timeout = const Duration(seconds: 15)}) {
  final ready = Completer<BillingApi?>();
  final sub = container.listen<BillingApi?>(billingApiProvider, (_, api) {
    if (api != null && !ready.isCompleted) ready.complete(api);
  }, fireImmediately: true);
  return ready.future.timeout(timeout, onTimeout: () => null).whenComplete(sub.close);
}

/// Server catalog (XPay prices by lookup key + payment-method registry).
final billingCatalogProvider = FutureProvider<BillingCatalog?>((ref) async {
  final api = ref.watch(billingApiProvider);
  final mid = ref.watch(currentMerchantIdProvider);
  if (api == null || mid.isEmpty) return null;
  return api.catalog();
});

/// XPay yearly prices by plan key, in whole EGP (only plans XPay can sell yearly).
/// Empty while the catalog is loading or when the Worker has no yearly prices.
final xpayYearlyPricesProvider = Provider<Map<String, int>>((ref) {
  final c = ref.watch(billingCatalogProvider).asData?.value;
  if (c == null) return const {};
  return {
    for (final p in c.yearlyPlans.values)
      if (p.available && p.unitAmount > 0) p.key: p.unitAmount ~/ 100,
  };
});

/// Manual rails derived from `platform/billing` with the same rule the Worker uses.
List<BillingMethod> manualMethodsFrom(AppBillingConfig cfg) => [
      BillingMethod(
        id: 'instapay',
        provider: 'manual',
        type: 'instapay',
        label: 'InstaPay',
        category: 'bank_transfer',
        available: cfg.configured,
        reason: cfg.configured ? '' : 'not_configured',
        instant: false,
        periods: const ['monthly', 'yearly'],
      ),
      BillingMethod(
        id: 'bank',
        provider: 'manual',
        type: 'bank',
        label: 'Bank transfer',
        category: 'bank_transfer',
        available: cfg.bankConfigured,
        reason: cfg.bankConfigured ? '' : 'not_configured',
        instant: false,
        periods: const ['monthly', 'yearly'],
      ),
    ];

/// The ONE list of payment methods used by the Subscriptions page and checkout.
/// Comes from the Worker registry; if the Worker is unreachable or not set up,
/// only the manual rails (from the same `platform/billing` data) are offered
/// and no online method is shown as operational.
final paymentMethodsProvider = Provider<AsyncValue<List<BillingMethod>>>((ref) {
  final catalog = ref.watch(billingCatalogProvider);
  final cfg = ref.watch(billingConfigProvider);
  if (catalog.isLoading && !catalog.hasValue) return const AsyncValue.loading();
  final c = catalog.asData?.value;
  if (c != null) return AsyncValue.data(c.methods);
  final config = cfg.asData?.value;
  if (config == null) return cfg.isLoading ? const AsyncValue.loading() : const AsyncValue.data([]);
  return AsyncValue.data(manualMethodsFrom(config));
});

/// Human label for any recorded payment method / XPay method type.
String billingMethodLabel(String m) {
  switch (m) {
    case 'xpay':
    case 'card':
      return 'Card';
    case 'valu':
      return 'valU';
    case 'fawry':
      return 'Fawry';
    case 'apple_pay':
      return 'Apple Pay';
    case 'mobile_wallet':
    case 'wallet':
      return 'Mobile wallet';
    case 'kiosk':
      return 'Kiosk';
    case 'instapay':
      return 'InstaPay';
    case 'bank':
      return 'Bank transfer';
    default:
      return m;
  }
}

/// Formats piasters as a money amount: 350000 → "3,500" (decimals only when needed).
String fmtMinor(int minor) {
  final neg = minor < 0;
  final abs = minor.abs();
  final whole = abs ~/ 100;
  final frac = abs % 100;
  final s = whole.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${neg ? '-' : ''}$s${frac == 0 ? '' : '.${frac.toString().padLeft(2, '0')}'}';
}
