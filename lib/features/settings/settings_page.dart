import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/cloudinary_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/toast.dart';
import '../migration/data_migration_section.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';

// ───────────────────────── Tokens ─────────────────────────
const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 200);
const _med = Duration(milliseconds: 360);
// Dolu (gradient) yüzeyler üstündeki ikon/yazı rengi.
const _ink = Colors.white;

// Inventory / Customers ile aynı palet
const _bgInk = Color(0xFF080507);
const _accent = Color(0xFFEF233C);
const _rose = Color(0xFFFF4D6D);
const _roseSoft = Color(0xFFFB7185);
const _emeraldSoft = Color(0xFF22C55E);
const _muted = Color(0x99FFFFFF); // %60 beyaz
const _faint = Color(0x66FFFFFF); // %40 beyaz

// Route (app_shell'deki path ile aynı olmalı)
const _branchesRoute = '/app/branches';
const _centerLogoAsset = 'assets/images/r_logo.png';

TextStyle _outfit(double s, {Color? c, FontWeight w = FontWeight.w600, double? ls}) =>
    GoogleFonts.outfit(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls);
TextStyle _inter(double s, {Color? c, FontWeight w = FontWeight.w400, double? ls, double? h}) =>
    GoogleFonts.inter(fontSize: s, color: c ?? AppColors.textSecondary, fontWeight: w, letterSpacing: ls, height: h);
TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? AppColors.textPrimary, fontWeight: w);

// ───────────────────────── Helpers ─────────────────────────
const _dayNames = {
  'mon': 'Monday',
  'tue': 'Tuesday',
  'wed': 'Wednesday',
  'thu': 'Thursday',
  'fri': 'Friday',
  'sat': 'Saturday',
  'sun': 'Sunday',
};
const _swatches = ['#8B1528', '#A62B3F', '#C9A227', '#2F6BFF', '#00B386', '#00EEFF', '#7A4DFF', '#FF8A00', '#E11D48', '#1F2937'];
const _payOptions = ['Cash', 'Card', 'InstaPay', 'Vodafone Cash', 'Bank transfer', 'Cheque'];

String _initials(String n) {
  final p = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  if (p.length == 1) return p[0][0].toUpperCase();
  return (p[0][0] + p[1][0]).toUpperCase();
}

Color? _parseHex(String s) {
  final t = s.trim().replaceAll('#', '');
  if (t.length != 6) return null;
  final v = int.tryParse('FF$t', radix: 16);
  return v == null ? null : Color(v);
}

String _normHex(String s) => '#${s.trim().replaceAll('#', '').toUpperCase()}';

TimeOfDay _tod(String s) {
  final p = s.split(':');
  return TimeOfDay(hour: int.tryParse(p[0]) ?? 9, minute: p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0);
}

String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
int _mins(String s) {
  final t = _tod(s);
  return t.hour * 60 + t.minute;
}

String _msg(Object e) => e is StateError ? e.message : '$e';

Future<void> _copy(BuildContext ctx, String label, String value) async {
  await Clipboard.setData(ClipboardData(text: value));
  if (!ctx.mounted) return;
  Toast.show(ctx, title: '$label copied', message: value);
}

Future<void> _try(BuildContext ctx, Future<void> Function() f, {String? title, String message = ''}) async {
  try {
    await f();
    if (!ctx.mounted) return;
    if (title != null) Toast.show(ctx, title: title, message: message);
  } catch (e) {
    if (!ctx.mounted) return;
    Toast.show(ctx, title: 'Could not update', message: _msg(e), tone: StatusTone.warning);
  }
}

Future<T?> _showSheetDialog<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 400),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: _ease, reverseCurve: Curves.easeInCubic);
      final pop = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8 * fade.value, sigmaY: 8 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(move),
              child: ScaleTransition(scale: Tween<double>(begin: 0.92, end: 1).animate(pop), child: child),
            ),
          ),
        ],
      );
    },
  );
}

// ───────────────────────── Sections ─────────────────────────
class _Sec {
  const _Sec(this.key, this.title, this.sub, this.icon, this.color);
  final String key;
  final String title;
  final String sub;
  final IconData icon;
  final Color color;
}

final _secs = <_Sec>[
  _Sec('profile', 'Center Profile', 'Name, contact and brand', CupertinoIcons.person, _accent),
  _Sec('branches', 'Branches', 'Locations of your center', CupertinoIcons.building_2_fill, AppColors.cyan),
  _Sec('hours', 'Working Hours', 'When customers can visit', CupertinoIcons.clock, AppColors.jade),
  _Sec('booking', 'Bookings', 'Slots, limits and approvals', CupertinoIcons.calendar, AppColors.plasma),
  _Sec('billing', 'Payments', 'Tax, invoices, payment methods', CupertinoIcons.creditcard, AppColors.amber),
  _Sec('notifications', 'Notifications', 'Alerts you receive', CupertinoIcons.bell, AppColors.crimson),
  _Sec('subscription', 'Subscription', 'Plan and usage', CupertinoIcons.star_fill, _accent),
  _Sec('security', 'Security & Account', 'Password and session', CupertinoIcons.lock, AppColors.plasma),
  _Sec('migration', 'Data Migration', 'Import & export from other systems', CupertinoIcons.arrow_2_squarepath, AppColors.cyan),
  _Sec('data', 'Data & Privacy', 'Export or delete', CupertinoIcons.arrow_down_doc, AppColors.textSecondary),
];
_Sec _secOf(String k) => _secs.firstWhere((e) => e.key == k, orElse: () => _secs.first);

class _PlanInfo {
  const _PlanInfo(this.key, this.name, this.price, this.branches, this.brand, this.loyalty, this.parts);
  final String key;
  final String name;
  final int price;
  final String branches;
  final bool brand;
  final bool loyalty;
  final bool parts;
}

// brand = özel renkler (Premium+) · loyalty alanı = haftalık e-posta raporu (Enterprise) · parts kullanılmıyor
const _plans = [
  _PlanInfo('standard', 'Standard', 2000, '1 branch', false, false, false),
  _PlanInfo('premium', 'Premium', 3500, '2 branches', true, false, false),
  _PlanInfo('enterprise', 'Enterprise', 5000, 'Up to 4 branches', true, true, false),
];

// ───────────────────────── Glass kit ─────────────────────────
// Stroke eklenmeden daha belirgin ve koyu buzlu cam yüzey.
class _Glass extends StatelessWidget {
  const _Glass({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
    this.tint,
    this.sigma = 26,
    this.alpha = 0.14,
    this.darkness = 0.28,
    this.delay,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? tint;
  final double sigma;
  final double alpha;
  final double darkness;

  /// null = inherit the stagger of the surrounding [_FadeSlide].
  final Duration? delay;

  @override
  Widget build(BuildContext context) {
    final d = delay ?? _Stagger.of(context);
    final total = 560 + d.inMilliseconds;
    final base = tint ?? Colors.white;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(d.inMilliseconds / total, 1, curve: _ease),
      builder: (_, t, c) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma * t + 0.01, sigmaY: sigma * t + 0.01),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: darkness * t),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  base.withValues(alpha: (alpha + 0.04) * t),
                  Colors.black.withValues(alpha: (darkness + 0.08) * t),
                ],
              ),
            ),
            child: Opacity(opacity: t, child: c),
          ),
        ),
      ),
      child: child,
    );
  }
}

class _PageBackdrop extends StatelessWidget {
  const _PageBackdrop();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: _bgInk)),
        Positioned.fill(
          child: RtlMirror(child: Image.asset(
            'assets/images/admin_bg.png',
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          )),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.2, 0.42, 0.7, 1],
                colors: [
                  _bgInk.withValues(alpha: 0.08),
                  _bgInk.withValues(alpha: 0.38),
                  _bgInk.withValues(alpha: 0.82),
                  _bgInk.withValues(alpha: 0.94),
                  _bgInk.withValues(alpha: 0.98),
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.95, 1.05),
                radius: 0.85,
                colors: [_accent.withValues(alpha: 0.16), _accent.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _KpiTile extends StatefulWidget {
  const _KpiTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.fmt,
    required this.sub,
    required this.subColor,
    required this.onTap,
    this.dot = false,
    this.delay = Duration.zero,
  });
  final IconData icon;
  final Color iconColor;
  final String label;
  final double value;
  final String Function(double) fmt;
  final String sub;
  final Color subColor;
  final VoidCallback? onTap;
  final bool dot;
  final Duration delay;

  @override
  State<_KpiTile> createState() => _KpiTileState();
}

class _KpiTileState extends State<_KpiTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return MouseRegion(
      cursor: w.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedSlide(
        duration: _med,
        curve: _ease,
        offset: Offset(0, _hover ? -0.035 : 0),
        child: _Tap(
          radius: 20,
          onTap: w.onTap,
          // KPI blur hafifletildi (sigma: 13) ve koyulaştırıldı (darkness: 0.44) ki arka plan daha belirgin görünsün.
          child: _Glass(
            radius: 20,
            delay: w.delay,
            sigma: 13,
            alpha: 0.11,
            darkness: 0.44,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: _med,
                  curve: _ease,
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [w.iconColor.withValues(alpha: 0.42), w.iconColor.withValues(alpha: 0.14)]),
                    boxShadow: [BoxShadow(color: w.iconColor.withValues(alpha: _hover ? 0.32 : 0.14), blurRadius: 16)],
                  ),
                  child: Icon(w.icon, size: 17, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(w.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10.5, c: _muted)),
                      const SizedBox(height: 1),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: w.value),
                        duration: const Duration(milliseconds: 800),
                        curve: _ease,
                        builder: (_, v, __) => FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(w.fmt(v), maxLines: 1, style: _outfit(16, w: FontWeight.w700, ls: -0.2)),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (w.dot) ...[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: w.subColor,
                                boxShadow: [BoxShadow(color: w.subColor.withValues(alpha: 0.7), blurRadius: 6)],
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Flexible(child: Text(w.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(9.5, c: w.subColor, w: FontWeight.w500))),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedContainer(
                  duration: _fast,
                  curve: _ease,
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: _hover ? 0.16 : 0.08)),
                  child: AnimatedSlide(
                    duration: _fast,
                    curve: _ease,
                    offset: Offset(_hover ? 0.06 : 0, 0),
                    child: const Icon(CupertinoIcons.chevron_right, size: 12, color: Color(0xCCFFFFFF)),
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

class _GlassActionBtn extends StatelessWidget {
  const _GlassActionBtn({required this.label, required this.icon, required this.onTap, this.mono = false});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.28),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.10),
        splashColor: Colors.white.withValues(alpha: 0.06),
        highlightColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: const Color(0xCCFFFFFF)),
              const SizedBox(width: 7),
              Text(label, style: mono ? _mono(11, c: const Color(0xEEFFFFFF)) : _inter(11, c: const Color(0xEEFFFFFF), w: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Page ─────────────────────────
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  String? _sec;
  int _dir = 1;

  void _open(String? k) => setState(() {
    _dir = k == null ? -1 : 1;
    _sec = k;
  });

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(centerSettingsProvider);
    final s = async.asData?.value;

    return Stack(
      children: [
        const Positioned.fill(child: _PageBackdrop()),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _FadeSlide(fade: false, dy: 8, child: _HeaderBar(s: s)),
              const SizedBox(height: 20),
              if (async.isLoading && s == null)
                const _Skeleton()
              else if (async.hasError)
                _ErrorBox(message: '${async.error}')
              else if (s == null)
                  const _Empty()
                else ...[
                    _FadeSlide(fade: false, delay: const Duration(milliseconds: 40), child: _KpiStrip(s: s, onOpen: _open)),
                    const SizedBox(height: 18),
                    _body(s),
                  ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ],
    );
  }

  Widget _switcher({required Widget child, required double dx, required int ms}) {
    return AnimatedSwitcher(
      duration: Duration(milliseconds: ms),
      switchInCurve: _ease,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (child, a) {
        final slide = SlideTransition(position: Tween<Offset>(begin: Offset(dx, 0), end: Offset.zero).animate(a), child: child);
        return AnimatedBuilder(
          animation: a,
          builder: (_, __) => a.status == AnimationStatus.reverse ? Opacity(opacity: a.value, child: slide) : slide,
        );
      },
      child: child,
    );
  }

  Widget _body(AppCenterSettings s) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 920;
      final sec = _sec ?? (wide ? 'profile' : null);
      final rail = _NavRail(s: s, selected: sec, onSelect: _open, compact: !wide);

      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 276, child: _FadeSlide(fade: false, delay: const Duration(milliseconds: 80), child: rail)),
            const SizedBox(width: 20),
            Expanded(
              child: _switcher(
                dx: 0.02,
                ms: 340,
                child: KeyedSubtree(key: ValueKey(sec), child: _Detail(sec: sec!, s: s, onOpen: _open)),
              ),
            ),
          ],
        );
      }

      return _switcher(
        dx: 0.08 * _dir,
        ms: 380,
        child: sec == null
            ? KeyedSubtree(key: const ValueKey('list'), child: rail)
            : KeyedSubtree(key: ValueKey(sec), child: _Detail(sec: sec, s: s, onBack: () => _open(null), onOpen: _open)),
      );
    });
  }
}

