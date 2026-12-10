// lib/features/subscription/checkout/payment_result_page.dart
//
// Shown after XPay checkout (inline confirm or redirect back). It NEVER
// assumes success: the status comes from the payments Worker, which re-reads
// the session from XPay's API (and activates the plan idempotently) before
// reporting `paid`.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:web/web.dart' as web;

import '../../../core/i18n/i18n.dart';
import '../../../providers/provider1.dart';
import '../../../shared/widgets/toast.dart';
import '../../shell/app_shell.dart';
import '../billing/billing_api.dart';
import '../subscription_page.dart' show revlinePlanInfo;
import 'checkout_kit.dart';

/// Session id carried back by XPay's redirect (`?xpay_session=…` before the hash).
abstract final class XPayReturn {
  static String? _pending;

  /// Keeps the session id from the address the app was opened with. The router
  /// calls this before its first navigation, which rewrites the address: a
  /// signed-out customer goes through login first and would lose the id.
  static void capture() {
    final sid = Uri.base.queryParameters['xpay_session'];
    if (sid != null && sid.startsWith('cs_')) _pending = sid;
  }

  /// Returns the pending session id once per page load (null afterwards).
  static String? takePending() {
    final sid = _pending;
    _pending = null;
    return sid;
  }

  /// Removes `?xpay_session=` from the address bar (keeps the hash route).
  static void clearFromUrl() {
    try {
      final loc = web.window.location;
      if (!loc.search.contains('xpay_session')) return;
      web.window.history.replaceState(null, '', '${loc.pathname}${loc.hash}');
    } catch (_) {}
  }
}

class XPayPaymentResultPage extends ConsumerStatefulWidget {
  const XPayPaymentResultPage({super.key, required this.sessionId});
  final String sessionId;

  @override
  ConsumerState<XPayPaymentResultPage> createState() => _XPayPaymentResultPageState();
}

enum _View { verifying, paid, pending, notCompleted, failed, cancelled, expired, review, error }

class _XPayPaymentResultPageState extends ConsumerState<XPayPaymentResultPage> {
  CheckoutStatus? _status;
  BillingException? _error;
  Timer? _timer;
  int _attempt = 0;
  late final DateTime _startedAt = DateTime.now();

  late final String _sid;

  @override
  void initState() {
    super.initState();
    // Capture the id first (route query, or XPay's `?xpay_session=` redirect), then tidy the URL.
    final pending = XPayReturn.takePending();
    _sid = widget.sessionId.isNotEmpty ? widget.sessionId : (pending ?? '');
    XPayReturn.clearFromUrl();
    WidgetsBinding.instance.addPostFrameCallback((_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    _timer?.cancel();
    if (_sid.isEmpty) {
      setState(() => _error = const BillingException('checkout_not_found'));
      return;
    }
    final api = await waitForBillingApi(ProviderScope.containerOf(context, listen: false));
    if (!mounted) return;
    if (api == null) {
      setState(() => _error = const BillingException('payments_not_configured'));
      return;
    }
    try {
      final s = await api.status(_sid);
      if (!mounted) return;
      setState(() {
        _status = s;
        _error = null;
      });
      _attempt++;
      final elapsed = DateTime.now().difference(_startedAt);
      // Keep verifying while XPay may still be confirming. Open sessions get a
      // short window (inline confirm returns before webhooks land); async
      // methods (kiosk/wallet) are re-checked for longer at a slower pace.
      if (s.status == 'open' && elapsed < const Duration(seconds: 40)) {
        _timer = Timer(const Duration(milliseconds: 2500), _poll);
      } else if (s.status == 'processing' && elapsed < const Duration(minutes: 10)) {
        _timer = Timer(Duration(seconds: _attempt < 10 ? 4 : 15), _poll);
      }
    } on BillingException catch (e) {
      if (!mounted) return;
      _attempt++;
      if (_attempt < 4 && e.code == 'network') {
        _timer = Timer(const Duration(seconds: 3), _poll);
        return;
      }
      setState(() => _error = e);
    }
  }

  _View get _view {
    final s = _status;
    if (s == null) return _error != null ? _View.error : _View.verifying;
    final elapsed = DateTime.now().difference(_startedAt);
    switch (s.status) {
      case 'paid':
        return _View.paid;
      case 'processing':
        return _View.pending;
      case 'failed':
        return _View.failed;
      case 'cancelled':
        return _View.cancelled;
      case 'expired':
        return _View.expired;
      case 'review':
        return _View.review;
      default:
        return elapsed < const Duration(seconds: 40) ? _View.verifying : _View.notCompleted;
    }
  }

  void _retryCheckout() {
    final plan = _status?.plan ?? '';
    context.go('/app/subscription/checkout?plan=${Uri.encodeQueryComponent(plan.isEmpty ? 'premium' : plan)}');
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    final tint = switch (view) {
      _View.paid => ckUp,
      _View.pending || _View.review || _View.verifying => ckGold,
      _View.cancelled || _View.expired || _View.notCompleted => ckCream,
      _ => ckDown,
    };
    final journey = switch (view) {
      _View.paid => 3,
      _View.verifying || _View.pending || _View.review => 2,
      _ => 1,
    };
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(child: CkBackdrop(glow: view == _View.paid ? ckRed : tint)),
        PageBody(
          maxWidth: 880,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              const Center(child: CkReveal(dy: 8, child: CkBrand(caption: 'Payment confirmation'))),
              const SizedBox(height: 22),
              Center(child: CkReveal(delay: const Duration(milliseconds: 80), dy: 8, child: CkJourney(current: journey))),
              const SizedBox(height: 28),
              AnimatedSwitcher(
                duration: Duration(milliseconds: skReduced(context) ? 0 : 460),
                switchInCurve: ckEase,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(a),
                    child: ScaleTransition(scale: Tween(begin: 0.98, end: 1.0).animate(a), child: child),
                  ),
                ),
                child: KeyedSubtree(key: ValueKey(view), child: _body(view)),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ],
    );
  }

