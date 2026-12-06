// lib/features/center_code/center_code_page.dart

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:fl_chart/fl_chart.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/code_registry.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';

/* ========================================================================== */
/* Config + helpers                                                           */
/* ========================================================================== */

/// QR içeriği: <scheme>://connect?code=XXXXX-XXXX
/// Müşteri uygulaman farklı bir scheme okuyorsa sadece burayı değiştir.
const _kDeepLinkScheme = 'revline';

/// Sayfa arka planı (assets/images altında).
const _kBgAsset = 'assets/images/admin_bg_revline.png';

/// Karışan karakterler (I, O, 0, 1) yok.
const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// ───────── Design tokens ─────────
const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 320);
const _red = Color(0xFFE0123F);
const _redHi = Color(0xFFFF2E5F);
const _wine = Color(0xFF0A0508);
const _fillRedTop = Color(0xD0731030);
const _fillRedBot = Color(0xE03A0A1B);
const _up = Color(0xFF34D17A);
const _down = Color(0xFFFF3B62);
const _gold = Color(0xFFF2C46C);

TextStyle _pj(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) =>
    GoogleFonts.plusJakartaSans(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls, height: h);

TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls);

Color _fade(Color c, double k) => c.withValues(alpha: math.min(1.0, math.max(0.0, c.a * k)));

String _generateServiceCode(String merchantName) {
  final rnd = math.Random.secure();
  var prefix = merchantName.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
  if (prefix.length < 3) prefix = 'REVLN';
  if (prefix.length > 5) prefix = prefix.substring(0, 5);
  final suffix = List.generate(4, (_) => _codeAlphabet[rnd.nextInt(_codeAlphabet.length)]).join();
  return '$prefix-$suffix';
}

String _inviteText(String name, String code) {
  final center = name.trim().isEmpty ? 'our center' : name.trim();
  return 'Connect to $center\n'
      'Service code: $code\n'
      'Open the app, tap "Connect to a center" and enter the code.';
}

int _normMs(int v) => (v > 0 && v < 100000000000) ? v * 1000 : v;

StatusTone _tierTone(String tier) => switch (tier.toLowerCase()) {
  'platinum' => StatusTone.info,
  'gold' => StatusTone.accent,
  'silver' => StatusTone.neutral,
  _ => StatusTone.warning,
};

Color _toneColor(StatusTone t) {
  if (t == StatusTone.info) return const Color(0xFF74C8FF);
  if (t == StatusTone.accent) return _gold;
  if (t == StatusTone.neutral) return const Color(0xFFBDBAC4);
  return const Color(0xFFF2BE62);
}

class _SubInfo {
  const _SubInfo(this.ok, this.detail);
  final bool ok;
  final String detail;
}

_SubInfo _subInfo(AppMerchant? m) {
  if (m == null) return const _SubInfo(false, 'Loading…');
  final plan = m.plan.trim().toLowerCase();
  final now = DateTime.now().millisecondsSinceEpoch;

  if (plan == 'trial' || plan.isEmpty) {
    final ends = _normMs(m.trialEndsAt);
    if (ends <= 0) return const _SubInfo(true, 'Trial active');
    final left = ends - now;
    if (left <= 0) return const _SubInfo(false, 'Trial expired');
    final days = (left / 86400000).ceil();
    return _SubInfo(true, 'Trial · $days day${days == 1 ? '' : 's'} left');
  }

  final label = '${plan[0].toUpperCase()}${plan.substring(1)}';
  return _SubInfo(m.isActive, m.isActive ? '$label plan · active' : '$label plan · inactive');
}

Future<bool> _confirm(
    BuildContext context, {
      required String title,
      required String message,
      required String confirmLabel,
      required IconData icon,
      bool danger = false,
    }) async {
  final color = danger ? _down : _red;
  final res = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: _Glass(
          radius: 14,
          tint: const Color(0xFF3A0F1E),
          blur: 30,
          dy: 18,
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [color.withValues(alpha: 0.40), color.withValues(alpha: 0.12)],
                    ),
                    boxShadow: [BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 20, spreadRadius: -2)],
                  ),
                  child: Icon(icon, size: 19, color: Colors.white),
                ),
                const SizedBox(height: 18),
                Text(title, style: _pj(17, c: Colors.white, w: FontWeight.w700, ls: -0.3)),
                const SizedBox(height: 8),
                Text(message, style: _pj(12.5, c: Colors.white.withValues(alpha: 0.62), w: FontWeight.w400, h: 1.55)),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _ActionPill(label: 'Cancel', height: 38, onTap: () => Navigator.of(ctx).pop(false)),
                    const SizedBox(width: 10),
                    _ActionPill(label: confirmLabel, icon: icon, primary: true, height: 38, onTap: () => Navigator.of(ctx).pop(true)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return res == true;
}

/* ========================================================================== */
/* Page                                                                       */
/* ========================================================================== */

class CenterCodePage extends ConsumerStatefulWidget {
  const CenterCodePage({super.key});

  @override
  ConsumerState<CenterCodePage> createState() => _CenterCodePageState();
}

class _CenterCodePageState extends ConsumerState<CenterCodePage> {
  bool _generating = false;

  Future<void> _copy(String text, String title, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    Toast.show(context, title: title, message: message);
  }

