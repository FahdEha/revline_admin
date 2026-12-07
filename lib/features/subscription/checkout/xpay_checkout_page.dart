// lib/features/subscription/checkout/xpay_checkout_page.dart
//
// Premium REVLINE checkout built around XPay's secure Payment Element.
// Amounts, discounts and the coupon are computed and validated by the
// payments Worker; this page only displays them. Card details are entered in
// XPay's element and never touch REVLINE code or the database.

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/i18n/i18n.dart';
import '../../../providers/provider1.dart';
import '../../shell/app_shell.dart';
import '../billing/billing_api.dart';
import '../billing/xpay_payment_element.dart';
import '../subscription_page.dart' show revlinePlanInfo, RevlinePlanInfo;
import 'checkout_kit.dart';

class XPayCheckoutPage extends ConsumerStatefulWidget {
  const XPayCheckoutPage({super.key, required this.plan, this.method = 'xpay', this.period = 'monthly'});

  final String plan;
  final String method;

  /// 'monthly' (1 month) or 'yearly' (12 months).
  final String period;

  @override
  ConsumerState<XPayCheckoutPage> createState() => _XPayCheckoutPageState();
}

class _XPayCheckoutPageState extends ConsumerState<XPayCheckoutPage> {
  final _couponC = TextEditingController();
  final _element = XPayElementController();

  CheckoutStart? _start;
  BillingException? _error;
  bool _starting = false;

  bool _couponBusy = false;
  String? _couponError;

  List<XPayMethodInfo> _methods = const [];
  String? _selectedType;
  bool _elementReady = false;
  XPayElementError? _elementError;

  bool _paying = false;
  String? _payError;
  bool _expired = false;
  Timer? _expiryTimer;
  String _locale = 'en';

  RevlinePlanInfo? get _info => revlinePlanInfo(widget.plan);
  bool get _yearly => widget.period == 'yearly';

  @override
  void initState() {
    super.initState();
    _locale = I18n.code;
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    _couponC.dispose();
    super.dispose();
  }

  BillingApi? get _api => ref.read(billingApiProvider);

  /// Starts (or restarts) the server checkout. [coupon] '' = no coupon.
  Future<bool> _begin({String coupon = ''}) async {
    final api = _api;
    if (api == null) {
      setState(() => _error = const BillingException('payments_not_configured'));
      return false;
    }
    if (_info == null) {
      setState(() => _error = const BillingException('plan_unavailable'));
      return false;
    }
    setState(() {
      _starting = true;
      _error = null;
      _payError = null;
    });
    try {
      final s = await api.startCheckout(plan: widget.plan, method: widget.method, coupon: coupon, locale: _locale, period: widget.period);
      if (!mounted) return false;
      setState(() {
        _start = s;
        _starting = false;
        // New session → the element remounts (keyed by session id).
        _expired = false;
        _elementReady = false;
        _elementError = null;
        _methods = const [];
        _selectedType = null;
      });
      _armExpiry(s.expiresAt);
      return true;
    } on BillingException catch (e) {
      if (!mounted) return false;
      setState(() {
        _starting = false;
        if (e.isCoupon && _start != null) {
          _couponError = e.message;
        } else {
          _error = e;
        }
      });
      return false;
    }
  }

  void _armExpiry(int expiresAt) {
    _expiryTimer?.cancel();
    if (expiresAt <= 0) return;
    final wait = expiresAt - DateTime.now().millisecondsSinceEpoch;
    if (wait <= 0) {
      setState(() => _expired = true);
      return;
    }
    _expiryTimer = Timer(Duration(milliseconds: wait), () {
      if (mounted && !_paying) setState(() => _expired = true);
    });
  }

  Future<void> _applyCoupon() async {
    final code = _couponC.text.trim().toUpperCase();
    if (code.isEmpty || _couponBusy) return;
    final api = _api;
    if (api == null) return;
    setState(() {
      _couponBusy = true;
      _couponError = null;
    });
    try {
      // Validate first (no side effects) so an invalid code keeps the current checkout.
      final q = await api.quote(plan: widget.plan, coupon: code, period: widget.period);
      final c = q.coupon;
      if (c == null || !c.valid) {
        if (mounted) setState(() => _couponError = BillingException(c?.error ?? 'coupon_invalid').message);
        return;
      }
      await _begin(coupon: code);
    } on BillingException catch (e) {
      if (mounted) setState(() => _couponError = e.message);
    } finally {
      if (mounted) setState(() => _couponBusy = false);
    }
  }