// ───────────────────────── Header ─────────────────────────
class _HeaderBar extends StatelessWidget {
  const _HeaderBar({required this.s});
  final AppCenterSettings? s;

  @override
  Widget build(BuildContext context) {
    final cs = s;
    final actions = <Widget>[
      if (cs != null) _PlanBadge(s: cs),
      if (cs != null)
        _GlassActionBtn(
          label: cs.serviceCode.isEmpty ? 'No code' : cs.serviceCode,
          icon: CupertinoIcons.doc_on_doc,
          mono: true,
          onTap: cs.serviceCode.isEmpty ? null : () => _copy(context, 'Service code', cs.serviceCode),
        ),
    ];

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Glass(
          radius: 20,
          sigma: 18,
          tint: _accent,
          alpha: 0.16,
          darkness: 0.30,
          delay: Duration.zero,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(CupertinoIcons.settings, size: 13, color: _rose),
              const SizedBox(width: 7),
              Text('Settings', style: _inter(11, c: const Color(0xEEFFFFFF), w: FontWeight.w500)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text('Settings', style: _outfit(28, w: FontWeight.w700, ls: -0.6)),
        const SizedBox(height: 4),
        Text('Manage your center settings and customize your workspace.', maxLines: 2, overflow: TextOverflow.ellipsis, style: _inter(12, c: _muted)),
      ],
    );

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 720) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: titleBlock),
            if (actions.isNotEmpty) ...[
              const SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 8), actions[i]]
                ],
              ),
            ],
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleBlock,
          if (actions.isNotEmpty) ...[const SizedBox(height: 14), Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions)],
        ],
      );
    });
  }
}

// ───────────────────────── KPI strip ─────────────────────────
class _KpiStrip extends StatelessWidget {
  const _KpiStrip({required this.s, required this.onOpen});
  final AppCenterSettings s;
  final ValueChanged<String?> onOpen;

  @override
  Widget build(BuildContext context) {
    final lim = s.branchLimit;
    final days = math.max(0, ((s.trialEndsAt - DateTime.now().millisecondsSinceEpoch) / 86400000).ceil());
    final planName = s.plan.isEmpty ? 'Trial' : s.plan[0].toUpperCase() + s.plan.substring(1);
    final price = _plans.where((p) => p.key == s.plan).map((p) => p.price).cast<int?>().firstWhere((_) => true, orElse: () => null);
    final free = lim == null ? null : math.max(0, lim - s.branchesUsed);
    final subTone = s.isExpired ? _accent : (s.isTrial ? AppColors.amber : _emeraldSoft);

    final tiles = <Widget>[
      _KpiTile(
        icon: CupertinoIcons.star_fill,
        iconColor: _rose,
        label: 'Plan',
        value: 1,
        fmt: (_) => planName,
        sub: price == null ? (s.isTrial ? 'Free trial running' : 'No plan selected') : '$price EGP / month',
        subColor: _muted,
        onTap: () => onOpen('subscription'),
      ),
      _KpiTile(
        icon: CupertinoIcons.arrow_branch,
        iconColor: _rose,
        label: 'Branches',
        value: s.branchesUsed.toDouble(),
        fmt: (v) => lim == null ? '${v.round()}' : '${v.round()} / $lim',
        sub: lim == null ? 'Unlimited on your plan' : '$free slot(s) free',
        subColor: (free == null || free > 0) ? _emeraldSoft : AppColors.amber,
        dot: true,
        delay: const Duration(milliseconds: 60),
        onTap: () => onOpen('branches'),
      ),
      _KpiTile(
        icon: s.isExpired ? CupertinoIcons.exclamationmark_triangle : (s.isTrial ? CupertinoIcons.clock : CupertinoIcons.check_mark_circled),
        iconColor: s.isExpired ? _accent : (s.isTrial ? AppColors.amber : _emeraldSoft),
        label: 'Subscription',
        value: 1,
        fmt: (_) => s.isExpired ? 'Expired' : (s.isTrial ? '${days}d left' : 'Active'),
        sub: s.isExpired ? 'Renew to unlock the system' : (s.isTrial ? 'Trial period' : 'Everything is up to date'),
        subColor: subTone,
        delay: const Duration(milliseconds: 120),
        onTap: () => onOpen('subscription'),
      ),
    ];

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 720) {
        return Row(children: [
          for (var i = 0; i < tiles.length; i++) ...[
            Expanded(child: tiles[i]),
            if (i != tiles.length - 1) const SizedBox(width: 14),
          ],
        ]);
      }
      return Column(children: [
        for (var i = 0; i < tiles.length; i++) ...[
          SizedBox(width: double.infinity, child: tiles[i]),
          if (i != tiles.length - 1) const SizedBox(height: 10),
        ],
      ]);
    });
  }
}

// ───────────────────────── Nav rail ─────────────────────────
class _NavRail extends StatelessWidget {
  const _NavRail({required this.s, required this.selected, required this.onSelect, this.compact = false});
  final AppCenterSettings s;
  final String? selected;
  final ValueChanged<String> onSelect;
  final bool compact;

  String _trail(String key) {
    switch (key) {
      case 'branches':
        final lim = s.branchLimit;
        return '${s.branchesUsed}${lim == null ? '' : '/$lim'}';
      case 'subscription':
        return s.plan.isEmpty ? '' : s.plan[0].toUpperCase() + s.plan.substring(1);
      default:
        return '';
    }
  }

  Widget _group(String title, List<String> keys) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 6),
        child: Text(title.toUpperCase(), style: _inter(9, c: const Color(0x55FFFFFF), ls: 1.3, w: FontWeight.w500)),
      ),
      for (final k in keys) _NavRow(sec: _secOf(k), selected: selected == k, trail: _trail(k), chevron: compact, onTap: () => onSelect(k)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (compact) ...[
          _RailHero(s: s),
          const SizedBox(height: 14),
        ],
        _Glass(
          radius: 24,
          padding: EdgeInsets.zero,
          child: Stack(
            children: [
              PositionedDirectional(start: 0, end: 0, bottom: 0, height: 96, child: IgnorePointer(child: CustomPaint(painter: _RailWavePainter(color: _accent)))),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 84),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _group('Center', ['profile', 'branches', 'hours', 'booking']),
                    _group('Business', ['billing', 'notifications', 'migration']),
                    _group('Account', ['subscription', 'security', 'data']),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RailWavePainter extends CustomPainter {
  _RailWavePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final back = Path()
      ..moveTo(0, h * 0.62)
      ..cubicTo(w * 0.28, h * 0.12, w * 0.55, h * 0.98, w, h * 0.34)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      back,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.0), color.withValues(alpha: 0.42)]).createShader(Offset.zero & size),
    );
    final front = Path()
      ..moveTo(0, h * 0.82)
      ..cubicTo(w * 0.32, h * 0.46, w * 0.62, h * 1.02, w, h * 0.58)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      front,
      Paint()
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.10), color.withValues(alpha: 0.55)]).createShader(Offset.zero & size),
    );
    final line = Path()
      ..moveTo(0, h * 0.82)
      ..cubicTo(w * 0.32, h * 0.46, w * 0.62, h * 1.02, w, h * 0.58);
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.16),
    );
  }

  @override
  bool shouldRepaint(covariant _RailWavePainter old) => old.color != color;
}

class _NavRow extends StatefulWidget {
  const _NavRow({required this.sec, required this.selected, required this.trail, required this.onTap, this.chevron = false});
  final _Sec sec;
  final bool selected;
  final String trail;
  final bool chevron;
  final VoidCallback onTap;

  @override
  State<_NavRow> createState() => _NavRowState();
}

class _NavRowState extends State<_NavRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final sec = widget.sec;
    final sel = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: _Tap(
        radius: 16,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _med,
          curve: _ease,
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: sel ? LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [_accent.withValues(alpha: 0.36), _accent.withValues(alpha: 0.07)]) : null,
            color: (!sel && _hover) ? Colors.white.withValues(alpha: 0.05) : Colors.transparent,
          ),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: AlignmentDirectional.centerStart,
            children: [
              PositionedDirectional(
                start: -18,
                top: 6,
                bottom: 6,
                child: AnimatedContainer(
                  duration: _med,
                  curve: _ease,
                  width: sel ? 3 : 0,
                  decoration: BoxDecoration(
                    color: _rose,
                    borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
                    boxShadow: sel ? [BoxShadow(color: _accent.withValues(alpha: 0.9), blurRadius: 12)] : const [],
                  ),
                ),
              ),
              Row(
                children: [
                  AnimatedContainer(
                    duration: _med,
                    curve: _ease,
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: sel ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF4D6D), Color(0xFFB3123A)]) : null,
                      color: sel ? null : Colors.transparent,
                      boxShadow: sel ? [BoxShadow(color: _accent.withValues(alpha: 0.45), blurRadius: 14)] : const [],
                    ),
                    child: Icon(sec.icon, size: 15, color: sel ? _ink : (_hover ? const Color(0xCCFFFFFF) : const Color(0x88FFFFFF))),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: AnimatedDefaultTextStyle(
                      duration: _fast,
                      style: _inter(12.5, c: sel ? Colors.white : (_hover ? Colors.white : const Color(0xCCFFFFFF)), w: sel ? FontWeight.w600 : FontWeight.w500),
                      child: Text(sec.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  if (widget.trail.isNotEmpty) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Text(widget.trail, style: _mono(10, c: _muted))),
                  if (widget.chevron)
                    AnimatedSlide(
                      duration: _fast,
                      curve: _ease,
                      offset: Offset(_hover ? 0.2 : 0, 0),
                      child: const Padding(padding: EdgeInsetsDirectional.only(end: 4), child: Icon(CupertinoIcons.chevron_right, size: 12, color: Color(0x66FFFFFF))),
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

class _RailHero extends StatelessWidget {
  const _RailHero({required this.s});
  final AppCenterSettings s;

  @override
  Widget build(BuildContext context) {
    final c1 = _parseHex(s.primaryColor) ?? _accent;
    return _Glass(
      radius: 22,
      padding: const EdgeInsets.all(14),
      tint: c1,
      alpha: 0.14,
      darkness: 0.30,
      child: Row(
        children: [
          _Logo(url: s.logoUrl, name: s.name, color: c1, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _outfit(15, w: FontWeight.w700)),
                const SizedBox(height: 1),
                Text(s.ownerName.isEmpty ? s.email : s.ownerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11, c: _muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanBadge extends StatelessWidget {
  const _PlanBadge({required this.s});
  final AppCenterSettings s;

  @override
  Widget build(BuildContext context) {
    if (s.isExpired) return const _Badge(label: 'Expired', color: AppColors.crimson, icon: CupertinoIcons.exclamationmark_triangle);
    if (s.isTrial) {
      final days = math.max(0, ((s.trialEndsAt - DateTime.now().millisecondsSinceEpoch) / 86400000).ceil());
      return _Badge(label: 'Trial · ${days}d left', color: AppColors.amber, icon: CupertinoIcons.clock);
    }
    final name = s.plan.isEmpty ? 'Plan' : s.plan[0].toUpperCase() + s.plan.substring(1);
    return _Badge(label: name, color: _roseSoft, icon: CupertinoIcons.star_fill);
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.url, required this.name, required this.color, this.size = 44});
  final String url;
  final String name;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(child: Text(_initials(name), style: _outfit(size * 0.36, c: Colors.white, w: FontWeight.w700)));
    final assetLogo = Image.asset(_centerLogoAsset, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback);

    return AnimatedContainer(
      duration: _med,
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.32),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.55), color.withValues(alpha: 0.22)]),
      ),
      child: url.trim().isEmpty
          ? assetLogo
          : Image.network(url.trim(), fit: BoxFit.cover, errorBuilder: (_, __, ___) => assetLogo),
    );
  }
}

// ───────────────────────── Logo uploader (Cloudinary) ─────────────────────────
class _LogoUploader extends ConsumerStatefulWidget {
  const _LogoUploader({required this.url, required this.name, required this.color, required this.onChanged});
  final String url;
  final String name;
  final Color color;
  final ValueChanged<String> onChanged;

  @override
  ConsumerState<_LogoUploader> createState() => _LogoUploaderState();
}

class _LogoUploaderState extends ConsumerState<_LogoUploader> {
  String? _error;

  Future<void> _pick() async {
    setState(() => _error = null);
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      final bytes = f.bytes;
      if (bytes == null) throw const CloudinaryException('Could not read the selected file.');
      final url = await CloudinaryService.uploadLogo(bytes: bytes, filename: f.name);
      await ref.read(settingsActionsProvider).saveLogo(url);
      if (!mounted) return;
      widget.onChanged(url);
      Toast.show(context, title: 'Logo updated', message: 'Your new logo is live everywhere.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is CloudinaryException ? e.message : _msg(e));
    }
  }

  Future<void> _remove() async {
    setState(() => _error = null);
    try {
      await ref.read(settingsActionsProvider).saveLogo('');
      if (!mounted) return;
      widget.onChanged('');
      Toast.show(context, title: 'Logo removed', message: 'The default Revline mark is used again.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _msg(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.url.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Logo(url: widget.url, name: widget.name, color: widget.color, size: 64),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(has ? 'Your center logo' : 'No logo yet', style: _inter(13.5, c: Colors.white, w: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      has ? 'Shown in the customer app and on invoices.' : 'Upload an image from your device.',
                      style: _inter(11.5, c: _muted, h: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _Btn(label: has ? 'Change logo' : 'Upload logo', icon: CupertinoIcons.cloud_upload, color: _accent, filled: true, onTap: _pick),
              if (has) _Btn(label: 'Remove', icon: CupertinoIcons.trash, color: _roseSoft, onTap: _remove),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: _inter(11.5, c: _roseSoft, h: 1.4)),
          ],
        ],
      ),
    );
  }
}