  Future<void> _share(String name, String code) async {
    final text = _inviteText(name, code);
    try {
      final res = await SharePlus.instance.share(ShareParams(text: text));
      if (!mounted) return;
      if (res.status == ShareResultStatus.unavailable) {
        await Clipboard.setData(ClipboardData(text: text));
        if (!mounted) return;
        Toast.show(
          context,
          title: 'Invite copied',
          message: 'Share sheet is unavailable here, so the message was copied.',
        );
      } else {
        Toast.show(context, title: 'Share sheet opened', message: 'Send the code by WhatsApp, SMS or email.');
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      Toast.show(context, title: 'Invite copied', message: 'The invitation message is on your clipboard.');
    }
  }

  Future<void> _generate(AppMerchant? merchant, {required bool hasCode}) async {
    if (_generating) return;
    final mid = ref.read(currentMerchantIdProvider);
    if (mid.isEmpty) {
      Toast.show(context, title: 'Authentication Error', message: 'No active merchant session found.');
      return;
    }

    if (hasCode) {
      final ok = await _confirm(
        context,
        title: 'Generate a new code?',
        message:
        'The current code stops working immediately. Customers who are already connected keep their access, but you will need to share the new code with future customers.',
        confirmLabel: 'Generate new code',
        icon: LucideIcons.refreshCw,
        danger: true,
      );
      if (!ok || !mounted) return;
    }

    setState(() => _generating = true);
    final started = DateTime.now();
    try {
      final oldCode = (merchant?.serviceCode ?? '').trim();
      // Yeni kodu önce platform/branchCodes kayıt defterinde transaction ile rezerve et:
      // başka bir merkez / şube aynı kodu alamaz (eşzamanlı üretimde de).
      String? newCode;
      for (var i = 0; i < 8 && newCode == null; i++) {
        final candidate = _generateServiceCode(merchant?.name ?? '');
        if (candidate == oldCode) continue;
        if (await CodeRegistry.usedByOtherMerchant(mid, candidate)) continue;
        final claim = await CodeRegistry.claimCenter(mid, candidate);
        if (claim != CodeClaim.taken) newCode = candidate;
      }
      if (newCode == null) throw StateError('Could not reserve a unique code. Please try again.');

      // Merkez şube kaydı (isCenter) da aynı kodu taşır: Şubeler sayfası ve şube QR'ı eski kodu
      // göstermesin. Hepsi tek atomik güncellemede.
      final updates = <String, Object?>{
        'serviceCode': newCode,
        'codeUpdatedAt': ServerValue.timestamp,
      };
      try {
        final bs = await FirebaseDatabase.instance.ref('merchants/$mid/branches').get();
        final bv = bs.value;
        if (bv is Map) {
          bv.forEach((k, v) {
            if (v is Map && v['isCenter'] == true) updates['branches/$k/code'] = newCode;
          });
        }
      } catch (_) {}
      try {
        await FirebaseDatabase.instance.ref('merchants/$mid').update(updates);
      } catch (e) {
        await CodeRegistry.releaseCenter(mid, newCode);
        rethrow;
      }
      // Eski kod artık çalışmaz (onay penceresinde söylendiği gibi): kayıt defterinden çıkar.
      if (oldCode.isNotEmpty && oldCode != newCode) await CodeRegistry.releaseCenter(mid, oldCode);

      // Animasyon en az 1.3 sn görünsün
      final elapsed = DateTime.now().difference(started);
      const minimum = Duration(milliseconds: 1300);
      if (elapsed < minimum) await Future.delayed(minimum - elapsed);

      if (!mounted) return;
      Toast.show(
        context,
        title: hasCode ? 'New code generated' : 'Code generated',
        message: '$newCode is now your service code.',
      );
    } catch (e) {
      if (!mounted) return;
      Toast.show(context, title: 'Generation failed', message: e.toString());
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/app/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final merchantAsync = ref.watch(merchantProvider);
    final merchant = merchantAsync.asData?.value;
    final customers = ref.watch(customersProvider).asData?.value ?? <AppCustomer>[];
    final vehicles = ref.watch(vehiclesProvider).asData?.value ?? <AppVehicle>[];

    final loading = merchantAsync.isLoading && merchant == null;
    final name = merchant?.name ?? '';
    final code = merchant?.serviceCode ?? '';
    final hasCode = code.isNotEmpty && code != '------';
    final active = merchant?.codeActive ?? true;
    final wide = MediaQuery.sizeOf(context).width > 1100;

    // ---- Dynamic metrics
    final now = DateTime.now();
    final thisMonth =
        customers.where((c) => c.joinedAt.year == now.year && c.joinedAt.month == now.month).length;

    // Son 3 ay (Connections kartındaki grafik)
    final months = [for (var i = 2; i >= 0; i--) DateTime(now.year, now.month - i, 1)];
    final counts = [
      for (final m in months)
        customers.where((c) => c.joinedAt.year == m.year && c.joinedAt.month == m.month).length,
    ];
    final labels = [for (final m in months) _monthShort[m.month - 1]];
    final lastMonthCount = counts.length >= 2 ? counts[counts.length - 2] : 0;

    final sortedCustomers = [...customers]..sort((a, b) => b.joinedAt.compareTo(a.joinedAt));
    final lastConnection = sortedCustomers.isEmpty ? '—' : Fmt.ago(sortedCustomers.first.joinedAt);

    final vehiclesByOwner = <String, int>{};
    for (final v in vehicles) {
      vehiclesByOwner[v.ownerId] = (vehiclesByOwner[v.ownerId] ?? 0) + 1;
    }

    // ---- Health checks
    final sub = _subInfo(merchant);
    final checks = <_Check>[
      _Check('Code generated', hasCode, hasCode ? code : 'No code yet'),
      _Check('Accepting new customers', active && hasCode, active ? 'Code is enabled' : 'Disabled by you'),
      _Check('Subscription active', sub.ok, sub.detail),
      _Check(
        'Customers connected',
        customers.isNotEmpty,
        customers.isEmpty ? 'No connections yet' : '${customers.length} connected',
      ),
    ];
    final updatedMs = merchant?.codeUpdatedAt ?? 0;
    final healthFooter = updatedMs > 0
        ? 'Code updated ${Fmt.ago(DateTime.fromMillisecondsSinceEpoch(_normMs(updatedMs)))}'
        : 'Generated when the center was registered';

    final hero = _CodeHero(
      merchantName: name,
      code: code,
      hasCode: hasCode,
      active: active,
      loading: loading,
      generating: _generating,
      onCopyCode: () => _copy(code, 'Copied', '$code is on your clipboard.'),
      onCopyInvite: () => _copy(_inviteText(name, code), 'Invite copied', 'Paste it into WhatsApp, SMS or email.'),
      onGenerate: () => _generate(merchant, hasCode: hasCode),
    );

    final connectionsCard = _ConnectionsCard(
      connections: customers.length,
      counts: counts,
      labels: labels,
      thisMonth: thisMonth,
      lastMonth: lastMonthCount,
      delay: const Duration(milliseconds: 260),
    );

    final thisMonthCard = _StatCard(
      icon: LucideIcons.calendar,
      label: 'This month',
      delay: const Duration(milliseconds: 340),
      value: _CountUp(
        value: thisMonth.toDouble(),
        format: (v) => Fmt.number(v.round()),
        style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5),
      ),
    );

    final lastConnectionCard = _StatCard(
      icon: LucideIcons.clock,
      label: 'Last connection',
      delay: const Duration(milliseconds: 420),
      value: Text(
        lastConnection,
        maxLines: 1,
        style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5),
      ),
    );

    final kpiUnderActivity = LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 460) {
          return Row(
            children: [
              Expanded(child: thisMonthCard),
              const SizedBox(width: 14),
              Expanded(child: lastConnectionCard),
            ],
          );
        }
        return Column(
          children: [
            thisMonthCard,
            const SizedBox(height: 12),
            lastConnectionCard,
          ],
        );
      },
    );

    final health = _HealthCard(checks: checks, active: active && hasCode, footer: healthFooter);
    final instructions = _Instructions(name: name, code: hasCode ? code : 'your code');
    final recent = _RecentConnections(
      customers: sortedCustomers.take(6).toList(),
      vehiclesByOwner: vehiclesByOwner,
      thisMonth: thisMonth,
      lastConnection: lastConnection,
      onViewAll: () => context.go('/app/customers'),
    );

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
                onBack: _back,
                onShare: () {
                  if (!hasCode) {
                    Toast.show(context, title: 'No code yet', message: 'Generate your service code first.');
                    return;
                  }
                  _share(name, code);
                },
              ),
              const SizedBox(height: 22),
              const _Title(),
              const SizedBox(height: 26),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 58,
                      child: Column(
                        children: [
                          hero,
                          const SizedBox(height: 16),
                          connectionsCard,
                          const SizedBox(height: 16),
                          instructions,
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 42,
                      child: Column(
                        children: [
                          health,
                          const SizedBox(height: 16),
                          recent,
                          const SizedBox(height: 16),
                          kpiUnderActivity,
                        ],
                      ),
                    ),
                  ],
                )
              else
                Column(
                  children: [
                    hero,
                    const SizedBox(height: 16),
                    connectionsCard,
                    const SizedBox(height: 16),
                    instructions,
                    const SizedBox(height: 16),
                    health,
                    const SizedBox(height: 16),
                    recent,
                    const SizedBox(height: 16),
                    kpiUnderActivity,
                  ],
                ),
              const SizedBox(height: 16),
              _DisableCard(active: active, hasCode: hasCode),
              const SizedBox(height: 14),
            ],
          ),
        ),
      ],
    );
  }
}