  Future<void> _removeCoupon() async {
    if (_couponBusy) return;
    setState(() {
      _couponBusy = true;
      _couponError = null;
    });
    _couponC.clear();
    await _begin();
    if (mounted) setState(() => _couponBusy = false);
  }

  String _payErrorText(XPayElementError e) {
    switch (e.code) {
      case 'card_declined':
        return 'Your card was declined. Try another card or contact your bank.';
      case 'expired_card':
        return 'This card has expired. Please use another card.';
      case 'incorrect_cvc':
      case 'invalid_cvc':
        return 'The security code (CVC) is incorrect.';
      case 'insufficient_funds':
        return 'Insufficient funds on this card.';
      case 'checkout_session_expired':
        return 'This checkout has expired. Start a new one to continue.';
      case 'payment_not_ready':
      case 'incomplete':
      case 'validation_error':
        return 'Please complete your payment details.';
      case 'payment_canceled':
        return 'The payment was cancelled.';
      case 'network_error':
        return 'Network problem while contacting the payment provider. Please try again.';
      default:
        return 'The payment could not be completed. Please check your details and try again.';
    }
  }

  Future<void> _pay() async {
    final s = _start;
    if (s == null || _paying || !_elementReady || _expired) return;
    setState(() {
      _paying = true;
      _payError = null;
    });
    final user = FirebaseAuth.instance.currentUser;
    final merchant = ref.read(merchantProvider).asData?.value;
    final name = (merchant?.ownerName.trim().isNotEmpty ?? false) ? merchant!.ownerName.trim() : (merchant?.name ?? '');
    final r = await _element.confirm(email: user?.email ?? '', name: name);
    if (!mounted) return;
    if (r.ok ||
        r.error?.code == 'payment_still_confirming' ||
        r.error?.code == 'payment_in_progress' ||
        r.error?.code == 'payment_already_completed' ||
        r.error?.code == 'checkout_session_complete') {
      // Never treat this as success: the result page verifies the status with the server.
      context.go('/app/subscription/payment?session_id=${Uri.encodeQueryComponent(s.sessionId)}');
      return;
    }
    setState(() {
      _paying = false;
      _payError = _payErrorText(r.error ?? const XPayElementError('unknown'));
      if (r.error?.code == 'checkout_session_expired') _expired = true;
    });
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/app/subscription');
    }
  }

  @override
  Widget build(BuildContext context) {
    // Language switch: remount XPay's element in the new language with the same session.
    ref.listen(localeProvider, (prev, next) {
      if (next.languageCode == _locale) return;
      setState(() {
        _locale = next.languageCode;
        _elementReady = false;
        _methods = const [];
        _selectedType = null;
      });
    });
    final info = _info;
    final tint = info?.color ?? ckRed;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(child: CkBackdrop(glow: tint)),
        PageBody(
          maxWidth: 1240,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Header(onBack: _back, livemode: _start?.livemode ?? true),
              const SizedBox(height: 22),
              const CkReveal(delay: Duration(milliseconds: 80), dy: 8, child: CkJourney(current: 1)),
              const SizedBox(height: 24),
              if (_error != null && _start == null)
                _FatalState(error: _error!, onRetry: () => _begin(), onBack: _back)
              else
                LayoutBuilder(builder: (context, c) {
                  final wide = c.maxWidth >= 960;
                  final summary = _PlanSummary(info: info, start: _start, yearly: _yearly);
                  final pay = _paymentCard(context);
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: CkReveal(delay: const Duration(milliseconds: 120), child: summary)),
                        const SizedBox(width: 24),
                        Expanded(flex: 6, child: CkReveal(delay: const Duration(milliseconds: 220), child: pay)),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CkReveal(delay: const Duration(milliseconds: 120), child: summary),
                      const SizedBox(height: 18),
                      CkReveal(delay: const Duration(milliseconds: 220), child: pay),
                    ],
                  );
                }),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ],
    );
  }

  Widget _paymentCard(BuildContext context) {
    final s = _start;
    final q = s?.result.quote;
    final coupon = s?.result.coupon;
    return CkGlass(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CkSectionLabel(index: '01', text: 'Order summary'),
          const SizedBox(height: 10),
          if (q == null)
            ..._skeletonLines()
          else ...[
            CkLine(label: '${s!.result.planName.isNotEmpty ? s.result.planName : (_info?.name ?? '')} · ${_yearly ? 'Yearly' : 'Monthly'}', value: ckMoney(q.price, q.currency)),
            if (q.credit > 0)
              CkLine(label: 'Unused time credit', value: '− ${ckMoney(q.credit, q.currency)}', valueColor: ckUp, icon: LucideIcons.rotateCcw),
            if (q.discount > 0)
              CkLine(
                label: 'Coupon ${coupon?.code ?? ''}',
                value: '− ${ckMoney(q.discount, q.currency)}',
                valueColor: ckGold,
                icon: LucideIcons.ticket,
              ),
            const SkPerforation(notch: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Total due today', style: ckText(13, c: ckDim(0.75), w: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text('Includes all fees · charged in Egyptian pounds', style: ckText(10.5, c: ckDim(0.42))),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SkRoll(
                  value: q.total,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (q.total != q.price)
                        Text(
                          ckMoney(q.price, q.currency),
                          style: ckText(12.5, c: ckDim(0.4)).copyWith(decoration: TextDecoration.lineThrough, decorationColor: ckDim(0.4)),
                        ),
                      Text(ckMoney(q.total, q.currency), style: ckText(30, c: ckCream, w: FontWeight.w800, ls: -0.8)),
                    ],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          _couponSection(coupon),
          const SizedBox(height: 26),
          CkSectionLabel(
            index: '02',
            text: 'Payment method',
            trailing: _selectedType != null
                ? Flexible(child: CkChip(label: 'Selected: ${_methodName(_selectedType!)}', icon: LucideIcons.checkCircle2, color: ckUp))
                : null,
          ),
          const SizedBox(height: 12),
          _methodsRow(),
          const SizedBox(height: 14),
          _elementBox(),
          if (_payError != null) ...[
            const SizedBox(height: 14),
            CkNotice(text: _payError!),
          ],
          if (_expired) ...[
            const SizedBox(height: 14),
            CkNotice(
              text: 'This checkout expired for your security. Start a new one to continue.',
              color: ckGold,
              icon: LucideIcons.clock,
              action: CkButton(label: 'Restart', primary: false, height: 34, onTap: () => _begin(coupon: coupon?.valid == true ? coupon!.code : '')),
            ),
          ],
          const SizedBox(height: 20),
          CkButton(
            label: _paying
                ? 'Processing payment…'
                : q == null
                    ? 'Preparing secure checkout…'
                    : 'Pay ${ckMoney(q.total, q.currency)}',
            icon: _paying ? null : LucideIcons.lock,
            busy: _paying || _starting,
            expand: true,
            height: 56,
            onTap: (q != null && _elementReady && !_expired && !_starting) ? _pay : null,
          ),
          const SizedBox(height: 16),
          const _TrustRow(),
        ],
      ),
    );
  }

  List<Widget> _skeletonLines() => const [
        Padding(padding: EdgeInsets.symmetric(vertical: 7), child: CkSkeleton(height: 14)),
        Padding(padding: EdgeInsets.symmetric(vertical: 7), child: CkSkeleton(height: 14, width: 220)),
        SizedBox(height: 10),
        Align(alignment: AlignmentDirectional.centerEnd, child: CkSkeleton(height: 34, width: 180)),
      ];

  String _methodName(String type) {
    for (final m in _methods) {
      if (m.type == type) return m.displayName;
    }
    return billingMethodLabel(type);
  }

  Widget _couponSection(CouponResult? coupon) {
    final applied = coupon != null && coupon.valid;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: ckEase,
      alignment: Alignment.topCenter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (applied)
            SkPop(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(colors: [ckGold.withValues(alpha: 0.16), ckGold.withValues(alpha: 0.05)]),
                  border: Border.all(color: ckGold.withValues(alpha: 0.38)),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.badgeCheck, size: 18, color: ckGold),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(coupon.code, style: ckMono(13, c: ckGold, w: FontWeight.w700)),
                          Text('Coupon applied · you save ${ckMoney(coupon.amountOff)}', style: ckText(11.5, c: ckDim(0.7))),
                        ],
                      ),
                    ),
                    CkButton(label: 'Remove', primary: false, height: 34, busy: _couponBusy, onTap: _paying ? null : _removeCoupon),
                  ],
                ),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _couponC,
                    enabled: !_couponBusy && !_paying,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_-]')), LengthLimitingTextInputFormatter(32)],
                    onSubmitted: (_) => _applyCoupon(),
                    onChanged: (_) {
                      if (_couponError != null) setState(() => _couponError = null);
                    },
                    style: ckMono(13.5, c: ckCream, w: FontWeight.w600),
                    cursorColor: ckRedHi,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: tr('Discount or coupon code'),
                      hintStyle: ckText(12.5, c: ckDim(0.38)),
                      prefixIcon: Icon(LucideIcons.ticket, size: 16, color: ckDim(0.5)),
                      filled: true,
                      fillColor: Colors.black.withValues(alpha: 0.36),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: (_couponError != null ? ckDown : ckCream).withValues(alpha: _couponError != null ? 0.55 : 0.10)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: ckRedHi.withValues(alpha: 0.75), width: 1.4),
                      ),
                      disabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: ckCream.withValues(alpha: 0.06)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                CkButton(
                  label: 'Apply',
                  primary: false,
                  height: 48,
                  busy: _couponBusy,
                  onTap: (_start == null || _paying) ? null : _applyCoupon,
                ),
              ],
            ),
          if (_couponError != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(LucideIcons.xCircle, size: 13, color: ckDown),
                const SizedBox(width: 6),
                Expanded(child: Text(_couponError!, style: ckText(11.5, c: ckDown))),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _methodsRow() {
    if (_methods.isEmpty) {
      return const Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          CkSkeleton(height: 34, width: 96, radius: 999),
          CkSkeleton(height: 34, width: 116, radius: 999),
          CkSkeleton(height: 34, width: 84, radius: 999),
        ],
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < _methods.length; i++)
          SkPop(
            delay: Duration(milliseconds: i * 50),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: ckEase,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: _methods[i].type == _selectedType
                    ? LinearGradient(colors: [ckRed.withValues(alpha: 0.30), ckRed.withValues(alpha: 0.12)])
                    : null,
                color: _methods[i].type == _selectedType ? null : Colors.white.withValues(alpha: 0.04),
                border: Border.all(color: _methods[i].type == _selectedType ? ckRedHi.withValues(alpha: 0.7) : ckCream.withValues(alpha: 0.12)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_categoryIcon(_methods[i].category), size: 13, color: _methods[i].type == _selectedType ? ckRedHi : ckDim(0.6)),
                  const SizedBox(width: 7),
                  Text(_methods[i].displayName,
                      style: ckText(11.5, c: _methods[i].type == _selectedType ? ckCream : ckDim(0.72), w: FontWeight.w600)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  IconData _categoryIcon(String c) => switch (c) {
        'card' => LucideIcons.creditCard,
        'digital_wallet' || 'mobile_wallet' => LucideIcons.smartphone,
        'bnpl' => LucideIcons.calendarClock,
        'kiosk' => LucideIcons.store,
        'bank_transfer' => LucideIcons.building2,
        _ => LucideIcons.wallet,
      };

  /// XPay's secure element inside a "vault" frame. Only the frame is
  /// decorative: the element, its key and its callbacks are unchanged.
  Widget _elementBox() {
    final s = _start;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: const Color(0xFF14090E).withValues(alpha: 0.88),
        border: Border.all(color: _elementReady ? ckUp.withValues(alpha: 0.22) : ckCream.withValues(alpha: 0.08)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: ckCream.withValues(alpha: 0.06))),
            ),
            child: Row(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  child: _elementReady
                      ? const Icon(LucideIcons.lock, key: ValueKey('l'), size: 13, color: ckUp)
                      : const SizedBox(key: ValueKey('w'), width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.6, color: ckGold)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _elementReady ? 'Secure payment form' : 'Preparing secure checkout…',
                    overflow: TextOverflow.ellipsis,
                    style: ckText(11, c: ckDim(0.7), w: FontWeight.w600),
                  ),
                ),
                Text('XPay', style: ckMono(10.5, c: ckDim(0.45), w: FontWeight.w600)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Stack(
              children: [
                if (s != null && !_expired)
                  Opacity(
                    opacity: _elementReady ? 1 : 0.01,
                    child: XPayPaymentElement(
                      key: ValueKey('${s.sessionId}|$_locale'),
                      publishableKey: s.publishableKey,
                      clientSecret: s.clientSecret,
                      locale: _locale,
                      controller: _element,
                      onReady: () {
                        if (mounted) setState(() => _elementReady = true);
                      },
                      onMethods: (m) {
                        if (mounted) setState(() => _methods = m);
                      },
                      onChange: (st) {
                        if (mounted && st.selectedType != null && st.selectedType != _selectedType) {
                          setState(() => _selectedType = st.selectedType);
                        }
                      },
                      onError: (e) {
                        if (!mounted) return;
                        setState(() {
                          if (e.code == 'checkout_session_expired') {
                            _expired = true;
                          } else {
                            _elementError = e;
                          }
                        });
                      },
                    ),
                  ),
                if (_elementError != null)
                  CkNotice(
                    text: 'The secure payment form could not be loaded. Check your connection and try again.',
                    action: CkButton(
                      label: 'Retry',
                      primary: false,
                      height: 34,
                      onTap: () => _begin(coupon: _start?.result.coupon?.valid == true ? _start!.result.coupon!.code : ''),
                    ),
                  )
                else if (!_elementReady && !_expired)
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CkSkeleton(height: 46, radius: 12),
                      SizedBox(height: 10),
                      Row(children: [Expanded(child: CkSkeleton(height: 46, radius: 12)), SizedBox(width: 10), Expanded(child: CkSkeleton(height: 46, radius: 12))]),
                      SizedBox(height: 10),
                      CkSkeleton(height: 46, radius: 12),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Header ─────────────────────────
class _Header extends StatelessWidget {
  const _Header({required this.onBack, required this.livemode});
  final VoidCallback onBack;
  final bool livemode;

  @override
  Widget build(BuildContext context) {
    return CkReveal(
      dy: 8,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 12,
        children: [
          SkPill(
            label: 'Back to subscription',
            icon: isRtl(context) ? LucideIcons.chevronRight : LucideIcons.chevronLeft,
            height: 40,
            onTap: onBack,
          ),
          const CkBrand(),
          const CkChip(label: 'Encrypted & secure', icon: LucideIcons.shieldCheck, color: ckUp),
          if (!livemode) const CkChip(label: 'XPay test mode', icon: LucideIcons.flaskConical, color: ckCyan),
        ],
      ),
    );
  }
}

// ───────────────────────── Plan summary ─────────────────────────
class _PlanSummary extends StatelessWidget {
  const _PlanSummary({required this.info, required this.start, this.yearly = false});
  final RevlinePlanInfo? info;
  final CheckoutStart? start;
  final bool yearly;

  @override
  Widget build(BuildContext context) {
    final i = info;
    final color = i?.color ?? ckGold;
    final q = start?.result.quote;
    final serverName = start?.result.planName ?? '';
    final desc = start?.result.planDescription ?? '';
    return CkGlass(
      strong: true,
      tint: color,
      padding: EdgeInsets.zero,
      child: Stack(
        children: [
          PositionedDirectional(top: -100, end: -80, child: SkBreathingGlow(color: color, size: 340)),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 26, 26, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(child: CkEyebrow('Your plan')),
                    SkStatusPill(label: yearly ? 'Yearly' : 'Monthly', color: color, icon: LucideIcons.calendarDays),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    SkPop(delay: const Duration(milliseconds: 260), child: SkIconTile(icon: i?.icon ?? LucideIcons.star, color: color, size: 56, glow: true)),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            serverName.isNotEmpty ? serverName : 'Revline ${i?.name ?? ''}',
                            style: ckText(24, c: ckCream, w: FontWeight.w800, ls: -0.5),
                          ),
                          const SizedBox(height: 3),
                          Text(i?.tagline ?? '', style: ckText(12.5, c: ckDim(0.62))),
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
                    if (q == null)
                      const CkSkeleton(height: 40, width: 170)
                    else
                      Text(ckMoney(q.price, q.currency), style: ckText(42, c: ckCream, w: FontWeight.w800, ls: -1.4, h: 1)),
                    Padding(padding: const EdgeInsets.only(bottom: 5), child: Text(yearly ? '/ year' : '/ month', style: ckText(13, c: ckDim(0.55)))),
                  ],
                ),
                if (desc.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(desc, style: ckText(12, c: ckDim(0.55), h: 1.5)),
                ],
                const SizedBox(height: 18),
                const CkHairline(),
                Text("What's included", style: ckText(12, c: ckDim(0.6), w: FontWeight.w700)),
                const SizedBox(height: 12),
                for (var k = 0; k < (i?.features.length ?? 0); k++)
                  CkReveal(
                    delay: Duration(milliseconds: 300 + k * 60),
                    dy: 6,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 20,
                            height: 20,
                            margin: const EdgeInsets.only(top: 1),
                            decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.16)),
                            child: Icon(LucideIcons.check, size: 12, color: color),
                          ),
                          const SizedBox(width: 11),
                          Expanded(child: Text(i!.features[k], style: ckText(13, c: ckDim(0.86), h: 1.45))),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: Colors.black.withValues(alpha: 0.28),
                    border: Border.all(color: ckCream.withValues(alpha: 0.08)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(LucideIcons.zap, size: 15, color: ckGold),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          yearly
                              ? 'Billed yearly — 12 months of access. Your plan activates as soon as XPay confirms the payment — no manual review.'
                              : 'Billed monthly. Your plan activates as soon as XPay confirms the payment — no manual review.',
                          style: ckText(11.5, c: ckDim(0.66), h: 1.5),
                        ),
                      ),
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

class _TrustRow extends StatelessWidget {
  const _TrustRow();

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, String text) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: ckDim(0.55)),
              const SizedBox(width: 6),
              Text(text, style: ckText(10.5, c: ckDim(0.55))),
            ],
          ),
        );
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            item(LucideIcons.lock, 'TLS encrypted'),
            item(LucideIcons.shieldCheck, '3-D Secure'),
            item(LucideIcons.badgeCheck, 'Processed by XPay'),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'Your card details are entered in XPay’s secure form and are never stored by REVLINE.',
          textAlign: TextAlign.center,
          style: ckText(10.5, c: ckDim(0.4), h: 1.45),
        ),
      ],
    );
  }
}