  Widget _body(_View view) {
    switch (view) {
      case _View.verifying:
        return const _StateCard(
          visual: _Spinner(),
          tint: ckGold,
          badge: SkStatusPill(label: 'Live verification', color: ckGold, pulse: true),
          title: 'Confirming your payment',
          message: 'We are verifying the payment directly with XPay. This usually takes a few seconds — please keep this page open.',
          actions: [],
        );
      case _View.paid:
        return _SuccessView(status: _status!);
      case _View.pending:
        return _StateCard(
          visual: const _IconBadge(icon: LucideIcons.hourglass, color: ckGold),
          tint: ckGold,
          badge: const SkStatusPill(label: 'Awaiting confirmation', color: ckGold, pulse: true),
          title: 'Payment pending',
          message:
              'Your payment has been started but is not confirmed yet (for example, a kiosk or wallet payment awaiting completion). Your plan activates automatically as soon as XPay confirms it.',
          details: _detailsFor(_status!),
          actions: [
            CkButton(label: 'Check again', icon: LucideIcons.refreshCw, onTap: _poll),
            CkButton(label: 'Back to subscription', primary: false, onTap: () => context.go('/app/subscription')),
          ],
        );
      case _View.notCompleted:
        return _StateCard(
          visual: const _IconBadge(icon: LucideIcons.circleSlash, color: ckCream),
          title: 'Payment not completed',
          message: 'We have not received a confirmed payment for this checkout, so your plan has not changed. You can try again at any time.',
          actions: [
            CkButton(label: 'Try again', icon: LucideIcons.rotateCcw, onTap: _retryCheckout),
            CkButton(label: 'Check again', primary: false, onTap: _poll),
          ],
        );
      case _View.failed:
        return _StateCard(
          visual: const _IconBadge(icon: LucideIcons.xCircle, color: ckDown),
          tint: ckDown,
          title: 'Payment failed',
          message: 'The payment could not be completed and you have not been charged by REVLINE. Please try again or use another payment method.',
          actions: [
            CkButton(label: 'Try again', icon: LucideIcons.rotateCcw, onTap: _retryCheckout),
            CkButton(label: 'Back to subscription', primary: false, onTap: () => context.go('/app/subscription')),
          ],
        );
      case _View.cancelled:
      case _View.expired:
        return _StateCard(
          visual: _IconBadge(icon: view == _View.expired ? LucideIcons.timerOff : LucideIcons.x, color: ckCream),
          title: view == _View.expired ? 'Checkout expired' : 'Checkout cancelled',
          message: view == _View.expired
              ? 'This checkout expired before a payment was confirmed. Your plan has not changed.'
              : 'This checkout was cancelled before a payment was confirmed. Your plan has not changed.',
          actions: [
            CkButton(label: 'Start a new checkout', icon: LucideIcons.rotateCcw, onTap: _retryCheckout),
            CkButton(label: 'Back to subscription', primary: false, onTap: () => context.go('/app/subscription')),
          ],
        );
      case _View.review:
        return _StateCard(
          visual: const _IconBadge(icon: LucideIcons.shieldAlert, color: ckGold),
          tint: ckGold,
          title: 'Payment under review',
          message:
              'We received a payment that does not match this checkout exactly, so it needs a manual check before your plan is activated. The REVLINE team will follow up with you.',
          details: _detailsFor(_status!),
          actions: [CkButton(label: 'Back to subscription', onTap: () => context.go('/app/subscription'))],
        );
      case _View.error:
        return _StateCard(
          visual: const _IconBadge(icon: LucideIcons.wifiOff, color: ckDown),
          tint: ckDown,
          title: 'We could not verify this payment',
          message: _error?.message ?? 'Something went wrong. Please try again.',
          actions: [
            CkButton(label: 'Try again', icon: LucideIcons.refreshCw, onTap: () {
              setState(() {
                _error = null;
                _attempt = 0;
              });
              _poll();
            }),
            CkButton(label: 'Back to subscription', primary: false, onTap: () => context.go('/app/subscription')),
          ],
        );
    }
  }