/* ========================================================================== */
/* Backdrop (Static)                                                          */
/* ========================================================================== */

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
                      colors: [_wine.withValues(alpha: 0.0), _wine.withValues(alpha: 0.20), _wine.withValues(alpha: 0.80), _wine],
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
                      colors: [_wine.withValues(alpha: 0.74), _wine.withValues(alpha: 0.30), _wine.withValues(alpha: 0.0)],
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

/* ========================================================================== */
/* Glass primitives                                                           */
/* ========================================================================== */

/// Real backdrop-blur glass with a soft bevel (no hard outline), outside-only shadow,
/// smooth entrance (blur + slide), hover and press animations.
class _Glass extends StatefulWidget {
  const _Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.blur = 14,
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
          top = tint.withValues(alpha: 0.30 + 0.05 * h);
          bottom = tint.withValues(alpha: 0.05);
        } else {
          top = Colors.white.withValues(alpha: 0.085 + 0.035 * h);
          bottom = Colors.white.withValues(alpha: 0.03 + 0.015 * h);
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
                colors: [Colors.white.withValues(alpha: 0.05 * t), Colors.white.withValues(alpha: 0)],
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
            alpha: widget.shadow ? 0.26 * t * (1 + 0.25 * h) : 0,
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

/// Shadow drawn only OUTSIDE the glass so the glass itself never darkens.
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

/// Soft, beveled glass edge: light from the top-left, faint inner rim, no hard stroke.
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
            Colors.black.withValues(alpha: 0.09 * alpha),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _BevelPainter o) =>
      o.radius != radius || o.alpha != alpha || o.mix != mix || o.boost != boost || o.tint != tint;
}

/* ========================================================================== */
/* Animated primitives                                                        */
/* ========================================================================== */

/// Opacity + slide. Only for text/plain content — never wrap a blurred glass in it.
class _FadeSlide extends StatefulWidget {
  const _FadeSlide({required this.child, this.delay = Duration.zero, this.dy = 18});

  final Widget child;
  final Duration delay;
  final double dy;

  @override
  State<_FadeSlide> createState() => _FadeSlideState();
}

class _FadeSlideState extends State<_FadeSlide> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
  AnimationController(vsync: this, duration: const Duration(milliseconds: 640));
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

/// Pops in (scale + fade) after [delay].
class _Pop extends StatefulWidget {
  const _Pop({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;

  @override
  State<_Pop> createState() => _PopState();
}

class _PopState extends State<_Pop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));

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
      animation: _c,
      builder: (context, child) {
        final s = Curves.easeOutBack.transform(_c.value);
        return Opacity(
          opacity: math.min(1.0, _c.value * 1.6),
          child: Transform.scale(scale: 0.6 + 0.4 * s, child: child),
        );
      },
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
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v), style: style),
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
  late final AnimationController _c =
  AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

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
        builder: (context, _) {
          final t = _c.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: s + (s * 2) * t,
                height: s + (s * 2) * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.35 * (1 - t)),
                ),
              ),
              Container(
                width: s,
                height: s,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
              ),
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
  late final AnimationController _c =
  AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))
    ..repeat(reverse: true);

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

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color, this.pulse = false});

  final String label;
  final Color color;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(pulse ? 6 : 12, 3, 12, 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse) _PulseDot(color: color, size: 5),
          if (pulse) const SizedBox(width: 1),
          Text(label, style: _pj(11.5, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Title word with a slow travelling crimson shine.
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

/// Pill button: primary (crimson, travelling shine) or glass. Smooth hover / press / spin.
class _ActionPill extends StatefulWidget {
  const _ActionPill({
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.height = 44,
    this.spin = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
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

  @override
  void initState() {
    super.initState();
    if (widget.primary) _sh.repeat();
    if (widget.spin) _sp.repeat();
  }

  @override
  void didUpdateWidget(covariant _ActionPill old) {
    super.didUpdateWidget(old);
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
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          RotationTransition(turns: _sp, child: Icon(widget.icon, size: 15, color: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.86))),
          const SizedBox(width: 9),
        ],
        Flexible(
          child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(12.5, c: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.9), w: FontWeight.w600)),
        ),
      ],
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: _ease,
          child: AnimatedContainer(
            duration: _med,
            curve: _ease,
            height: widget.height,
            transform: Matrix4.translationValues(0, _hover ? -1.5 : 0, 0),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(r),
              color: primary ? null : Colors.white.withValues(alpha: _hover ? 0.12 : 0.065),
              gradient: primary
                  ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _hover ? const [Color(0xFFDD1A4D), Color(0xFF960F30)] : const [Color(0xFFC4153F), Color(0xFF7E0D29)],
              )
                  : null,
              boxShadow: primary
                  ? [BoxShadow(color: _red.withValues(alpha: _hover ? 0.45 : 0.30), blurRadius: _hover ? 26 : 18, offset: const Offset(0, 6), spreadRadius: -4)]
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
                                      gradient: LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0)]),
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
    );
  }
}

