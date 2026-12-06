// lib/features/subscription/subscription_page.dart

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
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';
import 'billing/billing_api.dart';

// ───────────────────────── Tokens ─────────────────────────
const _kBgAsset = 'assets/images/admin_bg_revline.png';

const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 320);

const _red = Color(0xFFE0123F);
const _redHi = Color(0xFFFF2E5F);
const _wine = Color(0xFF0A0508);
const _fillRedTop = Color(0xD85E0C26);
const _fillRedBot = Color(0xEB2A0613);
const _glassDarkTop = Color(0xC412080D);
const _glassDarkBot = Color(0xD80A0508);
const _up = Color(0xFF34D17A);
const _down = Color(0xFFFF3B62);
const _gold = Color(0xFFF2C46C);
const _cyan = Color(0xFF56C8FF);
const _plasma = Color(0xFFC06BFF);

const _ink = Color(0xFF0A0508);
const _trialMs = 3 * 24 * 60 * 60 * 1000;

TextStyle _pj(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) =>
    GoogleFonts.plusJakartaSans(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls, height: h);

TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls);

Color _fade(Color c, double k) => c.withValues(alpha: math.min(1.0, math.max(0.0, c.a * k)));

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
    features: [
      '1 branch',
      'Unlimited customers',
      'Basic custom appearance (logo)',
      'Standard reports & exports',
      'Email support · 48h response',
    ],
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
    features: [
      'Everything in Standard',
      'Up to 2 branches',
      'Unlimited customers',
      'Full custom appearance (logo, colors)',
      'Priority support · 24h response',
    ],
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
    downloadTextFile(
      fileName: 'revline_receipt_${p.invoice}.html',
      content: _receiptHtml(p, merchant, code),
      mimeType: 'text/html;charset=utf-8',
    );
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
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.65),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: _ease, reverseCurve: Curves.easeInCubic);
      final pop = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10 * fade.value, sigmaY: 10 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(move),
              child: ScaleTransition(scale: Tween<double>(begin: 0.94, end: 1).animate(pop), child: child),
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

    final primaryLabel = sub == null
        ? 'Subscribe'
        : (sub.isPaidLive ? 'Change plan' : (sub.state == 'trial' ? 'Subscribe now' : 'Reactivate'));

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: _PageBackdrop()),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              _TopBar(
                primaryLabel: primaryLabel,
                onExport: () => _exportStatement(context, payments),
                onPrimary: () => _scrollTo(_plansKey),
              ),
              const SizedBox(height: 22),
              const _Title(),
              const SizedBox(height: 24),
              if (sub == null)
                (subAsync.hasError ? _ErrorBox(message: '${subAsync.error}') : const _Skeleton())
              else ...[
                ..._banners(context, sub, payments),
                _HeroRow(
                  sub: sub,
                  merchantName: name,
                  code: code,
                  onPlans: () => _scrollTo(_plansKey),
                ),
                const SizedBox(height: 24),
                Column(
                  key: _plansKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SectionHead(
                      title: sub.isPaidLive ? 'Plans' : 'Pick a plan and go live today',
                      subtitle: 'No contracts. Switch or cancel any time — unused time is credited.',
                      delay: const Duration(milliseconds: 220),
                      trailing: _PeriodToggle(yearly: _yearly, onChanged: (v) => setState(() => _yearly = v)),
                    ),
                    const SizedBox(height: 14),
                    _PlansGrid(sub: sub, yearly: _yearly),
                  ],
                ),
                const SizedBox(height: 16),
                const _MethodsStrip(),
                const SizedBox(height: 24),
                Column(
                  key: _billingKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SectionHead(
                      title: 'Billing history',
                      subtitle: 'Every payment, with downloadable receipts.',
                      delay: const Duration(milliseconds: 420),
                      trailing: payments.isEmpty
                          ? null
                          : _ActionPill(
                        label: 'Export CSV',
                        icon: LucideIcons.download,
                        height: 38,
                        onTap: () => _exportStatement(context, payments),
                      ),
                    ),
                    const SizedBox(height: 14),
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
                  const SizedBox(height: 18),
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
      items.add(_Banner(
        icon: LucideIcons.clock,
        color: _cyan,
        title: 'Payment under review',
        text:
        'Your ${plan?.name ?? 'plan'} is already active. We are confirming your ${_methodLabel(linked?.method ?? '')} payment${linked != null && linked.reference.isNotEmpty ? ' (${linked.reference})' : ''}.',
      ));
    }
    if (st == 'cancelling') {
      items.add(_Banner(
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
      ));
    }
    if (st == 'active' && daysLeft <= 7 && daysLeft >= 0) {
      items.add(_Banner(
        icon: LucideIcons.alertTriangle,
        color: _gold,
        title: daysLeft <= 1 ? 'Your plan ends today' : 'Your plan ends in $daysLeft days',
        text: 'Renew now so your service code and console never pause.',
        actionLabel: 'Renew',
        onAction: () => _openCheckout(context, plan: sub.plan, yearly: sub.period == 'yearly'),
      ));
    }
    if (st == 'trial' && sub.trialEnd > 0) {
      final left = ((sub.trialEnd - _now()) / 86400000).ceil();
      if (left <= 1) {
        items.add(_Banner(
          icon: LucideIcons.clock,
          color: _gold,
          title: 'Your trial ends soon',
          text: 'Subscribe before it ends to keep your customers, vehicles and data connected.',
          actionLabel: 'Subscribe',
          onAction: () => _openCheckout(context, plan: 'premium'),
        ));
      }
    }
    if (st == 'trial_expired' || st == 'expired') {
      items.add(_Banner(
        icon: LucideIcons.xCircle,
        color: _down,
        title: st == 'expired' ? 'Your subscription has expired' : 'Your free trial has ended',
        text: 'Your console is locked and your service code is paused. Subscribe to unlock everything instantly — your data is safe.',
        actionLabel: 'Subscribe',
        onAction: () => _openCheckout(context, plan: sub.isTrial ? 'premium' : sub.plan),
      ));
    }
    if (payments.isNotEmpty && payments.first.isRejected && !sub.provisional) {
      final p = payments.first;
      items.add(_Banner(
        icon: LucideIcons.xCircle,
        color: _down,
        title: 'Your last payment was rejected',
        text: p.note.isEmpty ? '${p.invoice} could not be confirmed. Please try again or contact support.' : '${p.invoice}: ${p.note}',
        actionLabel: 'Pay again',
        onAction: () => _openCheckout(context, plan: p.plan, yearly: p.period == 'yearly'),
      ));
    }

    return [
      for (var i = 0; i < items.length; i++) ...[
        _Glass(
          radius: 22,
          tint: items[i].color,
          delay: Duration(milliseconds: 80 + i * 60),
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          child: items[i],
        ),
        const SizedBox(height: 12),
      ],
    ];
  }
}

// ───────────────────────── Backdrop (Static) ─────────────────────────
class _PageBackdrop extends StatelessWidget {
  const _PageBackdrop();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth.isFinite ? c.maxWidth : 1200.0;
          final imgH = math.min(860.0, math.max(400.0, w * 0.58));
          return Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: _wine),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: ClipRect(
                  child: RtlMirror(child: Image.asset(
                    _kBgAsset,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  )),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [_wine.withValues(alpha: 0.0), _wine.withValues(alpha: 0.22), _wine.withValues(alpha: 0.82), _wine],
                      stops: const [0, 0.40, 0.84, 1],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [_wine.withValues(alpha: 0.76), _wine.withValues(alpha: 0.32), _wine.withValues(alpha: 0.0)],
                      stops: const [0, 0.36, 0.70],
                    ),
                  ),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0.95, 1.0),
                      radius: 0.95,
                      colors: [Color(0x40B10E36), Color(0x00B10E36)],
                    ),
                  ),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(-1.0, 0.15),
                      radius: 0.6,
                      colors: [Color(0x1CE0123F), Color(0x00E0123F)],
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

// ───────────────────────── Glass primitives ─────────────────────────
class _Glass extends StatefulWidget {
  const _Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.blur = 28,
    this.shadow = true,
    this.useBlur = true,
    this.delay = Duration.zero,
    this.dy = 16,
    this.onTap,
    this.active = false,
    this.enter = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final Color? tint;
  final double blur;
  final bool shadow;
  final bool useBlur;
  final Duration delay;
  final double dy;
  final VoidCallback? onTap;
  final bool active;
  final bool enter;

  @override
  State<_Glass> createState() => _GlassState();
}

class _GlassState extends State<_Glass> with TickerProviderStateMixin {
  late final AnimationController _in;
  late final Animation<double> _enter;
  late final AnimationController _hv;
  late final AnimationController _pr;
  late final AnimationController _ac;