  List<(String, String)> _detailsFor(CheckoutStatus s) => [
        ('Plan', s.productName.isNotEmpty ? s.productName : (revlinePlanInfo(s.plan)?.name ?? s.plan)),
        ('Amount', ckMoney(s.amount, s.currency)),
        ('Reference', s.sessionId),
      ];
}

// ───────────────────────── Success ─────────────────────────
class _SuccessView extends ConsumerWidget {
  const _SuccessView({required this.status});
  final CheckoutStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = status;
    final info = revlinePlanInfo(s.plan);
    final merchant = ref.watch(merchantProvider).asData?.value;
    final who = (merchant?.ownerName.trim().isNotEmpty ?? false) ? merchant!.ownerName.trim().split(' ').first : (merchant?.name ?? '');
    final planName = s.productName.isNotEmpty ? s.productName : 'Revline ${info?.name ?? s.plan}';
    final sub = ref.watch(subscriptionInfoProvider).asData?.value;
    final active = sub != null && sub.plan == s.plan && sub.isPaidLive;

    return CkGlass(
      strong: true,
      tint: ckRed,
      padding: EdgeInsets.zero,
      child: Stack(
        children: [
          const Positioned.fill(child: Align(alignment: Alignment(0, -1.4), child: SkBreathingGlow(color: ckUp, size: 420))),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 34, 28, 28),
            child: Column(
              children: [
                const _SuccessMark(),
                const SizedBox(height: 20),
                CkReveal(
                  delay: const Duration(milliseconds: 500),
                  child: Column(
                    children: [
                      const CkEyebrow('Payment confirmed', color: ckUp),
                      const SizedBox(height: 10),
                      Text(
                        who.isNotEmpty ? 'Congratulations, $who' : 'Congratulations',
                        textAlign: TextAlign.center,
                        style: ckText(30, c: ckCream, w: FontWeight.w800, ls: -0.8),
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Text(
                          'Welcome to $planName. Your subscription is active and every feature of your plan is ready to use.',
                          textAlign: TextAlign.center,
                          style: ckText(13.5, c: ckDim(0.7), h: 1.55),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),
                CkReveal(
                  delay: const Duration(milliseconds: 700),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: Colors.black.withValues(alpha: 0.32),
                      border: Border.all(color: ckCream.withValues(alpha: 0.09)),
                    ),
                    child: LayoutBuilder(builder: (context, c) {
                      final cols = c.maxWidth >= 560 ? 3 : (c.maxWidth >= 360 ? 2 : 1);
                      final tiles = <Widget>[
                        _Fact(label: 'Plan', value: planName, icon: info?.icon ?? LucideIcons.star, color: info?.color ?? ckGold),
                        _Fact(
                          label: 'Amount paid',
                          value: ckMoney(s.amount, s.currency),
                          sub: s.discount > 0 ? 'Saved ${ckMoney(s.discount, s.currency)}${s.coupon.isNotEmpty ? ' · ${s.coupon}' : ''}' : null,
                          icon: LucideIcons.receipt,
                          color: ckUp,
                        ),
                        _Fact(
                          label: 'Subscription status',
                          value: active ? 'Active' : 'Activating…',
                          icon: LucideIcons.checkCircle2,
                          color: active ? ckUp : ckGold,
                          pulse: !active,
                        ),
                        _Fact(label: 'Billing', value: '${s.period == 'yearly' ? 'Yearly' : 'Monthly'} · ${s.currency}', icon: LucideIcons.calendarDays, color: ckCyan),
                        _Fact(label: 'Starts', value: ckDate(s.periodStart), icon: LucideIcons.play, color: ckCream),
                        _Fact(label: 'Renews / expires', value: ckDate(s.periodEnd), icon: LucideIcons.repeat, color: ckCream),
                      ];
                      return Column(
                        children: [
                          for (var i = 0; i < tiles.length; i += cols)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (var k = 0; k < cols; k++) ...[
                                    if (k > 0) const SizedBox(width: 18),
                                    Expanded(
                                      child: i + k < tiles.length
                                          ? CkReveal(delay: Duration(milliseconds: 780 + (i + k) * 60), dy: 6, child: tiles[i + k])
                                          : const SizedBox(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          const SkPerforation(notch: 20),
                          const SizedBox(height: 4),
                          _RefRow(label: 'Invoice', value: s.invoice.isEmpty ? '—' : s.invoice),
                          const SizedBox(height: 8),
                          _RefRow(label: 'Transaction reference', value: s.sessionId),
                        ],
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 24),
                CkReveal(
                  delay: const Duration(milliseconds: 900),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      CkButton(
                        label: 'Go to the REVLINE console',
                        trailingIcon: LucideIcons.arrowRight,
                        onTap: () => context.go('/app/dashboard'),
                      ),
                      CkButton(label: 'View subscription & receipt', primary: false, onTap: () => context.go('/app/subscription')),
                    ],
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

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value, required this.icon, required this.color, this.sub, this.pulse = false});
  final String label;
  final String value;
  final String? sub;
  final IconData icon;
  final Color color;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkIconTile(icon: icon, color: color, size: 34),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: ckText(10.5, c: ckDim(0.5), w: FontWeight.w600)),
              const SizedBox(height: 2),
              Row(
                children: [
                  if (pulse) ...[SkPulseDot(color: color, size: 5), const SizedBox(width: 2)],
                  Flexible(child: Text(value, style: ckText(14, c: ckCream, w: FontWeight.w700))),
                ],
              ),
              if (sub != null) Text(sub!, style: ckText(11, c: ckGold)),
            ],
          ),
        ),
      ],
    );
  }
}

class _RefRow extends StatelessWidget {
  const _RefRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(label, style: ckText(11.5, c: ckDim(0.5))),
        const SizedBox(width: 12),
        Expanded(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Text(value, textAlign: isRtl(context) ? TextAlign.left : TextAlign.right, overflow: TextOverflow.ellipsis, style: ckMono(12, c: ckDim(0.85))),
          ),
        ),
        const SizedBox(width: 6),
        SkIconButton(
          icon: LucideIcons.copy,
          size: 28,
          tooltip: 'Copy',
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (context.mounted) Toast.show(context, title: '$label copied', message: value);
          },
        ),
      ],
    );
  }
}