/* ========================================================================== */
/* Header                                                                     */
/* ========================================================================== */

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onBack, required this.onShare});
  final VoidCallback onBack;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return _FadeSlide(
      dy: 10,
      child: Row(
        children: [
          _ActionPill(label: 'Back to Dashboard', icon: LucideIcons.chevronLeft, height: 40, onTap: onBack),
          const Spacer(),
          _ActionPill(label: 'Share code', icon: LucideIcons.share2, primary: true, height: 40, onTap: onShare),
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
              Text('Service ', style: style),
              _ShineText('code', style),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _FadeSlide(
          delay: const Duration(milliseconds: 160),
          dy: 12,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Text(
              'One code per center. Every customer who uses it is attributed to you.',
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

/* ========================================================================== */
/* Scramble (generate) animation                                              */
/* ========================================================================== */

class _ScrambleCode extends StatefulWidget {
  const _ScrambleCode({
    required this.code,
    required this.scrambling,
    required this.active,
    this.placeholder = false,
  });

  final String code;
  final bool scrambling;
  final bool active;
  final bool placeholder;

  @override
  State<_ScrambleCode> createState() => _ScrambleCodeState();
}

class _ScrambleCodeState extends State<_ScrambleCode> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final Stopwatch _sw = Stopwatch()..start();
  final math.Random _rnd = math.Random();

  List<String> _display = const [];
  int _resolveStartMs = 0;
  int _lastStep = -1;
  int _resolved = 0;

  static final _slotRe = RegExp(r'[A-Za-z0-9]');

  bool _isSlot(String ch) => _slotRe.hasMatch(ch);

  List<int> _ranks(String code) {
    final r = <int>[];
    var n = 0;
    for (var i = 0; i < code.length; i++) {
      if (_isSlot(code[i])) {
        r.add(n);
        n++;
      } else {
        r.add(-1);
      }
    }
    return r;
  }

  int _slotCount(String code) => _ranks(code).where((r) => r >= 0).length;

  List<String> _buildDisplay(int resolvedCount) {
    final code = widget.code;
    final ranks = _ranks(code);
    return [
      for (var i = 0; i < code.length; i++)
        ranks[i] < 0
            ? code[i]
            : (ranks[i] < resolvedCount ? code[i] : _codeAlphabet[_rnd.nextInt(_codeAlphabet.length)]),
    ];
  }

  @override
  void initState() {
    super.initState();
    _display = _buildDisplay(0);
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didUpdateWidget(covariant _ScrambleCode old) {
    super.didUpdateWidget(old);
    if (old.code != widget.code || old.scrambling != widget.scrambling) {
      _resolveStartMs = _sw.elapsedMilliseconds;
      if (!_ticker.isActive) _ticker.start();
    }
  }

  void _onTick(Duration _) {
    final ms = _sw.elapsedMilliseconds;
    final slots = _slotCount(widget.code);
    final resolved =
    widget.scrambling ? 0 : math.max(0, ((ms - _resolveStartMs - 250) / 110).floor());
    final done = !widget.scrambling && resolved >= slots;
    final step = ms ~/ 60;

    if (step != _lastStep || done) {
      _lastStep = step;
      setState(() {
        _resolved = math.min(resolved, slots);
        _display = _buildDisplay(_resolved);
      });
    }
    if (done) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.code;
    final ranks = _ranks(code);
    final accent = widget.active ? _red : const Color(0xFF8A8794);

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < code.length; i++)
            if (ranks[i] < 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Container(
                  width: 11,
                  height: 3,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              )
            else
              _Pop(
                key: ValueKey('k$i'),
                delay: Duration(milliseconds: 120 + i * 55),
                child: Builder(builder: (context) {
                  final resolved = !widget.placeholder && !widget.scrambling && ranks[i] < _resolved;
                  final ch = widget.placeholder ? '•' : (i < _display.length ? _display[i] : code[i]);
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    width: 40,
                    height: 50,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: resolved
                            ? [accent.withValues(alpha: 0.26), accent.withValues(alpha: 0.08)]
                            : [Colors.white.withValues(alpha: 0.10), Colors.white.withValues(alpha: 0.04)],
                      ),
                      boxShadow: resolved ? [BoxShadow(color: accent.withValues(alpha: 0.26), blurRadius: 18, spreadRadius: -4)] : const [],
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: Colors.white.withValues(alpha: resolved ? 0.14 : 0.07)),
                    ),
                    child: Text(
                      ch,
                      style: _pj(20, c: resolved ? Colors.white : Colors.white.withValues(alpha: 0.5), w: FontWeight.w700),
                    ),
                  );
                }),
              ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Hero                                                                       */
/* ========================================================================== */

class _ScanPainter extends CustomPainter {
  const _ScanPainter({required this.t, required this.color});
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final corner = w * 0.26;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..color = color;
    final path = Path()
      ..moveTo(0, corner)
      ..lineTo(0, 0)
      ..lineTo(corner, 0)
      ..moveTo(w - corner, 0)
      ..lineTo(w, 0)
      ..lineTo(w, corner)
      ..moveTo(w, h - corner)
      ..lineTo(w, h)
      ..lineTo(w - corner, h)
      ..moveTo(corner, h)
      ..lineTo(0, h)
      ..lineTo(0, h - corner);
    canvas.drawPath(path, p);
    final box = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = color.withValues(alpha: 0.85);
    final s = w * 0.2;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.27, h * 0.27, s, s), const Radius.circular(2)), box);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.53, h * 0.53, s, s), const Radius.circular(2)), box);

    // travelling scan line
    final y = h * (0.1 + 0.8 * t);
    canvas.drawLine(
      Offset(w * 0.06, y),
      Offset(w * 0.94, y),
      Paint()
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.9)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
  }

  @override
  bool shouldRepaint(covariant _ScanPainter o) => o.t != t || o.color != color;
}