  @override
  void initState() {
    super.initState();
    final total = 700 + widget.delay.inMilliseconds;
    _in = AnimationController(vsync: this, duration: Duration(milliseconds: total));
    _enter = CurvedAnimation(parent: _in, curve: Interval(widget.delay.inMilliseconds / total, 1, curve: Curves.easeOutCubic));
    _hv = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
    _pr = AnimationController(vsync: this, duration: const Duration(milliseconds: 120));
    _ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 400), value: widget.active ? 1 : 0);
    if (widget.enter) {
      _in.forward();
    } else {
      _in.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant _Glass old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      widget.active ? _ac.forward() : _ac.reverse();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _hv.dispose();
    _pr.dispose();
    _ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tappable = widget.onTap != null;
    Widget out = AnimatedBuilder(
      animation: Listenable.merge([_enter, _hv, _pr, _ac]),
      builder: (context, _) {
        final t = math.min(1.0, math.max(0.0, _enter.value));
        final h = Curves.easeOut.transform(_hv.value);
        final p = _pr.value;
        final ac = Curves.easeOutCubic.transform(_ac.value);
        final r = BorderRadius.circular(widget.radius);

        Color top;
        Color bottom;
        final tint = widget.tint;
        if (tint != null) {
          top = Color.lerp(_glassDarkTop, tint, 0.24 + 0.05 * h)!;
          bottom = Color.lerp(_glassDarkBot, tint, 0.07)!;
        } else {
          top = Color.lerp(_glassDarkTop, Colors.white, 0.05 + 0.03 * h)!;
          bottom = Color.lerp(_glassDarkBot, Colors.white, 0.015 + 0.01 * h)!;
        }
        top = Color.lerp(top, _fillRedTop, ac)!;
        bottom = Color.lerp(bottom, _fillRedBot, ac)!;
        top = _fade(top, t);
        bottom = _fade(bottom, t);

        final sigma = math.max(0.001, widget.blur * t);

        Widget body = DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom]),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: const Alignment(0, -0.1),
                colors: [Colors.white.withValues(alpha: 0.04 * t), Colors.white.withValues(alpha: 0)],
              ),
            ),
            child: Padding(
              padding: widget.padding,
              child: Opacity(opacity: t, child: widget.child),
            ),
          ),
        );
        if (widget.useBlur) {
          body = BackdropFilter(filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: body);
        }
        body = ClipRRect(borderRadius: r, child: body);
        body = CustomPaint(
          painter: _ShadowPainter(
            radius: widget.radius,
            alpha: widget.shadow ? 0.36 * t * (1 + 0.25 * h) : 0,
            color: Color.lerp(Colors.black, _red, ac * 0.55)!,
          ),
          foregroundPainter: _BevelPainter(radius: widget.radius, alpha: t, tint: tint, mix: ac, boost: h),
          child: body,
        );
        return Transform.translate(
          offset: Offset(0, (1 - t) * widget.dy - h * 1.5),
          child: Transform.scale(scale: 1 - p * 0.012, child: body),
        );
      },
    );

    if (tappable) {
      out = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _hv.forward(),
        onExit: (_) => _hv.reverse(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _pr.forward(),
          onTapUp: (_) => _pr.reverse(),
          onTapCancel: () => _pr.reverse(),
          onTap: widget.onTap,
          child: out,
        ),
      );
    }
    return out;
  }
}

class _ShadowPainter extends CustomPainter {
  const _ShadowPainter({required this.radius, required this.alpha, required this.color});
  final double radius;
  final double alpha;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003) return;
    final rr = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    final clip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(-90, -90, size.width + 180, size.height + 180))
      ..addRRect(rr);
    canvas.save();
    canvas.clipPath(clip);
    canvas.drawRRect(
      rr.shift(const Offset(0, 12)),
      Paint()
        ..color = color.withValues(alpha: math.min(1.0, math.max(0.0, alpha)))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShadowPainter o) => o.radius != radius || o.alpha != alpha || o.color != color;
}

class _BevelPainter extends CustomPainter {
  const _BevelPainter({required this.radius, required this.alpha, this.tint, this.mix = 0, this.boost = 0});
  final double radius;
  final double alpha;
  final Color? tint;
  final double mix;
  final double boost;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003 || size.isEmpty) return;
    final rect = Offset.zero & size;
    var base = Colors.white;
    if (tint != null) base = Color.lerp(base, tint!, 0.30)!;
    base = Color.lerp(base, _redHi, math.min(1.0, math.max(0.0, mix)))!;
    final strong = (0.26 + 0.22 * mix + 0.08 * boost) * alpha;

    final outer = RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(math.max(0, radius - 0.5)));
    canvas.drawRRect(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base.withValues(alpha: strong),
            base.withValues(alpha: 0.045 * alpha),
            base.withValues(alpha: 0.03 * alpha),
            base.withValues(alpha: strong * 0.5),
          ],
          stops: const [0, 0.38, 0.62, 1],
        ).createShader(rect),
    );

    final inner = RRect.fromRectAndRadius(rect.deflate(1.7), Radius.circular(math.max(0, radius - 1.7)));
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.085 * alpha),
            Colors.white.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0.12 * alpha),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _BevelPainter o) =>
      o.radius != radius || o.alpha != alpha || o.mix != mix || o.boost != boost || o.tint != tint;
}

// ───────────────────────── Animated primitives ─────────────────────────
class _FadeSlide extends StatefulWidget {
  const _FadeSlide({required this.child, this.delay = Duration.zero, this.dy = 18});

  final Widget child;
  final Duration delay;
  final double dy;

  @override
  State<_FadeSlide> createState() => _FadeSlideState();
}

class _FadeSlideState extends State<_FadeSlide> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 640));
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      builder: (context, child) => Opacity(
        opacity: _a.value,
        child: Transform.translate(
          offset: Offset(0, (1 - _a.value) * widget.dy),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.format, required this.style});
  final double value;
  final String Function(double) format;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: const Duration(milliseconds: 1100),
      curve: _ease,
      builder: (_, v, __) => Text(format(v), style: style),
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color, this.size = 6});
  final Color color;
  final double size;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s * 3,
      height: s * 3,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final t = _c.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: s + (s * 2) * t,
                height: s + (s * 2) * t,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.35 * (1 - t))),
              ),
              Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
            ],
          );
        },
      ),
    );
  }
}

class _BreathingGlow extends StatefulWidget {
  const _BreathingGlow({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  State<_BreathingGlow> createState() => _BreathingGlowState();
}

class _BreathingGlowState extends State<_BreathingGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_c.value);
          return Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  widget.color.withValues(alpha: 0.12 + 0.10 * t),
                  Colors.transparent,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ShineText extends StatefulWidget {
  const _ShineText(this.text, this.style);
  final String text;
  final TextStyle style;

  @override
  State<_ShineText> createState() => _ShineTextState();
}

class _ShineTextState extends State<_ShineText> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: const [Color(0xFFC4153F), Color(0xFFFF4D78), Color(0xFFC4153F)],
            stops: [math.max(0.0, t - 0.35), t, math.min(1.0, t + 0.35)],
            tileMode: TileMode.clamp,
          ).createShader(r),
          child: Text(widget.text, style: widget.style.copyWith(color: Colors.white)),
        );
      },
    );
  }
}

class _ActionPill extends StatefulWidget {
  const _ActionPill({
    required this.label,
    required this.onTap,
    this.icon,
    this.trailingIcon,
    this.primary = false,
    this.height = 44,
    this.spin = false,
  });

  final String label;
  final FutureOr<void> Function()? onTap;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool primary;
  final double height;
  final bool spin;

  @override
  State<_ActionPill> createState() => _ActionPillState();
}