// ───────────────────────── Detail ─────────────────────────
class _Detail extends StatelessWidget {
  const _Detail({required this.sec, required this.s, this.onBack, this.onOpen});
  final String sec;
  final AppCenterSettings s;
  final VoidCallback? onBack;
  final ValueChanged<String?>? onOpen;

  @override
  Widget build(BuildContext context) {
    final def = _secOf(sec);
    Widget body;
    switch (sec) {
      case 'branches':
        body = _BranchesSection(s: s, onOpen: onOpen);
        break;
      case 'hours':
        body = _HoursSection(s: s);
        break;
      case 'booking':
        body = _BookingSection(s: s);
        break;
      case 'billing':
        body = _BillingSection(s: s);
        break;
      case 'notifications':
        body = _NotifSection(s: s);
        break;
      case 'subscription':
        body = _SubSection(s: s);
        break;
      case 'security':
        body = _SecuritySection(s: s);
        break;
      case 'data':
        body = _DataSection(s: s);
        break;
      case 'migration':
        body = const DataMigrationSection();
        break;
      default:
        body = _ProfileSection(s: s);
    }

    final showHeader = onBack != null || sec != 'profile';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onBack != null) ...[
          _Tap(
            radius: 12,
            onTap: onBack,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(2, 6, 12, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(CupertinoIcons.chevron_left, size: 15, color: _roseSoft),
                  const SizedBox(width: 3),
                  Text('Settings', style: _inter(12.5, c: _roseSoft, w: FontWeight.w500)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (showHeader) ...[
          _FadeSlide(
            fade: false,
            child: SizedBox(
              width: double.infinity,
              child: _Glass(
                radius: 22,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFF4D6D), Color(0xFFB3123A)]),
                        boxShadow: [BoxShadow(color: _accent.withValues(alpha: 0.4), blurRadius: 16)],
                      ),
                      child: Icon(def.icon, size: 17, color: _ink),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(def.title, style: _outfit(16, w: FontWeight.w700, ls: -0.2)),
                          const SizedBox(height: 1),
                          Text(def.sub, style: _inter(11, c: _muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        body,
      ],
    );
  }
}

// ───────────────────────── Profile ─────────────────────────
class _ProfileSection extends ConsumerStatefulWidget {
  const _ProfileSection({required this.s});
  final AppCenterSettings s;

  @override
  ConsumerState<_ProfileSection> createState() => _ProfileSectionState();
}

class _ProfileSectionState extends ConsumerState<_ProfileSection> {
  late final _name = TextEditingController(text: widget.s.name);
  late final _slogan = TextEditingController(text: widget.s.slogan);
  late final _owner = TextEditingController(text: widget.s.ownerName);
  late final _phone = TextEditingController(text: widget.s.phone);
  late final _address = TextEditingController(text: widget.s.address);
  late final _wa = TextEditingController(text: widget.s.whatsapp);
  late final _maps = TextEditingController(text: widget.s.mapsUrl);
  late final _logo = TextEditingController(text: widget.s.logoUrl);
  late final _p1 = TextEditingController(text: _normHex(widget.s.primaryColor));
  late final _p2 = TextEditingController(text: _normHex(widget.s.secondaryColor));
  String? _err;

  @override
  void dispose() {
    for (final c in [_name, _slogan, _owner, _phone, _address, _wa, _maps, _logo, _p1, _p2]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _unlocked => widget.s.brandingUnlocked;

  bool get _dirty {
    final s = widget.s;
    final base = _name.text.trim() != s.name ||
        _slogan.text.trim() != s.slogan ||
        _owner.text.trim() != s.ownerName ||
        _phone.text.trim() != s.phone ||
        _address.text.trim() != s.address ||
        _wa.text.trim() != s.whatsapp ||
        _maps.text.trim() != s.mapsUrl ||
        _logo.text.trim() != s.logoUrl;
    if (!_unlocked) return base;
    return base || _normHex(_p1.text) != _normHex(s.primaryColor) || _normHex(_p2.text) != _normHex(s.secondaryColor);
  }

  void _discard() {
    final s = widget.s;
    setState(() {
      _name.text = s.name;
      _slogan.text = s.slogan;
      _owner.text = s.ownerName;
      _phone.text = s.phone;
      _address.text = s.address;
      _wa.text = s.whatsapp;
      _maps.text = s.mapsUrl;
      _logo.text = s.logoUrl;
      _p1.text = _normHex(s.primaryColor);
      _p2.text = _normHex(s.secondaryColor);
      _err = null;
    });
  }

  String? _validate() {
    if (_name.text.trim().isEmpty) return 'Your center needs a name.';
    for (final p in [_phone.text, _wa.text]) {
      if (p.trim().isNotEmpty && p.replaceAll(RegExp(r'\D'), '').length < 7) return 'Enter a valid phone number.';
    }
    final m = _maps.text.trim();
    if (m.isNotEmpty && !m.startsWith('http')) return 'The map link must start with http.';
    if (_unlocked) {
      if (_parseHex(_p1.text) == null || _parseHex(_p2.text) == null) return 'Colors must be hex like #8B1528.';
    }
    final l = _logo.text.trim();
    if (l.isNotEmpty && !l.startsWith('http')) return 'The logo URL must start with http.';
    return null;
  }

  Future<void> _save() async {
    final e = _validate();
    if (e != null) {
      setState(() => _err = e);
      return;
    }
    try {
      await ref.read(settingsActionsProvider).saveProfile(
        name: _name.text.trim(),
        slogan: _slogan.text.trim(),
        ownerName: _owner.text.trim(),
        phone: _phone.text.trim(),
        address: _address.text.trim(),
        whatsapp: _wa.text.trim(),
        mapsUrl: _maps.text.trim(),
        logoUrl: _logo.text.trim(),
        primaryColor: _unlocked ? _normHex(_p1.text) : null,
        secondaryColor: _unlocked ? _normHex(_p2.text) : null,
      );
      if (!mounted) return;
      setState(() => _err = null);
      Toast.show(context, title: 'Profile saved', message: 'Your center details are live.');
    } catch (e) {
      if (mounted) setState(() => _err = 'Could not save: ${_msg(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final c1 = _parseHex(_p1.text) ?? _accent;
    final c2 = _parseHex(_p2.text) ?? c1;
    final dirty = _dirty;
    void touch() => setState(() => _err = null);
    final shownName = _name.text.trim().isEmpty ? 'Your center' : _name.text.trim();
    final shownLogo = _unlocked ? _logo.text : '';
    final shownC1 = _unlocked ? c1 : _accent;

    return _Stack(children: [
      _SaveBar(visible: dirty, error: _err, onSave: _save, onDiscard: _discard),
      _BrandPreview(name: shownName, slogan: _slogan.text.trim(), logo: shownLogo, c1: shownC1, c2: _unlocked ? c2 : _accent),
      _CenterInfoRow(
        name: shownName,
        logo: shownLogo,
        color: shownC1,
        group: _Group(
          title: 'Center Information',
          footer: 'Renaming your center doesn’t rename branches: jobs and bookings are linked to branch names.',
          children: [
            _InputRow(icon: CupertinoIcons.tag, label: 'Name', controller: _name, hint: 'Smouha Automotive', onChanged: (_) => touch()),
            _InputRow(icon: CupertinoIcons.bag, label: 'Slogan', controller: _slogan, hint: 'Premium Auto Care', onChanged: (_) => touch()),
            _InputRow(icon: CupertinoIcons.person, label: 'Owner', controller: _owner, hint: 'Full name', onChanged: (_) => touch()),
          ],
        ),
      ),
      _Group(
        title: 'Contact',
        footer: 'Email is your login and can’t be changed here. Phone, WhatsApp, address and map link are shared with your main branch.',
        children: [
          _InputRow(icon: CupertinoIcons.phone, label: 'Phone', controller: _phone, hint: '+20 100 000 0000', keyboard: TextInputType.phone, formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s-]'))], onChanged: (_) => touch()),
          _InputRow(icon: CupertinoIcons.chat_bubble_text, label: 'WhatsApp', controller: _wa, hint: 'Optional', keyboard: TextInputType.phone, formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s-]'))], onChanged: (_) => touch()),
          _ReadRow(icon: CupertinoIcons.mail, label: 'Email', value: s.email.isEmpty ? '—' : s.email),
          _InputRow(icon: CupertinoIcons.map_pin_ellipse, label: 'Address', controller: _address, hint: 'Street, district, city', onChanged: (_) => touch()),
          _InputRow(icon: CupertinoIcons.link, label: 'Map link', controller: _maps, hint: 'https://maps.google.com/…', onChanged: (_) => touch()),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Group(
            title: 'Logo',
            footer: 'PNG, JPG, WebP or SVG · up to 5 MB. Used in the customer app, invoices and your center page.',
            children: [
              _LogoUploader(
                url: _logo.text.trim(),
                name: _name.text.trim().isEmpty ? s.name : _name.text.trim(),
                color: _parseHex(_p1.text) ?? _accent,
                onChanged: (url) => setState(() => _logo.text = url),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!_unlocked) ...[
            _LockBanner(text: 'Custom brand colors are part of Premium and Enterprise.', onTap: () => context.go('/app/subscription')),
            const SizedBox(height: 12),
          ],
          IgnorePointer(
            ignoring: !_unlocked,
            child: AnimatedOpacity(
              duration: _med,
              opacity: _unlocked ? 1 : 0.45,
              child: _Group(
                title: 'Colors',
                footer: 'Used in the customer app, invoices and your center page.',
                children: [
                  _ColorPicker(label: 'Primary', controller: _p1, onChanged: touch),
                  _ColorPicker(label: 'Secondary', controller: _p2, onChanged: touch),
                ],
              ),
            ),
          ),
        ],
      ),
      _Group(
        title: 'Service code',
        footer: 'Customers enter this code in the app to connect with your center. It is permanent.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                const Icon(CupertinoIcons.lock, size: 16, color: _muted),
                const SizedBox(width: 14),
                Expanded(child: Text(s.serviceCode, style: _mono(16, c: Colors.white, w: FontWeight.w600))),
                _Badge(label: s.codeActive ? 'Active' : 'Disabled', color: s.codeActive ? AppColors.jade : AppColors.amber, icon: s.codeActive ? CupertinoIcons.check_mark_circled : CupertinoIcons.clock),
                const SizedBox(width: 8),
                _IconAction(icon: CupertinoIcons.doc_on_doc, tooltip: 'Copy', color: AppColors.textSecondary, onTap: () => _copy(context, 'Service code', s.serviceCode)),
              ],
            ),
          ),
        ],
      ),
    ]);
  }
}

class _CenterInfoRow extends StatelessWidget {
  const _CenterInfoRow({required this.group, required this.name, required this.logo, required this.color});
  final Widget group;
  final String name;
  final String logo;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 680) return group;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: group),
          const SizedBox(width: 18),
          SizedBox(width: 210, height: 214, child: _LogoTile(name: name, url: logo, color: color)),
        ],
      );
    });
  }
}

