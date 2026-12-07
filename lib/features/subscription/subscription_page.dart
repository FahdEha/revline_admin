// lib/features/subscription/subscription_page.dart
//
// REVLINE subscription experience: plan pass, plan studio, billing ledger
// and the checkout wizard. Presentation follows the Service Code page through
// ui/sub_kit.dart. Billing rules (plan catalogue, unused-time credit, payment
// submission, reconciliation, cancellation) are unchanged.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/file_download.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';
import 'billing/billing_api.dart';
import 'ui/sub_kit.dart';

// ───────────────────────── Tokens ─────────────────────────
const _ease = skEase;
const _fast = skFast;
const _med = skMed;

const _red = skRed;
const _redHi = skRedHi;
const _up = skUp;
const _down = skDown;
const _gold = skGold;
const _cyan = skCyan;
const _plasma = skPlasma;

const _ink = skInk;
const _trialMs = 3 * 24 * 60 * 60 * 1000;

TextStyle _pj(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) => skText(s, c: c, w: w, ls: ls, h: h);

TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls}) => skMono(s, c: c, w: w, ls: ls);

// ───────────────────────── Plans ─────────────────────────
class _PlanDef {
  const _PlanDef({
    required this.key,
    required this.name,
    required this.tagline,
    required this.monthly,
    required this.color,
    required this.icon,
    required this.branches,
    required this.features,
    this.popular = false,
  });

  final String key;
  final String name;
  final String tagline;
  final int monthly;
  final Color color;
  final IconData icon;
  final int? branches; // null = unlimited
  final List<String> features;
  final bool popular;
}

const _plans = <_PlanDef>[
  _PlanDef(
    key: 'standard',
    name: 'Standard',
    tagline: 'Everything to run one workshop',
    monthly: 2000,
    color: _cyan,
    icon: LucideIcons.wrench,
    branches: 1,
    features: ['1 branch', 'Unlimited customers', 'Basic custom appearance (logo)', 'Standard reports & exports', 'Email support · 48h response'],
  ),
  _PlanDef(
    key: 'premium',
    name: 'Premium',
    tagline: 'Your brand, your loyalty program',
    monthly: 3500,
    color: _gold,
    icon: LucideIcons.star,
    branches: 2,
    popular: true,
    features: ['Everything in Standard', 'Up to 2 branches', 'Unlimited customers', 'Full custom appearance (logo, colors)', 'Priority support · 24h response'],
  ),
  _PlanDef(
    key: 'enterprise',
    name: 'Enterprise',
    tagline: 'Scale across every branch',
    monthly: 5000,
    color: _plasma,
    icon: LucideIcons.building2,
    branches: 4,
    features: [
      'Everything in Premium',
      'Up to 4 branches',
      'Advanced reports & analytics (weekly email)',
      'Priority feature requests',
      'Quarterly business review',
    ],
  ),
];

_PlanDef? _planByKey(String k) {
  for (final p in _plans) {
    if (p.key == k) return p;
  }
  return null;
}

/// Read-only view of the REVLINE plan definitions above (used by the XPay
/// checkout so plan names/features stay defined in exactly one place).
class RevlinePlanInfo {
  const RevlinePlanInfo._(this._d);
  final _PlanDef _d;
  String get key => _d.key;
  String get name => _d.name;
  String get tagline => _d.tagline;
  int get monthly => _d.monthly;
  Color get color => _d.color;
  IconData get icon => _d.icon;
  List<String> get features => _d.features;
}

RevlinePlanInfo? revlinePlanInfo(String key) {
  final d = _planByKey(key);
  return d == null ? null : RevlinePlanInfo._(d);
}

int _planIndex(String k) => _plans.indexWhere((p) => p.key == k);
int _priceFor(_PlanDef p, bool yearly) => yearly ? p.monthly * 10 : p.monthly;

/// Price shown and charged for [p]: the XPay yearly price from the billing
/// catalog when the Worker provides one, otherwise the existing rule above.
/// Monthly prices are unchanged.
int _displayPrice(_PlanDef p, bool yearly, Map<String, int> xpayYearly) {
  final x = xpayYearly[p.key];
  return yearly && x != null && x > 0 ? x : _priceFor(p, yearly);
}

/// Yearly savings line under a plan price (12 × monthly − yearly price).
String _yearlyHint(_PlanDef def, int yearlyPrice) {
  final saving = def.monthly * 12 - yearlyPrice;
  if (saving == def.monthly * 2) return '2 months free · you save ${Fmt.egp(saving.toDouble())}';
  if (saving > 0) return 'Billed yearly · saves ${Fmt.egp(saving.toDouble())}';
  return 'Billed yearly · 12 months';
}

/// Mevcut dönemde kalan kullanılmamış değerin kredisi (plan değişiminde)
double _creditFor(AppSubscription s, _PlanDef target) {
  final now = _now();
  if (!s.isPaidLive || s.plan == target.key) return 0;
  final cur = _planByKey(s.plan);
  if (cur == null) return 0;
  final end = s.periodEnd;
  if (end <= now) return 0;
  final yearly = s.period == 'yearly';
  final start = s.periodStart;
  final total = (start > 0 && end > start) ? end - start : (yearly ? 365 : 30) * 86400000;
  final remaining = (end - now).clamp(0, total).toInt();
  return (_priceFor(cur, yearly) * remaining / total).floorToDouble();
}