class _ActionPillState extends State<_ActionPill> with TickerProviderStateMixin {
  late final AnimationController _sh = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));
  late final AnimationController _sp = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _hover = false;
  bool _down = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.primary) _sh.repeat();
    if (widget.spin) _sp.repeat();
  }

  @override
  void didUpdateWidget(covariant _ActionPill old) {
    super.didUpdateWidget(old);
    if (widget.primary && !_sh.isAnimating) {
      _sh.repeat();
    } else if (!widget.primary && _sh.isAnimating) {
      _sh.stop();
    }
    if (old.spin != widget.spin) {
      if (widget.spin) {
        _sp.repeat();
      } else {
        _sp.stop();
        _sp.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    }
  }

  @override
  void dispose() {
    _sh.dispose();
    _sp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.height / 2;
    final primary = widget.primary;
    final enabled = widget.onTap != null && !_busy;

    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (_busy) ...[
          const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
          const SizedBox(width: 9),
        ] else if (widget.icon != null) ...[
          RotationTransition(
            turns: _sp,
            child: Icon(widget.icon, size: 15, color: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.86)),
          ),
          const SizedBox(width: 9),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _pj(12.5, c: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.9), w: FontWeight.w600),
          ),
        ),
        if (widget.trailingIcon != null) ...[
          const SizedBox(width: 8),
          Icon(widget.trailingIcon, size: 14, color: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.86)),
        ],
      ],
    );

    return AnimatedOpacity(
      duration: _fast,
      opacity: widget.onTap == null ? 0.42 : 1,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => setState(() => _down = true) : null,
          onTapUp: enabled ? (_) => setState(() => _down = false) : null,
          onTapCancel: () => setState(() => _down = false),
          onTap: enabled
              ? () async {
            setState(() => _busy = true);
            try {
              await widget.onTap!();
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          }
              : null,
          child: AnimatedScale(
            scale: _down ? 0.97 : 1,
            duration: const Duration(milliseconds: 120),
            curve: _ease,
            child: AnimatedContainer(
              duration: _med,
              curve: _ease,
              height: widget.height,
              transform: Matrix4.translationValues(0, _hover && enabled ? -1.5 : 0, 0),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(r),
                color: primary ? null : Colors.black.withValues(alpha: _hover ? 0.46 : 0.34),
                gradient: primary
                    ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: _hover
                      ? const [Color(0xFFDD1A4D), Color(0xFF960F30)]
                      : const [Color(0xFFC4153F), Color(0xFF7E0D29)],
                )
                    : null,
                border: primary ? null : Border.all(color: Colors.white.withValues(alpha: _hover ? 0.16 : 0.08)),
                boxShadow: primary
                    ? [
                  BoxShadow(
                    color: _red.withValues(alpha: _hover ? 0.45 : 0.30),
                    blurRadius: _hover ? 26 : 18,
                    offset: const Offset(0, 6),
                    spreadRadius: -4,
                  ),
                ]
                    : const [],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(r),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (primary)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: const Alignment(0, 0.1),
                              colors: [Colors.white.withValues(alpha: 0.20), Colors.white.withValues(alpha: 0)],
                            ),
                          ),
                        ),
                      ),
                    if (primary)
                      Positioned.fill(
                        child: LayoutBuilder(builder: (context, c) {
                          return AnimatedBuilder(
                            animation: _sh,
                            builder: (context, _) {
                              final x = -90 + (c.maxWidth + 180) * Curves.easeInOut.transform(_sh.value);
                              return Transform.translate(
                                offset: Offset(x, 0),
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Transform(
                                    transform: Matrix4.skewX(-0.35),
                                    child: Container(
                                      width: 44,
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [
                                            Colors.white.withValues(alpha: 0),
                                            Colors.white.withValues(alpha: 0.22),
                                            Colors.white.withValues(alpha: 0),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        }),
                      ),
                    content,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
    return _FadeSlide(
      dy: 10,
      child: Row(
        children: [
          _ActionPill(label: 'Export statement', icon: LucideIcons.download, height: 40, onTap: onExport),
          const Spacer(),
          _ActionPill(label: primaryLabel, trailingIcon: LucideIcons.arrowRight, primary: true, height: 40, onTap: onPrimary),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) {
    final style = _pj(40, c: const Color(0xFFF5F2F4), w: FontWeight.w700, ls: -1.4, h: 1.05);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FadeSlide(
          delay: const Duration(milliseconds: 60),
          dy: 16,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('Account ', style: style),
              _ShineText('subscription', style),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _FadeSlide(
          delay: const Duration(milliseconds: 160),
          dy: 12,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Text(
              'Your plan, payments and receipts, all in one place.',
              style: _pj(13, c: Colors.white.withValues(alpha: 0.6), w: FontWeight.w400, h: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 16),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1100),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => Container(
            width: 8 + 38 * t,
            height: 3,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              gradient: const LinearGradient(colors: [_red, _redHi]),
              boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.5 * t), blurRadius: 10)],
            ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Banner ─────────────────────────
class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final String? actionLabel;
  final FutureOr<void> Function()? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Icon(icon, size: 17, color: color),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: _pj(14, c: Colors.white, w: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(text, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.62), w: FontWeight.w400, h: 1.45)),
            ],
          ),
        ),
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(width: 12),
          _ActionPill(label: actionLabel!, primary: true, height: 36, onTap: onAction),
        ],
      ],
    );
  }
}

// ───────────────────────── Hero & Usage ─────────────────────────
class _HeroRow extends StatelessWidget {
  const _HeroRow({required this.sub, required this.merchantName, required this.code, required this.onPlans});
  final AppSubscription sub;
  final String merchantName;
  final String code;
  final VoidCallback onPlans;

  @override
  Widget build(BuildContext context) {
    final hero = _Hero(sub: sub, merchantName: merchantName, code: code, onPlans: onPlans);
    final usage = _UsageCard(sub: sub);
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 1050) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 60, child: hero),
            const SizedBox(width: 16),
            Expanded(flex: 40, child: usage),
          ],
        );
      }
      return Column(children: [hero, const SizedBox(height: 16), usage]);
    });
  }
}

class _Hero extends ConsumerWidget {
  const _Hero({required this.sub, required this.merchantName, required this.code, required this.onPlans});
  final AppSubscription sub;
  final String merchantName;
  final String code;
  final VoidCallback onPlans;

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