class _LogoTile extends StatefulWidget {
  const _LogoTile({required this.name, required this.url, required this.color});
  final String name;
  final String url;
  final Color color;

  @override
  State<_LogoTile> createState() => _LogoTileState();
}

class _LogoTileState extends State<_LogoTile> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 5))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _mark() {
    final w = widget;
    final letter = _initials(w.name)[0];
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [w.color.withValues(alpha: 0.8), w.color.withValues(alpha: 0.25)],
      ).createShader(r),
      child: Text(letter, style: GoogleFonts.outfit(fontSize: 96, fontWeight: FontWeight.w800, fontStyle: FontStyle.italic, color: Colors.white, height: 1)),
    );
  }

  Widget _assetCover() {
    return SizedBox.expand(
      child: Image.asset(
        _centerLogoAsset,
        fit: BoxFit.cover,
        alignment: Alignment.center,
        errorBuilder: (_, __, ___) => Center(child: _mark()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final trimmed = w.url.trim();
    return _Glass(
      radius: 26,
      padding: EdgeInsets.zero,
      tint: Color.lerp(Colors.white, w.color, 0.4),
      alpha: 0.14,
      darkness: 0.30,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final t = Curves.easeInOut.transform(_c.value);
              return DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 0.75 + 0.1 * t,
                    colors: [w.color.withValues(alpha: 0.28 + 0.12 * t), w.color.withValues(alpha: 0)],
                  ),
                ),
              );
            },
          ),
          AnimatedSwitcher(
            duration: _med,
            switchInCurve: _ease,
            switchOutCurve: _ease,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(anim), child: child),
            ),
            child: trimmed.isEmpty
                ? KeyedSubtree(key: const ValueKey('asset_logo'), child: _assetCover())
                : SizedBox.expand(
              key: ValueKey(trimmed),
              child: Image.network(
                trimmed,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                errorBuilder: (_, __, ___) => _assetCover(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandPreview extends StatelessWidget {
  const _BrandPreview({required this.name, required this.slogan, required this.logo, required this.c1, required this.c2});
  final String name;
  final String slogan;
  final String logo;
  final Color c1;
  final Color c2;

  @override
  Widget build(BuildContext context) {
    final edge = Color.lerp(c1, Colors.white, 0.5)!;
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color.lerp(c1, Colors.black, 0.2)!, Color.lerp(c1, Colors.black, 0.52)!, Color.lerp(c2, Colors.black, 0.74)!],
        ),
        boxShadow: [BoxShadow(color: c1.withValues(alpha: 0.2), blurRadius: 36, offset: const Offset(0, 14))],
      ),
      child: Stack(
        children: [
          const Positioned.fill(child: CustomPaint(painter: _SwooshPainter())),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Row(
              children: [
                _Logo(url: logo, name: name, color: Color.lerp(c1, Colors.white, 0.4)!, size: 58),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('CUSTOMER APP PREVIEW', maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(9, c: Colors.white.withValues(alpha: 0.68), ls: 1.6, w: FontWeight.w500)),
                      const SizedBox(height: 5),
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _outfit(19, c: Colors.white, w: FontWeight.w700, ls: -0.3)),
                      if (slogan.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 1), child: Text(slogan, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12, c: Colors.white.withValues(alpha: 0.8)))),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: edge.withValues(alpha: 0.85)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.calendar, size: 14, color: edge),
                      const SizedBox(width: 8),
                      Text('Book a service', style: _inter(11.5, c: Colors.white, w: FontWeight.w500)),
                      const SizedBox(width: 8),
                      Icon(CupertinoIcons.chevron_right, size: 11, color: edge),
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

class _SwooshPainter extends CustomPainter {
  const _SwooshPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final curve = Path()
      ..moveTo(w * 0.5, h)
      ..cubicTo(w * 0.62, h * 0.3, w * 0.8, h * 0.02, w, 0);
    final fill = Path.from(curve)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(fill, Paint()..color = Colors.white.withValues(alpha: 0.035));
    canvas.drawPath(
      curve,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.18),
    );
  }

  @override
  bool shouldRepaint(covariant _SwooshPainter old) => false;
}

class _ColorPicker extends StatelessWidget {
  const _ColorPicker({required this.label, required this.controller, required this.onChanged});
  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final cur = _normHex(controller.text);
    final parsed = _parseHex(controller.text);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(width: 134, child: Text(label, style: _inter(12.5, c: _muted))),
              AnimatedContainer(
                duration: _med,
                curve: _ease,
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: parsed ?? Colors.transparent,
                  shape: BoxShape.circle,
                  boxShadow: parsed == null ? const [] : [BoxShadow(color: parsed.withValues(alpha: 0.5), blurRadius: 12)],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: controller,
                  cursorColor: _accent,
                  style: _mono(13, c: Colors.white),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[#0-9a-fA-F]')), LengthLimitingTextInputFormatter(7)],
                  onChanged: (_) => onChanged(),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: tr('#8B1528'),
                    hintStyle: _mono(13, c: const Color(0x44FFFFFF)),
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final h in _swatches)
                _Tap(
                  radius: 20,
                  onTap: () {
                    controller.text = h;
                    onChanged();
                  },
                  child: AnimatedContainer(
                    duration: _med,
                    curve: _ease,
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: _parseHex(h),
                      shape: BoxShape.circle,
                      border: Border.all(color: cur == h ? Colors.white : Colors.transparent, width: 2),
                      boxShadow: cur == h ? [BoxShadow(color: _parseHex(h)!.withValues(alpha: 0.55), blurRadius: 14)] : null,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Branches ─────────────────────────
class _BranchesSection extends ConsumerWidget {
  const _BranchesSection({required this.s, this.onOpen});
  final AppCenterSettings s;
  final ValueChanged<String?>? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(branchViewProvider);
    final loaded = async.asData != null;
    final list = async.asData?.value ?? const <AppBranch>[];
    final limit = s.branchLimit;
    final used = (loaded && list.isNotEmpty) ? list.length : s.branchesUsed;
    final canAdd = limit == null || used < limit;
    final needsMain = loaded && list.isEmpty;

    return _Stack(children: [
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Branch slots', style: _outfit(14)),
                const Spacer(),
                Text(limit == null ? '$used · unlimited' : '$used of $limit used', style: _mono(11.5, c: AppColors.textTertiary)),
              ],
            ),
            const SizedBox(height: 12),
            _Meter(value: limit == null ? math.min(1.0, used / 5) : used / limit, color: canAdd ? AppColors.cyan : AppColors.amber),
            const SizedBox(height: 10),
            Text(
              canAdd
                  ? 'You can add ${limit == null ? 'as many' : '${limit - used} more'} branch${limit == null || limit - used != 1 ? 'es' : ''} on your plan.'
                  : 'Your plan’s branch limit is reached. Upgrade to add more locations.',
              style: _inter(11.5, c: AppColors.textTertiary, h: 1.4),
            ),
            if (!canAdd) ...[
              const SizedBox(height: 12),
              _Btn(label: 'View plans', icon: CupertinoIcons.star_fill, color: _accent, onTap: () async => context.go('/app/subscription')),
            ],
          ],
        ),
      ),
      if (needsMain)
        _Card(
          child: Column(
            children: [
              const Icon(CupertinoIcons.building_2_fill, size: 26, color: AppColors.textTertiary),
              const SizedBox(height: 12),
              Text('Your center is your main branch', style: _outfit(14)),
              const SizedBox(height: 4),
              Text(
                'Activate it in one tap. Name, phone, address, WhatsApp, map link and working hours come straight from your settings, and your service code becomes its code.',
                textAlign: TextAlign.center,
                style: _inter(11.5, c: AppColors.textTertiary, h: 1.4),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _Btn(label: 'Open Branches', icon: CupertinoIcons.arrow_branch, onTap: () async => context.go(_branchesRoute)),
                  _Btn(
                    label: 'Activate main branch',
                    icon: CupertinoIcons.check_mark,
                    filled: true,
                    onTap: () => _try(
                      context,
                          () async {
                        await ref.read(branchActionsProvider).create(BranchInput.fromCenter(s), limit: s.branchLimit);
                      },
                      title: 'Main branch ready',
                      message: s.name,
                    ),
                  ),
                ],
              ),
            ],
          ),
        )
      else if (list.isNotEmpty)
        _Group(
          title: 'Locations',
          inset: 60,
          children: [for (final b in list) _BranchRow(b: b, onTap: () => context.go(_branchesRoute))],
        ),
      _Group(
        title: 'Linked to your main branch',
        footer: 'Your center is always the main branch. Change its address, phone, WhatsApp, map link or hours here and Branches updates instantly.',
        children: [
          _ActionRow(icon: CupertinoIcons.building_2_fill, color: _accent, title: 'Center profile', subtitle: 'Address, phone, WhatsApp, map link', onTap: () => onOpen?.call('profile')),
          _ActionRow(icon: CupertinoIcons.clock, color: AppColors.jade, title: 'Working hours', subtitle: 'Opening hours used by your main branch', onTap: () => onOpen?.call('hours')),
        ],
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: _Btn(label: 'Manage branches', icon: CupertinoIcons.arrow_branch, filled: true, onTap: () async => context.go(_branchesRoute)),
      ),
    ]);
  }
}

class _BranchRow extends StatelessWidget {
  const _BranchRow({required this.b, required this.onTap});
  final AppBranch b;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    String label;
    Color color;
    IconData icon;
    if (!b.active) {
      label = 'Paused';
      color = AppColors.amber;
      icon = CupertinoIcons.pause;
    } else if (b.isOpenNow) {
      label = 'Open now';
      color = AppColors.jade;
      icon = CupertinoIcons.check_mark_circled;
    } else {
      label = 'Closed';
      color = AppColors.textTertiary;
      icon = CupertinoIcons.clock;
    }
    final sub = [if (b.fullAddress.isNotEmpty) b.fullAddress, if (b.phone.isNotEmpty) b.phone].join('  ·  ');

    return _Tap(
      radius: 0,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: AppColors.cyan.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(11)),
              child: Icon(b.isCenter ? CupertinoIcons.star_fill : CupertinoIcons.map_pin_ellipse, size: 16, color: AppColors.cyan),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(13, c: AppColors.textPrimary, w: FontWeight.w500))),
                      if (b.isCenter) ...[
                        const SizedBox(width: 8),
                        const _Badge(label: 'Main', color: _accent, icon: CupertinoIcons.star_fill),
                      ],
                    ],
                  ),
                  Text(sub.isEmpty ? 'No details yet' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10.5, c: AppColors.textTertiary)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _Badge(label: label, color: color, icon: icon),
            const SizedBox(width: 6),
            const Icon(CupertinoIcons.chevron_right, size: 14, color: AppColors.textDisabled),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Working hours ─────────────────────────