class _FatalState extends StatelessWidget {
  const _FatalState({required this.error, required this.onRetry, required this.onBack});
  final BillingException error;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final soft = error.code == 'no_payment_due' || error.code == 'manual_payment_under_review' || error.code == 'payment_in_progress';
    final color = soft ? ckGold : ckDown;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: CkReveal(
          delay: const Duration(milliseconds: 120),
          child: CkGlass(
            tint: color,
            padding: const EdgeInsets.fromLTRB(30, 34, 30, 28),
            child: Column(
              children: [
                SkPop(delay: const Duration(milliseconds: 260), child: SkIconTile(icon: soft ? LucideIcons.info : LucideIcons.alertTriangle, color: color, size: 64, glow: true)),
                const SizedBox(height: 18),
                Text(
                  soft ? 'Nothing to pay by card right now' : 'Checkout unavailable',
                  textAlign: TextAlign.center,
                  style: ckText(22, c: ckCream, w: FontWeight.w800, ls: -0.4),
                ),
                const SizedBox(height: 8),
                Text(error.message, textAlign: TextAlign.center, style: ckText(13, c: ckDim(0.66), h: 1.5)),
                const SizedBox(height: 24),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    CkButton(label: 'Back to subscription', primary: soft, onTap: onBack),
                    if (!soft) CkButton(label: 'Try again', icon: LucideIcons.refreshCw, onTap: onRetry),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