    Widget body;
    if (trial) {
      final expired = st == 'trial_expired';
      final progress = expired ? 1.0 : (sub.trialEnd > 0 ? (1 - (sub.trialEnd - now) / _trialMs).clamp(0.0, 1.0) : 0.0);
      body = Column(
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
          const SizedBox(height: 20),
          if (!expired && sub.trialEnd > 0) _Countdown(endMs: sub.trialEnd, color: accent),
          if (!expired && sub.trialEnd > 0) const SizedBox(height: 14),
          _ProgressBar(value: progress, color: expired ? _down : accent),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(expired ? 'Ended ${_fmtDate(sub.trialEnd)}' : 'Trial progress', style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5))),
              const Spacer(),
              Text(expired ? 'Expired' : 'Ends ${_fmtDate(sub.trialEnd)}', style: _mono(10, c: expired ? _down : accent)),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _ActionPill(label: 'Subscribe now', icon: LucideIcons.zap, primary: true, onTap: () => _openCheckout(context, plan: 'premium')),
              _ActionPill(label: 'Compare plans', trailingIcon: LucideIcons.arrowRight, onTap: onPlans),
            ],
          ),
        ],
      );
    } else {
      final total = (sub.periodStart > 0 && end > sub.periodStart) ? end - sub.periodStart : (sub.period == 'yearly' ? 365 : 30) * 86400000;
      final progress = live ? (1 - (end - now) / total).clamp(0.0, 1.0) : 1.0;
      final price = def == null ? 0 : _priceFor(def, sub.period == 'yearly');
      final endLabel = st == 'cancelling' ? 'Ends on' : (live ? 'Renews on' : 'Ended on');

      final ring = _Ring(
        progress: progress,
        color: live ? accent : _down,
        size: 152,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _CountUp(value: daysLeft.toDouble(), format: (v) => '${v.round()}', style: _pj(38, c: Colors.white, w: FontWeight.w700, ls: -1)),
            Text(live ? 'days left' : 'expired', style: _pj(11, c: Colors.white.withValues(alpha: 0.5))),
          ],
        ),
      );

      final details = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: accent.withValues(alpha: 0.35)),
                ),
                child: Icon(def?.icon ?? LucideIcons.star, size: 17, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text('${def?.name ?? sub.plan} plan', style: _pj(26, c: Colors.white, w: FontWeight.w700, ls: -0.8))),
            ],
          ),
          const SizedBox(height: 8),
          Text(def?.tagline ?? '', style: _pj(12.5, c: Colors.white.withValues(alpha: 0.55))),
          const SizedBox(height: 16),
          Wrap(
            spacing: 22,
            runSpacing: 12,
            children: [
              _Fact(label: 'Billing', value: _periodLabel(sub.period)),
              _Fact(label: endLabel, value: _fmtDate(end), color: live ? null : _down),
              _Fact(label: 'Price', value: '${Fmt.egp(price.toDouble())} / ${sub.period == 'yearly' ? 'yr' : 'mo'}', mono: true),
              if (sub.periodStart > 0) _Fact(label: 'Started', value: _fmtDate(sub.periodStart)),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (st == 'cancelling')
                _ActionPill(
                  label: 'Resume subscription',
                  icon: LucideIcons.rotateCcw,
                  primary: true,
                  onTap: () async {
                    try {
                      await ref.read(subscriptionActionsProvider).resume();
                      if (context.mounted) Toast.show(context, title: 'Subscription resumed', message: 'Your plan will keep going.');
                    } catch (e) {
                      if (context.mounted) Toast.show(context, title: 'Could not resume', message: '$e', tone: StatusTone.warning);
                    }
                  },
                )
              else
                _ActionPill(
                  label: live ? 'Renew' : 'Reactivate',
                  icon: LucideIcons.zap,
                  primary: true,
                  onTap: () => _openCheckout(context, plan: sub.plan, yearly: sub.period == 'yearly'),
                ),
              _ActionPill(label: 'Change plan', trailingIcon: LucideIcons.arrowRight, onTap: onPlans),
            ],
          ),
        ],
      );

      body = LayoutBuilder(builder: (context, c) {
        if (c.maxWidth >= 560) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [ring, const SizedBox(width: 24), Expanded(child: details)],
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Center(child: ring), const SizedBox(height: 18), details]);
      });
    }

    return _Glass(
      radius: 26,
      tint: accent,
      active: live && !trial,
      delay: const Duration(milliseconds: 120),
      child: Stack(
        children: [
          PositionedDirectional(top: -80, end: -60, child: _BreathingGlow(color: accent, size: 320)),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _StatePill(info: info, pulse: live),
                    const Spacer(),
                    Flexible(
                      child: Text(
                        '${merchantName.toUpperCase()} · $code',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _mono(10, c: Colors.white.withValues(alpha: 0.48), ls: 1.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                body,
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
        Text(label.toUpperCase(), style: _pj(9, c: Colors.white.withValues(alpha: 0.45), w: FontWeight.w600, ls: 1.1)),
        const SizedBox(height: 4),
        Text(value, style: mono ? _mono(13, c: color, w: FontWeight.w600) : _pj(13, c: color ?? Colors.white, w: FontWeight.w600)),
      ],
    );
  }
}

class _StatePill extends StatelessWidget {
  const _StatePill({required this.info, required this.pulse});
  final _Info info;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(pulse ? 6 : 12, 3, 12, 3),
      decoration: BoxDecoration(
        color: info.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse)
            _PulseDot(color: info.color, size: 5)
          else
            Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Icon(info.icon, size: 11, color: info.color)),
          Text(info.label, style: _pj(11.5, c: info.color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ───────────────────────── Countdown + ring + progress ─────────────────────────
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
    return Row(
      children: [
        _TimeTile(value: d, label: 'DAYS', color: widget.color),
        const SizedBox(width: 10),
        _TimeTile(value: h, label: 'HOURS', color: widget.color),
        const SizedBox(width: 10),
        _TimeTile(value: m, label: 'MINUTES', color: widget.color),
        const SizedBox(width: 10),
        _TimeTile(value: s, label: 'SECONDS', color: widget.color),
      ],
    );
  }
}

class _TimeTile extends StatelessWidget {
  const _TimeTile({required this.value, required this.label, required this.color});
  final int value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.42),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Column(
          children: [
            ClipRect(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: _ease,
                transitionBuilder: (child, anim) => SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, -0.6), end: Offset.zero).animate(anim),
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: Text(_two(value), key: ValueKey(value), style: _pj(28, c: color, w: FontWeight.w700, ls: -0.5)),
              ),
            ),
            const SizedBox(height: 2),
            Text(label, style: _pj(8.5, c: Colors.white.withValues(alpha: 0.45), w: FontWeight.w600, ls: 1.2)),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - 14) / 2;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..color = Colors.white.withValues(alpha: 0.08);
    canvas.drawCircle(center, radius, track);
    if (progress <= 0) return;
    final sweep = 2 * math.pi * progress;
    final shader = SweepGradient(
      startAngle: 0,
      endAngle: 2 * math.pi,
      colors: [color.withValues(alpha: 0.35), color, color],
      stops: const [0, 0.55, 1],
      transform: const GradientRotation(-math.pi / 2),
    ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..shader = shader
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress || old.color != color;
}

class _Ring extends StatelessWidget {
  const _Ring({required this.progress, required this.color, required this.size, required this.child});
  final double progress;
  final Color color;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: progress.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 1400),
      curve: _ease,
      builder: (_, v, __) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _RingPainter(progress: v, color: color), child: Center(child: child)),
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 7,
        child: Stack(
          children: [
            Container(color: Colors.white.withValues(alpha: 0.08)),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 1100),
              curve: _ease,
              builder: (_, t, __) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: t,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [color.withValues(alpha: 0.55), color]),
                    boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 8)],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Usage ─────────────────────────
class _UsageCard extends ConsumerWidget {
  const _UsageCard({required this.sub});
  final AppSubscription sub;

  Widget _buildRow(IconData icon, String label, int value, Color accent, {int? max}) {
    final ratio = max == null || max == 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    final warn = max != null && ratio >= 0.9;
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: _redHi),
              const SizedBox(width: 9),
              Text(label, style: _pj(12, c: Colors.white.withValues(alpha: 0.72))),
              const Spacer(),
              _CountUp(value: value.toDouble(), format: (v) => '${v.round()}', style: _mono(12.5, w: FontWeight.w600)),
              Text(max == null ? '  ·  unlimited' : ' / $max', style: _mono(10, c: Colors.white.withValues(alpha: 0.42))),
            ],
          ),
          const SizedBox(height: 6),
          if (max == null)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Container(height: 4, color: accent.withValues(alpha: 0.22)),
            )
          else
            _ProgressBarThin(value: ratio, color: warn ? _gold : accent),
        ],
      ),
    );
  }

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
    final limit = def?.branches;
    final accent = def?.color ?? _gold;

    return _Glass(
      radius: 26,
      delay: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.activity, size: 17, color: _redHi),
              const SizedBox(width: 9),
              Text('Plan Usage', style: _pj(14, c: Colors.white, w: FontWeight.w600)),
              const Spacer(),
              _Badge(label: def == null ? 'Trial' : def.name, color: accent, icon: def?.icon ?? LucideIcons.clock),
            ],
          ),
          const SizedBox(height: 16),
          _buildRow(LucideIcons.building2, 'Branches', branches, accent, max: sub.isTrial ? null : limit),
          _buildRow(LucideIcons.user, 'Customers', customers, accent),
          _buildRow(LucideIcons.car, 'Vehicles', vehicles, accent),
          _buildRow(LucideIcons.wrench, 'Job orders this month', jobsMonth, accent),
          _buildRow(LucideIcons.package, 'Inventory products', products, accent),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.07)),
          const SizedBox(height: 12),
          Text(
            'INCLUDED IN ${(def?.name ?? 'YOUR TRIAL').toUpperCase()}',
            style: _pj(9, c: Colors.white.withValues(alpha: 0.45), w: FontWeight.w600, ls: 1.1),
          ),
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

class _ProgressBarThin extends StatelessWidget {
  const _ProgressBarThin({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 4,
        child: Stack(
          children: [
            Container(color: Colors.white.withValues(alpha: 0.08)),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: value),
              duration: const Duration(milliseconds: 900),
              curve: _ease,
              builder: (_, t, __) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: t,
                child: Container(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Plans ─────────────────────────
class _SectionHead extends StatelessWidget {
  const _SectionHead({required this.title, required this.subtitle, this.trailing, this.delay = Duration.zero});
  final String title;
  final String subtitle;
  final Widget? trailing;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return _FadeSlide(
      delay: delay,
      dy: 12,
      child: Wrap(
        spacing: 16,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5)),
              const SizedBox(height: 3),
              Text(subtitle, style: _pj(12, c: Colors.white.withValues(alpha: 0.55))),
            ],
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _PeriodToggle extends StatelessWidget {
  const _PeriodToggle({required this.yearly, required this.onChanged});
  final bool yearly;
  final ValueChanged<bool> onChanged;

  Widget _buildItem(bool y, String label) {
    const w = 164.0;
    return SizedBox(
      width: w,
      height: 36,
      child: _Tap(
        radius: 11,
        onTap: () => onChanged(y),
        child: Center(
          child: AnimatedDefaultTextStyle(
            duration: _fast,
            style: _pj(12, c: yearly == y ? Colors.white : Colors.white.withValues(alpha: 0.62), w: FontWeight.w600),
            child: Text(label),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const w = 164.0;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: SizedBox(
        width: w * 2,
        height: 36,
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: _med,
              curve: Curves.easeOutBack,
              left: yearly ? w : 0,
              top: 0,
              bottom: 0,
              width: w,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFC4153F), Color(0xFF8A0F2C)]),
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.4), blurRadius: 14)],
                ),
              ),
            ),
            Row(children: [_buildItem(false, 'Monthly'), _buildItem(true, 'Yearly · save 17%')]),
          ],
        ),
      ),
    );
  }
}

class _PlansGrid extends StatelessWidget {
  const _PlansGrid({required this.sub, required this.yearly});
  final AppSubscription sub;
  final bool yearly;