class _HoursSection extends ConsumerStatefulWidget {
  const _HoursSection({required this.s});
  final AppCenterSettings s;

  @override
  ConsumerState<_HoursSection> createState() => _HoursSectionState();
}

class _HoursSectionState extends ConsumerState<_HoursSection> {
  late Map<String, AppDayHours> _h = {for (final k in AppCenterSettings.dayKeys) k: widget.s.hours[k] ?? AppDayHours.defaultFor(k)};
  String? _err;

  bool get _dirty {
    for (final k in AppCenterSettings.dayKeys) {
      final a = _h[k]!;
      final b = widget.s.hours[k] ?? AppDayHours.defaultFor(k);
      if (a.closed != b.closed || a.open != b.open || a.close != b.close) return true;
    }
    return false;
  }

  void _discard() => setState(() {
    _h = {for (final k in AppCenterSettings.dayKeys) k: widget.s.hours[k] ?? AppDayHours.defaultFor(k)};
    _err = null;
  });

  void _set(String k, AppDayHours v) => setState(() {
    _h = {..._h, k: v};
    _err = null;
  });

  Future<void> _pick(String k, bool open) async {
    final cur = _h[k]!;
    final t = await showTimePicker(context: context, initialTime: _tod(open ? cur.open : cur.close));
    if (t == null || !mounted) return;
    _set(k, open ? cur.copyWith(open: _hhmm(t)) : cur.copyWith(close: _hhmm(t)));
  }

  void _all(AppDayHours Function(AppDayHours) f) => setState(() {
    _h = {for (final k in AppCenterSettings.dayKeys) k: f(_h[k]!)};
    _err = null;
  });

  Future<void> _save() async {
    for (final k in AppCenterSettings.dayKeys) {
      final d = _h[k]!;
      if (!d.closed && _mins(d.close) <= _mins(d.open)) {
        setState(() => _err = '${_dayNames[k]}: closing time must be after opening time.');
        return;
      }
    }
    try {
      await ref.read(settingsActionsProvider).saveHours(_h);
      if (!mounted) return;
      setState(() => _err = null);
      Toast.show(context, title: 'Hours saved', message: 'Customers see the new schedule.');
    } catch (e) {
      if (mounted) setState(() => _err = 'Could not save: ${_msg(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final openDays = _h.values.where((d) => !d.closed).length;
    final weekMin = _h.values.where((d) => !d.closed).fold<int>(0, (a, d) => a + math.max(0, _mins(d.close) - _mins(d.open)));

    return _Stack(children: [
      _SaveBar(visible: _dirty, error: _err, onSave: _save, onDiscard: _discard),
      _Card(
        child: Row(
          children: [
            Expanded(child: _MiniStat(label: 'Open days', value: '$openDays / 7', color: AppColors.jade)),
            Expanded(child: _MiniStat(label: 'Hours per week', value: (weekMin / 60).toStringAsFixed(weekMin % 60 == 0 ? 0 : 1), color: _accent)),
          ],
        ),
      ),
      _LinkNote(
        icon: CupertinoIcons.arrow_branch,
        text: 'These are your center’s hours and they apply to your main branch. Other branches keep their own hours in Branches.',
        action: 'Branches',
        onTap: () => context.go(_branchesRoute),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _PickChip(
            label: 'Copy Monday to all',
            icon: CupertinoIcons.doc_on_doc,
            selected: false,
            onTap: () {
              final m = _h['mon']!;
              _all((d) => d.copyWith(closed: m.closed, open: m.open, close: m.close));
            },
          ),
          _PickChip(label: '9 – 6', selected: false, onTap: () => _all((d) => d.copyWith(open: '09:00', close: '18:00'))),
          _PickChip(label: '8 – 8', selected: false, onTap: () => _all((d) => d.copyWith(open: '08:00', close: '20:00'))),
          _PickChip(label: 'Close Fridays', selected: false, onTap: () => _set('fri', _h['fri']!.copyWith(closed: true))),
          _PickChip(label: 'Open every day', selected: false, onTap: () => _all((d) => d.copyWith(closed: false))),
        ],
      ),
      _Group(
        title: 'Weekly schedule',
        children: [
          for (final k in AppCenterSettings.dayKeys)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  SizedBox(width: 86, child: Text(_dayNames[k]!, style: _inter(13, c: AppColors.textPrimary, w: FontWeight.w500))),
                  _Tap(radius: 20, onTap: () => _set(k, _h[k]!.copyWith(closed: !_h[k]!.closed)), child: _Switch(value: !_h[k]!.closed, color: AppColors.jade)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: _fast,
                      child: _h[k]!.closed
                          ? Align(alignment: AlignmentDirectional.centerStart, key: ValueKey('c$k'), child: Text('Closed', style: _inter(12, c: AppColors.textDisabled)))
                          : Row(
                        key: ValueKey('o$k'),
                        children: [
                          _TimePill(label: _tod(_h[k]!.open).format(context), onTap: () => _pick(k, true)),
                          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('–', style: TextStyle(color: AppColors.textDisabled))),
                          _TimePill(label: _tod(_h[k]!.close).format(context), onTap: () => _pick(k, false)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ]);
  }
}

class _TimePill extends StatelessWidget {
  const _TimePill({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(12)),
      child: _Tap(radius: 12, onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text(label, style: _mono(11.5, c: Colors.white)))),
    );
  }
}

// ───────────────────────── Bookings ─────────────────────────
class _BookingSection extends ConsumerStatefulWidget {
  const _BookingSection({required this.s});
  final AppCenterSettings s;

  @override
  ConsumerState<_BookingSection> createState() => _BookingSectionState();
}

class _BookingSectionState extends ConsumerState<_BookingSection> {
  late int _slot = widget.s.slotMinutes;
  late int _buffer = widget.s.bufferMinutes;
  late int _max = widget.s.maxPerSlot;
  late int _advance = widget.s.advanceDays;
  late int _cancel = widget.s.cancelWindowHours;
  late bool _auto = widget.s.autoConfirm;
  String? _err;

  bool get _dirty {
    final s = widget.s;
    return _slot != s.slotMinutes || _buffer != s.bufferMinutes || _max != s.maxPerSlot || _advance != s.advanceDays || _cancel != s.cancelWindowHours || _auto != s.autoConfirm;
  }

  void _discard() => setState(() {
    final s = widget.s;
    _slot = s.slotMinutes;
    _buffer = s.bufferMinutes;
    _max = s.maxPerSlot;
    _advance = s.advanceDays;
    _cancel = s.cancelWindowHours;
    _auto = s.autoConfirm;
    _err = null;
  });

  Future<void> _save() async {
    try {
      await ref.read(settingsActionsProvider).saveBooking(
        slotMinutes: _slot,
        bufferMinutes: _buffer,
        maxPerSlot: _max,
        advanceDays: _advance,
        cancelWindowHours: _cancel,
        autoConfirm: _auto,
      );
      if (!mounted) return;
      setState(() => _err = null);
      Toast.show(context, title: 'Booking rules saved', message: 'Applied to new bookings.');
    } catch (e) {
      if (mounted) setState(() => _err = 'Could not save: ${_msg(e)}');
    }
  }

  Widget _chips(List<int> values, int current, ValueChanged<int> onPick, String Function(int) label) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [for (final v in values) _PickChip(label: label(v), selected: current == v, onTap: () => setState(() => onPick(v)))],
  );

  @override
  Widget build(BuildContext context) {
    return _Stack(children: [
      _SaveBar(visible: _dirty, error: _err, onSave: _save, onDiscard: _discard),
      _Card(
        child: Row(
          children: [
            const Icon(CupertinoIcons.calendar, size: 16, color: AppColors.plasma),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Customers can book up to $_advance days ahead in $_slot-minute slots${_buffer > 0 ? ' with a $_buffer-minute buffer' : ''}, up to $_max vehicle${_max == 1 ? '' : 's'} per slot. New bookings are ${_auto ? 'confirmed automatically' : 'sent for your approval'}.',
                style: _inter(12, h: 1.5),
              ),
            ),
          ],
        ),
      ),
      _Group(title: 'Slots', children: [
        _FormRow(label: 'Slot length', child: _chips(const [15, 30, 45, 60, 90], _slot, (v) => _slot = v, (v) => '${v}m')),
        _FormRow(label: 'Buffer between slots', child: _chips(const [0, 5, 10, 15, 30], _buffer, (v) => _buffer = v, (v) => v == 0 ? 'None' : '${v}m')),
        _FormRow(label: 'Vehicles per slot', child: _Stepper(value: _max, min: 1, max: 20, onChanged: (v) => setState(() => _max = v))),
        _FormRow(label: 'Book ahead', child: _chips(const [7, 14, 30, 60, 90], _advance, (v) => _advance = v, (v) => '${v}d')),
      ]),
      _Group(title: 'Approval & cancellation', children: [
        _ToggleRow(icon: CupertinoIcons.check_mark_circled, color: AppColors.jade, title: 'Auto-confirm bookings', subtitle: 'Skip the approval queue for new bookings', value: _auto, onChanged: (v) => setState(() => _auto = v)),
        _FormRow(label: 'Free cancellation until', child: _chips(const [0, 2, 12, 24, 48], _cancel, (v) => _cancel = v, (v) => v == 0 ? 'Anytime' : '${v}h before')),
      ]),
    ]);
  }
}

// ───────────────────────── Billing ─────────────────────────
class _BillingSection extends ConsumerStatefulWidget {
  const _BillingSection({required this.s});
  final AppCenterSettings s;

  @override
  ConsumerState<_BillingSection> createState() => _BillingSectionState();
}

class _BillingSectionState extends ConsumerState<_BillingSection> {
  late int _tax = widget.s.taxRate.round();
  late final _prefix = TextEditingController(text: widget.s.invoicePrefix);
  late final _footer = TextEditingController(text: widget.s.invoiceFooter);
  late int _terms = widget.s.paymentTerms;
  late Set<String> _methods = {...widget.s.payMethods};
  String? _err;

  @override
  void dispose() {
    _prefix.dispose();
    _footer.dispose();
    super.dispose();
  }

  bool get _dirty {
    final s = widget.s;
    return _tax != s.taxRate.round() ||
        _prefix.text.trim() != s.invoicePrefix ||
        _footer.text.trim() != s.invoiceFooter ||
        _terms != s.paymentTerms ||
        !(_methods.length == s.payMethods.length && _methods.containsAll(s.payMethods));
  }

  void _discard() => setState(() {
    final s = widget.s;
    _tax = s.taxRate.round();
    _prefix.text = s.invoicePrefix;
    _footer.text = s.invoiceFooter;
    _terms = s.paymentTerms;
    _methods = {...s.payMethods};
    _err = null;
  });