// ───────────────────────── Generic state card ─────────────────────────
class _StateCard extends StatelessWidget {
  const _StateCard({required this.visual, required this.title, required this.message, required this.actions, this.details, this.tint, this.badge});
  final Widget visual;
  final String title;
  final String message;
  final List<Widget> actions;
  final List<(String, String)>? details;
  final Color? tint;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: CkGlass(
          tint: tint,
          padding: const EdgeInsets.fromLTRB(28, 34, 28, 28),
          child: Column(
            children: [
              SkPop(delay: const Duration(milliseconds: 120), child: visual),
              if (badge != null) ...[const SizedBox(height: 16), badge!],
              const SizedBox(height: 18),
              CkReveal(
                delay: const Duration(milliseconds: 200),
                dy: 8,
                child: Column(
                  children: [
                    Text(title, textAlign: TextAlign.center, style: ckText(24, c: ckCream, w: FontWeight.w800, ls: -0.5)),
                    const SizedBox(height: 10),
                    Text(message, textAlign: TextAlign.center, style: ckText(13.5, c: ckDim(0.68), h: 1.55)),
                  ],
                ),
              ),
              if (details != null) ...[
                const SizedBox(height: 20),
                CkReveal(
                  delay: const Duration(milliseconds: 300),
                  dy: 8,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: Colors.black.withValues(alpha: 0.30),
                      border: Border.all(color: ckCream.withValues(alpha: 0.08)),
                    ),
                    child: Column(
                      children: [
                        for (final d in details!) SkKv(label: d.$1, value: d.$2, mono: d.$1 == 'Reference'),
                      ],
                    ),
                  ),
                ),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 24),
                CkReveal(
                  delay: const Duration(milliseconds: 380),
                  dy: 8,
                  child: Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: actions),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 96,
      height: 96,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SkBreathingGlow(color: color, size: 96),
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color.withValues(alpha: 0.26), color.withValues(alpha: 0.06)],
              ),
              border: Border.all(color: color.withValues(alpha: 0.35)),
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.22), blurRadius: 30)],
            ),
            child: Icon(icon, size: 30, color: color),
          ),
        ],
      ),
    );
  }
}