  String _cta(_PlanDef d) {
    if (sub.isPaidLive) {
      if (sub.plan == d.key) return 'Renew';
      return _planIndex(d.key) > _planIndex(sub.plan) ? 'Upgrade to ${d.name}' : 'Switch to ${d.name}';
    }
    if (sub.state == 'expired' && sub.plan == d.key) return 'Reactivate ${d.name}';
    return 'Subscribe to ${d.name}';
  }

  Widget _buildCard(BuildContext context, int i, {required bool fill}) {
    final d = _plans[i];
    return _PlanCard(
      def: d,
      yearly: yearly,
      cta: _cta(d),
      current: sub.isPaidLive && sub.plan == d.key,
      fill: fill,
      index: i,
      onTap: () => _openCheckout(context, plan: d.key, yearly: yearly),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 900;
      if (wide) {
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _plans.length; i++) ...[
                Expanded(child: _buildCard(context, i, fill: true)),
                if (i != _plans.length - 1) const SizedBox(width: 14),
              ],
            ],
          ),
        );
      }
      return Column(
        children: [
          for (var i = 0; i < _plans.length; i++) ...[
            _buildCard(context, i, fill: false),
            if (i != _plans.length - 1) const SizedBox(height: 14),
          ],
        ],
      );
    });
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.def,
    required this.yearly,
    required this.cta,
    required this.current,
    required this.fill,
    required this.index,
    required this.onTap,
  });

  final _PlanDef def;
  final bool yearly;
  final String cta;
  final bool current;
  final bool fill;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final price = _priceFor(def, yearly);
    final feats = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final f in def.features)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 17,
                  height: 17,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(color: def.color.withValues(alpha: 0.16), shape: BoxShape.circle),
                  child: Icon(LucideIcons.check, size: 10, color: def.color),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(f, style: _pj(12, c: Colors.white.withValues(alpha: 0.74), h: 1.35))),
              ],
            ),
          ),
      ],
    );

    return _Glass(
      radius: 24,
      tint: def.color,
      active: current || def.popular,
      delay: Duration(milliseconds: 260 + index * 80),
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: def.color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: def.color.withValues(alpha: 0.35)),
                ),
                child: Icon(def.icon, size: 18, color: def.color),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(def.name, style: _pj(20, c: Colors.white, w: FontWeight.w700, ls: -0.3))),
              if (current)
                _Badge(label: 'Current', color: _up, icon: LucideIcons.check)
              else if (def.popular)
                _Badge(label: 'Most popular', color: def.color, icon: LucideIcons.star),
            ],
          ),
          const SizedBox(height: 8),
          Text(def.tagline, style: _pj(12, c: Colors.white.withValues(alpha: 0.52))),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: _med,
            switchInCurve: _ease,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(begin: const Offset(0, 0.25), end: Offset.zero).animate(anim),
                child: child,
              ),
            ),
            child: Row(
              key: ValueKey(yearly),
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(Fmt.egp(price.toDouble()), style: _pj(34, c: Colors.white, w: FontWeight.w700, ls: -1)),
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(yearly ? '/ year' : '/ month', style: _pj(12, c: Colors.white.withValues(alpha: 0.5))),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          AnimatedSwitcher(
            duration: _fast,
            child: Text(
              yearly ? '2 months free · you save ${Fmt.egp((def.monthly * 2).toDouble())}' : 'Billed monthly · no commitment',
              key: ValueKey(yearly),
              style: _pj(
                11,
                c: yearly ? _up : Colors.white.withValues(alpha: 0.42),
                w: yearly ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.07)),
          const SizedBox(height: 16),
          if (fill) Expanded(child: feats) else feats,
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: _ActionPill(
              label: cta,
              trailingIcon: LucideIcons.arrowRight,
              primary: true,
              onTap: onTap,
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Payment methods strip ─────────────────────────
class _MethodsStrip extends ConsumerWidget {
  const _MethodsStrip();

  Widget _buildChip(String label, String hint, IconData icon, Color color, {String? badge, Color? badgeColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: _pj(12.5, c: Colors.white, w: FontWeight.w600)),
              Text(hint, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.45))),
            ],
          ),
          if (badge != null) ...[
            const SizedBox(width: 10),
            _Badge(label: badge, color: badgeColor ?? _up, icon: LucideIcons.zap),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Same registry as checkout and the payments backend (see billing_api.dart).
    final methods = ref.watch(paymentMethodsProvider);
    final list = (methods.asData?.value ?? const <BillingMethod>[]).where((m) => m.available).toList();
    return _Glass(
      radius: 22,
      delay: const Duration(milliseconds: 360),
      padding: const EdgeInsets.all(14),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('PAY WITH', style: _pj(9.5, c: Colors.white.withValues(alpha: 0.48), ls: 1.2, w: FontWeight.w600)),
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
                    m.provider == 'xpay' ? 'Secure online payment via XPay · monthly' : 'Online payment',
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

// ───────────────────────── Billing history ─────────────────────────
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
    return Expanded(
      child: _Glass(
        radius: 20,
        tint: color,
        delay: Duration(milliseconds: dMs),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, size: 15, color: color),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _pj(8.5, c: Colors.white.withValues(alpha: 0.48), w: FontWeight.w600, ls: 1),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: value),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty) {
      return _Glass(
        radius: 24,
        delay: const Duration(milliseconds: 460),
        padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
        child: Column(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(color: _red.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(18)),
              child: const Icon(LucideIcons.fileText, size: 22, color: _redHi),
            ),
            const SizedBox(height: 14),
            Text('No payments yet', style: _pj(17, c: Colors.white, w: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              'Your invoices and receipts will appear here after your first payment.',
              textAlign: TextAlign.center,
              style: _pj(12, c: Colors.white.withValues(alpha: 0.52)),
            ),
            const SizedBox(height: 16),
            _ActionPill(label: 'Choose a plan', trailingIcon: LucideIcons.arrowRight, primary: true, onTap: onSubscribe),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _buildStat(
              LucideIcons.wallet,
              'Total paid',
              _CountUp(value: total, format: (v) => Fmt.egp(v), style: _pj(18, c: Colors.white, w: FontWeight.w700)),
              _up,
              440,
            ),
            const SizedBox(width: 12),
            _buildStat(
              LucideIcons.fileText,
              'Payments',
              _CountUp(value: payments.length.toDouble(), format: (v) => '${v.round()}', style: _pj(18, c: Colors.white, w: FontWeight.w700)),
              _gold,
              490,
            ),
            const SizedBox(width: 12),
            _buildStat(
              LucideIcons.clock,
              'Last payment',
              Text(last == null ? '—' : Fmt.date(_dt(last.createdAt)), style: _pj(16, c: Colors.white, w: FontWeight.w700)),
              _cyan,
              540,
            ),
          ],
        ),
        const SizedBox(height: 14),
        _Segmented(
          items: const ['all', 'paid', 'pending', 'rejected'],
          labels: const {'all': 'All', 'paid': 'Paid', 'pending': 'Pending', 'rejected': 'Failed'},
          counts: {'all': payments.length, 'paid': paid.length, 'pending': pending, 'rejected': rejected},
          value: filter,
          itemWidth: 100,
          onChanged: onFilter,
        ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: _ease,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, if (current != null) current]),
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(position: Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero).animate(a), child: c),
          ),
          child: KeyedSubtree(
            key: ValueKey(filter),
            child: list.isEmpty
                ? _Glass(
              radius: 20,
              padding: const EdgeInsets.symmetric(vertical: 26),
              child: Center(child: Text('No payments in this view.', style: _pj(12, c: Colors.white.withValues(alpha: 0.5)))),
            )
                : Column(
              children: [
                for (var i = 0; i < list.length; i++)
                  _PaymentTile(key: ValueKey(list[i].id), p: list[i], index: i, merchantName: merchantName, code: code),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PaymentTile extends ConsumerStatefulWidget {
  const _PaymentTile({super.key, required this.p, required this.index, required this.merchantName, required this.code});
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
        radius: 8,
        onTap: onCopy,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(k.toUpperCase(), style: _pj(8.5, c: Colors.white.withValues(alpha: 0.45), w: FontWeight.w600, ls: 1)),
              const SizedBox(height: 3),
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
                  if (onCopy != null) ...[
                    const SizedBox(width: 6),
                    Icon(LucideIcons.copy, size: 11, color: Colors.white.withValues(alpha: 0.45)),
                  ],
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
      padding: const EdgeInsets.only(bottom: 10),
      child: _Glass(
        radius: 20,
        tint: _open ? info.color : null,
        active: _open,
        delay: Duration(milliseconds: math.min(520 + widget.index * 55, 780)),
        child: Column(
          children: [
            _Tap(
              radius: 20,
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: info.color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(13)),
                      child: p.isPending ? _SpinIcon(color: info.color) : Icon(info.icon, size: 17, color: info.color),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '$plan · ${_periodLabel(p.period)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _pj(14.5, c: Colors.white, w: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(width: 8),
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
                        _Badge(label: info.label, color: info.color, icon: info.icon),
                      ],
                    ),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: _open ? 0.25 : 0,
                      duration: _fast,
                      child: Icon(LucideIcons.chevronRight, size: 15, color: Colors.white.withValues(alpha: 0.55)),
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
                    Container(height: 1, color: Colors.white.withValues(alpha: 0.07)),
                    const SizedBox(height: 12),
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
                        if (p.verifiedAt > 0)
                          _buildKv(context, 'Confirmed', '${Fmt.date(_dt(p.verifiedAt))} · ${_hm(_dt(p.verifiedAt))}'),
                      ],
                    ),
                    if (p.note.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(p.note, style: _pj(11.5, c: p.isRejected ? _down : Colors.white.withValues(alpha: 0.55))),
                    ],
                    if (p.isPending) ...[
                      const SizedBox(height: 10),
                      Text(
                        'We are confirming this payment. Your plan is already active in the meantime.',
                        style: _pj(11.5, c: _cyan),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _ActionPill(
                          label: 'Download receipt',
                          icon: LucideIcons.download,
                          primary: true,
                          height: 38,
                          onTap: () => _downloadReceipt(context, p, widget.merchantName, widget.code),
                        ),
                        if (p.isPending)
                          _ActionPill(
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
                          _ActionPill(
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

class _SpinIcon extends StatefulWidget {
  const _SpinIcon({required this.color});
  final Color color;

  @override
  State<_SpinIcon> createState() => _SpinIconState();
}

class _SpinIconState extends State<_SpinIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(turns: _c, child: Icon(LucideIcons.refreshCw, size: 16, color: widget.color));
}

// ───────────────────────── Cancel zone + dialog ─────────────────────────
class _CancelZone extends ConsumerWidget {
  const _CancelZone({required this.sub});
  final AppSubscription sub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cancelling = sub.state == 'cancelling';
    final color = cancelling ? _up : _down;
    return _Glass(
      radius: 22,
      tint: color,
      delay: const Duration(milliseconds: 600),
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_gold.withValues(alpha: 0.30), _gold.withValues(alpha: 0.10)],
              ),
            ),
            child: Icon(cancelling ? LucideIcons.rotateCcw : LucideIcons.alertTriangle, size: 17, color: _gold),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(cancelling ? 'Cancellation scheduled' : 'Cancel subscription', style: _pj(13.5, c: Colors.white, w: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  cancelling
                      ? 'Your plan ends on ${_fmtDate(sub.cancelAt)}. Resume any time before then and nothing changes.'
                      : 'You keep full access until ${_fmtDate(sub.periodEnd)}. After that the service code is paused and your data is kept for 90 days.',
                  style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52), w: FontWeight.w400, h: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          if (cancelling)
            _ActionPill(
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
          else
            _ActionPill(
              label: 'Cancel subscription',
              icon: LucideIcons.x,
              height: 40,
              onTap: () => _showSheet<void>(context, (_) => _CancelDialog(sub: sub)),
            ),
        ],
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

  Widget _buildConsequence(IconData icon, String title, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.42), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 14, color: Colors.white.withValues(alpha: 0.78)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _pj(12.5, c: Colors.white, w: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(text, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52), h: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final end = _fmtDate(widget.sub.periodEnd);
    return _DialogShell(
      maxWidth: 520,
      tint: _down,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _down.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _down.withValues(alpha: 0.35)),
                  ),
                  child: const Icon(LucideIcons.alertTriangle, size: 19, color: _down),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Cancel your subscription?', style: _pj(19, c: Colors.white, w: FontWeight.w700)),
                      Text('You keep full access until $end.', style: _pj(12, c: Colors.white.withValues(alpha: 0.55))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 20),
            _buildConsequence(LucideIcons.zap, 'Service code paused', 'After $end, new customers cannot connect with your code.'),
            _buildConsequence(LucideIcons.building2, 'Console locked', 'Your dashboard and tools become unavailable until you subscribe again.'),
            _buildConsequence(LucideIcons.fileText, 'Your data is kept for 90 days', 'Customers, vehicles and history stay safe. Come back any time to restore everything.'),
            const SizedBox(height: 6),
            const _Label('Why are you leaving? (optional)'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in _reasons)
                  _PickChip(
                    label: r,
                    selected: _reason == r,
                    color: _down,
                    onTap: () => setState(() => _reason = _reason == r ? '' : r),
                  ),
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
                  : Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: _pj(11.5, c: _down))),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _ActionPill(label: 'Keep my plan', primary: true, height: 38, onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _ActionPill(label: 'Cancel at period end', icon: LucideIcons.x, height: 38, onTap: _ok ? _submit : null),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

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
    final price = _priceFor(d, _yearly).toDouble();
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
        router.go('/app/subscription/checkout?plan=${Uri.encodeQueryComponent(_plan)}&method=${Uri.encodeQueryComponent(m.id)}');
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
      final p = await ref.read(subscriptionActionsProvider).submitPayment(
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
      return _DialogShell(maxWidth: 520, tint: def.color, child: _Processing(step: _proc));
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
    final body = AnimatedSize(
      duration: _med,
      curve: _ease,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: _med,
        switchInCurve: _ease,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(alignment: AlignmentDirectional.topStart, children: [...previous, if (current != null) current]),
        transitionBuilder: (child, anim) {
          final incoming = child.key == ValueKey<int>(_step);
          final dx = (_fwd ? 0.05 : -0.05) * (incoming ? 1 : -1);
          return FadeTransition(
            opacity: anim,
            child: SlideTransition(position: Tween<Offset>(begin: Offset(dx, 0), end: Offset.zero).animate(anim), child: child),
          );
        },
        child: KeyedSubtree(
          key: ValueKey<int>(_step),
          child: _step == 0 ? _stepPlan(sub) : (_step == 1 ? _stepMethod() : _stepPay(cfg, q, free)),
        ),
      ),
    );

    final summary = _Summary(def: def, yearly: _yearly, q: q, method: free ? 'credit' : _method, step: _step);

    return _DialogShell(
      maxWidth: 940,
      tint: def.color,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: def.color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: def.color.withValues(alpha: 0.35)),
                  ),
                  child: Icon(LucideIcons.zap, size: 18, color: def.color),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sub.isPaidLive ? 'Update your subscription' : 'Activate your subscription',
                        style: _pj(20, c: Colors.white, w: FontWeight.w700, ls: -0.3),
                      ),
                      Text('Live in under a minute · cancel any time', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 18),
            _StepRow(step: _step, labels: labels, skipped: free ? 1 : -1),
            const SizedBox(height: 20),
            LayoutBuilder(builder: (context, c) {
              if (c.maxWidth >= 760) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: body),
                    const SizedBox(width: 20),
                    SizedBox(width: 290, child: summary),
                  ],
                );
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [summary, const SizedBox(height: 18), body]);
            }),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _down.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _down.withValues(alpha: 0.32)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(LucideIcons.alertTriangle, size: 14, color: _down),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_error!, style: _pj(12, c: _down, h: 1.4))),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                if (_step > 0)
                  _ActionPill(label: 'Back', icon: LucideIcons.chevronLeft, height: 42, onTap: () => _back(q))
                else
                  _ActionPill(label: 'Cancel', height: 42, onTap: () => Navigator.of(context).pop()),
                const Spacer(),
                if (_step < 2)
                  _ActionPill(label: 'Continue', trailingIcon: LucideIcons.arrowRight, primary: true, height: 42, onTap: () => _next(q))
                else
                  _ActionPill(
                    label: free ? 'Confirm plan change' : 'I have paid — activate now',
                    icon: LucideIcons.check,
                    primary: true,
                    height: 42,
                    onTap: () => _pay(sub, q, name),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepPlan(AppSubscription sub) {
    final extending = sub.isPaidLive && sub.plan == _plan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PeriodToggle(yearly: _yearly, onChanged: (v) => setState(() => _yearly = v)),
        const SizedBox(height: 14),
        for (final d in _plans)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _PlanPick(
              def: d,
              yearly: _yearly,
              selected: _plan == d.key,
              current: sub.isPaidLive && sub.plan == d.key,
              onTap: () => setState(() => _plan = d.key),
            ),
          ),
        if (extending)
          Text(
            'Same plan: the new period is added on top of your current one (until ${_fmtDate(sub.periodEnd)}).',
            style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52), h: 1.4),
          )
        else if (sub.isPaidLive)
          Text(
            'Switching plans credits the unused time from your current plan automatically.',
            style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52), h: 1.4),
          ),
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
      cards.add(_MethodCard(
        icon: icon,
        color: usable ? color : Colors.white.withValues(alpha: 0.5),
        title: title,
        text: text,
        tag: tag,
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
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Label('How would you like to pay?'),
        if (async.isLoading && methods.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text('Loading payment methods…', style: _pj(12, c: Colors.white.withValues(alpha: 0.5))),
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
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _up.withValues(alpha: 0.30)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(LucideIcons.checkCircle2, size: 20, color: _up),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Nothing to pay today', style: _pj(16, c: Colors.white, w: FontWeight.w700)),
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
        _CopyRow(
          label: 'Exact amount',
          value: q.due.toStringAsFixed(q.due == q.due.roundToDouble() ? 0 : 2),
          mono: true,
          suffix: 'EGP',
          accent: _up,
        ),
        _CopyRow(label: 'Payment note (so we can match it)', value: _note, mono: true, accent: _gold),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: (instapay ? _gold : _cyan).withValues(alpha: 0.3)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [(instapay ? _gold : _cyan).withValues(alpha: 0.11), Colors.black.withValues(alpha: 0.42)],
            ),
          ),
          child: LayoutBuilder(builder: (context, c) {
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
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: instructions), const SizedBox(width: 16), qr]);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                instructions,
                if (qr != null) ...[const SizedBox(height: 12), Center(child: qr)],
              ],
            );
          }),
        ),
        if (!cfg.configured) ...[
          const SizedBox(height: 10),
          Text(
            'Demo payment details: set platform/billing in your database to show your real InstaPay and bank details.',
            style: _pj(10.5, c: _gold, h: 1.4),
          ),
        ],
        const SizedBox(height: 16),
        const _Label('Transaction reference number *'),
        _Field(controller: _refC, hint: 'From your InstaPay / bank receipt', icon: LucideIcons.hash, caps: true, onChanged: (_) => setState(() => _error = null)),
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