  Future<void> _save() async {
    final p = _prefix.text.trim().toUpperCase();
    if (p.isEmpty || p.length > 8 || !RegExp(r'^[A-Z0-9-]+$').hasMatch(p)) {
      setState(() => _err = 'Invoice prefix: 1–8 letters or digits.');
      return;
    }
    if (_methods.isEmpty) {
      setState(() => _err = 'Accept at least one payment method.');
      return;
    }
    try {
      await ref.read(settingsActionsProvider).saveBilling(
        taxRate: _tax.toDouble(),
        invoicePrefix: p,
        invoiceFooter: _footer.text.trim(),
        paymentTerms: _terms,
        payMethods: _payOptions.where(_methods.contains).toList(),
      );
      if (!mounted) return;
      _prefix.text = p;
      setState(() => _err = null);
      Toast.show(context, title: 'Billing saved', message: 'New invoices use these settings.');
    } catch (e) {
      if (mounted) setState(() => _err = 'Could not save: ${_msg(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    const sample = 1000.0;
    final tax = sample * _tax / 100;
    return _Stack(children: [
      _SaveBar(visible: _dirty, error: _err, onSave: _save, onDiscard: _discard),
      _Card(
        child: Row(
          children: [
            const Icon(CupertinoIcons.creditcard, size: 16, color: AppColors.amber),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Example: a ${Fmt.egp(sample)} service adds ${Fmt.egp(tax)} VAT for a total of ${Fmt.egp(sample + tax)}. Invoices are numbered ${_prefix.text.trim().isEmpty ? 'INV' : _prefix.text.trim().toUpperCase()}-0001.',
                style: _inter(12, h: 1.5),
              ),
            ),
          ],
        ),
      ),
      _Group(title: 'Tax & invoices', children: [
        _FormRow(
          label: 'VAT rate',
          child: Row(children: [
            _Stepper(value: _tax, min: 0, max: 30, suffix: '%', onChanged: (v) => setState(() => _tax = v)),
            const SizedBox(width: 12),
            Wrap(spacing: 8, children: [for (final v in const [0, 5, 14]) _PickChip(label: '$v%', selected: _tax == v, onTap: () => setState(() => _tax = v))]),
          ]),
        ),
        _InputRow(
          label: 'Invoice prefix',
          controller: _prefix,
          hint: 'INV',
          mono: true,
          formatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9-]')), LengthLimitingTextInputFormatter(8)],
          onChanged: (_) => setState(() => _err = null),
        ),
        _FormRow(
          label: 'Payment terms',
          child: Wrap(spacing: 8, runSpacing: 8, children: [for (final v in const [0, 7, 15, 30]) _PickChip(label: v == 0 ? 'Due on receipt' : 'Net $v', selected: _terms == v, onTap: () => setState(() => _terms = v))]),
        ),
        _InputRow(label: 'Footer note', controller: _footer, hint: 'Shown at the bottom of every invoice', maxLines: 2, onChanged: (_) => setState(() {})),
        const _ReadRow(label: 'Currency', value: 'EGP · Egyptian Pound'),
        const _ReadRow(label: 'Time zone', value: 'Africa/Cairo (GMT+2)'),
      ]),
      _Group(
        title: 'Accepted payment methods',
        footer: 'Shown when recording payments and on invoices.',
        children: [
          for (final m in _payOptions)
            _ToggleRow(
              icon: m == 'Cash' ? CupertinoIcons.star_fill : CupertinoIcons.creditcard,
              color: AppColors.amber,
              title: m,
              subtitle: '',
              value: _methods.contains(m),
              onChanged: (v) => setState(() {
                v ? _methods.add(m) : _methods.remove(m);
                _err = null;
              }),
            ),
        ],
      ),
    ]);
  }
}

// ───────────────────────── Notifications ─────────────────────────
class _NotifSection extends ConsumerStatefulWidget {
  const _NotifSection({required this.s});
  final AppCenterSettings s;

  @override
  ConsumerState<_NotifSection> createState() => _NotifSectionState();
}

class _NotifSectionState extends ConsumerState<_NotifSection> {
  final Map<String, bool> _pending = {};

  bool _val(String key, bool def) => _pending[key] ?? widget.s.notif(key, def: def);

  Future<void> _toggle(String key, bool v) async {
    setState(() => _pending[key] = v);
    try {
      await ref.read(settingsActionsProvider).setNotification(key, v);
    } catch (e) {
      if (!mounted) return;
      setState(() => _pending.remove(key));
      Toast.show(context, title: 'Could not update', message: _msg(e), tone: StatusTone.warning);
    }
  }

  Widget _row(String key, IconData icon, Color color, String title, String sub, {bool def = true}) =>
      _ToggleRow(icon: icon, color: color, title: title, subtitle: sub, value: _val(key, def), onChanged: (v) => _toggle(key, v));

  @override
  Widget build(BuildContext context) {
    return _Stack(children: [
      _Group(title: 'Channels', footer: 'Changes apply instantly.', children: [
        _row('channel_push', CupertinoIcons.bell, AppColors.crimson, 'Push notifications', 'Booking reminders and job updates'),
        _row('channel_sms', CupertinoIcons.device_phone_portrait, AppColors.jade, 'SMS', 'Renewal warnings and one-time codes'),
        _row('channel_email', CupertinoIcons.mail, AppColors.cyan, 'Email', 'Invoices, receipts and digests'),
      ]),
      _Group(title: 'Alert me when', children: [
        _row('ev_newBooking', CupertinoIcons.calendar, _accent, 'A new booking arrives', 'From the customer app'),
        _row('ev_cancelled', CupertinoIcons.xmark_circle, AppColors.crimson, 'A booking is cancelled', 'Frees the slot again'),
        _row('ev_jobReady', CupertinoIcons.check_mark_circled, AppColors.jade, 'A job order is ready', 'Vehicle is ready for pickup'),
        _row('ev_payment', CupertinoIcons.creditcard, AppColors.amber, 'A payment is received', 'Invoices marked as paid'),
        if (widget.s.weeklyReportUnlocked)
          _row(
            'ev_weekly',
            CupertinoIcons.arrow_down_doc,
            AppColors.plasma,
            'Weekly analytics email',
            widget.s.email.isEmpty ? 'Advanced report to your center email every Monday' : 'Advanced report to ${widget.s.email} every Monday',
          )
        else
          _ToggleRow(
            icon: CupertinoIcons.lock,
            color: AppColors.plasma,
            title: 'Weekly analytics email',
            subtitle: 'Enterprise only · advanced report emailed to your center every Monday',
            value: false,
            onChanged: (_) => context.go('/app/subscription'),
          ),
      ]),
      _Group(
        title: 'Customers',
        footer: 'Billing and renewal reminders always send and can’t be switched off.',
        children: [
          _row('marketing', CupertinoIcons.speaker_2, AppColors.plasma, 'Marketing messages', 'Seasonal campaigns to opted-in customers', def: false),
        ],
      ),
    ]);
  }
}

// ───────────────────────── Subscription ─────────────────────────
class _SubSection extends StatelessWidget {
  const _SubSection({required this.s});
  final AppCenterSettings s;

  @override
  Widget build(BuildContext context) {
    final days = s.isTrial ? math.max(0, ((s.trialEndsAt - DateTime.now().millisecondsSinceEpoch) / 86400000).ceil()) : 0;
    final trialProgress = s.isTrial ? (days / 3).clamp(0.0, 1.0) : 1.0;
    final limit = s.branchLimit;
    final name = s.plan.isEmpty ? 'Plan' : s.plan[0].toUpperCase() + s.plan.substring(1);
    final c = s.isExpired ? AppColors.crimson : _accent;

    return _Stack(children: [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.30), c.withValues(alpha: 0.05)]),
          boxShadow: [BoxShadow(color: c.withValues(alpha: 0.14), blurRadius: 32, offset: const Offset(0, 12))],
        ),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              height: 76,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: trialProgress),
                    duration: const Duration(milliseconds: 900),
                    curve: _ease,
                    builder: (_, v, __) => SizedBox(
                      width: 76,
                      height: 76,
                      child: CircularProgressIndicator(value: v, strokeWidth: 5, backgroundColor: Colors.white.withValues(alpha: 0.08), color: c),
                    ),
                  ),
                  Text(s.isTrial ? '${days}d' : '✓', style: _outfit(s.isTrial ? 20 : 24, c: c)),
                ],
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.isTrial ? 'Free trial' : '$name plan', style: _outfit(18, w: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(
                    s.isExpired ? 'Your plan has expired. Renew to unlock the console.' : (s.isTrial ? '$days day${days == 1 ? '' : 's'} left, then choose a plan to keep going.' : 'Active. All $name features are unlocked.'),
                    style: _inter(12, c: AppColors.textTertiary, h: 1.4),
                  ),
                  const SizedBox(height: 12),
                  _Btn(label: s.isExpired || s.isTrial ? 'Choose a plan' : 'Manage plan', icon: CupertinoIcons.arrow_right, filled: true, color: c, onTap: () async => context.go('/app/subscription')),
                ],
              ),
            ),
          ],
        ),
      ),
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Usage', style: _outfit(14)),
            const SizedBox(height: 14),
            Row(children: [
              Text('Branches', style: _inter(12.5, c: AppColors.textPrimary)),
              const Spacer(),
              Text(limit == null ? '${s.branchesUsed} · unlimited' : '${s.branchesUsed} / $limit', style: _mono(11.5, c: AppColors.textTertiary)),
            ]),
            const SizedBox(height: 8),
            _Meter(value: limit == null ? math.min(1.0, s.branchesUsed / 5) : s.branchesUsed / limit, color: AppColors.cyan),
          ],
        ),
      ),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 640 ? 3 : 1;
        final w = (c.maxWidth - 12 * (cols - 1)) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final p in _plans) SizedBox(width: w, child: _PlanCard(p: p, current: s.plan == p.key))],
        );
      }),
    ]);
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.p, required this.current});
  final _PlanInfo p;
  final bool current;

  Widget _f(bool on, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Row(children: [
      Icon(on ? CupertinoIcons.check_mark_circled : CupertinoIcons.xmark_circle, size: 14, color: on ? AppColors.jade : const Color(0x44FFFFFF)),
      const SizedBox(width: 9),
      Expanded(child: Text(text, style: _inter(11.5, c: on ? const Color(0xE6FFFFFF) : const Color(0x44FFFFFF)))),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 22,
      padding: const EdgeInsets.all(18),
      tint: current ? _accent : null,
      alpha: current ? 0.18 : 0.12,
      darkness: current ? 0.34 : 0.28,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text(p.name, style: _outfit(15, w: FontWeight.w700)),
            const Spacer(),
            if (current) const _Badge(label: 'Current', color: _rose, icon: CupertinoIcons.check_mark_circled),
          ]),
          const SizedBox(height: 6),
          Text(Fmt.egp(p.price.toDouble()), style: _mono(16, c: _rose, w: FontWeight.w600)),
          const SizedBox(height: 14),
          _f(true, p.branches),
          _f(true, 'Custom logo'),
          _f(p.brand, 'Custom brand colors'),
          _f(p.loyalty, 'Weekly analytics email'),
        ],
      ),
    );
  }
}

// ───────────────────────── Security ─────────────────────────
class _SecuritySection extends ConsumerWidget {
  const _SecuritySection({required this.s});
  final AppCenterSettings s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Stack(children: [
      _Group(title: 'Account', children: [
        _ReadRow(label: 'Login email', value: s.email.isEmpty ? '—' : s.email),
        _ReadRow(label: 'Owner', value: s.ownerName.isEmpty ? '—' : s.ownerName),
        _ReadRow(label: 'Workspace ID', value: s.id, mono: true),
      ]),
      _Group(title: 'Password', footer: 'You’ll be asked for your current password to confirm it’s you.', children: [
        _ActionRow(
          icon: CupertinoIcons.lock,
          color: AppColors.plasma,
          title: 'Change password',
          subtitle: 'Use at least 6 characters',
          onTap: () => _showSheetDialog<void>(context, (_) => const _PasswordDialog()),
        ),
      ]),
      _Group(title: 'Session', children: [
        _ActionRow(
          icon: CupertinoIcons.arrow_right_square,
          color: AppColors.crimson,
          title: 'Sign out',
          subtitle: 'Return to the login screen',
          onTap: () async {
            final ok = await _showSheetDialog<bool>(
              context,
                  (_) => const _ConfirmDialog(
                title: 'Sign out?',
                message: 'You’ll need your email and password to get back in.',
                confirmLabel: 'Sign out',
                danger: true,
              ),
            );
            if (ok != true) return;
            await signOutAndReset(ref);
            if (context.mounted) context.go('/login');
          },
        ),
      ]),
    ]);
  }
}