class _ScanTile extends StatefulWidget {
  const _ScanTile({required this.color});
  final Color color;

  @override
  State<_ScanTile> createState() => _ScanTileState();
}

class _ScanTileState extends State<_ScanTile> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 66,
      height: 66,
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white.withValues(alpha: 0.07), Colors.white.withValues(alpha: 0.02)],
        ),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(painter: _ScanPainter(t: Curves.easeInOut.transform(_c.value), color: widget.color)),
      ),
    );
  }
}

class _CodeHero extends StatelessWidget {
  const _CodeHero({
    required this.merchantName,
    required this.code,
    required this.hasCode,
    required this.active,
    required this.loading,
    required this.generating,
    required this.onCopyCode,
    required this.onCopyInvite,
    required this.onGenerate,
  });

  final String merchantName;
  final String code;
  final bool hasCode;
  final bool active;
  final bool loading;
  final bool generating;
  final VoidCallback onCopyCode;
  final VoidCallback onCopyInvite;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    final enabled = active && hasCode;
    final accent = enabled ? _red : const Color(0xFF8A8794);
    final shown = hasCode ? code : 'XXXXX-XXXX';
    final centerName = merchantName.trim().isEmpty ? 'your center' : merchantName.trim();

    final headline = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Give this to\nyour customers.', style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5, h: 1.15)),
        const SizedBox(height: 10),
        Text(
          'Customers enter this code once in the app to connect to $centerName.',
          style: _pj(12, c: Colors.white.withValues(alpha: 0.55), w: FontWeight.w400, h: 1.55),
        ),
      ],
    );

    final qr = _QrTile(code: code, hasCode: hasCode, enabled: enabled, busy: generating);

    return _Glass(
      radius: 14,
      tint: enabled ? const Color(0xFF8A1030) : null,
      delay: const Duration(milliseconds: 120),
      child: Stack(
        children: [
          PositionedDirectional(top: -90, end: -70, child: _BreathingGlow(color: accent, size: 340)),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _StatusPill(
                      label: !hasCode ? 'No code' : (active ? 'Code Active' : 'Code Disabled'),
                      color: !hasCode ? const Color(0xFFBDBAC4) : (active ? _up : _down),
                      pulse: enabled,
                    ),
                    const Spacer(),
                    Flexible(
                      child: Text(
                        merchantName.trim().isEmpty ? 'REVLINE CENTER' : merchantName.trim().toUpperCase(),
                        overflow: TextOverflow.ellipsis,
                        style: _mono(10, c: Colors.white.withValues(alpha: 0.45), ls: 3),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                LayoutBuilder(
                  builder: (context, c) {
                    if (c.maxWidth < 520) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [_ScanTile(color: _redHi), const SizedBox(width: 16), Expanded(child: headline)],
                          ),
                          const SizedBox(height: 20),
                          qr,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ScanTile(color: _redHi),
                        const SizedBox(width: 18),
                        Expanded(child: headline),
                        const SizedBox(width: 20),
                        qr,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),
                _ScrambleCode(
                  code: shown,
                  scrambling: loading || generating,
                  active: enabled,
                  placeholder: !loading && !generating && !hasCode,
                ),
                const SizedBox(height: 22),
                LayoutBuilder(
                  builder: (context, c) {
                    final copy = _ActionPill(label: 'Copy code', icon: LucideIcons.copy, primary: true, onTap: onCopyCode);
                    final invite = _ActionPill(label: 'Copy invite', icon: LucideIcons.send, onTap: onCopyInvite);
                    final regen = _ActionPill(
                      label: generating ? 'Generating...' : 'Regenerate',
                      icon: LucideIcons.refreshCw,
                      spin: generating,
                      onTap: generating ? () {} : onGenerate,
                    );
                    final gen = _ActionPill(
                      label: generating ? 'Generating...' : 'Generate code',
                      icon: LucideIcons.refreshCw,
                      primary: true,
                      spin: generating,
                      onTap: (generating || loading) ? () {} : onGenerate,
                    );
                    if (!hasCode) return Align(alignment: AlignmentDirectional.centerStart, child: gen);
                    if (c.maxWidth >= 460) {
                      return Row(
                        children: [
                          Expanded(child: copy),
                          const SizedBox(width: 10),
                          Expanded(child: invite),
                          const SizedBox(width: 10),
                          Expanded(child: regen),
                        ],
                      );
                    }
                    return Wrap(spacing: 10, runSpacing: 10, children: [copy, invite, regen]);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QrTile extends StatefulWidget {
  const _QrTile({
    required this.code,
    required this.hasCode,
    required this.enabled,
    required this.busy,
  });

  final String code;
  final bool hasCode;
  final bool enabled;
  final bool busy;

  @override
  State<_QrTile> createState() => _QrTileState();
}

class _QrTileState extends State<_QrTile> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const q = 108.0;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutBack,
      builder: (context, enter, child) => Opacity(
        opacity: math.min(1.0, enter),
        child: Transform.scale(scale: 0.88 + 0.12 * enter, child: child),
      ),
      child: AnimatedOpacity(
        duration: _med,
        opacity: widget.enabled ? 1 : 0.35,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) {
            final t = Curves.easeInOut.transform(_c.value);
            return Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: _red.withValues(alpha: widget.enabled ? 0.30 + 0.22 * t : 0),
                    blurRadius: 30 + 12 * t,
                    spreadRadius: -4,
                  ),
                ],
              ),
              child: child,
            );
          },
          child: SizedBox(
            width: q,
            height: q,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 500),
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(scale: Tween<double>(begin: 0.85, end: 1).animate(anim), child: child),
                  ),
                  child: (widget.hasCode && !widget.busy)
                      ? QrImageView(
                    key: ValueKey(widget.code),
                    data: '$_kDeepLinkScheme://connect?code=${widget.code}',
                    version: QrVersions.auto,
                    size: q,
                    gapless: true,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF0A0B0E)),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Color(0xFF0A0B0E),
                    ),
                  )
                      : Container(
                    key: const ValueKey('qr-placeholder'),
                    width: q,
                    height: q,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F2F4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(LucideIcons.lock, size: 24, color: Color(0xFF9AA0AA)),
                  ),
                ),
                if (widget.hasCode && !widget.enabled && !widget.busy)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(color: Color(0xFF0A0B0E), shape: BoxShape.circle),
                    child: const Icon(LucideIcons.eyeOff, size: 18, color: Colors.white),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Stats & Connections card                                                   */