class _PlanPick extends StatelessWidget {
  const _PlanPick({required this.def, required this.yearly, required this.selected, required this.current, required this.onTap});
  final _PlanDef def;
  final bool yearly;
  final bool selected;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      decoration: BoxDecoration(
        color: selected ? def.color.withValues(alpha: 0.12) : Colors.black.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: selected ? def.color : Colors.white.withValues(alpha: 0.08), width: selected ? 1.5 : 1),
        boxShadow: [BoxShadow(color: def.color.withValues(alpha: selected ? 0.18 : 0), blurRadius: 24)],
      ),
      child: _Tap(
        radius: 18,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: def.color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(13)),
                child: Icon(def.icon, size: 17, color: def.color),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(def.name, style: _pj(16, c: Colors.white, w: FontWeight.w700)),
                        if (current) _Badge(label: 'Current', color: _up, icon: LucideIcons.check),
                        if (def.popular && !current) _Badge(label: 'Popular', color: def.color, icon: LucideIcons.star),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(def.tagline, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(11, c: Colors.white.withValues(alpha: 0.5))),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AnimatedSwitcher(
                    duration: _fast,
                    child: Text(Fmt.egp(_priceFor(def, yearly).toDouble()), key: ValueKey(yearly), style: _mono(14, w: FontWeight.w600)),
                  ),
                  Text(yearly ? 'per year' : 'per month', style: _pj(10, c: Colors.white.withValues(alpha: 0.48))),
                ],
              ),
              const SizedBox(width: 12),
              AnimatedContainer(
                duration: _med,
                curve: _ease,
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? def.color : Colors.transparent,
                  border: Border.all(color: selected ? def.color : Colors.white.withValues(alpha: 0.24), width: 1.5),
                ),
                child: AnimatedScale(scale: selected ? 1 : 0, duration: _med, curve: Curves.easeOutBack, child: const Icon(LucideIcons.check, size: 13, color: _ink)),
              ),
            ],
          ),
        ),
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
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final String? tag;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: disabled ? 0.55 : 1,
      child: AnimatedContainer(
        duration: _med,
        curve: _ease,
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.12) : Colors.black.withValues(alpha: 0.38),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? color : Colors.white.withValues(alpha: 0.08), width: selected ? 1.5 : 1),
          boxShadow: [BoxShadow(color: color.withValues(alpha: selected ? 0.18 : 0), blurRadius: 24)],
        ),
        child: _Tap(
          radius: 18,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(13)),
                  child: Icon(icon, size: 18, color: color),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(title, style: _pj(15.5, c: Colors.white, w: FontWeight.w700)),
                          if (tag != null)
                            _Badge(
                              label: tag!,
                              color: disabled ? Colors.white.withValues(alpha: 0.5) : _up,
                              icon: disabled ? LucideIcons.clock : LucideIcons.check,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(text, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52), h: 1.4)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                AnimatedContainer(
                  duration: _med,
                  curve: _ease,
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? color : Colors.transparent,
                    border: Border.all(color: selected ? color : Colors.white.withValues(alpha: 0.24), width: 1.5),
                  ),
                  child: AnimatedScale(scale: selected ? 1 : 0, duration: _med, curve: Curves.easeOutBack, child: const Icon(LucideIcons.check, size: 13, color: _ink)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CopyRow extends StatelessWidget {
  const _CopyRow({required this.label, required this.value, this.mono = false, this.suffix, this.accent});
  final String label;
  final String value;
  final bool mono;
  final String? suffix;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _Tap(
        radius: 12,
        onTap: () => _copy(context, label, value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _pj(8.5, c: Colors.white.withValues(alpha: 0.45), w: FontWeight.w600, ls: 1),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: mono ? _mono(14, c: accent ?? Colors.white, w: FontWeight.w600) : _pj(13, c: Colors.white, w: FontWeight.w600),
                          ),
                        ),
                        if (suffix != null) ...[
                          const SizedBox(width: 6),
                          Text(suffix!, style: _mono(10, c: Colors.white.withValues(alpha: 0.5))),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(LucideIcons.copy, size: 14, color: Colors.white.withValues(alpha: 0.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.def, required this.yearly, required this.q, required this.method, required this.step});
  final _PlanDef def;
  final bool yearly;
  final _Quote q;
  final String method;
  final int step;

  Widget _buildLine(String k, String v, {Color? c}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Text(k, style: _pj(12, c: Colors.white.withValues(alpha: 0.52))),
          const Spacer(),
          Flexible(child: Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(12, c: c ?? Colors.white, w: FontWeight.w600))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: def.color.withValues(alpha: 0.32)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [def.color.withValues(alpha: 0.12), Colors.black.withValues(alpha: 0.42)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ORDER SUMMARY', style: _pj(9.5, c: Colors.white.withValues(alpha: 0.48), ls: 1.2, w: FontWeight.w600)),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: def.color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(12)),
                child: Icon(def.icon, size: 16, color: def.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${def.name} plan', style: _pj(15, c: Colors.white, w: FontWeight.w700)),
                    Text(_periodLabel(yearly ? 'yearly' : 'monthly'), style: _pj(11, c: Colors.white.withValues(alpha: 0.5))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          const SizedBox(height: 14),
          _buildLine('Plan price', Fmt.egp(q.price)),
          if (yearly) _buildLine('Yearly saving', '2 months free', c: _up),
          if (q.credit > 0) _buildLine('Unused time credit', '- ${Fmt.egp(q.credit)}', c: _up),
          if (step >= 1 && q.due > 0) _buildLine('Payment method', _methodLabel(method)),
          const SizedBox(height: 4),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('DUE TODAY', style: _pj(9.5, c: Colors.white.withValues(alpha: 0.48), ls: 1.2, w: FontWeight.w600)),
              const Spacer(),
              _CountUp(value: q.due, format: (v) => Fmt.egp(v), style: _mono(20, c: def.color, w: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 16),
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

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.labels, required this.skipped});
  final int step;
  final List<String> labels;
  final int skipped;

  Widget _buildNode(int i) {
    final done = i < step || (i == skipped && step > i - 1 && step >= 2);
    final cur = i == step;
    final reached = i <= step || done;
    return Row(
      children: [
        AnimatedContainer(
          duration: _med,
          curve: _ease,
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: reached ? _red.withValues(alpha: cur ? 0.28 : 0.16) : Colors.black.withValues(alpha: 0.42),
            border: Border.all(
              color: reached ? _redHi.withValues(alpha: cur ? 1 : 0.5) : Colors.white.withValues(alpha: 0.12),
              width: cur ? 1.5 : 1,
            ),
            boxShadow: [BoxShadow(color: _red.withValues(alpha: cur ? 0.35 : 0), blurRadius: 12)],
          ),
          child: AnimatedSwitcher(
            duration: _fast,
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: done && !cur
                ? const Icon(LucideIcons.check, key: ValueKey('c'), size: 13, color: _redHi)
                : Text(
              '${i + 1}',
              key: ValueKey('n$i'),
              style: _mono(10.5, c: reached ? _redHi : Colors.white.withValues(alpha: 0.4), w: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(width: 8),
        AnimatedDefaultTextStyle(
          duration: _fast,
          style: _pj(
            11.5,
            c: cur ? Colors.white : (reached ? Colors.white.withValues(alpha: 0.72) : Colors.white.withValues(alpha: 0.42)),
            w: cur ? FontWeight.w600 : FontWeight.w400,
          ),
          child: Text(labels[i]),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          _buildNode(i),
          if (i != labels.length - 1)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: SizedBox(
                  height: 3,
                  child: Stack(
                    children: [
                      Container(color: Colors.white.withValues(alpha: 0.08)),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: i < step ? 1 : 0),
                        duration: const Duration(milliseconds: 500),
                        curve: _ease,
                        builder: (_, t, __) => Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(widthFactor: t, child: Container(height: 3, color: _redHi)),
                        ),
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

class _Processing extends StatelessWidget {
  const _Processing({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) {
    const items = ['Checking your reference number', 'Securing your payment', 'Activating your plan'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 34, 28, 34),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Orbit(),
          const SizedBox(height: 22),
          Text('Setting things up…', style: _pj(20, c: Colors.white, w: FontWeight.w700)),
          const SizedBox(height: 6),
          Text('This only takes a moment.', style: _pj(12, c: Colors.white.withValues(alpha: 0.55))),
          const SizedBox(height: 22),
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  AnimatedSwitcher(
                    duration: _med,
                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                    child: i < step
                        ? const Icon(LucideIcons.checkCircle2, key: ValueKey('d'), size: 18, color: _up)
                        : (i == step
                        ? const SizedBox(
                      key: ValueKey('s'),
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: _redHi),
                    )
                        : Container(
                      key: const ValueKey('p'),
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.all(5),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.18)),
                    )),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    items[i],
                    style: _pj(
                      13,
                      c: i <= step ? Colors.white : Colors.white.withValues(alpha: 0.4),
                      w: i == step ? FontWeight.w600 : FontWeight.w400,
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
  const _Orbit();

  @override
  State<_Orbit> createState() => _OrbitState();
}

class _OrbitState extends State<_Orbit> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 84,
      height: 84,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 60 + 24 * _c.value,
              height: 60 + 24 * _c.value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: _redHi.withValues(alpha: 0.45 * (1 - _c.value)), width: 2),
              ),
            ),
            RotationTransition(turns: _c, child: const Icon(LucideIcons.refreshCw, size: 28, color: _redHi)),
          ],
        ),
      ),
    );
  }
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
  const _Success({
    required this.payment,
    required this.def,
    required this.free,
    required this.onReceipt,
    required this.onDone,
  });

  final AppPayment payment;
  final _PlanDef def;
  final bool free;
  final VoidCallback onReceipt;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 30, 28, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1200),
            curve: Curves.easeInOutCubic,
            builder: (_, t, __) => Container(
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
          _FadeSlide(
            delay: const Duration(milliseconds: 500),
            dy: 10,
            child: Text("You're subscribed!", style: _pj(26, c: Colors.white, w: FontWeight.w700, ls: -0.6)),
          ),
          const SizedBox(height: 6),
          _FadeSlide(
            delay: const Duration(milliseconds: 600),
            dy: 10,
            child: Text(
              '${def.name} is active until ${_fmtDate(payment.periodEnd)}.',
              textAlign: TextAlign.center,
              style: _pj(13, c: Colors.white.withValues(alpha: 0.68)),
            ),
          ),
          const SizedBox(height: 16),
          _FadeSlide(
            delay: const Duration(milliseconds: 700),
            dy: 10,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Text('Invoice', style: _pj(12, c: Colors.white.withValues(alpha: 0.5))),
                      const Spacer(),
                      Text(payment.invoice, style: _mono(12, c: _gold)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('Amount', style: _pj(12, c: Colors.white.withValues(alpha: 0.5))),
                      const Spacer(),
                      Text(Fmt.egp(payment.amount), style: _mono(12)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('Status', style: _pj(12, c: Colors.white.withValues(alpha: 0.5))),
                      const Spacer(),
                      _Badge(
                        label: free ? 'Paid' : 'Verifying',
                        color: free ? _up : _cyan,
                        icon: free ? LucideIcons.check : LucideIcons.clock,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (!free) ...[
            const SizedBox(height: 12),
            _FadeSlide(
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
              _ActionPill(label: 'Download receipt', icon: LucideIcons.download, height: 42, onTap: onReceipt),
              _ActionPill(label: 'Done', icon: LucideIcons.check, primary: true, height: 42, onTap: onDone),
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
    final insets = MediaQuery.of(context).viewInsets;
    return AnimatedPadding(
      duration: _fast,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(16, 24, 16, 24 + insets.bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          // showGeneralDialog rotasında Material yoktur: Text'lerde sarı çift alt çizgi,
          // TextField'da "No Material widget found" (kırmızı ekran) hatası buradan çıkıyordu.
          child: Material(
            type: MaterialType.transparency,
            textStyle: GoogleFonts.plusJakartaSans(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              decoration: TextDecoration.none,
            ),
            child: _Glass(
              radius: 28,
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

class _CloseX extends StatelessWidget {
  const _CloseX();

  @override
  Widget build(BuildContext context) {
    return _Tap(
      radius: 12,
      onTap: () => Navigator.of(context).pop(),
      child: SizedBox(width: 34, height: 34, child: Icon(LucideIcons.x, size: 16, color: Colors.white.withValues(alpha: 0.65))),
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
        splashColor: Colors.white.withValues(alpha: 0.06),
        highlightColor: Colors.transparent,
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color, required this.icon});
  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: color),
          const SizedBox(width: 4),
          Text(label, style: _pj(10.5, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text(text.toUpperCase(), style: _pj(9.5, c: Colors.white.withValues(alpha: 0.48), ls: 1, w: FontWeight.w600)),
  );
}

OutlineInputBorder _ob(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: c));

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
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: _ob(Colors.white.withValues(alpha: 0.09)),
        enabledBorder: _ob(Colors.white.withValues(alpha: 0.09)),
        focusedBorder: _ob(_redHi.withValues(alpha: 0.65)),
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
          child: Text(
            label,
            style: _pj(
              11.5,
              c: selected ? Colors.white : Colors.white.withValues(alpha: 0.68),
              w: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 15, color: value ? color : Colors.white.withValues(alpha: 0.5)),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _pj(12.5, c: Colors.white, w: FontWeight.w600)),
                    Text(subtitle, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5))),
                  ],
                ),
              ),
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
                  alignment: value ? Alignment.centerRight : Alignment.centerLeft,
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
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.items,
    required this.labels,
    required this.value,
    required this.onChanged,
    this.counts,
    this.itemWidth = 108,
  });

  final List<String> items;
  final Map<String, String> labels;
  final String value;
  final ValueChanged<String> onChanged;
  final Map<String, int>? counts;
  final double itemWidth;

  @override
  Widget build(BuildContext context) {
    final idx = math.max(0, items.indexOf(value));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.48),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: SizedBox(
          width: itemWidth * items.length,
          height: 34,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: _med,
                curve: Curves.easeOutBack,
                left: idx * itemWidth,
                top: 0,
                bottom: 0,
                width: itemWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFFC4153F), Color(0xFF8A0F2C)]),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final it in items)
                    SizedBox(
                      width: itemWidth,
                      height: 34,
                      child: _Tap(
                        radius: 10,
                        onTap: () => onChanged(it),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedDefaultTextStyle(
                                duration: _fast,
                                style: _pj(
                                  12,
                                  c: it == value ? Colors.white : Colors.white.withValues(alpha: 0.58),
                                  w: it == value ? FontWeight.w600 : FontWeight.w400,
                                ),
                                child: Text(labels[it] ?? it),
                              ),
                              if (counts != null && counts!.containsKey(it)) ...[
                                const SizedBox(width: 6),
                                AnimatedDefaultTextStyle(
                                  duration: _fast,
                                  style: _mono(9.5, c: it == value ? Colors.white : _gold),
                                  child: Text('${counts![it]}'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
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
    return _Glass(
      radius: 18,
      tint: _down,
      padding: const EdgeInsets.all(18),
      child: Text('Could not load your subscription.\n$message', style: _pj(12, c: _down)),
    );
  }
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _buildBox(double h, double o) {
    return Container(
      height: h,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.52 + o),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final o = 0.04 * _c.value;
        return Column(
          children: [
            _buildBox(260, o),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _buildBox(300, o)),
                const SizedBox(width: 14),
                Expanded(child: _buildBox(300, o)),
                const SizedBox(width: 14),
                Expanded(child: _buildBox(300, o)),
              ],
            ),
          ],
        );
      },
    );
  }
}