class _PasswordDialog extends ConsumerStatefulWidget {
  const _PasswordDialog();

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final _cur = TextEditingController();
  final _new = TextEditingController();
  final _rep = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _cur.dispose();
    _new.dispose();
    _rep.dispose();
    super.dispose();
  }

  double get _strength {
    final p = _new.text;
    var sc = 0.0;
    if (p.length >= 6) sc += 0.25;
    if (p.length >= 10) sc += 0.25;
    if (RegExp(r'[A-Z]').hasMatch(p) && RegExp(r'[a-z]').hasMatch(p)) sc += 0.25;
    if (RegExp(r'\d').hasMatch(p) && RegExp(r'[^A-Za-z0-9]').hasMatch(p)) sc += 0.25;
    return sc;
  }

  Future<void> _save() async {
    if (_cur.text.isEmpty) {
      setState(() => _err = 'Enter your current password.');
      return;
    }
    if (_new.text.length < 6) {
      setState(() => _err = 'The new password needs at least 6 characters.');
      return;
    }
    if (_new.text != _rep.text) {
      setState(() => _err = 'The two new passwords don’t match.');
      return;
    }
    try {
      await ref.read(settingsActionsProvider).changePassword(current: _cur.text, next: _new.text);
      if (!mounted) return;
      Toast.show(context, title: 'Password updated', message: 'Use it next time you sign in.');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _err = _msg(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _strength;
    final col = st <= 0.25 ? AppColors.crimson : (st <= 0.5 ? AppColors.amber : AppColors.jade);
    return _DialogShell(
      maxWidth: 440,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: AppColors.plasma.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: const Icon(CupertinoIcons.lock, size: 18, color: AppColors.plasma),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text('Change password', style: _outfit(16))),
              const _CloseX(),
            ]),
            const SizedBox(height: 18),
            const _Label('Current password'),
            _Field(controller: _cur, hint: '••••••••', icon: CupertinoIcons.lock, obscure: true, onChanged: (_) => setState(() => _err = null)),
            const SizedBox(height: 14),
            const _Label('New password'),
            _Field(controller: _new, hint: '••••••••', icon: CupertinoIcons.lock, obscure: true, onChanged: (_) => setState(() => _err = null)),
            const SizedBox(height: 8),
            _Meter(value: st, color: col),
            const SizedBox(height: 14),
            const _Label('Repeat new password'),
            _Field(controller: _rep, hint: '••••••••', icon: CupertinoIcons.lock, obscure: true, onChanged: (_) => setState(() => _err = null)),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _err == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: _inter(11.5, c: AppColors.crimson))),
            ),
            const SizedBox(height: 18),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              _Btn(label: 'Cancel', color: AppColors.textTertiary, onTap: () async => Navigator.of(context).pop()),
              const SizedBox(width: 8),
              _Btn(label: 'Update password', icon: CupertinoIcons.check_mark, filled: true, onTap: _save),
            ]),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Data & privacy ─────────────────────────
class _DataSection extends ConsumerWidget {
  const _DataSection({required this.s});
  final AppCenterSettings s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(settingsActionsProvider);
    return _Stack(children: [
      _Group(
        title: 'Your data',
        footer: 'The export is a JSON copy of everything stored under your center: profile, bookings, invoices, job orders, suppliers and loyalty setup.',
        children: [
          _ActionRow(
            icon: CupertinoIcons.arrow_down_doc,
            color: AppColors.cyan,
            title: 'Export workspace data',
            subtitle: 'Copies a full JSON backup to your clipboard',
            onTap: () async {
              try {
                final data = await actions.exportData();
                final json = const JsonEncoder.withIndent('  ').convert(data ?? <String, Object?>{});
                await Clipboard.setData(ClipboardData(text: json));
                if (!context.mounted) return;
                Toast.show(context, title: 'Backup copied', message: '${(json.length / 1024).toStringAsFixed(1)} KB · paste it into a file to keep.');
              } catch (e) {
                if (!context.mounted) return;
                Toast.show(context, title: 'Could not export', message: _msg(e), tone: StatusTone.warning);
              }
            },
          ),
        ],
      ),
      _Card(
        danger: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(CupertinoIcons.exclamationmark_shield, size: 16, color: AppColors.crimson),
              const SizedBox(width: 10),
              Text('Danger zone', style: _outfit(15, c: AppColors.crimson)),
            ]),
            const SizedBox(height: 10),
            Text(
              'Deleting your workspace permanently removes your center data and your login. Customers lose their connection to your service code. This can’t be undone.',
              style: _inter(12, c: AppColors.textTertiary, h: 1.5),
            ),
            const SizedBox(height: 14),
            _Btn(
              label: 'Delete workspace',
              icon: CupertinoIcons.trash,
              color: AppColors.crimson,
              onTap: () async => _showSheetDialog<void>(context, (_) => _DeleteDialog(s: s)),
            ),
          ],
        ),
      ),
    ]);
  }
}

class _DeleteDialog extends ConsumerStatefulWidget {
  const _DeleteDialog({required this.s});
  final AppCenterSettings s;

  @override
  ConsumerState<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends ConsumerState<_DeleteDialog> {
  final _name = TextEditingController();
  final _pass = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    _pass.dispose();
    super.dispose();
  }

  bool get _ok => _name.text.trim().toLowerCase() == widget.s.name.trim().toLowerCase() && _pass.text.isNotEmpty;

  Future<void> _go() async {
    try {
      await ref.read(settingsActionsProvider).deleteWorkspace(password: _pass.text);
      if (!mounted) return;
      Navigator.of(context).pop();
      context.go('/login');
    } catch (e) {
      if (mounted) setState(() => _err = _msg(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return _DialogShell(
      maxWidth: 460,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: AppColors.crimson.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: const Icon(CupertinoIcons.exclamationmark_shield, size: 18, color: AppColors.crimson),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text('Delete workspace', style: _outfit(16, c: AppColors.crimson))),
              const _CloseX(),
            ]),
            const SizedBox(height: 14),
            Text('This permanently deletes ${widget.s.name} and your login. Export a backup first if you need one.', style: _inter(12.5, h: 1.5)),
            const SizedBox(height: 16),
            _Label('Type “${widget.s.name}” to confirm'),
            _Field(controller: _name, hint: widget.s.name, icon: CupertinoIcons.building_2_fill, onChanged: (_) => setState(() => _err = null)),
            const SizedBox(height: 14),
            const _Label('Password'),
            _Field(controller: _pass, hint: '••••••••', icon: CupertinoIcons.lock, obscure: true, onChanged: (_) => setState(() => _err = null)),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _err == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: _inter(11.5, c: AppColors.crimson))),
            ),
            const SizedBox(height: 18),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              _Btn(label: 'Cancel', color: AppColors.textTertiary, onTap: () async => Navigator.of(context).pop()),
              const SizedBox(width: 8),
              _Btn(label: 'Delete forever', icon: CupertinoIcons.trash, filled: true, color: AppColors.crimson, onTap: _ok ? _go : null),
            ]),
          ],
        ),
      ),
    );
  }
}

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({required this.title, required this.message, required this.confirmLabel, this.danger = false});
  final String title;
  final String message;
  final String confirmLabel;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = danger ? AppColors.crimson : _accent;
    return _DialogShell(
      maxWidth: 400,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: _outfit(16)),
            const SizedBox(height: 8),
            Text(message, style: _inter(12.5, h: 1.5)),
            const SizedBox(height: 20),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              _Btn(label: 'Cancel', color: AppColors.textTertiary, onTap: () async => Navigator.of(context).pop(false)),
              const SizedBox(width: 8),
              _Btn(label: confirmLabel, filled: true, color: c, onTap: () async => Navigator.of(context).pop(true)),
            ]),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Shared UI ─────────────────────────
class _Stack extends StatelessWidget {
  const _Stack({required this.children});
  final List<Widget> children;

  static bool _glassy(Widget w) => w is _Group || w is _Card || w is _CenterInfoRow || w is _LinkNote || w is _SaveBar || w is LayoutBuilder || w is Column;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          _FadeSlide(delay: Duration(milliseconds: 55 * i), dy: 12, fade: !_glassy(children[i]), child: children[i]),
          if (i != children.length - 1) const SizedBox(height: 16),
        ],
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children, this.title, this.footer, this.inset = 18});
  final List<Widget> children;
  final String? title;
  final String? footer;
  final double inset;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 2, bottom: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 14,
                  height: 2.5,
                  decoration: BoxDecoration(
                    color: _rose,
                    borderRadius: BorderRadius.circular(2),
                    boxShadow: [BoxShadow(color: _accent.withValues(alpha: 0.7), blurRadius: 8)],
                  ),
                ),
                const SizedBox(width: 9),
                Text(title!, style: _outfit(13.5, w: FontWeight.w600)),
              ],
            ),
          ),
        _Glass(
          radius: 20,
          padding: EdgeInsets.zero,
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Container(height: 1, margin: EdgeInsets.only(left: inset, right: 18), color: Colors.white.withValues(alpha: 0.06)),
                  children[i],
                ],
              ],
            ),
          ),
        ),
        if (footer != null) Padding(padding: const EdgeInsetsDirectional.only(start: 4, top: 8), child: Text(footer!, style: _inter(10.5, c: _faint, h: 1.45))),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.danger = false});
  final Widget child;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: _Glass(
        radius: 20,
        padding: const EdgeInsets.all(18),
        tint: danger ? AppColors.crimson : null,
        alpha: danger ? 0.14 : 0.13,
        darkness: danger ? 0.34 : 0.28,
        child: child,
      ),
    );
  }
}

class _InputRow extends StatefulWidget {
  const _InputRow({
    required this.label,
    required this.controller,
    this.hint = '',
    this.keyboard,
    this.formatters,
    this.onChanged,
    this.maxLines = 1,
    this.mono = false,
    this.icon,
  });
  final String label;
  final TextEditingController controller;
  final String hint;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final int maxLines;
  final bool mono;
  final IconData? icon;

  @override
  State<_InputRow> createState() => _InputRowState();
}

class _InputRowState extends State<_InputRow> {
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final multi = w.maxLines > 1;
    return Focus(
      onFocusChange: (v) => setState(() => _focus = v),
      child: AnimatedContainer(
        duration: _fast,
        curve: _ease,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        color: _focus ? _accent.withValues(alpha: 0.08) : Colors.transparent,
        child: Row(
          crossAxisAlignment: multi ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            if (w.icon != null) ...[
              Padding(
                padding: EdgeInsets.only(top: multi ? 16 : 0),
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: _focus ? _rose : _muted),
                  duration: _fast,
                  builder: (_, c, __) => Icon(w.icon, size: 16, color: c),
                ),
              ),
              const SizedBox(width: 14),
            ],
            SizedBox(
              width: 104,
              child: Padding(
                padding: EdgeInsets.only(top: multi ? 15 : 0),
                child: AnimatedDefaultTextStyle(
                  duration: _fast,
                  style: _inter(12.5, c: _focus ? Colors.white : _muted, w: _focus ? FontWeight.w500 : FontWeight.w400),
                  child: Text(w.label),
                ),
              ),
            ),
            Expanded(
              child: TextField(
                controller: w.controller,
                maxLines: w.maxLines,
                keyboardType: w.keyboard,
                inputFormatters: w.formatters,
                onChanged: w.onChanged,
                cursorColor: _rose,
                style: w.mono ? _mono(12.5, c: Colors.white) : _inter(13, c: Colors.white, w: FontWeight.w500),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  hoverColor: Colors.transparent,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  hintText: tr(w.hint),
                  hintStyle: _inter(13, c: const Color(0x44FFFFFF)),
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadRow extends StatelessWidget {
  const _ReadRow({required this.label, required this.value, this.mono = false, this.icon});
  final String label;
  final String value;
  final bool mono;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 16, color: _muted), const SizedBox(width: 14)],
          SizedBox(width: 104, child: Text(label, style: _inter(12.5, c: _muted))),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: mono ? _mono(12, c: const Color(0xCCFFFFFF)) : _inter(13, c: const Color(0xCCFFFFFF), w: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _FormRow extends StatelessWidget {
  const _FormRow({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label, style: _inter(12.5, c: const Color(0xE6FFFFFF), w: FontWeight.w500)), const SizedBox(height: 11), child],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({required this.icon, required this.color, required this.title, required this.subtitle, required this.value, required this.onChanged});
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return _Tap(
      radius: 0,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            AnimatedContainer(
              duration: _med,
              curve: _ease,
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: value ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color, Color.lerp(color, Colors.black, 0.35)!]) : null,
                color: value ? null : Colors.white.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(11),
                boxShadow: value ? [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 4))] : const [],
              ),
              child: Icon(icon, size: 15, color: value ? _ink : _muted),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _inter(12.5, c: Colors.white, w: FontWeight.w500)),
                  if (subtitle.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 1), child: Text(subtitle, style: _inter(10.5, c: _faint))),
                ],
              ),
            ),
            _Switch(value: value, color: color),
          ],
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.icon, required this.color, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Tap(
      radius: 0,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                gradient: RadialGradient(colors: [color.withValues(alpha: 0.30), color.withValues(alpha: 0.12)]),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _inter(12.5, c: Colors.white, w: FontWeight.w500)),
                  Padding(padding: const EdgeInsets.only(top: 1), child: Text(subtitle, style: _inter(10.5, c: _faint))),
                ],
              ),
            ),
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.07)),
              child: const Icon(CupertinoIcons.chevron_right, size: 11, color: Color(0x99FFFFFF)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({required this.value, required this.color});
  final bool value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      width: 46,
      height: 27,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: value ? color : Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        boxShadow: value ? [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 12)] : const [],
      ),
      child: AnimatedAlign(
        duration: _med,
        curve: Curves.easeOutBack,
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(width: 22, height: 22, decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: 4)])),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.visible, required this.onSave, required this.onDiscard, this.error});
  final bool visible;
  final String? error;
  final Future<void> Function() onSave;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final show = visible || error != null;
    final tone = error == null ? _accent : AppColors.crimson;
    return AnimatedSize(
      duration: _med,
      curve: _ease,
      alignment: Alignment.topCenter,
      child: !show
          ? const SizedBox(width: double.infinity)
          : SizedBox(
        width: double.infinity,
        child: _Glass(
          radius: 20,
          delay: Duration.zero,
          tint: tone,
          alpha: 0.16,
          darkness: 0.34,
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(error == null ? CupertinoIcons.info : CupertinoIcons.exclamationmark_triangle, size: 14, color: error == null ? _rose : AppColors.crimson),
              const SizedBox(width: 10),
              Expanded(child: Text(error ?? 'You have unsaved changes', style: _inter(12, c: error == null ? Colors.white : AppColors.crimson, w: FontWeight.w500))),
              const SizedBox(width: 8),
              _Btn(label: 'Discard', color: AppColors.textTertiary, onTap: () async => onDiscard()),
              const SizedBox(width: 8),
              _Btn(label: 'Save', icon: CupertinoIcons.check_mark, filled: true, onTap: onSave),
            ],
          ),
        ),
      ),
    );
  }
}