// ───────────────────────── Helpers ─────────────────────────
int _now() => DateTime.now().millisecondsSinceEpoch;
DateTime _dt(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);
String _two(int n) => n.toString().padLeft(2, '0');
String _hm(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
String _periodLabel(String p) => p == 'yearly' ? 'Yearly' : 'Monthly';
String _fmtDate(int ms) => ms <= 0 ? '—' : Fmt.date(_dt(ms));

String _methodLabel(String m) {
  switch (m) {
    case 'instapay':
      return 'InstaPay';
    case 'bank':
      return 'Bank transfer';
    case 'card':
      return 'Card';
    case 'credit':
      return 'Plan credit';
    default:
      return m.isEmpty ? '—' : billingMethodLabel(m);
  }
}

class _Info {
  const _Info(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

_Info _stateInfo(String st) {
  switch (st) {
    case 'trial':
      return const _Info('Free trial', _gold, LucideIcons.clock);
    case 'trial_expired':
      return const _Info('Trial ended', _down, LucideIcons.alertTriangle);
    case 'active':
      return const _Info('Active', _up, LucideIcons.checkCircle2);
    case 'verifying':
      return const _Info('Verifying payment', _cyan, LucideIcons.clock);
    case 'cancelling':
      return const _Info('Ends soon', _gold, LucideIcons.alertTriangle);
    case 'expired':
      return const _Info('Expired', _down, LucideIcons.xCircle);
    default:
      return const _Info('Inactive', _down, LucideIcons.xCircle);
  }
}

_Info _payInfo(String st) {
  switch (st) {
    case 'paid':
      return const _Info('Paid', _up, LucideIcons.checkCircle2);
    case 'verifying':
      return const _Info('Verifying', _cyan, LucideIcons.clock);
    case 'rejected':
      return const _Info('Rejected', _down, LucideIcons.xCircle);
    case 'refunded':
      return const _Info('Refunded', _gold, LucideIcons.rotateCcw);
    default:
      return _Info('Cancelled', Colors.white.withValues(alpha: 0.55), LucideIcons.x);
  }
}

Future<void> _copy(BuildContext ctx, String label, String value) async {
  if (value.trim().isEmpty) return;
  await Clipboard.setData(ClipboardData(text: value));
  if (!ctx.mounted) return;
  Toast.show(ctx, title: '$label copied', message: value);
}

String _receiptHtml(AppPayment p, String merchant, String code) {
  String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  final plan = _planByKey(p.plan)?.name ?? p.plan;
  final st = _payInfo(p.status).label;
  final created = p.createdAt > 0 ? '${Fmt.date(_dt(p.createdAt))} ${_hm(_dt(p.createdAt))}' : '—';
  String row(String k, String v) => '<tr><td class="k">${esc(k)}</td><td class="v">${esc(v)}</td></tr>';
  return '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>${esc(p.invoice)} · Revline receipt</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#eef0f4;font-family:Inter,Arial,sans-serif;color:#14171f}
.sheet{max-width:720px;margin:32px auto;background:#fff;border-radius:18px;overflow:hidden;box-shadow:0 20px 60px rgba(20,23,31,.12)}
.head{padding:32px 40px;background:linear-gradient(135deg,#0d1017,#1b2030);color:#fff;display:flex;justify-content:space-between;align-items:flex-end}
.brand{font-size:26px;font-weight:700;letter-spacing:-.5px}.tag{font-size:11px;letter-spacing:2px;opacity:.6;text-transform:uppercase}
.inv{text-align:right}.inv b{display:block;font-size:20px;font-family:monospace}
.body{padding:32px 40px}.amount{font-size:40px;font-weight:700;letter-spacing:-1px;margin:6px 0 4px}
.badge{display:inline-block;padding:4px 12px;border-radius:20px;background:#e8f7ef;color:#12803f;font-size:12px;font-weight:600}
table{width:100%;border-collapse:collapse;margin-top:24px}td{padding:12px 0;border-bottom:1px solid #eceef3;font-size:14px}
td.k{color:#7a8091;width:40%}td.v{text-align:right;font-weight:600}
.foot{padding:20px 40px;background:#f6f7fa;font-size:12px;color:#7a8091}
@media print{body{background:#fff}.sheet{box-shadow:none;margin:0}}
</style></head><body><div class="sheet">
<div class="head"><div><div class="brand">Revline</div><div class="tag">Subscription receipt</div></div>
<div class="inv"><span class="tag">Invoice</span><b>${esc(p.invoice)}</b></div></div>
<div class="body"><span class="badge">${esc(st)}</span>
<div class="amount">${esc(Fmt.egp(p.amount))}</div>
<div style="color:#7a8091;font-size:13px">${esc(plan)} plan · ${esc(_periodLabel(p.period))}</div>
<table>
${row('Billed to', merchant)}
${row('Service code', code)}
${row('Plan', '$plan · ${_periodLabel(p.period)}')}
${row('Service period', '${_fmtDate(p.periodStart)} – ${_fmtDate(p.periodEnd)}')}
${row('Payment method', _methodLabel(p.method))}
${row('Transaction reference', p.reference.isEmpty ? '—' : p.reference)}
${p.credit > 0 ? row('Plan credit applied', '- ${Fmt.egp(p.credit)}') : ''}
${row('Date', created)}
</table></div>
<div class="foot">This receipt was generated by Revline. Open it in your browser and use Print → Save as PDF to keep a copy.</div>
</div></body></html>''';
}

void _downloadReceipt(BuildContext ctx, AppPayment p, String merchant, String code) {
  try {
    downloadTextFile(fileName: 'revline_receipt_${p.invoice}.html', content: _receiptHtml(p, merchant, code), mimeType: 'text/html;charset=utf-8');
    Toast.show(ctx, title: 'Receipt downloaded', message: '${p.invoice} · open it and use Print → Save as PDF.');
  } catch (e) {
    Toast.show(ctx, title: 'Download failed', message: '$e', tone: StatusTone.warning);
  }
}

void _exportStatement(BuildContext ctx, List<AppPayment> list) {
  if (list.isEmpty) {
    Toast.show(ctx, title: 'Nothing to export', message: 'There are no payments yet.', tone: StatusTone.warning);
    return;
  }
  String cell(Object? v) {
    var s = v?.toString() ?? '';
    if (s.startsWith('=') || s.startsWith('@')) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  final rows = <List<Object?>>[
    ['Invoice', 'Date', 'Plan', 'Period', 'Method', 'Amount', 'Credit', 'Status', 'Reference', 'Service from', 'Service until'],
    for (final p in list)
      [
        p.invoice,
        p.createdAt > 0 ? Fmt.date(_dt(p.createdAt)) : '',
        _planByKey(p.plan)?.name ?? p.plan,
        _periodLabel(p.period),
        _methodLabel(p.method),
        p.amount.toStringAsFixed(2),
        p.credit.toStringAsFixed(2),
        _payInfo(p.status).label,
        p.reference,
        _fmtDate(p.periodStart),
        _fmtDate(p.periodEnd),
      ],
  ];
  final csv = rows.map((r) => r.map(cell).join(',')).join('\r\n');
  final n = DateTime.now();
  try {
    downloadTextFile(fileName: 'revline_billing_${n.year}${_two(n.month)}${_two(n.day)}.csv', content: csv);
    Toast.show(ctx, title: 'Statement ready', message: '${list.length} payments exported.');
  } catch (e) {
    Toast.show(ctx, title: 'Export failed', message: '$e', tone: StatusTone.warning);
  }
}

// ───────────────────────── Overlays ─────────────────────────
Future<T?> _showSheet<T>(BuildContext context, Widget Function(BuildContext) builder) {
  final reduced = skReduced(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.62),
    transitionDuration: Duration(milliseconds: reduced ? 120 : 460),
    pageBuilder: (ctx, _, _) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: fade,
              builder: (_, _) => BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12 * fade.value, sigmaY: 12 * fade.value),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: reduced
                ? child
                : SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.035), end: Offset.zero).animate(move),
                    child: ScaleTransition(scale: Tween<double>(begin: 0.965, end: 1).animate(move), child: child),
                  ),
          ),
        ],
      );
    },
  );
}

void _openCheckout(BuildContext context, {String? plan, bool yearly = false}) =>
    _showSheet<void>(context, (_) => _CheckoutDialog(initialPlan: plan, initialYearly: yearly, host: context));

// ───────────────────────── Page ─────────────────────────
class SubscriptionPage extends ConsumerStatefulWidget {
  const SubscriptionPage({super.key});

  @override
  ConsumerState<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends ConsumerState<SubscriptionPage> {
  bool _yearly = false;
  String _filter = 'all';
  String _reconKey = '';
  final _plansKey = GlobalKey();
  final _billingKey = GlobalKey();

  void _scrollTo(GlobalKey k) {
    final c = k.currentContext;
    if (c == null) return;
    Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 700), curve: Curves.easeInOutCubic, alignment: 0.02);
  }

  void _reconcile(AppSubscription sub, List<AppPayment> payments) {
    if (!sub.provisional) return;
    AppPayment? linked;
    for (final p in payments) {
      if (p.id == sub.provisionalPaymentId) linked = p;
    }
    if (linked == null || linked.status == 'verifying') return;
    final key = '${sub.provisionalPaymentId}|${linked.status}';
    if (key == _reconKey) return;
    _reconKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await ref.read(subscriptionActionsProvider).reconcile(sub, payments);
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) {
    final subAsync = ref.watch(subscriptionInfoProvider);
    final sub = subAsync.asData?.value;
    final payments = ref.watch(paymentsProvider).asData?.value ?? const <AppPayment>[];
    final merchant = ref.watch(merchantProvider).asData?.value;
    final name = merchant?.name ?? 'Your center';
    final code = merchant?.serviceCode ?? '------';

    if (sub != null) _reconcile(sub, payments);

    final primaryLabel = sub == null ? 'Subscribe' : (sub.isPaidLive ? 'Change plan' : (sub.state == 'trial' ? 'Subscribe now' : 'Reactivate'));

    final def = sub == null ? null : _planByKey(sub.plan);
    final glow = sub == null ? _red : (sub.isTrial ? _gold : (def?.color ?? _red));

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(child: SkBackdrop(glow: glow)),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              _TopBar(primaryLabel: primaryLabel, onExport: () => _exportStatement(context, payments), onPrimary: () => _scrollTo(_plansKey)),
              const SizedBox(height: 22),
              const SkTitle(lead: 'Plan & ', shine: 'billing', subtitle: 'Your plan, payments and receipts, all in one place.'),
              const SizedBox(height: 26),
              if (sub == null)
                (subAsync.hasError ? _ErrorBox(message: '${subAsync.error}') : const _Skeleton())
              else ...[
                ..._banners(context, sub, payments),
                _HeroRow(sub: sub, merchantName: name, code: code, onPlans: () => _scrollTo(_plansKey)),
                const SizedBox(height: 40),
                Column(
                  key: _plansKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkSectionHead(
                      index: '01',
                      title: sub.isPaidLive ? 'Plans' : 'Pick a plan and go live today',
                      subtitle: 'No contracts. Switch or cancel any time — unused time is credited.',
                      delay: const Duration(milliseconds: 220),
                      trailing: _PeriodSwitch(yearly: _yearly, onChanged: (v) => setState(() => _yearly = v)),
                    ),
                    const SizedBox(height: 18),
                    _PlanStudio(sub: sub, yearly: _yearly),
                    const SizedBox(height: 14),
                    const _MethodsStrip(),
                  ],
                ),
                const SizedBox(height: 40),
                Column(
                  key: _billingKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkSectionHead(
                      index: '02',
                      title: 'Billing history',
                      subtitle: 'Every payment, with downloadable receipts.',
                      delay: const Duration(milliseconds: 420),
                      trailing: payments.isEmpty
                          ? null
                          : SkPill(label: 'Export CSV', icon: LucideIcons.download, height: 38, onTap: () => _exportStatement(context, payments)),
                    ),
                    const SizedBox(height: 18),
                    _BillingSection(
                      payments: payments,
                      filter: _filter,
                      onFilter: (v) => setState(() => _filter = v),
                      merchantName: name,
                      code: code,
                      onSubscribe: () => _scrollTo(_plansKey),
                    ),
                  ],
                ),
                if (sub.isPaidLive) ...[
                  const SizedBox(height: 40),
                  const SkSectionHead(index: '03', title: 'Subscription controls', delay: Duration(milliseconds: 520)),
                  const SizedBox(height: 16),
                  _CancelZone(sub: sub),
                ],
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _banners(BuildContext context, AppSubscription sub, List<AppPayment> payments) {
    final items = <_Banner>[];
    final st = sub.state;
    final daysLeft = ((sub.endMs - _now()) / 86400000).ceil();
    final plan = _planByKey(sub.plan);

    AppPayment? linked;
    for (final p in payments) {
      if (p.id == sub.provisionalPaymentId) linked = p;
    }

    if (st == 'verifying') {
      items.add(
        _Banner(
          icon: LucideIcons.clock,
          color: _cyan,
          title: 'Payment under review',
          text:
              'Your ${plan?.name ?? 'plan'} is already active. We are confirming your ${_methodLabel(linked?.method ?? '')} payment${linked != null && linked.reference.isNotEmpty ? ' (${linked.reference})' : ''}.',
        ),
      );
    }
    if (st == 'cancelling') {
      items.add(
        _Banner(
          icon: LucideIcons.alertTriangle,
          color: _gold,
          title: 'Cancellation scheduled',
          text: 'Your plan stays active until ${_fmtDate(sub.cancelAt)}. Changed your mind? You can resume any time before then.',
          actionLabel: 'Resume',
          onAction: () async {
            try {
              await ref.read(subscriptionActionsProvider).resume();
              if (context.mounted) Toast.show(context, title: 'Subscription resumed', message: 'Your plan will keep going.');
            } catch (e) {
              if (context.mounted) Toast.show(context, title: 'Could not resume', message: '$e', tone: StatusTone.warning);
            }
          },
        ),
      );
    }
    if (st == 'active' && daysLeft <= 7 && daysLeft >= 0) {
      items.add(
        _Banner(
          icon: LucideIcons.alertTriangle,
          color: _gold,
          title: daysLeft <= 1 ? 'Your plan ends today' : 'Your plan ends in $daysLeft days',
          text: 'Renew now so your service code and console never pause.',
          actionLabel: 'Renew',
          onAction: () => _openCheckout(context, plan: sub.plan, yearly: sub.period == 'yearly'),
        ),
      );
    }
    if (st == 'trial' && sub.trialEnd > 0) {
      final left = ((sub.trialEnd - _now()) / 86400000).ceil();
      if (left <= 1) {
        items.add(
          _Banner(
            icon: LucideIcons.clock,
            color: _gold,
            title: 'Your trial ends soon',
            text: 'Subscribe before it ends to keep your customers, vehicles and data connected.',
            actionLabel: 'Subscribe',
            onAction: () => _openCheckout(context, plan: 'premium'),
          ),
        );
      }
    }
    if (st == 'trial_expired' || st == 'expired') {
      items.add(
        _Banner(
          icon: LucideIcons.xCircle,
          color: _down,
          title: st == 'expired' ? 'Your subscription has expired' : 'Your free trial has ended',
          text: 'Your console is locked and your service code is paused. Subscribe to unlock everything instantly — your data is safe.',
          actionLabel: 'Subscribe',
          onAction: () => _openCheckout(context, plan: sub.isTrial ? 'premium' : sub.plan),
        ),
      );
    }
    if (payments.isNotEmpty && payments.first.isRejected && !sub.provisional) {
      final p = payments.first;
      items.add(
        _Banner(
          icon: LucideIcons.xCircle,
          color: _down,
          title: 'Your last payment was rejected',
          text: p.note.isEmpty ? '${p.invoice} could not be confirmed. Please try again or contact support.' : '${p.invoice}: ${p.note}',
          actionLabel: 'Pay again',
          onAction: () => _openCheckout(context, plan: p.plan, yearly: p.period == 'yearly'),
        ),
      );
    }

    return [
      for (var i = 0; i < items.length; i++) ...[
        _AlertCard(
          banner: items[i],
          delay: Duration(milliseconds: 80 + i * 60),
        ),
        const SizedBox(height: 12),
      ],
      if (items.isNotEmpty) const SizedBox(height: 8),
    ];
  }
}

// ───────────────────────── Header ─────────────────────────
class _TopBar extends StatelessWidget {
  const _TopBar({required this.primaryLabel, required this.onExport, required this.onPrimary});
  final String primaryLabel;
  final VoidCallback onExport;
  final VoidCallback onPrimary;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 520;
    return SkFadeSlide(
      dy: 10,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: SkPill(label: narrow ? 'Statement' : 'Export statement', icon: LucideIcons.download, height: 40, onTap: onExport),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: SkPill(label: primaryLabel, trailingIcon: LucideIcons.arrowRight, primary: true, height: 40, onTap: onPrimary),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Alerts ─────────────────────────
class _Banner {
  const _Banner({required this.icon, required this.color, required this.title, required this.text, this.actionLabel, this.onAction});

  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final String? actionLabel;
  final FutureOr<void> Function()? onAction;
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({required this.banner, required this.delay});
  final _Banner banner;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final b = banner;
    return SkGlass(
      radius: 16,
      tint: b.color,
      delay: delay,
      // No IntrinsicHeight here: the LayoutBuilder below cannot report
      // intrinsic sizes (it collapses to 0 in release builds).
      child: Stack(
        children: [
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [b.color, b.color.withValues(alpha: 0.2)]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 14, 14),
            child: LayoutBuilder(
              builder: (context, c) {
                final text = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkPop(
                      delay: delay + const Duration(milliseconds: 160),
                      child: SkIconTile(icon: b.icon, color: b.color, size: 38),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.title,
                            style: _pj(14, c: Colors.white, w: FontWeight.w700),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            b.text,
                            style: _pj(11.5, c: Colors.white.withValues(alpha: 0.62), w: FontWeight.w400, h: 1.45),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
                final action = (b.actionLabel != null && b.onAction != null)
                    ? SkPill(label: b.actionLabel!, primary: true, height: 36, trailingIcon: LucideIcons.arrowRight, onTap: b.onAction)
                    : null;
                if (action == null) return text;
                if (c.maxWidth < 520) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      text,
                      const SizedBox(height: 12),
                      Align(alignment: AlignmentDirectional.centerEnd, child: action),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: text),
                    const SizedBox(width: 14),
                    action,
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Hero: plan pass + usage ─────────────────────────
class _HeroRow extends StatelessWidget {
  const _HeroRow({required this.sub, required this.merchantName, required this.code, required this.onPlans});
  final AppSubscription sub;
  final String merchantName;
  final String code;
  final VoidCallback onPlans;

  @override
  Widget build(BuildContext context) {
    final pass = _PlanPass(sub: sub, merchantName: merchantName, code: code, onPlans: onPlans);
    final usage = _UsageCard(sub: sub);
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 1080) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 62, child: pass),
              const SizedBox(width: 16),
              Expanded(flex: 38, child: usage),
            ],
          );
        }
        return Column(children: [pass, const SizedBox(height: 16), usage]);
      },
    );
  }
}

class _PlanPass extends ConsumerWidget {
  const _PlanPass({required this.sub, required this.merchantName, required this.code, required this.onPlans});
  final AppSubscription sub;
  final String merchantName;
  final String code;
  final VoidCallback onPlans;

  Future<void> _resume(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(subscriptionActionsProvider).resume();
      if (context.mounted) Toast.show(context, title: 'Subscription resumed', message: 'Your plan will keep going.');
    } catch (e) {
      if (context.mounted) Toast.show(context, title: 'Could not resume', message: '$e', tone: StatusTone.warning);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = sub.state;
    final info = _stateInfo(st);
    final def = _planByKey(sub.plan);
    final trial = sub.isTrial;
    final accent = trial ? _gold : (def?.color ?? info.color);
    final live = st == 'trial' || st == 'active' || st == 'verifying' || st == 'cancelling';
    final now = _now();
    final end = sub.endMs;
    final daysLeft = end > 0 ? math.max(0, ((end - now) / 86400000).ceil()) : 0;

    late final Widget identity;
    late final Widget meter;
    late final Widget track;
    late final Widget facts;
    late final List<Widget> actions;

    if (trial) {
      final expired = st == 'trial_expired';
      final start = sub.trialEnd > 0 ? sub.trialEnd - _trialMs : 0;
      identity = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            expired ? 'Your free trial has ended' : 'Everything is unlocked.\nFor a limited time.',
            style: _pj(28, c: Colors.white, w: FontWeight.w700, ls: -0.8, h: 1.12),
          ),
          const SizedBox(height: 10),
          Text(
            expired
                ? 'Subscribe to unlock your console again. All your customers, vehicles and data are safely kept.'
                : 'You are on the free trial with every feature enabled. Subscribe before it ends to keep your service code and data live.',
            style: _pj(12.5, c: Colors.white.withValues(alpha: 0.62), w: FontWeight.w400, h: 1.5),
          ),
        ],
      );
      meter = (!expired && sub.trialEnd > 0) ? _Countdown(endMs: sub.trialEnd, color: accent) : const SizedBox.shrink();
      track = _PeriodTrack(
        startMs: start,
        endMs: sub.trialEnd,
        color: expired ? _down : accent,
        startLabel: 'Trial progress',
        endLabel: expired ? 'Expired' : 'Ends ${_fmtDate(sub.trialEnd)}',
        finished: expired,
      );
      facts = const SizedBox.shrink();
      actions = [
        SkPill(
          label: 'Subscribe now',
          icon: LucideIcons.zap,
          primary: true,
          onTap: () => _openCheckout(context, plan: 'premium'),
        ),
        SkPill(label: 'Compare plans', trailingIcon: LucideIcons.arrowRight, onTap: onPlans),
      ];
    } else {
      final total = (sub.periodStart > 0 && end > sub.periodStart) ? end - sub.periodStart : (sub.period == 'yearly' ? 365 : 30) * 86400000;
      final price = def == null ? 0 : _priceFor(def, sub.period == 'yearly');
      final endLabel = st == 'cancelling' ? 'Ends on' : (live ? 'Renews on' : 'Ended on');

      identity = Row(
        children: [
          SkIconTile(icon: def?.icon ?? LucideIcons.star, color: accent, size: 52, glow: live),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${def?.name ?? sub.plan} plan',
                  style: _pj(28, c: Colors.white, w: FontWeight.w700, ls: -0.8),
                ),
                const SizedBox(height: 4),
                Text(def?.tagline ?? '', style: _pj(12.5, c: Colors.white.withValues(alpha: 0.55))),
              ],
            ),
          ),
        ],
      );
      meter = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _DigitTiles(value: daysLeft, color: live ? accent : _down),
          const SizedBox(height: 8),
          Text(
            live ? 'days left' : 'expired',
            style: _pj(11, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w600),
          ),
        ],
      );
      track = _PeriodTrack(
        startMs: end - total,
        endMs: end,
        color: live ? accent : _down,
        startLabel: sub.periodStart > 0 ? 'Started ${_fmtDate(sub.periodStart)}' : _periodLabel(sub.period),
        endLabel: '$endLabel ${_fmtDate(end)}',
        finished: !live,
      );
      facts = Wrap(
        spacing: 26,
        runSpacing: 14,
        children: [
          _Fact(label: 'Billing', value: _periodLabel(sub.period)),
          _Fact(label: endLabel, value: _fmtDate(end), color: live ? null : _down),
          _Fact(label: 'Price', value: '${Fmt.egp(price.toDouble())} / ${sub.period == 'yearly' ? 'yr' : 'mo'}', mono: true),
          if (sub.periodStart > 0) _Fact(label: 'Started', value: _fmtDate(sub.periodStart)),
        ],
      );
      actions = [
        if (st == 'cancelling')
          SkPill(label: 'Resume subscription', icon: LucideIcons.rotateCcw, primary: true, onTap: () => _resume(context, ref))
        else
          SkPill(
            label: live ? 'Renew' : 'Reactivate',
            icon: LucideIcons.zap,
            primary: true,
            onTap: () => _openCheckout(context, plan: sub.plan, yearly: sub.period == 'yearly'),
          ),
        SkPill(label: 'Change plan', trailingIcon: LucideIcons.arrowRight, onTap: onPlans),
      ];
    }

    return SkGlass(
      radius: 16,
      tint: accent,
      active: live && !trial,
      delay: const Duration(milliseconds: 120),
      child: Stack(
        children: [
          PositionedDirectional(top: -90, end: -70, child: SkBreathingGlow(color: accent, size: 340)),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SkStatusPill(label: info.label, color: info.color, pulse: live, icon: info.icon),
                    const SizedBox(width: 12),
                    const Spacer(),
                    Flexible(
                      child: Text(
                        '${merchantName.toUpperCase()} · $code',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _mono(10, c: Colors.white.withValues(alpha: 0.45), ls: 2.4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                LayoutBuilder(
                  builder: (context, c) {
                    if (trial) {
                      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [identity, const SizedBox(height: 20), meter]);
                    }
                    if (c.maxWidth >= 560) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: identity),
                          const SizedBox(width: 20),
                          meter,
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        identity,
                        const SizedBox(height: 18),
                        Align(alignment: AlignmentDirectional.centerStart, child: meter),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 22),
                track,
                if (!trial) ...[const SizedBox(height: 20), facts],
                const SizedBox(height: 22),
                Wrap(spacing: 10, runSpacing: 10, children: actions),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value, this.mono = false, this.color});
  final String label;
  final String value;
  final bool mono;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SkEyebrow(label),
        const SizedBox(height: 5),
        Text(
          value,
          style: mono ? _mono(13, c: color, w: FontWeight.w600) : _pj(13.5, c: color ?? Colors.white, w: FontWeight.w600),
        ),
      ],
    );
  }
}

/// Days-left number in the Service Code tile style: digits scramble briefly
/// and resolve one by one.
class _DigitTiles extends StatelessWidget {
  const _DigitTiles({required this.value, required this.color});
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = value.toString().padLeft(2, '0');
    final rnd = math.Random(value);
    final noise = List.generate(24, (_) => rnd.nextInt(10));
    return Directionality(
      textDirection: TextDirection.ltr,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(s),
        tween: Tween<double>(begin: skReduced(context) ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 1100),
        curve: Curves.linear,
        builder: (context, t, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < s.length; i++)
                SkPop(
                  delay: Duration(milliseconds: 260 + i * 70),
                  child: Builder(
                    builder: (context) {
                      final resolved = t >= 0.35 + 0.5 * (i + 1) / s.length;
                      final ch = resolved ? s[i] : '${noise[(i * 5 + (t * 30).floor()) % noise.length]}';
                      return AnimatedContainer(
                        duration: _med,
                        curve: _ease,
                        width: 46,
                        height: 58,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: resolved
                                ? [color.withValues(alpha: 0.28), color.withValues(alpha: 0.08)]
                                : [Colors.white.withValues(alpha: 0.10), Colors.white.withValues(alpha: 0.04)],
                          ),
                          boxShadow: resolved ? [BoxShadow(color: color.withValues(alpha: 0.26), blurRadius: 18, spreadRadius: -4)] : const [],
                        ),
                        foregroundDecoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white.withValues(alpha: resolved ? 0.14 : 0.07)),
                        ),
                        child: Text(
                          ch,
                          style: _pj(26, c: resolved ? Colors.white : Colors.white.withValues(alpha: 0.5), w: FontWeight.w700),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Billing period as a track: start → today marker → end.
class _PeriodTrack extends StatelessWidget {
  const _PeriodTrack({
    required this.startMs,
    required this.endMs,
    required this.color,
    required this.startLabel,
    required this.endLabel,
    this.finished = false,
  });
  final int startMs;
  final int endMs;
  final Color color;
  final String startLabel;
  final String endLabel;
  final bool finished;

  @override
  Widget build(BuildContext context) {
    final now = _now();
    final span = endMs - startMs;
    final p = finished ? 1.0 : (span > 0 ? ((now - startMs) / span).clamp(0.0, 1.0) : 0.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 18,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: skReduced(context) ? p : 0, end: p),
            duration: const Duration(milliseconds: 1400),
            curve: _ease,
            builder: (context, t, _) => LayoutBuilder(
              builder: (context, c) {
                final w = c.maxWidth;
                return Stack(
                  clipBehavior: Clip.none,
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    Container(
                      height: 6,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(6)),
                    ),
                    Container(
                      width: math.max(6, w * t),
                      height: 6,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        gradient: LinearGradient(colors: [color.withValues(alpha: 0.45), color]),
                        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 10)],
                      ),
                    ),
                    if (!finished)
                      PositionedDirectional(
                        start: (w * t - 9).clamp(-3.0, w - 15),
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: skWine,
                            border: Border.all(color: color, width: 2),
                            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 12)],
                          ),
                          child: Center(
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                startLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5)),
              ),
            ),
            const SizedBox(width: 10),
            Text(endLabel, style: _mono(10, c: finished ? _down : color)),
          ],
        ),
      ],
    );
  }
}

// ───────────────────────── Countdown (trial) ─────────────────────────
class _Countdown extends StatefulWidget {
  const _Countdown({required this.endMs, required this.color});
  final int endMs;
  final Color color;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final diff = math.max(0, widget.endMs - _now());
    final d = diff ~/ 86400000;
    final h = (diff % 86400000) ~/ 3600000;
    final m = (diff % 3600000) ~/ 60000;
    final s = (diff % 60000) ~/ 1000;
    final tiles = [(d, 'DAYS'), (h, 'HOURS'), (m, 'MINUTES'), (s, 'SECONDS')];
    return Row(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: SkPop(
              delay: Duration(milliseconds: 260 + i * 70),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [widget.color.withValues(alpha: 0.20), Colors.black.withValues(alpha: 0.35)],
                  ),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                ),
                child: Column(
                  children: [
                    SkRoll(
                      value: tiles[i].$1,
                      child: Text(
                        _two(tiles[i].$1),
                        style: _pj(26, c: widget.color, w: FontWeight.w700, ls: -0.5),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tiles[i].$2,
                      style: _pj(8.5, c: Colors.white.withValues(alpha: 0.45), w: FontWeight.w600, ls: 1.2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ───────────────────────── Usage ─────────────────────────
class _UsageCard extends ConsumerWidget {
  const _UsageCard({required this.sub});
  final AppSubscription sub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customers = ref.watch(customersProvider).asData?.value.length ?? 0;
    final vehicles = ref.watch(vehiclesProvider).asData?.value.length ?? 0;
    final products = ref.watch(inventoryProvider).asData?.value.length ?? 0;
    final branchRaw = ref.watch(branchCountProvider).asData?.value ?? 0;
    final jobs = ref.watch(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];
    final n = DateTime.now();
    final monthStart = DateTime(n.year, n.month, 1).millisecondsSinceEpoch;
    final jobsMonth = jobs.where((j) => j.createdAt >= monthStart).length;

    final def = _planByKey(sub.plan);
    final branches = math.max(1, branchRaw);
    final limit = sub.isTrial ? null : def?.branches;
    final accent = def?.color ?? _gold;

    final tiles = [
      (LucideIcons.user, 'Customers', customers),
      (LucideIcons.car, 'Vehicles', vehicles),
      (LucideIcons.wrench, 'Job orders this month', jobsMonth),
      (LucideIcons.package, 'Inventory products', products),
    ];

    return SkGlass(
      radius: 16,
      delay: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.activity, size: 17, color: _redHi),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Plan Usage',
                  style: _pj(14, c: Colors.white, w: FontWeight.w600),
                ),
              ),
              SkBadge(label: def == null ? 'Trial' : def.name, color: accent, icon: def?.icon ?? LucideIcons.clock),
            ],
          ),
          const SizedBox(height: 18),
          // Branch capacity as slots
          Row(
            children: [
              const Icon(LucideIcons.building2, size: 13, color: _redHi),
              const SizedBox(width: 9),
              Expanded(
                child: Text('Branches', style: _pj(12, c: Colors.white.withValues(alpha: 0.72))),
              ),
              SkCountUp(
                value: branches.toDouble(),
                format: (v) => '${v.round()}',
                style: _mono(12.5, w: FontWeight.w600),
              ),
              Text(limit == null ? '  ·  unlimited' : ' / $limit', style: _mono(10, c: Colors.white.withValues(alpha: 0.42))),
            ],
          ),
          const SizedBox(height: 9),
          _Slots(used: branches, max: limit, color: accent),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth >= 240 ? 2 : 1;
              final w = (c.maxWidth - (cols - 1) * 10) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (var i = 0; i < tiles.length; i++)
                    SizedBox(
                      width: w,
                      child: SkFadeSlide(
                        delay: Duration(milliseconds: 320 + i * 70),
                        dy: 8,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.30),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(tiles[i].$1, size: 14, color: accent),
                              const SizedBox(height: 8),
                              SkCountUp(
                                value: tiles[i].$3.toDouble(),
                                format: (v) => Fmt.number(v.round()),
                                style: _pj(20, c: Colors.white, w: FontWeight.w700, ls: -0.4),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tiles[i].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _pj(10.5, c: Colors.white.withValues(alpha: 0.55)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SkHairline(margin: EdgeInsets.symmetric(vertical: 16)),
          SkEyebrow('INCLUDED IN ${(def?.name ?? 'YOUR TRIAL').toUpperCase()}'),
          const SizedBox(height: 10),
          for (final f in (def?.features ?? _plans.last.features).take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  Icon(LucideIcons.check, size: 12, color: accent),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      f,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _pj(11.5, c: Colors.white.withValues(alpha: 0.75)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Capacity as discrete slots (bounded) or a soft open bar (unlimited).
class _Slots extends StatelessWidget {
  const _Slots({required this.used, required this.max, required this.color});
  final int used;
  final int? max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final m = max;
    if (m == null || m <= 0) {
      return Container(
        height: 8,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: LinearGradient(colors: [color.withValues(alpha: 0.55), color.withValues(alpha: 0.06)]),
        ),
      );
    }
    final warn = used >= m;
    return Row(
      children: [
        for (var i = 0; i < m; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: SkPop(
              delay: Duration(milliseconds: 300 + i * 80),
              child: AnimatedContainer(
                duration: _med,
                height: 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  color: i < used ? (warn ? _gold : color) : Colors.white.withValues(alpha: 0.08),
                  boxShadow: i < used ? [BoxShadow(color: (warn ? _gold : color).withValues(alpha: 0.4), blurRadius: 8)] : const [],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ───────────────────────── Plan studio ─────────────────────────
class _PeriodSwitch extends ConsumerWidget {
  const _PeriodSwitch({required this.yearly, required this.onChanged});
  final bool yearly;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final xp = ref.watch(xpayYearlyPricesProvider);
    var best = 0.0;
    for (final p in _plans) {
      final full = p.monthly * 12;
      if (full <= 0) continue;
      final save = 1 - _displayPrice(p, true, xp) / full;
      if (save > best) best = save;
    }
    final pct = (best * 100).round();
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth < 360 ? c.maxWidth : 300.0;
        return SkSegmented<bool>(
          width: w.isFinite ? w : 300,
          value: yearly,
          onChanged: onChanged,
          items: [
            const SkSegmentItem(false, 'Monthly'),
            SkSegmentItem(true, 'Yearly', badge: pct > 0 ? '−$pct%' : null),
          ],
        );
      },
    );
  }
}

class _PlanStudio extends ConsumerStatefulWidget {
  const _PlanStudio({required this.sub, required this.yearly});
  final AppSubscription sub;
  final bool yearly;

  @override
  ConsumerState<_PlanStudio> createState() => _PlanStudioState();
}

class _PlanStudioState extends ConsumerState<_PlanStudio> {
  late String _focus = widget.sub.isPaidLive && _planByKey(widget.sub.plan) != null ? widget.sub.plan : 'premium';
  bool _forward = true;

  AppSubscription get sub => widget.sub;

  String _cta(_PlanDef d) {
    if (sub.isPaidLive) {
      if (sub.plan == d.key) return 'Renew';
      return _planIndex(d.key) > _planIndex(sub.plan) ? 'Upgrade to ${d.name}' : 'Switch to ${d.name}';
    }
    if (sub.state == 'expired' && sub.plan == d.key) return 'Reactivate ${d.name}';
    return 'Subscribe to ${d.name}';
  }

  void _select(String key) {
    if (key == _focus) return;
    setState(() {
      _forward = _planIndex(key) > _planIndex(_focus);
      _focus = key;
    });
  }

  @override
  Widget build(BuildContext context) {
    final yearly = widget.yearly;
    final xp = ref.watch(xpayYearlyPricesProvider);
    final def = _planByKey(_focus) ?? _plans[1];
    final detail = _PlanDetail(
      def: def,
      sub: sub,
      yearly: yearly,
      price: _displayPrice(def, yearly, xp),
      cta: _cta(def),
      forward: _forward,
      onTap: () => _openCheckout(context, plan: def.key, yearly: yearly),
    );

    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: math.min(400, c.maxWidth * 0.38),
                child: Column(
                  children: [
                    for (var i = 0; i < _plans.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      _PlanRow(
                        def: _plans[i],
                        index: i,
                        price: _displayPrice(_plans[i], yearly, xp),
                        yearly: yearly,
                        focused: _focus == _plans[i].key,
                        current: sub.isPaidLive && sub.plan == _plans[i].key,
                        onTap: () => _select(_plans[i].key),
                      ),
                    ],
                    const SizedBox(height: 12),
                    SkFadeSlide(
                      delay: const Duration(milliseconds: 520),
                      dy: 8,
                      child: Row(
                        children: [
                          Icon(LucideIcons.info, size: 13, color: Colors.white.withValues(alpha: 0.4)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text('Select a plan to see everything it includes.', style: _pj(11, c: Colors.white.withValues(alpha: 0.45))),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(child: detail),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SkFadeSlide(
              delay: const Duration(milliseconds: 260),
              dy: 10,
              child: SkSegmented<String>(value: _focus, onChanged: _select, items: [for (final p in _plans) SkSegmentItem(p.key, p.name)]),
            ),
            const SizedBox(height: 14),
            detail,
          ],
        );
      },
    );
  }
}

class _PlanRow extends StatelessWidget {
  const _PlanRow({
    required this.def,
    required this.index,
    required this.price,
    required this.yearly,
    required this.focused,
    required this.current,
    required this.onTap,
  });

  final _PlanDef def;
  final int index;
  final int price;
  final bool yearly;
  final bool focused;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SkGlass(
      radius: 16,
      tint: def.color,
      active: focused,
      delay: Duration(milliseconds: 260 + index * 80),
      onTap: onTap,
      semanticLabel: def.name,
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkIconTile(icon: def.icon, color: def.color, size: 40, glow: focused),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          def.name,
                          style: _pj(16, c: Colors.white, w: FontWeight.w700),
                        ),
                        if (current)
                          const SkBadge(label: 'Current', color: _up, icon: LucideIcons.check)
                        else if (def.popular)
                          SkBadge(label: 'Most popular', color: def.color, icon: LucideIcons.star),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      def.tagline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _pj(11, c: Colors.white.withValues(alpha: 0.52)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SkRoll(
                    value: '$price',
                    child: Text(Fmt.egp(price.toDouble()), style: _mono(13.5, w: FontWeight.w600)),
                  ),
                  Text(yearly ? 'per year' : 'per month', style: _pj(10, c: Colors.white.withValues(alpha: 0.48))),
                ],
              ),
              const SizedBox(width: 6),
              AnimatedSlide(
                duration: _med,
                curve: _ease,
                offset: Offset(focused ? (isRtl(context) ? -0.15 : 0.15) : 0, 0),
                child: AnimatedOpacity(
                  duration: _med,
                  opacity: focused ? 1 : 0.35,
                  child: Transform.flip(
                    flipX: isRtl(context),
                    child: const Icon(LucideIcons.chevronRight, size: 16, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Slots(used: def.branches ?? 0, max: def.branches, color: def.color),
          const SizedBox(height: 6),
          Text(
            def.branches == null ? 'Unlimited branches' : (def.branches == 1 ? '1 branch' : 'Up to ${def.branches} branches'),
            style: _pj(10, c: Colors.white.withValues(alpha: 0.45), w: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _PlanDetail extends StatelessWidget {
  const _PlanDetail({
    required this.def,
    required this.sub,
    required this.yearly,
    required this.price,
    required this.cta,
    required this.forward,
    required this.onTap,
  });

  final _PlanDef def;
  final AppSubscription sub;
  final bool yearly;
  final int price;
  final String cta;
  final bool forward;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final current = sub.isPaidLive && sub.plan == def.key;
    final rel = !sub.isPaidLive || current ? 0 : (_planIndex(def.key) > _planIndex(sub.plan) ? 1 : -1);
    final credit = _creditFor(sub, def);
    final rtl = isRtl(context);

    final body = Column(
      key: ValueKey(def.key),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SkPop(
              child: SkIconTile(icon: def.icon, color: def.color, size: 56, glow: true),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        def.name,
                        style: _pj(28, c: Colors.white, w: FontWeight.w700, ls: -0.8),
                      ),
                      if (current)
                        const SkBadge(label: 'Your current plan', color: _up, icon: LucideIcons.check)
                      else if (rel == 1)
                        const SkBadge(label: 'Upgrade', color: _up, icon: LucideIcons.arrowUpRight)
                      else if (rel == -1)
                        SkBadge(label: 'Downgrade', color: Colors.white.withValues(alpha: 0.7), icon: LucideIcons.arrowDownRight)
                      else if (def.popular)
                        SkBadge(label: 'Most popular', color: def.color, icon: LucideIcons.star),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(def.tagline, style: _pj(13, c: Colors.white.withValues(alpha: 0.58))),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 8,
          children: [
            SkRoll(
              value: '${def.key}|$yearly|$price',
              child: Text(
                Fmt.egp(price.toDouble()),
                style: _pj(44, c: Colors.white, w: FontWeight.w700, ls: -1.6, h: 1),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(yearly ? '/ year' : '/ month', style: _pj(13, c: Colors.white.withValues(alpha: 0.5))),
            ),
          ],
        ),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: _fast,
          child: Text(
            yearly ? _yearlyHint(def, price) : 'Billed monthly · no commitment',
            key: ValueKey('$yearly|$price'),
            style: _pj(11.5, c: yearly ? _up : Colors.white.withValues(alpha: 0.45), w: yearly ? FontWeight.w600 : FontWeight.w400),
          ),
        ),
        if (credit > 0) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: _up.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _up.withValues(alpha: 0.25)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(LucideIcons.rotateCcw, size: 13, color: _up),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Unused time credit: − ${Fmt.egp(credit)}',
                    style: _pj(11.5, c: _up, w: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SkHairline(margin: EdgeInsets.symmetric(vertical: 20)),
        Text(
          "What's included",
          style: _pj(12, c: Colors.white.withValues(alpha: 0.6), w: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 560 ? 2 : 1;
            final w = (c.maxWidth - (cols - 1) * 18) / cols;
            return Wrap(
              spacing: 18,
              runSpacing: 10,
              children: [
                for (var i = 0; i < def.features.length; i++)
                  SizedBox(
                    width: w,
                    child: SkFadeSlide(
                      delay: Duration(milliseconds: 60 + i * 55),
                      dx: 10,
                      dy: 0,
                      child: _FeatureLine(text: def.features[i], color: def.color),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, c) {
            final button = SkPill(label: cta, trailingIcon: LucideIcons.arrowRight, primary: true, height: 48, expand: c.maxWidth < 520, onTap: onTap);
            final note = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.shieldCheck, size: 13, color: Colors.white.withValues(alpha: 0.45)),
                const SizedBox(width: 7),
                Flexible(
                  child: Text('Cancel any time', style: _pj(11, c: Colors.white.withValues(alpha: 0.45))),
                ),
              ],
            );
            if (c.maxWidth < 520) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  button,
                  const SizedBox(height: 12),
                  Center(child: note),
                ],
              );
            }
            return Row(
              children: [
                button,
                const SizedBox(width: 16),
                Flexible(child: note),
              ],
            );
          },
        ),
      ],
    );

    return SkGlass(
      radius: 16,
      tint: def.color,
      delay: const Duration(milliseconds: 340),
      child: Stack(
        children: [
          PositionedDirectional(
            top: -110,
            end: -90,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              child: SkBreathingGlow(key: ValueKey(def.key), color: def.color, size: 380),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 26, 26, 24),
            child: AnimatedSize(
              duration: skDur(context, _med),
              curve: _ease,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: skDur(context, const Duration(milliseconds: 380)),
                switchInCurve: _ease,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (cur, prev) => Stack(alignment: AlignmentDirectional.topStart, children: [...prev, ?cur]),
                transitionBuilder: (child, anim) {
                  final incoming = child.key == ValueKey(def.key);
                  final dx = (forward ? 0.04 : -0.04) * (incoming ? 1 : -1) * (rtl ? -1 : 1);
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(begin: Offset(dx, 0), end: Offset.zero).animate(anim),
                      child: child,
                    ),
                  );
                },
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureLine extends StatelessWidget {
  const _FeatureLine({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final inherited = text.startsWith('Everything in ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 20,
          height: 20,
          margin: const EdgeInsets.only(top: 1),
          decoration: BoxDecoration(
            color: color.withValues(alpha: inherited ? 0.08 : 0.16),
            shape: BoxShape.circle,
          ),
          child: Icon(inherited ? LucideIcons.layers : LucideIcons.check, size: 11, color: color),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            text,
            style: _pj(
              12.5,
              c: Colors.white.withValues(alpha: inherited ? 0.6 : 0.82),
              w: inherited ? FontWeight.w600 : FontWeight.w500,
              h: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Payment methods strip ─────────────────────────
class _MethodsStrip extends ConsumerWidget {
  const _MethodsStrip();

  Widget _buildChip(String label, String hint, IconData icon, Color color, {String? badge, Color? badgeColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: _pj(12, c: Colors.white, w: FontWeight.w600),
                ),
                if (hint.isNotEmpty) Text(hint, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.45))),
              ],
            ),
          ),
          if (badge != null) ...[const SizedBox(width: 10), SkBadge(label: badge, color: badgeColor ?? _up, icon: LucideIcons.zap)],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Same registry as checkout and the payments backend (see billing_api.dart).
    final methods = ref.watch(paymentMethodsProvider);
    final list = (methods.asData?.value ?? const <BillingMethod>[]).where((m) => m.available).toList();
    return SkGlass(
      radius: 14,
      delay: const Duration(milliseconds: 460),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.wallet, size: 14, color: _redHi),
              const SizedBox(width: 8),
              Text(
                'PAY WITH',
                style: _pj(9.5, c: Colors.white.withValues(alpha: 0.55), ls: 1.3, w: FontWeight.w700),
              ),
              const SizedBox(width: 6),
            ],
          ),
          if (methods.isLoading && list.isEmpty)
            Text('Loading payment methods…', style: _pj(11, c: Colors.white.withValues(alpha: 0.45)))
          else if (list.isEmpty)
            Text('No payment method is available right now.', style: _pj(11, c: Colors.white.withValues(alpha: 0.45)))
          else
            for (final m in list)
              switch (m.id) {
                'instapay' => _buildChip('InstaPay', 'Instant activation', LucideIcons.zap, _gold),
                'bank' => _buildChip('Bank transfer', 'Local EGP transfer', LucideIcons.building2, _cyan),
                _ when m.online => _buildChip(
                  m.provider == 'xpay' ? 'Card & wallets' : m.label,
                  m.provider == 'xpay'
                      ? (m.supports(true) ? 'Secure online payment via XPay · monthly or yearly' : 'Secure online payment via XPay · monthly')
                      : 'Online payment',
                  LucideIcons.creditCard,
                  _redHi,
                  badge: 'Instant',
                ),
                _ => _buildChip(m.label, '', LucideIcons.wallet, Colors.white.withValues(alpha: 0.6)),
              },
        ],
      ),
    );
  }
}

// ───────────────────────── Billing ledger ─────────────────────────
class _BillingSection extends StatelessWidget {
  const _BillingSection({
    required this.payments,
    required this.filter,
    required this.onFilter,
    required this.merchantName,
    required this.code,
    required this.onSubscribe,
  });

  final List<AppPayment> payments;
  final String filter;
  final ValueChanged<String> onFilter;
  final String merchantName;
  final String code;
  final VoidCallback onSubscribe;

  Widget _buildStat(IconData icon, String label, Widget value, Color color, int dMs) {
    return SkGlass(
      radius: 16,
      delay: Duration(milliseconds: dMs),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Row(
        children: [
          SkIconTile(icon: icon, color: color, size: 40),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: value),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _pj(11.5, c: Colors.white.withValues(alpha: 0.58)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty) {
      return SkGlass(
        radius: 16,
        delay: const Duration(milliseconds: 460),
        padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 20),
        child: Column(
          children: [
            const SkPop(
              delay: Duration(milliseconds: 600),
              child: SkIconTile(icon: LucideIcons.fileText, color: _redHi, size: 56, glow: true),
            ),
            const SizedBox(height: 16),
            Text(
              'No payments yet',
              textAlign: TextAlign.center,
              style: _pj(17, c: Colors.white, w: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Your invoices and receipts will appear here after your first payment.',
              textAlign: TextAlign.center,
              style: _pj(12, c: Colors.white.withValues(alpha: 0.52)),
            ),
            const SizedBox(height: 18),
            SkPill(label: 'Choose a plan', trailingIcon: LucideIcons.arrowRight, primary: true, onTap: onSubscribe),
          ],
        ),
      );
    }

    final paid = payments.where((p) => p.isPaid).toList();
    final total = paid.fold<double>(0, (a, p) => a + p.amount);
    final pending = payments.where((p) => p.isPending).length;
    final rejected = payments.where((p) => p.isRejected).length;
    final last = paid.isEmpty ? null : paid.first;

    final list = payments.where((p) {
      switch (filter) {
        case 'paid':
          return p.isPaid;
        case 'pending':
          return p.isPending;
        case 'rejected':
          return p.status == 'rejected' || p.status == 'cancelled';
        default:
          return true;
      }
    }).toList();

    final stats = [
      _buildStat(
        LucideIcons.wallet,
        'Total paid',
        SkCountUp(
          value: total,
          format: (v) => Fmt.egp(v),
          style: _pj(20, c: Colors.white, w: FontWeight.w700, ls: -0.4),
        ),
        _up,
        440,
      ),
      _buildStat(
        LucideIcons.fileText,
        'Payments',
        SkCountUp(
          value: payments.length.toDouble(),
          format: (v) => '${v.round()}',
          style: _pj(20, c: Colors.white, w: FontWeight.w700, ls: -0.4),
        ),
        _gold,
        490,
      ),
      _buildStat(
        LucideIcons.clock,
        'Last payment',
        Text(
          last == null ? '—' : Fmt.date(_dt(last.createdAt)),
          style: _pj(18, c: Colors.white, w: FontWeight.w700, ls: -0.3),
        ),
        _cyan,
        540,
      ),
    ];

    final counts = {'all': payments.length, 'paid': paid.length, 'pending': pending, 'rejected': rejected};
    const labels = {'all': 'All', 'paid': 'Paid', 'pending': 'Pending', 'rejected': 'Failed'};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= 640) {
              return Row(
                children: [
                  for (var i = 0; i < stats.length; i++) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: stats[i])],
                ],
              );
            }
            return Column(
              children: [
                for (var i = 0; i < stats.length; i++) ...[if (i > 0) const SizedBox(height: 10), stats[i]],
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        SkFadeSlide(
          delay: const Duration(milliseconds: 560),
          dy: 8,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: LayoutBuilder(
              builder: (context, c) {
                return SkSegmented<String>(
                  width: math.min(480, c.maxWidth),
                  height: 36,
                  value: filter,
                  onChanged: onFilter,
                  items: [
                    for (final k in const ['all', 'paid', 'pending', 'rejected']) SkSegmentItem(k, labels[k]!, badge: '${counts[k]}'),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: _ease,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero).animate(a),
              child: c,
            ),
          ),
          child: KeyedSubtree(
            key: ValueKey(filter),
            child: list.isEmpty
                ? SkGlass(
                    radius: 14,
                    padding: const EdgeInsets.symmetric(vertical: 26),
                    child: Center(
                      child: Text('No payments in this view.', style: _pj(12, c: Colors.white.withValues(alpha: 0.5))),
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < list.length; i++)
                        _LedgerEntry(key: ValueKey(list[i].id), p: list[i], index: i, last: i == list.length - 1, merchantName: merchantName, code: code),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

/// One ledger row: timeline gutter (status node + connector) + payment card.
class _LedgerEntry extends StatelessWidget {
  const _LedgerEntry({super.key, required this.p, required this.index, required this.last, required this.merchantName, required this.code});
  final AppPayment p;
  final int index;
  final bool last;
  final String merchantName;
  final String code;

  @override
  Widget build(BuildContext context) {
    final info = _payInfo(p.status);
    final delay = Duration(milliseconds: math.min(560 + index * 60, 860));
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 30,
            child: Column(
              children: [
                const SizedBox(height: 22),
                SkPop(
                  delay: delay + const Duration(milliseconds: 120),
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [info.color.withValues(alpha: 0.55), info.color.withValues(alpha: 0.15)],
                      ),
                      boxShadow: [BoxShadow(color: info.color.withValues(alpha: 0.35), blurRadius: 10, spreadRadius: -2)],
                    ),
                    child: Icon(info.icon, size: 11, color: Colors.white),
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.only(top: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [info.color.withValues(alpha: 0.45), Colors.white.withValues(alpha: 0.06)],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _PaymentTile(p: p, index: index, merchantName: merchantName, code: code),
          ),
        ],
      ),
    );
  }
}

class _PaymentTile extends ConsumerStatefulWidget {
  const _PaymentTile({required this.p, required this.index, required this.merchantName, required this.code});
  final AppPayment p;
  final int index;
  final String merchantName;
  final String code;

  @override
  ConsumerState<_PaymentTile> createState() => _PaymentTileState();
}

class _PaymentTileState extends ConsumerState<_PaymentTile> {
  bool _open = false;

  Widget _buildKv(BuildContext context, String k, String v, {bool mono = false, VoidCallback? onCopy}) {
    return SizedBox(
      width: 210,
      child: _Tap(
        radius: 10,
        onTap: onCopy,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkEyebrow(k),
              const SizedBox(height: 4),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      v,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: mono ? _mono(11.5) : _pj(12, c: Colors.white, w: FontWeight.w500),
                    ),
                  ),
                  if (onCopy != null) ...[const SizedBox(width: 6), Icon(LucideIcons.copy, size: 11, color: Colors.white.withValues(alpha: 0.45))],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final info = _payInfo(p.status);
    final def = _planByKey(p.plan);
    final plan = def?.name ?? p.plan;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SkGlass(
        radius: 14,
        tint: _open ? info.color : null,
        delay: Duration(milliseconds: math.min(560 + widget.index * 60, 860)),
        child: Column(
          children: [
            _Tap(
              radius: 14,
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Row(
                  children: [
                    SkIconTile(icon: def?.icon ?? LucideIcons.receipt, color: def?.color ?? info.color, size: 38),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '$plan · ${_periodLabel(p.period)}',
                                style: _pj(14.5, c: Colors.white, w: FontWeight.w700),
                              ),
                              Text(p.invoice, style: _mono(10, c: _gold)),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [if (p.createdAt > 0) '${Fmt.date(_dt(p.createdAt))} · ${_hm(_dt(p.createdAt))}', _methodLabel(p.method)].join('  ·  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _pj(11, c: Colors.white.withValues(alpha: 0.5)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(Fmt.egp(p.amount), style: _mono(13.5, w: FontWeight.w600)),
                        const SizedBox(height: 5),
                        p.isPending
                            ? SkStatusPill(label: info.label, color: info.color, pulse: true)
                            : SkBadge(label: info.label, color: info.color, icon: info.icon),
                      ],
                    ),
                    const SizedBox(width: 8),
                    AnimatedRotation(
                      turns: _open ? 0.25 * (isRtl(context) ? -1 : 1) : 0,
                      duration: _fast,
                      child: Transform.flip(
                        flipX: isRtl(context),
                        child: Icon(LucideIcons.chevronRight, size: 15, color: Colors.white.withValues(alpha: 0.55)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: !_open
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SkPerforation(notch: 16),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 16,
                            runSpacing: 8,
                            children: [
                              _buildKv(context, 'Invoice', p.invoice, mono: true, onCopy: () => _copy(context, 'Invoice number', p.invoice)),
                              _buildKv(context, 'Service period', '${_fmtDate(p.periodStart)} → ${_fmtDate(p.periodEnd)}'),
                              _buildKv(context, 'Method', _methodLabel(p.method)),
                              if (p.reference.isNotEmpty)
                                _buildKv(context, 'Reference', p.reference, mono: true, onCopy: () => _copy(context, 'Reference', p.reference)),
                              if (p.sender.isNotEmpty) _buildKv(context, 'Sender', p.sender),
                              if (p.credit > 0) _buildKv(context, 'Plan credit applied', '- ${Fmt.egp(p.credit)}'),
                              if (p.verifiedAt > 0) _buildKv(context, 'Confirmed', '${Fmt.date(_dt(p.verifiedAt))} · ${_hm(_dt(p.verifiedAt))}'),
                            ],
                          ),
                          if (p.note.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(p.note, style: _pj(11.5, c: p.isRejected ? _down : Colors.white.withValues(alpha: 0.55))),
                          ],
                          if (p.isPending) ...[
                            const SizedBox(height: 10),
                            Text('We are confirming this payment. Your plan is already active in the meantime.', style: _pj(11.5, c: _cyan)),
                          ],
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              SkPill(
                                label: 'Download receipt',
                                icon: LucideIcons.download,
                                primary: true,
                                height: 38,
                                onTap: () => _downloadReceipt(context, p, widget.merchantName, widget.code),
                              ),
                              if (p.isPending)
                                SkPill(
                                  label: 'Cancel request',
                                  icon: LucideIcons.x,
                                  height: 38,
                                  onTap: () async {
                                    try {
                                      await ref.read(subscriptionActionsProvider).cancelPayment(p);
                                      if (context.mounted) {
                                        Toast.show(context, title: 'Request cancelled', message: '${p.invoice} was cancelled and your plan was reverted.');
                                      }
                                    } catch (e) {
                                      if (context.mounted) Toast.show(context, title: 'Could not cancel', message: '$e', tone: StatusTone.warning);
                                    }
                                  },
                                ),
                              if (p.isRejected || p.status == 'cancelled')
                                SkPill(
                                  label: 'Pay again',
                                  icon: LucideIcons.zap,
                                  height: 38,
                                  onTap: () => _openCheckout(context, plan: p.plan, yearly: p.period == 'yearly'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Cancel zone + dialog ─────────────────────────
class _CancelZone extends ConsumerWidget {
  const _CancelZone({required this.sub});
  final AppSubscription sub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cancelling = sub.state == 'cancelling';
    final color = cancelling ? _up : _down;
    return SkGlass(
      radius: 14,
      tint: color,
      delay: const Duration(milliseconds: 600),
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, c) {
          final text = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkIconTile(icon: cancelling ? LucideIcons.rotateCcw : LucideIcons.alertTriangle, color: _gold, size: 40),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cancelling ? 'Cancellation scheduled' : 'Cancel subscription',
                      style: _pj(14, c: Colors.white, w: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      cancelling
                          ? 'Your plan ends on ${_fmtDate(sub.cancelAt)}. Resume any time before then and nothing changes.'
                          : 'You keep full access until ${_fmtDate(sub.periodEnd)}. After that the service code is paused and your data is kept for 90 days.',
                      style: _pj(11.5, c: Colors.white.withValues(alpha: 0.55), w: FontWeight.w400, h: 1.5),
                    ),
                  ],
                ),
              ),
            ],
          );
          final action = cancelling
              ? SkPill(
                  label: 'Resume',
                  icon: LucideIcons.rotateCcw,
                  primary: true,
                  height: 40,
                  onTap: () async {
                    try {
                      await ref.read(subscriptionActionsProvider).resume();
                      if (context.mounted) Toast.show(context, title: 'Subscription resumed', message: 'Your plan will keep going.');
                    } catch (e) {
                      if (context.mounted) Toast.show(context, title: 'Could not resume', message: '$e', tone: StatusTone.warning);
                    }
                  },
                )
              : SkPill(
                  label: 'Cancel subscription',
                  icon: LucideIcons.x,
                  height: 40,
                  tone: _down,
                  onTap: () => _showSheet<void>(context, (_) => _CancelDialog(sub: sub)),
                );
          if (c.maxWidth < 560) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text,
                const SizedBox(height: 14),
                Align(alignment: AlignmentDirectional.centerEnd, child: action),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: 16),
              action,
            ],
          );
        },
      ),
    );
  }
}

class _CancelDialog extends ConsumerStatefulWidget {
  const _CancelDialog({required this.sub});
  final AppSubscription sub;

  @override
  ConsumerState<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends ConsumerState<_CancelDialog> {
  String _reason = '';
  final _confirm = TextEditingController();
  String? _error;

  static const _reasons = ['Too expensive', 'Missing features', 'Switching to another tool', 'Closing my business', 'Just testing', 'Other'];

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  bool get _ok => _confirm.text.trim().toUpperCase() == 'CANCEL';

  Future<void> _submit() async {
    if (!_ok) {
      setState(() => _error = 'Type CANCEL to confirm.');
      return;
    }
    try {
      await ref.read(subscriptionActionsProvider).cancel(widget.sub, reason: _reason);
      if (!mounted) return;
      Toast.show(context, title: 'Cancellation scheduled', message: 'Active until ${_fmtDate(widget.sub.periodEnd)}.', tone: StatusTone.warning);
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not cancel: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final end = _fmtDate(widget.sub.periodEnd);
    final steps = [
      (LucideIcons.zap, 'Service code paused', 'After $end, new customers cannot connect with your code.'),
      (LucideIcons.building2, 'Console locked', 'Your dashboard and tools become unavailable until you subscribe again.'),
      (LucideIcons.fileText, 'Your data is kept for 90 days', 'Customers, vehicles and history stay safe. Come back any time to restore everything.'),
    ];
    return _DialogShell(
      maxWidth: 540,
      tint: _down,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SkIconTile(icon: LucideIcons.alertTriangle, color: _down, size: 44, glow: true),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cancel your subscription?',
                        style: _pj(19, c: Colors.white, w: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text('You keep full access until $end.', style: _pj(12, c: Colors.white.withValues(alpha: 0.55))),
                    ],
                  ),
                ),
                SkIconButton(icon: LucideIcons.x, tooltip: 'Close', onTap: () => Navigator.of(context).pop()),
              ],
            ),
            const SizedBox(height: 22),
            const SkEyebrow('What happens next'),
            const SizedBox(height: 12),
            for (var i = 0; i < steps.length; i++)
              SkFadeSlide(
                delay: Duration(milliseconds: 180 + i * 90),
                dy: 8,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 30,
                        child: Column(
                          children: [
                            SkPop(
                              delay: Duration(milliseconds: 240 + i * 90),
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withValues(alpha: 0.4),
                                  border: Border.all(color: _down.withValues(alpha: 0.35)),
                                ),
                                child: Icon(steps[i].$1, size: 13, color: Colors.white.withValues(alpha: 0.8)),
                              ),
                            ),
                            if (i < steps.length - 1)
                              Expanded(
                                child: Container(width: 1.5, margin: const EdgeInsets.symmetric(vertical: 4), color: Colors.white.withValues(alpha: 0.08)),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(top: 4, bottom: i == steps.length - 1 ? 0 : 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                steps[i].$2,
                                style: _pj(12.5, c: Colors.white, w: FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              Text(steps[i].$3, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52), h: 1.4)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 20),
            const _Label('Why are you leaving? (optional)'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in _reasons)
                  _PickChip(label: r, selected: _reason == r, color: _down, onTap: () => setState(() => _reason = _reason == r ? '' : r)),
              ],
            ),
            const SizedBox(height: 18),
            const _Label('Type CANCEL to confirm'),
            _Field(controller: _confirm, hint: 'CANCEL', icon: LucideIcons.alertTriangle, caps: true, onChanged: (_) => setState(() => _error = null)),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: SkNotice(text: _error!),
                    ),
            ),
            const SizedBox(height: 22),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                SkPill(label: 'Cancel at period end', icon: LucideIcons.x, height: 40, tone: _down, onTap: _ok ? _submit : null),
                SkPill(label: 'Keep my plan', primary: true, height: 40, onTap: () => Navigator.of(context).pop()),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Checkout wizard ─────────────────────────
// ───────────────────────── Checkout ─────────────────────────
class _Quote {
  const _Quote(this.price, this.credit, this.due);
  final double price;
  final double credit;
  final double due;
}

class _CheckoutDialog extends ConsumerStatefulWidget {
  const _CheckoutDialog({required this.initialPlan, required this.initialYearly, required this.host});
  final String? initialPlan;
  final bool initialYearly;
  final BuildContext host;

  @override
  ConsumerState<_CheckoutDialog> createState() => _CheckoutDialogState();
}

class _CheckoutDialogState extends ConsumerState<_CheckoutDialog> {
  int _step = 0;
  bool _fwd = true;
  late String _plan;
  late bool _yearly;
  String _method = 'instapay';
  final _refC = TextEditingController();
  final _senderC = TextEditingController();
  bool _sent = false;
  String _phase = 'form';
  int _proc = 0;
  String? _error;
  AppPayment? _result;
  late final String _note;

  @override
  void initState() {
    super.initState();
    _plan = _planByKey(widget.initialPlan ?? '') != null ? widget.initialPlan! : 'premium';
    _yearly = widget.initialYearly;
    final mid = ref.read(currentMerchantIdProvider);
    const al = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = math.Random();
    final head = mid.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    _note = 'RL-${head.length >= 4 ? head.substring(0, 4) : head.padRight(4, 'X')}-${List.generate(4, (_) => al[rnd.nextInt(al.length)]).join()}';
  }

  @override
  void dispose() {
    _refC.dispose();
    _senderC.dispose();
    super.dispose();
  }

  _Quote _quote(AppSubscription sub) {
    final d = _planByKey(_plan) ?? _plans[1];
    final price = _displayPrice(d, _yearly, ref.watch(xpayYearlyPricesProvider)).toDouble();
    var credit = _creditFor(sub, d);
    if (credit > price) credit = price;
    return _Quote(price, credit, price - credit);
  }

  void _go(int to) {
    setState(() {
      _fwd = to > _step;
      _step = to;
      _error = null;
    });
  }

  void _next(_Quote q) {
    if (_step == 0) {
      _go(q.due <= 0 ? 2 : 1);
    } else if (_step == 1) {
      final methods = ref.read(paymentMethodsProvider).asData?.value ?? const <BillingMethod>[];
      BillingMethod? m;
      for (final x in methods) {
        if (x.id == _method) m = x;
      }
      if (m == null || !m.available) {
        setState(() => _error = 'Choose an available payment method.');
        return;
      }
      if (!m.supports(_yearly)) {
        setState(() => _error = 'Online payments are billed monthly. Switch to monthly billing to pay by card.');
        return;
      }
      if (m.online) {
        // Online payments continue in the branded REVLINE checkout (XPay secure element).
        final router = GoRouter.of(widget.host);
        Navigator.of(context).pop();
        router.go(
          '/app/subscription/checkout?plan=${Uri.encodeQueryComponent(_plan)}&method=${Uri.encodeQueryComponent(m.id)}${_yearly ? '&period=yearly' : ''}',
        );
        return;
      }
      _go(2);
    }
  }

  void _back(_Quote q) {
    if (_step == 2) {
      _go(q.due <= 0 ? 0 : 1);
    } else if (_step == 1) {
      _go(0);
    }
  }

  Future<void> _pay(AppSubscription sub, _Quote q, String merchantName) async {
    final free = q.due <= 0;
    final refKey = _refC.text.trim().replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    if (!free) {
      if (refKey.length < 8) {
        setState(() => _error = 'Enter the transaction reference number from your payment receipt (at least 8 characters).');
        return;
      }
      if (!_sent) {
        setState(() => _error = 'Please confirm that you sent the exact amount.');
        return;
      }
    }

    setState(() {
      _phase = 'processing';
      _proc = 0;
      _error = null;
    });
    final started = DateTime.now();
    var s = 0;
    final timer = Timer.periodic(const Duration(milliseconds: 750), (_) {
      if (mounted && s < 2) setState(() => _proc = ++s);
    });
    try {
      final p = await ref
          .read(subscriptionActionsProvider)
          .submitPayment(
            current: sub,
            merchantName: merchantName,
            plan: _plan,
            period: _yearly ? 'yearly' : 'monthly',
            method: _method,
            amount: q.due,
            credit: q.credit,
            reference: _refC.text,
            sender: _senderC.text,
          );
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      if (elapsed < 2300) await Future.delayed(Duration(milliseconds: 2300 - elapsed));
      timer.cancel();
      if (!mounted) return;
      setState(() {
        _result = p;
        _proc = 3;
        _phase = 'done';
      });
    } catch (e) {
      timer.cancel();
      if (!mounted) return;
      setState(() {
        _phase = 'form';
        _error = e.toString().replaceFirst('Bad state: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  static const _captions = ['Choose plan & billing', "How you'll pay", 'Review and activate'];

  (String, String) _heading(bool free) {
    switch (_step) {
      case 0:
        return ('Choose your plan', 'Pick a plan and billing period. You can switch any time.');
      case 1:
        return ('How would you like to pay?', 'Card payments continue on a secure XPay page.');
      default:
        return free
            ? ('Confirm your new plan', 'Nothing to pay today — your unused time covers it.')
            : ('Send your payment', 'Transfer the exact amount, then enter the reference from your receipt.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final sub = ref.watch(subscriptionInfoProvider).asData?.value ?? const AppSubscription();
    final cfg = ref.watch(billingConfigProvider).asData?.value ?? const AppBillingConfig();
    final merchant = ref.watch(merchantProvider).asData?.value;
    final name = merchant?.name ?? 'Your center';
    final code = merchant?.serviceCode ?? '------';
    final def = _planByKey(_plan) ?? _plans[1];
    final q = _quote(sub);
    final free = q.due <= 0;

    if (_phase == 'processing') {
      return _DialogShell(
        maxWidth: 520,
        tint: def.color,
        child: _Processing(step: _proc, color: def.color),
      );
    }
    if (_phase == 'done' && _result != null) {
      return _DialogShell(
        maxWidth: 560,
        tint: _up,
        child: _Success(
          payment: _result!,
          def: def,
          free: free,
          onReceipt: () => _downloadReceipt(context, _result!, name, code),
          onDone: () => Navigator.of(context).pop(),
        ),
      );
    }

    const labels = ['Plan', 'Payment', 'Confirm'];
    final steps = [for (var i = 0; i < labels.length; i++) SkStep(labels[i], caption: _captions[i])];
    final rtl = isRtl(context);
    final heading = _heading(free);

    final body = AnimatedSize(
      duration: skDur(context, _med),
      curve: _ease,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: skDur(context, const Duration(milliseconds: 360)),
        switchInCurve: _ease,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(alignment: AlignmentDirectional.topStart, children: [...previous, ?current]),
        transitionBuilder: (child, anim) {
          final incoming = child.key == ValueKey<int>(_step);
          final dx = (_fwd ? 0.06 : -0.06) * (incoming ? 1 : -1) * (rtl ? -1 : 1);
          return FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(begin: Offset(dx, 0), end: Offset.zero).animate(anim),
              child: child,
            ),
          );
        },
        child: KeyedSubtree(
          key: ValueKey<int>(_step),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                heading.$1,
                style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5),
              ),
              const SizedBox(height: 4),
              Text(heading.$2, style: _pj(12, c: Colors.white.withValues(alpha: 0.55), h: 1.45)),
              const SizedBox(height: 18),
              _step == 0 ? _stepPlan(sub) : (_step == 1 ? _stepMethod() : _stepPay(cfg, q, free)),
            ],
          ),
        ),
      ),
    );

    final summary = _Summary(def: def, yearly: _yearly, q: q, method: free ? 'credit' : _method, step: _step);

    final error = AnimatedSize(
      duration: _med,
      curve: _ease,
      alignment: Alignment.topCenter,
      child: _error == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 16),
              child: SkNotice(text: _error!),
            ),
    );

    Widget footer(bool narrow) {
      final back = _step > 0
          ? SkPill(label: 'Back', icon: rtl ? LucideIcons.chevronRight : LucideIcons.chevronLeft, height: 44, onTap: () => _back(q))
          : SkPill(label: 'Cancel', height: 44, onTap: () => Navigator.of(context).pop());
      final next = _step < 2
          ? SkPill(label: 'Continue', trailingIcon: LucideIcons.arrowRight, primary: true, height: 44, expand: narrow, onTap: () => _next(q))
          : SkPill(
              label: free ? 'Confirm plan change' : 'I have paid — activate now',
              icon: LucideIcons.check,
              primary: true,
              height: 44,
              expand: narrow,
              onTap: () => _pay(sub, q, name),
            );
      if (narrow) {
        return Row(
          children: [
            back,
            const SizedBox(width: 10),
            Expanded(child: next),
          ],
        );
      }
      return Row(children: [back, const Spacer(), next]);
    }

    final title = sub.isPaidLive ? 'Update your subscription' : 'Activate your subscription';

    return _DialogShell(
      maxWidth: 1000,
      tint: def.color,
      child: LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth >= 820) {
            // The rail's tinted background is a positioned layer so the row
            // needs no IntrinsicHeight (step bodies contain LayoutBuilders,
            // which cannot report intrinsic sizes).
            return Stack(
              children: [
                PositionedDirectional(
                  start: 0,
                  top: 0,
                  bottom: 0,
                  width: 310,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.24),
                      border: BorderDirectional(end: BorderSide(color: Colors.white.withValues(alpha: 0.07))),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Rail: identity, progress, live summary.
                    Container(
                      width: 310,
                      padding: const EdgeInsets.fromLTRB(24, 24, 22, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SkIconTile(icon: LucideIcons.zap, color: def.color, size: 38, glow: true),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  title,
                                  style: _pj(15.5, c: Colors.white, w: FontWeight.w700, ls: -0.2),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text('Live in under a minute · cancel any time', style: _pj(11, c: Colors.white.withValues(alpha: 0.5))),
                          const SizedBox(height: 26),
                          SkRailStepper(steps: steps, current: _step, skipped: free ? 1 : -1, onStepTap: (i) => _go(i)),
                          const SizedBox(height: 26),
                          summary,
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(28, 20, 24, 22),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 520),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        tr('Step {0} of {1}').replaceAll('{0}', '${_step + 1}').replaceAll('{1}', '3'),
                                        style: _mono(10.5, c: _redHi, w: FontWeight.w600, ls: 1),
                                      ),
                                      const Spacer(),
                                      SkIconButton(icon: LucideIcons.x, tooltip: 'Close', onTap: () => Navigator.of(context).pop()),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  body,
                                  error,
                                ],
                              ),
                              Padding(padding: const EdgeInsets.only(top: 22), child: footer(false)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SkIconTile(icon: LucideIcons.zap, color: def.color, size: 36, glow: true),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: _pj(16, c: Colors.white, w: FontWeight.w700, ls: -0.2),
                          ),
                          Text('Live in under a minute · cancel any time', style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5))),
                        ],
                      ),
                    ),
                    SkIconButton(icon: LucideIcons.x, tooltip: 'Close', onTap: () => Navigator.of(context).pop()),
                  ],
                ),
                const SizedBox(height: 18),
                SkStepper(steps: steps, current: _step, skipped: free ? 1 : -1, compact: true),
                const SizedBox(height: 18),
                body,
                error,
                const SizedBox(height: 18),
                summary,
                const SizedBox(height: 18),
                footer(true),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _stepPlan(AppSubscription sub) {
    final extending = sub.isPaidLive && sub.plan == _plan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PeriodSwitch(yearly: _yearly, onChanged: (v) => setState(() => _yearly = v)),
        const SizedBox(height: 16),
        for (var i = 0; i < _plans.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SkFadeSlide(
              delay: Duration(milliseconds: 60 + i * 60),
              dy: 8,
              child: _PlanPick(
                def: _plans[i],
                yearly: _yearly,
                selected: _plan == _plans[i].key,
                current: sub.isPaidLive && sub.plan == _plans[i].key,
                onTap: () => setState(() => _plan = _plans[i].key),
              ),
            ),
          ),
        if (extending)
          _Hint(icon: LucideIcons.calendarPlus, text: 'Same plan: the new period is added on top of your current one (until ${_fmtDate(sub.periodEnd)}).')
        else if (sub.isPaidLive)
          const _Hint(icon: LucideIcons.rotateCcw, text: 'Switching plans credits the unused time from your current plan automatically.'),
      ],
    );
  }

  Widget _stepMethod() {
    final async = ref.watch(paymentMethodsProvider);
    final methods = async.asData?.value ?? const <BillingMethod>[];
    final cards = <Widget>[];
    for (final m in methods) {
      final periodOk = m.supports(_yearly);
      final usable = m.available && periodOk;
      final (icon, color, title, text, tag) = switch (m.id) {
        'instapay' => (
          LucideIcons.zap,
          _gold,
          'InstaPay',
          m.available ? 'Send from your InstaPay app in seconds. Your plan activates instantly.' : 'Currently unavailable.',
          m.available ? 'Recommended' : null,
        ),
        'bank' => (
          LucideIcons.building2,
          _cyan,
          'Bank transfer',
          m.available ? 'Transfer from any Egyptian bank account. Your plan activates instantly.' : 'Currently unavailable.',
          null,
        ),
        _ => (
          LucideIcons.creditCard,
          _redHi,
          m.provider == 'xpay' ? 'Card & wallets' : m.label,
          !m.available
              ? 'Currently unavailable.'
              : !periodOk
              ? 'Online payments are billed monthly. Switch to monthly billing to pay by card.'
              : 'Pay securely with your card or wallet through XPay. Your plan activates as soon as the payment is confirmed.',
          usable ? 'Instant' : null,
        ),
      };
      if (cards.isNotEmpty) cards.add(const SizedBox(height: 10));
      cards.add(
        SkFadeSlide(
          delay: Duration(milliseconds: 60 + cards.length * 30),
          dy: 8,
          child: _MethodCard(
            icon: icon,
            color: usable ? color : Colors.white.withValues(alpha: 0.5),
            title: title,
            text: text,
            tag: tag,
            online: m.online,
            selected: _method == m.id && usable,
            disabled: !usable,
            onTap: () => setState(() {
              if (usable) {
                _method = m.id;
                _error = null;
              } else {
                _error = !m.available
                    ? 'This payment method is not available right now.'
                    : 'Online payments are billed monthly. Switch to monthly billing to pay by card.';
              }
            }),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (async.isLoading && methods.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Row(
              children: [
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: _redHi)),
                const SizedBox(width: 10),
                Text('Loading payment methods…', style: _pj(12, c: Colors.white.withValues(alpha: 0.5))),
              ],
            ),
          )
        else if (methods.isEmpty)
          Text('No payment method is available right now.', style: _pj(12, c: Colors.white.withValues(alpha: 0.5)))
        else
          ...cards,
      ],
    );
  }

  Widget _stepPay(AppBillingConfig cfg, _Quote q, bool free) {
    if (free) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: _up.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _up.withValues(alpha: 0.30)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SkIconTile(icon: LucideIcons.checkCircle2, color: _up, size: 40),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nothing to pay today',
                    style: _pj(16, c: Colors.white, w: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Your unused time (${Fmt.egp(q.credit)}) covers this plan. Confirm to switch right away.',
                    style: _pj(12, c: Colors.white.withValues(alpha: 0.68), h: 1.45),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final instapay = _method == 'instapay';
    final accent = instapay ? _gold : _cyan;
    final dest = instapay
        ? [
            _CopyRow(label: 'Send to (InstaPay address)', value: cfg.instapayAddress, mono: true, accent: _gold),
            _CopyRow(label: 'Account name', value: cfg.instapayName),
          ]
        : [
            _CopyRow(label: 'Bank', value: cfg.bankName),
            _CopyRow(label: 'Account name', value: cfg.bankAccountName),
            _CopyRow(label: 'Account / IBAN', value: cfg.bankAccount, mono: true, accent: _cyan),
          ];

    final instructions = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...dest,
        _CopyRow(label: 'Exact amount', value: q.due.toStringAsFixed(q.due == q.due.roundToDouble() ? 0 : 2), mono: true, suffix: 'EGP', accent: _up),
        _CopyRow(label: 'Payment note (so we can match it)', value: _note, mono: true, accent: _gold),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: 0.3)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [accent.withValues(alpha: 0.11), Colors.black.withValues(alpha: 0.42)],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(instapay ? LucideIcons.zap : LucideIcons.building2, size: 15, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      instapay ? 'InstaPay' : 'Bank transfer',
                      style: _pj(13, c: Colors.white, w: FontWeight.w700),
                    ),
                  ),
                  Text('Tap any line to copy', style: _pj(10.5, c: Colors.white.withValues(alpha: 0.45))),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, c) {
                  final qr = instapay && cfg.instapayAddress.trim().isNotEmpty
                      ? Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                          child: QrImageView(
                            data: cfg.instapayAddress,
                            size: 112,
                            backgroundColor: Colors.white,
                            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: _ink),
                            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: _ink),
                          ),
                        )
                      : null;
                  if (qr != null && c.maxWidth >= 480) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: instructions),
                        const SizedBox(width: 16),
                        qr,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      instructions,
                      if (qr != null) ...[const SizedBox(height: 12), Center(child: qr)],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        if (!cfg.configured) ...[
          const SizedBox(height: 10),
          Text('Demo payment details: set platform/billing in your database to show your real InstaPay and bank details.', style: _pj(10.5, c: _gold, h: 1.4)),
        ],
        const SizedBox(height: 18),
        const _Label('Transaction reference number *'),
        _Field(
          controller: _refC,
          hint: 'From your InstaPay / bank receipt',
          icon: LucideIcons.hash,
          caps: true,
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: 12),
        const _Label('Sender name or InstaPay address (optional)'),
        _Field(controller: _senderC, hint: 'Who sent the payment?', icon: LucideIcons.user),
        const SizedBox(height: 14),
        _SwitchRow(
          icon: LucideIcons.checkCircle2,
          title: 'I sent exactly ${Fmt.egp(q.due)}',
          subtitle: 'Include the payment note so we can match it quickly',
          color: _up,
          value: _sent,
          onChanged: (v) => setState(() {
            _sent = v;
            _error = null;
          }),
        ),
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 13, color: Colors.white.withValues(alpha: 0.45)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52), h: 1.4)),
          ),
        ],
      ),
    );
  }
}

/// Selectable card with a radio indicator (plan / payment method pickers).
class _SelectCard extends StatefulWidget {
  const _SelectCard({required this.color, required this.selected, required this.onTap, required this.child, this.disabled = false});
  final Color color;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_SelectCard> createState() => _SelectCardState();
}

class _SelectCardState extends State<_SelectCard> {
  bool _hl = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.color;
    final sel = widget.selected;
    return Semantics(
      button: true,
      selected: sel,
      enabled: !widget.disabled,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hl = v),
        onShowFocusHighlight: (v) => setState(() => _hl = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedOpacity(
            duration: _fast,
            opacity: widget.disabled ? 0.55 : 1,
            child: AnimatedContainer(
              duration: _med,
              curve: _ease,
              transform: Matrix4.translationValues(0, _hl && !sel ? -1.5 : 0, 0),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: sel
                      ? [c.withValues(alpha: 0.18), Colors.black.withValues(alpha: 0.38)]
                      : [Colors.white.withValues(alpha: _hl ? 0.06 : 0.03), Colors.black.withValues(alpha: 0.38)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: sel ? c : Colors.white.withValues(alpha: _hl ? 0.16 : 0.08),
                  width: sel ? 1.5 : 1,
                ),
                boxShadow: [BoxShadow(color: c.withValues(alpha: sel ? 0.20 : 0), blurRadius: 24, spreadRadius: -4)],
              ),
              child: Row(
                children: [
                  Expanded(child: widget.child),
                  const SizedBox(width: 12),
                  AnimatedContainer(
                    duration: _med,
                    curve: _ease,
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: sel ? c : Colors.transparent,
                      border: Border.all(color: sel ? c : Colors.white.withValues(alpha: 0.24), width: 1.5),
                    ),
                    child: AnimatedScale(
                      scale: sel ? 1 : 0,
                      duration: _med,
                      curve: Curves.easeOutBack,
                      child: const Icon(LucideIcons.check, size: 13, color: _ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanPick extends ConsumerWidget {
  const _PlanPick({required this.def, required this.yearly, required this.selected, required this.current, required this.onTap});
  final _PlanDef def;
  final bool yearly;
  final bool selected;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final price = _displayPrice(def, yearly, ref.watch(xpayYearlyPricesProvider));
    return _SelectCard(
      color: def.color,
      selected: selected,
      onTap: onTap,
      child: Row(
        children: [
          SkIconTile(icon: def.icon, color: def.color, size: 40),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      def.name,
                      style: _pj(15.5, c: Colors.white, w: FontWeight.w700),
                    ),
                    if (current) const SkBadge(label: 'Current', color: _up, icon: LucideIcons.check),
                    if (def.popular && !current) SkBadge(label: 'Popular', color: def.color, icon: LucideIcons.star),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  def.tagline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _pj(11, c: Colors.white.withValues(alpha: 0.5)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SkRoll(
                value: '$price',
                child: Text(Fmt.egp(price.toDouble()), style: _mono(14, w: FontWeight.w600)),
              ),
              Text(yearly ? 'per year' : 'per month', style: _pj(10, c: Colors.white.withValues(alpha: 0.48))),
            ],
          ),
        ],
      ),
    );
  }
}

class _MethodCard extends StatelessWidget {
  const _MethodCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
    required this.selected,
    required this.onTap,
    this.tag,
    this.disabled = false,
    this.online = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final String? tag;
  final bool selected;
  final bool disabled;
  final bool online;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _SelectCard(
      color: color,
      selected: selected,
      disabled: disabled,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkIconTile(icon: icon, color: color, size: 42),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: _pj(15, c: Colors.white, w: FontWeight.w700),
                    ),
                    if (tag != null)
                      SkBadge(label: tag!, color: disabled ? Colors.white.withValues(alpha: 0.5) : _up, icon: disabled ? LucideIcons.clock : LucideIcons.check),
                    if (online && !disabled) SkBadge(label: 'Secure page', color: Colors.white.withValues(alpha: 0.6), icon: LucideIcons.lock),
                  ],
                ),
                const SizedBox(height: 4),
                Text(text, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52), h: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CopyRow extends StatefulWidget {
  const _CopyRow({required this.label, required this.value, this.mono = false, this.suffix, this.accent});
  final String label;
  final String value;
  final bool mono;
  final String? suffix;
  final Color? accent;

  @override
  State<_CopyRow> createState() => _CopyRowState();
}

class _CopyRowState extends State<_CopyRow> {
  bool _copied = false;
  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _onCopy() async {
    await _copy(context, widget.label, widget.value);
    if (!mounted || widget.value.trim().isEmpty) return;
    setState(() => _copied = true);
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _Tap(
        radius: 12,
        onTap: _onCopy,
        child: AnimatedContainer(
          duration: _med,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.40),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _copied ? _up.withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _pj(8.5, c: Colors.white.withValues(alpha: 0.45), w: FontWeight.w600, ls: 1),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            widget.value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: widget.mono ? _mono(14, c: widget.accent ?? Colors.white, w: FontWeight.w600) : _pj(13, c: Colors.white, w: FontWeight.w600),
                          ),
                        ),
                        if (widget.suffix != null) ...[
                          const SizedBox(width: 6),
                          Text(widget.suffix!, style: _mono(10, c: Colors.white.withValues(alpha: 0.5))),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedSwitcher(
                duration: _fast,
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: _copied
                    ? const Icon(LucideIcons.check, key: ValueKey('ok'), size: 14, color: _up)
                    : Icon(LucideIcons.copy, key: const ValueKey('cp'), size: 14, color: Colors.white.withValues(alpha: 0.5)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live order summary styled as a ticket stub.
class _Summary extends StatelessWidget {
  const _Summary({required this.def, required this.yearly, required this.q, required this.method, required this.step});
  final _PlanDef def;
  final bool yearly;
  final _Quote q;
  final String method;
  final int step;

  Widget _buildLine(String k, String v, {Color? c}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        children: [
          Expanded(
            child: Text(k, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52))),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              v,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: _pj(11.5, c: c ?? Colors.white, w: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: def.color.withValues(alpha: 0.30)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [def.color.withValues(alpha: 0.12), Colors.black.withValues(alpha: 0.45)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ORDER SUMMARY',
            style: _pj(9.5, c: Colors.white.withValues(alpha: 0.48), ls: 1.2, w: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SkIconTile(icon: def.icon, color: def.color, size: 34),
              const SizedBox(width: 11),
              Expanded(
                child: SkRoll(
                  value: '${def.key}|$yearly',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${def.name} plan',
                        style: _pj(14.5, c: Colors.white, w: FontWeight.w700),
                      ),
                      Text(_periodLabel(yearly ? 'yearly' : 'monthly'), style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5))),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildLine('Plan price', Fmt.egp(q.price)),
          if (yearly) _buildLine('Subscription period', '12 months'),
          if (yearly && def.monthly * 12 - q.price == def.monthly * 2)
            _buildLine('Yearly saving', '2 months free', c: _up)
          else if (yearly && def.monthly * 12 - q.price > 0)
            _buildLine('Yearly saving', Fmt.egp(def.monthly * 12 - q.price), c: _up),
          if (q.credit > 0) _buildLine('Unused time credit', '- ${Fmt.egp(q.credit)}', c: _up),
          if (step >= 1 && q.due > 0) _buildLine('Payment method', _methodLabel(method)),
          const SkPerforation(notch: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  'DUE TODAY',
                  style: _pj(9.5, c: Colors.white.withValues(alpha: 0.48), ls: 1.2, w: FontWeight.w600),
                ),
              ),
              SkCountUp(
                key: ValueKey(q.due),
                value: q.due,
                duration: const Duration(milliseconds: 700),
                format: (v) => Fmt.egp(v),
                style: _mono(20, c: def.color, w: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(LucideIcons.zap, size: 12, color: _up),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Your plan activates the moment you confirm. We verify the transfer in the background.',
                  style: _pj(10.5, c: Colors.white.withValues(alpha: 0.52), h: 1.45),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Processing extends StatelessWidget {
  const _Processing({required this.step, required this.color});
  final int step;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const items = ['Checking your reference number', 'Securing your payment', 'Activating your plan'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 34, 28, 30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Orbit(progress: (step + 0.5) / items.length, color: color),
          const SizedBox(height: 22),
          Text(
            'Setting things up…',
            style: _pj(20, c: Colors.white, w: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text('This only takes a moment.', style: _pj(12, c: Colors.white.withValues(alpha: 0.55))),
          const SizedBox(height: 24),
          for (var i = 0; i < items.length; i++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 26,
                    child: Column(
                      children: [
                        AnimatedSwitcher(
                          duration: _med,
                          transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                          child: i < step
                              ? const SkStepNode(key: ValueKey('d'), index: 0, done: true, current: false, size: 24)
                              : (i == step
                                    ? const SizedBox(
                                        key: ValueKey('s'),
                                        width: 24,
                                        height: 24,
                                        child: Padding(
                                          padding: EdgeInsets.all(3),
                                          child: CircularProgressIndicator(strokeWidth: 2, color: _redHi),
                                        ),
                                      )
                                    : SkStepNode(key: const ValueKey('p'), index: i, done: false, current: false, size: 24)),
                        ),
                        if (i < items.length - 1)
                          Expanded(
                            child: Container(
                              width: 1.5,
                              margin: const EdgeInsets.symmetric(vertical: 3),
                              color: i < step ? _redHi.withValues(alpha: 0.6) : Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: 3, bottom: i == items.length - 1 ? 0 : 14),
                      child: AnimatedDefaultTextStyle(
                        duration: _fast,
                        style: _pj(13, c: i <= step ? Colors.white : Colors.white.withValues(alpha: 0.4), w: i == step ? FontWeight.w600 : FontWeight.w400),
                        child: Text(items[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Orbit extends StatefulWidget {
  const _Orbit({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  State<_Orbit> createState() => _OrbitState();
}

class _OrbitState extends State<_Orbit> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!skReduced(context) && !_c.isAnimating) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: widget.progress.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 600),
      curve: _ease,
      builder: (context, p, _) => SizedBox(
        width: 96,
        height: 96,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(
            painter: _OrbitPainter(progress: p, spin: _c.value, color: widget.color),
            child: const Center(child: Icon(LucideIcons.shieldCheck, size: 26, color: Colors.white)),
          ),
        ),
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter({required this.progress, required this.spin, required this.color});
  final double progress;
  final double spin;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 6;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.white.withValues(alpha: 0.08),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(colors: [_red.withValues(alpha: 0.5), _redHi, color], transform: const GradientRotation(-math.pi / 2)).createShader(rect),
    );
    final a = spin * 2 * math.pi - math.pi / 2;
    final o = c + Offset(math.cos(a) * (r + 1), math.sin(a) * (r + 1));
    canvas.drawCircle(o, 4, Paint()..color = _redHi);
    canvas.drawCircle(
      o,
      9,
      Paint()
        ..color = _redHi.withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter o) => o.progress != progress || o.spin != spin || o.color != color;
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 4;
    final circleP = (t / 0.6).clamp(0.0, 1.0);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * circleP, false, stroke);
    final checkP = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
    if (checkP > 0) {
      final path = Path()
        ..moveTo(size.width * 0.29, size.height * 0.52)
        ..lineTo(size.width * 0.45, size.height * 0.68)
        ..lineTo(size.width * 0.73, size.height * 0.36);
      final m = path.computeMetrics().first;
      canvas.drawPath(m.extractPath(0, m.length * checkP), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _CheckPainter old) => old.t != t || old.color != color;
}

class _Success extends StatelessWidget {
  const _Success({required this.payment, required this.def, required this.free, required this.onReceipt, required this.onDone});

  final AppPayment payment;
  final _PlanDef def;
  final bool free;
  final VoidCallback onReceipt;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 30, 26, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: skReduced(context) ? 1 : 0, end: 1),
            duration: const Duration(milliseconds: 1200),
            curve: Curves.easeInOutCubic,
            builder: (_, t, _) => Container(
              width: 96,
              height: 96,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _up.withValues(alpha: 0.10 * t),
                boxShadow: [BoxShadow(color: _up.withValues(alpha: 0.28 * t), blurRadius: 40)],
              ),
              child: CustomPaint(painter: _CheckPainter(t, _up)),
            ),
          ),
          const SizedBox(height: 18),
          SkFadeSlide(
            delay: const Duration(milliseconds: 500),
            dy: 10,
            child: Text(
              "You're subscribed!",
              textAlign: TextAlign.center,
              style: _pj(26, c: Colors.white, w: FontWeight.w700, ls: -0.6),
            ),
          ),
          const SizedBox(height: 6),
          SkFadeSlide(
            delay: const Duration(milliseconds: 600),
            dy: 10,
            child: Text(
              '${def.name} is active until ${_fmtDate(payment.periodEnd)}.',
              textAlign: TextAlign.center,
              style: _pj(13, c: Colors.white.withValues(alpha: 0.68)),
            ),
          ),
          const SizedBox(height: 18),
          SkFadeSlide(
            delay: const Duration(milliseconds: 700),
            dy: 10,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      SkIconTile(icon: def.icon, color: def.color, size: 32),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${def.name} plan',
                          style: _pj(13.5, c: Colors.white, w: FontWeight.w700),
                        ),
                      ),
                      SkBadge(label: free ? 'Paid' : 'Verifying', color: free ? _up : _cyan, icon: free ? LucideIcons.check : LucideIcons.clock),
                    ],
                  ),
                  const SkPerforation(notch: 16),
                  SkKv(label: 'Invoice', value: payment.invoice, mono: true, valueColor: _gold),
                  SkKv(label: 'Amount', value: Fmt.egp(payment.amount), mono: true),
                ],
              ),
            ),
          ),
          if (!free) ...[
            const SizedBox(height: 12),
            SkFadeSlide(
              delay: const Duration(milliseconds: 800),
              dy: 10,
              child: Text(
                'We are confirming your transfer. You can use everything right now — no waiting.',
                textAlign: TextAlign.center,
                style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52), h: 1.45),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              SkPill(label: 'Download receipt', icon: LucideIcons.download, height: 42, onTap: onReceipt),
              SkPill(label: 'Done', icon: LucideIcons.check, primary: true, height: 42, onTap: onDone),
            ],
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Shared UI ─────────────────────────
class _DialogShell extends StatelessWidget {
  const _DialogShell({required this.child, required this.maxWidth, this.tint});
  final Widget child;
  final double maxWidth;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final small = mq.size.width < 560;
    return AnimatedPadding(
      duration: _fast,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(small ? 10 : 16, small ? 14 : 24, small ? 10 : 16, (small ? 14 : 24) + mq.viewInsets.bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          // showGeneralDialog routes have no Material ancestor: without this,
          // Text shows the yellow underline and TextField throws.
          child: Material(
            type: MaterialType.transparency,
            textStyle: GoogleFonts.plusJakartaSans(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500, decoration: TextDecoration.none),
            child: SkGlass(
              radius: 20,
              tint: tint,
              blur: 32,
              dy: 18,
              child: SingleChildScrollView(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tap extends StatelessWidget {
  const _Tap({required this.child, this.onTap, this.radius = 12});
  final Widget child;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        hoverColor: Colors.white.withValues(alpha: 0.03),
        focusColor: Colors.white.withValues(alpha: 0.06),
        splashColor: Colors.white.withValues(alpha: 0.06),
        highlightColor: Colors.transparent,
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text.toUpperCase(),
      style: _pj(9.5, c: Colors.white.withValues(alpha: 0.5), ls: 1.1, w: FontWeight.w700),
    ),
  );
}

OutlineInputBorder _ob(Color c, [double w = 1]) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(13),
  borderSide: BorderSide(color: c, width: w),
);

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.hint, this.icon, this.caps = false, this.onChanged});
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final bool caps;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textCapitalization: caps ? TextCapitalization.characters : TextCapitalization.none,
      cursorColor: _redHi,
      style: _pj(13, c: Colors.white),
      decoration: InputDecoration(
        isDense: true,
        hintText: tr(hint),
        hintStyle: _pj(13, c: Colors.white.withValues(alpha: 0.36)),
        prefixIcon: icon == null ? null : Icon(icon, size: 16, color: Colors.white.withValues(alpha: 0.5)),
        prefixIconConstraints: const BoxConstraints(minWidth: 42),
        filled: true,
        fillColor: Colors.black.withValues(alpha: 0.42),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: _ob(Colors.white.withValues(alpha: 0.09)),
        enabledBorder: _ob(Colors.white.withValues(alpha: 0.09)),
        focusedBorder: _ob(_redHi.withValues(alpha: 0.75), 1.4),
      ),
    );
  }
}

class _PickChip extends StatelessWidget {
  const _PickChip({required this.label, required this.selected, required this.onTap, this.color});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? _redHi;
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      decoration: BoxDecoration(
        color: selected ? c.withValues(alpha: 0.18) : Colors.black.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? c.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.08)),
      ),
      child: _Tap(
        radius: 20,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSize(
                duration: _fast,
                child: selected
                    ? Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Icon(LucideIcons.check, size: 11, color: c),
                      )
                    : const SizedBox.shrink(),
              ),
              Text(
                label,
                style: _pj(11.5, c: selected ? Colors.white : Colors.white.withValues(alpha: 0.68), w: selected ? FontWeight.w600 : FontWeight.w400),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.icon, required this.title, required this.subtitle, required this.color, required this.value, required this.onChanged});

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      child: AnimatedContainer(
        duration: _fast,
        curve: _ease,
        decoration: BoxDecoration(
          color: value ? color.withValues(alpha: 0.12) : Colors.black.withValues(alpha: 0.38),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: value ? color.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.08)),
        ),
        child: _Tap(
          radius: 14,
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Icon(icon, size: 15, color: value ? color : Colors.white.withValues(alpha: 0.5)),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: _pj(12.5, c: Colors.white, w: FontWeight.w600),
                      ),
                      Text(subtitle, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5))),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                AnimatedContainer(
                  duration: _med,
                  curve: _ease,
                  width: 48,
                  height: 27,
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    color: value ? null : Colors.white.withValues(alpha: 0.14),
                    gradient: value ? const LinearGradient(colors: [Color(0xFFC4153F), Color(0xFF8A0F2C)]) : null,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: AnimatedAlign(
                    duration: _med,
                    curve: Curves.easeOutBack,
                    alignment: value ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 4)],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return SkGlass(
      radius: 16,
      tint: _down,
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkIconTile(icon: LucideIcons.wifiOff, color: _down, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Text('Could not load your subscription.\n$message', style: _pj(12.5, c: _down, h: 1.5)),
          ),
        ],
      ),
    );
  }
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _buildBox(double h, double t) {
    return Container(
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        gradient: LinearGradient(
          begin: Alignment(-1.5 + 3 * t, 0),
          end: Alignment(-0.5 + 3 * t, 0),
          colors: [Colors.black.withValues(alpha: 0.45), Colors.white.withValues(alpha: 0.06), Colors.black.withValues(alpha: 0.45)],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = skReduced(context) ? 0.5 : _c.value;
        return LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= 900;
            return Column(
              children: [
                if (wide)
                  Row(
                    children: [
                      Expanded(flex: 62, child: _buildBox(300, t)),
                      const SizedBox(width: 16),
                      Expanded(flex: 38, child: _buildBox(300, t)),
                    ],
                  )
                else
                  _buildBox(300, t),
                const SizedBox(height: 40),
                if (wide)
                  Row(
                    children: [
                      SizedBox(
                        width: 340,
                        child: Column(children: [_buildBox(96, t), const SizedBox(height: 12), _buildBox(96, t), const SizedBox(height: 12), _buildBox(96, t)]),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: _buildBox(312, t)),
                    ],
                  )
                else
                  _buildBox(360, t),
              ],
            );
          },
        );
      },
    );
  }
}