/* ========================================================================== */

/// Decorative / data-less soft wave with a slow drift.
class _WavePainter extends CustomPainter {
  const _WavePainter({required this.color, required this.t, required this.phase});
  final Color color;
  final double t;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || t <= 0) return;
    const n = 28;
    final pts = <Offset>[
      for (var i = 0; i <= n; i++)
        Offset(
          i / n * size.width,
          size.height * (0.62 - 0.26 * (0.5 + 0.5 * math.sin(i / n * math.pi * 2.2 + phase)) - 0.12 * (0.5 + 0.5 * math.sin(i / n * math.pi * 4.6 + phase * 1.6)) - 0.18 * (i / n)),
        ),
    ];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final mid = Offset((pts[i - 1].dx + pts[i].dx) / 2, (pts[i - 1].dy + pts[i].dy) / 2);
      path.quadraticBezierTo(pts[i - 1].dx, pts[i - 1].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * t, size.height));
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.26), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.5),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WavePainter o) => o.t != t || o.phase != phase || o.color != color;
}

class _Wave extends StatefulWidget {
  const _Wave({required this.color});
  final Color color;

  @override
  State<_Wave> createState() => _WaveState();
}

class _WaveState extends State<_Wave> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1500),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(painter: _WavePainter(color: widget.color, t: t, phase: _c.value * math.pi * 2)),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.icon, required this.label, required this.value, required this.delay});
  final IconData icon;
  final String label;
  final Widget value;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 108,
      child: _Glass(
        radius: 22,
        delay: delay,
        child: Stack(
          children: [
            const Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: AlignmentDirectional.bottomEnd,
                  child: FractionallySizedBox(widthFactor: 0.62, heightFactor: 0.5, child: _Wave(color: _red)),
                ),
              ),
            ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(icon, size: 22, color: _redHi),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: value),
                          const SizedBox(height: 3),
                          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.6), w: FontWeight.w500)),
                        ],
                      ),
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

class _RevealClipper extends CustomClipper<Rect> {
  _RevealClipper(this.t);

  final double t;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * t, size.height);

  @override
  bool shouldReclip(covariant _RevealClipper old) => old.t != t;
}

class _ConnectionsCard extends StatelessWidget {
  const _ConnectionsCard({
    required this.connections,
    required this.counts,
    required this.labels,
    required this.thisMonth,
    required this.lastMonth,
    required this.delay,
  });

  final int connections;
  final List<int> counts;
  final List<String> labels;
  final int thisMonth;
  final int lastMonth;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final peak = counts.isEmpty ? 0 : counts.reduce(math.max);
    final maxY = (peak < 4 ? 4 : peak).toDouble() * 1.25;
    final total = counts.fold<int>(0, (a, b) => a + b);

    double? delta;
    if (lastMonth > 0) delta = (thisMonth - lastMonth) / lastMonth * 100;

    final up = (delta ?? (thisMonth > 0 ? 1 : 0)) >= 0;
    final deltaColor = up ? _up : _down;
    final deltaLabel = delta != null
        ? '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)}%'
        : (thisMonth > 0 ? 'New' : '—');