class _LockBanner extends StatelessWidget {
  const _LockBanner({required this.text, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: _Glass(
        radius: 20,
        tint: _accent,
        alpha: 0.14,
        darkness: 0.32,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(CupertinoIcons.lock, size: 15, color: _rose),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: _inter(11.5, c: const Color(0xCCFFFFFF), h: 1.4))),
            const SizedBox(width: 8),
            _Btn(label: 'View plans', color: _accent, onTap: () async => onTap()),
          ],
        ),
      ),
    );
  }
}

class _LinkNote extends StatelessWidget {
  const _LinkNote({required this.icon, required this.text, required this.action, required this.onTap});
  final IconData icon;
  final String text;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: _Glass(
        radius: 20,
        tint: AppColors.cyan,
        alpha: 0.12,
        darkness: 0.30,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(icon, size: 15, color: AppColors.cyan),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: _inter(11.5, c: const Color(0xCCFFFFFF), h: 1.4))),
            const SizedBox(width: 8),
            _Btn(label: action, color: AppColors.cyan, onTap: () async => onTap()),
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: _inter(9.5, c: _faint, ls: 1)),
        const SizedBox(height: 5),
        AnimatedSwitcher(duration: _fast, child: Text(value, key: ValueKey(value), style: _outfit(21, c: color))),
      ],
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 6,
        child: Stack(
          children: [
            Container(color: Colors.white.withValues(alpha: 0.08)),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 800),
              curve: _ease,
              builder: (_, t, __) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: t,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [Color.lerp(color, Colors.black, 0.25)!, color]),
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

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onChanged, this.suffix, this.min = 1, this.max = 100});
  final int value;
  final ValueChanged<int> onChanged;
  final String? suffix;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, VoidCallback? onTap) => _Tap(
      radius: 11,
      onTap: onTap,
      child: SizedBox(width: 34, height: 34, child: Icon(icon, size: 14, color: onTap == null ? const Color(0x33FFFFFF) : Colors.white)),
    );
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(14)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(CupertinoIcons.minus, value > min ? () => onChanged(value - 1) : null),
          SizedBox(
            width: 62,
            child: Center(
              child: AnimatedSwitcher(
                duration: _fast,
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                child: Text('$value${suffix ?? ''}', key: ValueKey(value), style: _mono(12.5, c: Colors.white, w: FontWeight.w600)),
              ),
            ),
          ),
          btn(CupertinoIcons.plus, value < max ? () => onChanged(value + 1) : null),
        ],
      ),
    );
  }
}

class _PickChip extends StatelessWidget {
  const _PickChip({required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    const c = _accent;
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      decoration: BoxDecoration(
        gradient: selected ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.46), c.withValues(alpha: 0.20)]) : null,
        color: selected ? null : Colors.black.withValues(alpha: 0.24),
        borderRadius: BorderRadius.circular(20),
        boxShadow: selected ? [BoxShadow(color: c.withValues(alpha: 0.25), blurRadius: 14)] : const [],
      ),
      child: _Tap(
        radius: 20,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 12, color: selected ? Colors.white : _muted), const SizedBox(width: 6)],
              Text(label, style: _inter(11.5, c: selected ? Colors.white : const Color(0xB3FFFFFF), w: selected ? FontWeight.w600 : FontWeight.w400)),
            ],
          ),
        ),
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
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 10, color: color), const SizedBox(width: 4), Text(label, style: _inter(10.5, c: color, w: FontWeight.w600))]),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({required this.icon, required this.tooltip, required this.color, required this.onTap, this.size = 34});
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(tooltip),
      child: Material(
        color: color.withValues(alpha: 0.12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          hoverColor: color.withValues(alpha: 0.2),
          splashColor: color.withValues(alpha: 0.2),
          onTap: onTap,
          child: SizedBox(width: size, height: size, child: Icon(icon, size: 15, color: color)),
        ),
      ),
    );
  }
}

class _Btn extends StatefulWidget {
  const _Btn({required this.label, required this.onTap, this.icon, this.color, this.filled = false});
  final String label;
  final Future<void> Function()? onTap;
  final IconData? icon;
  final Color? color;
  final bool filled;

  @override
  State<_Btn> createState() => _BtnState();
}

class _BtnState extends State<_Btn> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? _accent;
    final fg = widget.filled ? _ink : c;
    final enabled = widget.onTap != null && !_busy;
    return AnimatedOpacity(
      duration: _fast,
      opacity: widget.onTap == null ? 0.4 : 1,
      child: AnimatedContainer(
        duration: _med,
        curve: _ease,
        decoration: BoxDecoration(
          gradient: widget.filled ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c, Color.lerp(c, Colors.black, 0.38)!]) : null,
          color: widget.filled ? null : c.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
          boxShadow: widget.filled ? [BoxShadow(color: c.withValues(alpha: 0.28), blurRadius: 16, offset: const Offset(0, 6))] : const [],
        ),
        child: _Tap(
          radius: 14,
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
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: _fast,
                  child: _busy
                      ? SizedBox(key: const ValueKey('b'), width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                      : (widget.icon != null ? Icon(widget.icon, key: ValueKey('i${widget.icon.hashCode}'), size: 13, color: fg) : const SizedBox.shrink(key: ValueKey('n'))),
                ),
                if (widget.icon != null || _busy) const SizedBox(width: 7),
                Flexible(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12, c: fg, w: FontWeight.w600))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tap extends StatefulWidget {
  const _Tap({required this.child, this.onTap, this.radius = 12});
  final Widget child;
  final VoidCallback? onTap;
  final double radius;

  @override
  State<_Tap> createState() => _TapState();
}

class _TapState extends State<_Tap> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: (_down && widget.onTap != null && widget.radius > 0) ? 0.97 : 1,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(widget.radius),
          hoverColor: Colors.white.withValues(alpha: 0.035),
          splashColor: Colors.white.withValues(alpha: 0.05),
          highlightColor: Colors.transparent,
          onTap: widget.onTap,
          onHighlightChanged: (v) => setState(() => _down = v),
          child: widget.child,
        ),
      ),
    );
  }
}

class _Stagger extends InheritedWidget {
  const _Stagger({required this.delay, required super.child});
  final Duration delay;

  static Duration of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_Stagger>()?.delay ?? Duration.zero;

  @override
  bool updateShouldNotify(_Stagger old) => old.delay != delay;
}

class _FadeSlide extends StatelessWidget {
  const _FadeSlide({required this.child, this.delay = Duration.zero, this.dy = 14, this.fade = true});
  final Widget child;
  final Duration delay;
  final double dy;
  final bool fade;

  @override
  Widget build(BuildContext context) {
    final total = 560 + delay.inMilliseconds;
    return _Stagger(
      delay: delay,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: Duration(milliseconds: total),
        curve: Interval(delay.inMilliseconds / total, 1, curve: _ease),
        builder: (_, t, c) {
          final moved = Transform.translate(offset: Offset(0, (1 - t) * dy), child: c);
          return fade ? Opacity(opacity: t, child: moved) : moved;
        },
        child: child,
      ),
    );
  }
}

class _CloseX extends StatelessWidget {
  const _CloseX();

  @override
  Widget build(BuildContext context) {
    return _Tap(radius: 12, onTap: () => Navigator.of(context).pop(), child: const SizedBox(width: 34, height: 34, child: Icon(CupertinoIcons.xmark, size: 15, color: Color(0x99FFFFFF))));
  }
}

class _DialogShell extends StatelessWidget {
  const _DialogShell({required this.child, required this.maxWidth});
  final Widget child;
  final double maxWidth;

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
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 60, offset: const Offset(0, 24))],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF211219), Color(0xFF140B11)]),
                  ),
                  child: SingleChildScrollView(child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 7), child: Text(text.toUpperCase(), style: _inter(9.5, c: _faint, ls: 1, w: FontWeight.w500)));
}

class _Field extends StatefulWidget {
  const _Field({required this.controller, required this.hint, this.icon, this.keyboard, this.formatters, this.onChanged, this.obscure = false});
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final bool obscure;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return Focus(
      onFocusChange: (v) => setState(() => _focus = v),
      child: AnimatedContainer(
        duration: _med,
        curve: _ease,
        decoration: BoxDecoration(
          color: _focus ? _accent.withValues(alpha: 0.12) : Colors.black.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(14),
        ),
        child: TextField(
          controller: w.controller,
          obscureText: w.obscure,
          keyboardType: w.keyboard,
          inputFormatters: w.formatters,
          onChanged: w.onChanged,
          cursorColor: _rose,
          style: _inter(13, c: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            hintText: tr(w.hint),
            hintStyle: _inter(13, c: const Color(0x44FFFFFF)),
            prefixIcon: w.icon == null ? null : Icon(w.icon, size: 16, color: _focus ? _rose : _muted),
            prefixIconConstraints: const BoxConstraints(minWidth: 44),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: _Glass(
        radius: 22,
        padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
        child: Column(
          children: [
            const Icon(CupertinoIcons.building_2_fill, size: 28, color: _faint),
            const SizedBox(height: 14),
            Text('No center found for this login', style: _outfit(14)),
            const SizedBox(height: 6),
            Text('Sign in with the account you registered your center with.', textAlign: TextAlign.center, style: _inter(11.5, c: _muted)),
          ],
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
    return SizedBox(
      width: double.infinity,
      child: _Glass(
        radius: 20,
        tint: AppColors.crimson,
        alpha: 0.14,
        darkness: 0.34,
        padding: const EdgeInsets.all(18),
        child: Text('Could not load settings.\n$message', style: _inter(12, c: AppColors.crimson)),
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
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final o = 0.035 + 0.045 * Curves.easeInOut.transform(_c.value);
        Widget block(double h) => Container(
          height: h,
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: o), borderRadius: BorderRadius.circular(22)),
        );
        return Column(children: [block(66), block(240), block(160)]);
      },
    );
  }
}