class _Spinner extends StatefulWidget {
  const _Spinner();
  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300), value: 0.2);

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
    return SizedBox(
      width: 96,
      height: 96,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(painter: _ArcPainter(_c.value)),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 6;
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = ckCream.withValues(alpha: 0.08));
    canvas.drawCircle(c, r - 12, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = ckCream.withValues(alpha: 0.05));
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(
      rect,
      t * 2 * math.pi,
      math.pi * 0.7,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(colors: [ckGold, ckRed]).createShader(rect),
    );
    final inner = Rect.fromCircle(center: c, radius: r - 12);
    canvas.drawArc(
      inner,
      -t * 2 * math.pi,
      math.pi * 0.45,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = ckRedHi.withValues(alpha: 0.6),
    );
    final lock = Paint()..color = ckGold.withValues(alpha: 0.9);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c.translate(0, 4), width: 18, height: 14), const Radius.circular(3)), lock);
    canvas.drawArc(Rect.fromCenter(center: c.translate(0, -2), width: 12, height: 14), math.pi, math.pi, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..color = ckGold.withValues(alpha: 0.9));
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.t != t;
}

/// Ring draw → check stroke → a restrained burst of cream/gold/red sparks.
class _SuccessMark extends StatefulWidget {
  const _SuccessMark();
  @override
  State<_SuccessMark> createState() => _SuccessMarkState();
}

class _SuccessMarkState extends State<_SuccessMark> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.value > 0) return;
    if (skReduced(context)) {
      _c.value = 0.999;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      height: 150,
      child: AnimatedBuilder(animation: _c, builder: (context, _) => CustomPaint(painter: _SuccessPainter(_c.value))),
    );
  }
}

class _SuccessPainter extends CustomPainter {
  _SuccessPainter(this.t);
  final double t;

  static double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const r = 46.0;
    final ring = Curves.easeOutCubic.transform(_seg(t, 0.0, 0.45));
    final check = Curves.easeOutCubic.transform(_seg(t, 0.35, 0.7));
    final burst = _seg(t, 0.55, 1.0);

    // Glow
    canvas.drawCircle(
      c,
      r + 10,
      Paint()
        ..color = ckUp.withValues(alpha: 0.18 * ring)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
    );
    // Fill
    canvas.drawCircle(c, r * (0.6 + 0.4 * ring), Paint()..color = ckUp.withValues(alpha: 0.12 * ring));
    // Ring
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * ring,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(colors: [ckUp, ckGold, ckUp]).createShader(rect),
    );
    // Check
    if (check > 0) {
      final p1 = c.translate(-17, 1);
      final p2 = c.translate(-5, 13);
      final p3 = c.translate(19, -13);
      final path = Path()..moveTo(p1.dx, p1.dy);
      final firstLen = (p2 - p1).distance;
      final secondLen = (p3 - p2).distance;
      final drawn = (firstLen + secondLen) * check;
      if (drawn <= firstLen) {
        final q = Offset.lerp(p1, p2, drawn / firstLen)!;
        path.lineTo(q.dx, q.dy);
      } else {
        path.lineTo(p2.dx, p2.dy);
        final q = Offset.lerp(p2, p3, (drawn - firstLen) / secondLen)!;
        path.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = ckCream,
      );
    }
    // Sparks
    if (burst > 0 && burst < 1) {
      const colors = [ckGold, ckCream, ckRedHi];
      for (var i = 0; i < 14; i++) {
        final a = (i / 14) * 2 * math.pi + 0.2;
        final dist = r + 8 + 26 * Curves.easeOutCubic.transform(burst) * (i.isEven ? 1 : 0.75);
        final o = c + Offset(math.cos(a) * dist, math.sin(a) * dist);
        canvas.drawCircle(o, (i.isEven ? 2.4 : 1.6) * (1 - burst), Paint()..color = colors[i % 3].withValues(alpha: 1 - burst));
      }
    }
  }

  @override
  bool shouldRepaint(_SuccessPainter old) => old.t != t;
}