    final left = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.users, size: 22, color: _redHi),
            const SizedBox(width: 10),
            _CountUp(value: connections.toDouble(), format: (v) => Fmt.number(v.round()), style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5)),
          ],
        ),
        const SizedBox(height: 4),
        Text('Connections', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.6), w: FontWeight.w500)),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: deltaColor.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)),
            child: Text('$deltaLabel vs last month', style: _pj(9.5, c: deltaColor, w: FontWeight.w700)),
          ),
        ),
      ],
    );

    final chart = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Text('$total in 3 mo', style: _pj(9.5, c: Colors.white.withValues(alpha: 0.45), w: FontWeight.w500)),
        ),
        const SizedBox(height: 2),
        Expanded(
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1500),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => ClipRect(clipper: _RevealClipper(t), child: child),
            child: LineChart(
              LineChartData(
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                minX: -0.25,
                maxX: (counts.length - 1) + 0.25,
                minY: 0,
                maxY: maxY,
                lineTouchData: const LineTouchData(enabled: false),
                titlesData: FlTitlesData(
                  show: true,
                  leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 20,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        final i = value.round();
                        if (i < 0 || i >= labels.length || (value - i).abs() > 0.01) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(labels[i], style: _pj(9.5, c: Colors.white.withValues(alpha: i == labels.length - 1 ? 0.85 : 0.42), w: FontWeight.w500)),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: [
                      for (var i = 0; i < counts.length; i++) FlSpot(i.toDouble(), counts[i].toDouble()),
                    ],
                    isCurved: true,
                    curveSmoothness: 0.34,
                    gradient: const LinearGradient(colors: [Color(0xFFB4123A), _redHi]),
                    barWidth: 2.2,
                    dotData: FlDotData(
                      show: true,
                      getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                        radius: index == counts.length - 1 ? 3.8 : 2.8,
                        color: _redHi,
                        strokeWidth: 2,
                        strokeColor: const Color(0xFF1A0A10),
                      ),
                    ),
                    belowBarData: BarAreaData(
                      show: true,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [_red.withValues(alpha: 0.34), _red.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    return SizedBox(
      height: 108,
      child: _Glass(
        radius: 22,
        delay: delay,
        padding: const EdgeInsets.fromLTRB(16, 10, 14, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(flex: 5, child: left),
            const SizedBox(width: 12),
            Expanded(flex: 6, child: chart),
          ],
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Health                                                                     */
/* ========================================================================== */

class _Check {
  const _Check(this.label, this.ok, this.detail);
  final String label;
  final bool ok;
  final String detail;
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - 12) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..color = Colors.white.withValues(alpha: 0.07);
    canvas.drawCircle(center, radius, track);
    if (progress <= 0) return;
    final sweep = 2 * math.pi * progress;
    final shader = SweepGradient(
      startAngle: 0,
      endAngle: 2 * math.pi,
      colors: [color.withValues(alpha: 0.35), color, color],
      stops: const [0, 0.55, 1],
      transform: const GradientRotation(-math.pi / 2),
    ).createShader(rect);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..shader = shader
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress || old.color != color;
}

class _HealthCard extends StatelessWidget {
  const _HealthCard({required this.checks, required this.active, required this.footer});

  final List<_Check> checks;
  final bool active;
  final String footer;

  @override
  Widget build(BuildContext context) {
    final passed = checks.where((c) => c.ok).length;
    final pct = checks.isEmpty ? 0.0 : passed / checks.length;
    final color = pct >= 0.75 ? _red : (pct >= 0.5 ? _gold : _down);
    final headline = pct >= 1 ? 'All systems go' : (pct >= 0.5 ? 'Almost there' : 'Needs attention');

    final ring = TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: pct),
      duration: const Duration(milliseconds: 1400),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox(
        width: 96,
        height: 96,
        child: CustomPaint(
          painter: _RingPainter(progress: v, color: color),
          child: Center(child: Text('${(v * 100).round()}%', style: _pj(19, c: Colors.white, w: FontWeight.w700, ls: -0.4))),
        ),
      ),
    );

    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(headline, style: _pj(14.5, c: Colors.white, w: FontWeight.w700, ls: -0.2)),
        const SizedBox(height: 4),
        Text('$passed of ${checks.length} checks passing', style: _pj(11, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w400)),
      ],
    );

    final list = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < checks.length; i++)
          _FadeSlide(
            delay: Duration(milliseconds: 380 + i * 100),
            dy: 8,
            child: _checkRow(checks[i], 380 + i * 100),
          ),
      ],
    );

    return _Glass(
      radius: 14,
      delay: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.activity, size: 18, color: _redHi),
              const SizedBox(width: 10),
              Text('Code Health', style: _pj(14, c: Colors.white, w: FontWeight.w600)),
              const Spacer(),
              _StatusPill(label: active ? 'Live' : 'Off', color: active ? _up : _down, pulse: active),
            ],
          ),
          const SizedBox(height: 20),
          LayoutBuilder(builder: (context, c) {
            if (c.maxWidth >= 440) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ring,
                  const SizedBox(width: 16),
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 124), child: summary),
                  const SizedBox(width: 14),
                  Container(width: 1, height: 120, color: Colors.white.withValues(alpha: 0.08)),
                  const SizedBox(width: 14),
                  Expanded(child: list),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [ring, const SizedBox(width: 16), Expanded(child: summary)]),
                const SizedBox(height: 18),
                list,
              ],
            );
          }),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Icon(LucideIcons.clock, size: 14, color: _redHi.withValues(alpha: 0.9)),
                const SizedBox(width: 10),
                Expanded(child: Text(footer, style: _pj(11, c: Colors.white.withValues(alpha: 0.55), w: FontWeight.w400))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _checkRow(_Check c, int delayMs) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Pop(
            delay: Duration(milliseconds: delayMs + 120),
            child: AnimatedSwitcher(
              duration: _med,
              child: Container(
                key: ValueKey(c.ok),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: c.ok
                      ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF2E5F), Color(0xFFB4123A)])
                      : null,
                  color: c.ok ? null : Colors.white.withValues(alpha: 0.10),
                  boxShadow: c.ok ? [BoxShadow(color: _red.withValues(alpha: 0.40), blurRadius: 10, spreadRadius: -2)] : const [],
                ),
                child: Icon(c.ok ? LucideIcons.check : LucideIcons.x, size: 11, color: c.ok ? Colors.white : Colors.white.withValues(alpha: 0.55)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.label, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.88), w: FontWeight.w500)),
                const SizedBox(height: 1),
                Text(c.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(10, c: Colors.white.withValues(alpha: 0.4), w: FontWeight.w400)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Instructions                                                               */
/* ========================================================================== */

class _Instructions extends StatelessWidget {
  const _Instructions({required this.name, required this.code});

  final String name;
  final String code;

  @override
  Widget build(BuildContext context) {
    final center = name.trim().isEmpty ? 'your center' : name.trim();
    final steps = <(String, String)>[
      ('Share the code', 'Send it by WhatsApp, print the QR on your reception card, or add it to your invoice footer.'),
      ('Customer opens the app', 'They tap “Connect to a center” on the welcome screen.'),
      ('They enter the code', 'Customers enter $code once. Their vehicles and loyalty balance appear under $center instantly.'),
      ('You see them here', 'The new customer and their vehicles show up in Customers and Vehicles in real time.'),
    ];

    return _Glass(
      radius: 14,
      delay: const Duration(milliseconds: 500),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.checkCircle2, size: 17, color: _redHi),
              const SizedBox(width: 10),
              Text('How it works', style: _pj(14, c: Colors.white, w: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 20),
          for (var i = 0; i < steps.length; i++)
            _FadeSlide(
              delay: Duration(milliseconds: 650 + i * 120),
              dy: 10,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 30,
                    child: Column(
                      children: [
                        _Pop(
                          delay: Duration(milliseconds: 700 + i * 120),
                          child: Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [_red.withValues(alpha: 0.45), _red.withValues(alpha: 0.12)],
                              ),
                              boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.25), blurRadius: 12, spreadRadius: -3)],
                            ),
                            child: Text('${i + 1}', style: _pj(11, c: Colors.white, w: FontWeight.w700)),
                          ),
                        ),
                        if (i < steps.length - 1)
                          TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: 0, end: 1),
                            duration: Duration(milliseconds: 700 + i * 120),
                            curve: Curves.easeOutCubic,
                            builder: (context, t, _) => Container(
                              width: 1.5,
                              height: 36 * t,
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(2),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [_red.withValues(alpha: 0.5), Colors.white.withValues(alpha: 0.06)],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: i == steps.length - 1 ? 0 : 20, top: 3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(steps[i].$1, style: _pj(13, c: Colors.white, w: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(steps[i].$2, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w400, h: 1.6)),
                        ],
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

/* ========================================================================== */
/* Recent connections                                                         */
/* ========================================================================== */

class _RecentConnections extends StatefulWidget {
  const _RecentConnections({
    required this.customers,
    required this.vehiclesByOwner,
    required this.thisMonth,
    required this.lastConnection,
    required this.onViewAll,
  });

  final List<AppCustomer> customers;
  final Map<String, int> vehiclesByOwner;
  final int thisMonth;
  final String lastConnection;
  final VoidCallback onViewAll;

  @override
  State<_RecentConnections> createState() => _RecentConnectionsState();
}

class _RecentConnectionsState extends State<_RecentConnections> {
  bool _hoverAll = false;

  @override
  Widget build(BuildContext context) {
    final customers = widget.customers;
    return _Glass(
      radius: 26,
      delay: const Duration(milliseconds: 380),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.list, size: 18, color: _redHi),
              const SizedBox(width: 10),
              Text('Recent Activity', style: _pj(14, c: Colors.white, w: FontWeight.w600)),
              const Spacer(),
              MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hoverAll = true),
                onExit: (_) => setState(() => _hoverAll = false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onViewAll,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('View all', style: _pj(11.5, c: Colors.white.withValues(alpha: _hoverAll ? 1 : 0.75), w: FontWeight.w600)),
                        const SizedBox(width: 6),
                        AnimatedSlide(
                          duration: _med,
                          curve: _ease,
                          offset: Offset(_hoverAll ? 0.35 : 0, 0),
                          child: Icon(LucideIcons.arrowRight, size: 14, color: Colors.white.withValues(alpha: _hoverAll ? 1 : 0.75)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (customers.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(16)),
              child: Column(
                children: [
                  Icon(LucideIcons.users, size: 26, color: Colors.white.withValues(alpha: 0.4)),
                  const SizedBox(height: 10),
                  Text(
                    'No customers have connected yet.\nShare your code to get started.',
                    textAlign: TextAlign.center,
                    style: _pj(12, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w400, h: 1.5),
                  ),
                ],
              ),
            )
          else ...[
            // summary row with live wave
            Container(
              height: 64,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(16)),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: IgnorePointer(
                      child: Align(
                        alignment: AlignmentDirectional.bottomEnd,
                        child: FractionallySizedBox(widthFactor: 0.55, heightFactor: 0.9, child: _Wave(color: _red)),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: _red.withValues(alpha: 0.18)),
                            child: const _PulseDot(color: _redHi, size: 5),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${widget.thisMonth} new connection${widget.thisMonth == 1 ? '' : 's'} this month',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _pj(12.5, c: Colors.white, w: FontWeight.w600),
                                ),
                                const SizedBox(height: 2),
                                Text('Last connection ${widget.lastConnection}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w400)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < customers.length; i++) ...[
              _FadeSlide(
                delay: Duration(milliseconds: 520 + i * 80),
                dy: 8,
                child: _row(customers[i]),
              ),
              if (i < customers.length - 1) Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 4), color: Colors.white.withValues(alpha: 0.06)),
            ],
          ],
        ],
      ),
    );
  }

  Widget _row(AppCustomer c) {
    final count = widget.vehiclesByOwner[c.id] ?? 0;
    final tc = _toneColor(_tierTone(c.tier));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Row(
        children: [
          Avatar(name: c.name, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(12.5, c: Colors.white, w: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('$count vehicle${count == 1 ? '' : 's'}', style: _pj(10.5, c: Colors.white.withValues(alpha: 0.42), w: FontWeight.w400)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(color: tc.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
            child: Text(c.tier, style: _pj(10, c: tc, w: FontWeight.w600)),
          ),
          const SizedBox(width: 12),
          Text(Fmt.ago(c.joinedAt), style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w500)),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Disable / enable                                                           */
/* ========================================================================== */

class _GlassSwitch extends StatelessWidget {
  const _GlassSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          width: 50,
          height: 28,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: value ? null : Colors.white.withValues(alpha: 0.14),
            gradient: value ? const LinearGradient(colors: [Color(0xFFC4153F), Color(0xFF8A0F2C)]) : null,
            boxShadow: value ? [BoxShadow(color: _red.withValues(alpha: 0.4), blurRadius: 14, spreadRadius: -3)] : const [],
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutBack,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 6)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DisableCard extends ConsumerStatefulWidget {
  const _DisableCard({required this.active, required this.hasCode});

  final bool active;
  final bool hasCode;

  @override
  ConsumerState<_DisableCard> createState() => _DisableCardState();
}

class _DisableCardState extends ConsumerState<_DisableCard> {
  bool _busy = false;

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    final mid = ref.read(currentMerchantIdProvider);
    if (mid.isEmpty) return;

    if (!widget.hasCode) {
      Toast.show(context, title: 'No code yet', message: 'Generate your service code first.');
      return;
    }

    if (!value) {
      final ok = await _confirm(
        context,
        title: 'Disable the code?',
        message:
        'No new customer will be able to connect with it until you turn it back on. Customers who are already connected are not affected.',
        confirmLabel: 'Disable code',
        icon: LucideIcons.eyeOff,
        danger: true,
      );
      if (!ok || !mounted) return;
    }

    setState(() => _busy = true);
    try {
      await FirebaseDatabase.instance.ref('merchants/$mid').update({'codeActive': value});
      if (!mounted) return;
      Toast.show(
        context,
        title: value ? 'Code reactivated' : 'Code disabled',
        message: value ? 'Customers can connect again.' : 'Existing customers are unaffected.',
      );
    } catch (e) {
      if (!mounted) return;
      Toast.show(context, title: 'Update failed', message: e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    return _Glass(
      radius: 22,
      delay: const Duration(milliseconds: 600),
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          AnimatedContainer(
            duration: _med,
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
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: RotationTransition(turns: Tween<double>(begin: 0.9, end: 1).animate(a), child: c)),
              child: Icon(
                active ? LucideIcons.eyeOff : LucideIcons.eye,
                key: ValueKey(active),
                size: 17,
                color: _gold,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSwitcher(
                  duration: _med,
                  child: Text(
                    active ? 'Temporarily deactivate this code' : 'Reactivate this code',
                    key: ValueKey(active),
                    style: _pj(13, c: Colors.white, w: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  active
                      ? 'New customers cannot connect while disabled. Customers who are already connected keep their access.'
                      : 'Customers will be able to connect again immediately.',
                  style: _pj(11.5, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w400, h: 1.55),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          AnimatedSwitcher(
            duration: _fast,
            child: _busy
                ? const SizedBox(key: ValueKey('busy'), width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _redHi))
                : _GlassSwitch(key: const ValueKey('sw'), value: active, onChanged: _toggle),
          ),
        ],
      ),
    );
  }
}
