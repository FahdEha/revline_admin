// lib/features/branches/branches_page.dart

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/premium_button.dart';
import '../../shared/widgets/premium_card.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';

/* ========================================================================== */
/* Config + Design Tokens (Crimson Glass Language)                            */
/* ========================================================================== */

const _kBgAsset = 'assets/images/admin_bg_revline.png';
const _kDeepLinkScheme = 'revline';

const _ease = Curves.easeOutCubic;
const _sheetCurve = Cubic(0.32, 0.72, 0, 1);
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 320);

// Color Tokens
const _wine = Color(0xFF0A0508);
const _fillRedTop = Color(0xD0731030);
const _fillRedBot = Color(0xE03A0A1B);
const _red = Color(0xFFE0123F);
const _redHi = Color(0xFFFF2E5F);
const _up = Color(0xFF34D17A);
const _down = Color(0xFFFF3B62);
const _gold = Color(0xFFF2C46C);
const _sep = Color(0x14FFFFFF);

const _daysFull = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _settingsRoute = '/app/settings';
const _toSettings = -1;
const _mainId = '__main__';

TextStyle _pj(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) =>
    GoogleFonts.plusJakartaSans(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls, height: h);

TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls);

Color _fade(Color c, double k) => c.withValues(alpha: math.min(1.0, math.max(0.0, c.a * k)));

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

String _planName(String p) {
  switch (p.trim().toLowerCase()) {
    case 'enterprise':
      return 'Enterprise';
    case 'premium':
      return 'Premium';
    case 'standard':
      return 'Standard';
    default:
      return 'Trial';
  }
}

String _upgradeHint(String plan) {
  switch (plan.trim().toLowerCase()) {
    case 'enterprise':
      return 'You are on the highest plan. Enterprise includes up to 4 branches.';
    case 'premium':
      return 'Upgrade to Enterprise for up to 4 branches.';
    case 'standard':
      return 'Upgrade to Premium for 2 branches or Enterprise for 4.';
    default:
      return 'Choose a plan to keep your branches after the trial ends.';
  }
}

String _branchLink(String code) => '${AppInfo.domain}/b/$code';

Future<void> _copy(BuildContext context, String text, String what) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) Toast.show(context, title: 'Copied', message: what);
}

String _msg(Object e) => e is StateError ? e.message : e.toString();
String _two(int v) => v.toString().padLeft(2, '0');

String _todayLine(AppBranch b) {
  if (!b.active) return 'Bookings paused';
  final h = b.todayHours;
  return h.closed ? 'Closed today' : 'Today ${h.open} – ${h.close}';
}

({String label, Color color}) _statusOf(AppBranch b) {
  if (_isVirtual(b)) return (label: 'Setup needed', color: _gold);
  if (!b.active) return (label: 'Paused', color: _gold);
  if (b.isOpenNow) return (label: 'Open now', color: _up);
  return (label: 'Closed', color: Colors.white.withValues(alpha: 0.45));
}

bool _isVirtual(AppBranch b) => b.id == _mainId;

String _centerCode(AppCenterSettings? c) {
  final v = (c?.serviceCode ?? '').trim();
  return v.replaceAll('-', '').isEmpty ? '' : v;
}

AppBranch _mainFromCenter(AppCenterSettings? c) {
  final n = (c?.name ?? '').trim();
  final base = AppBranch(id: _mainId, name: n.isEmpty ? 'Main branch' : n, code: _centerCode(c), isDefault: true, isCenter: true);
  return c == null ? base : base.withCenter(c);
}

/* ========================================================================== */
/* Stats & Completion Logic                                                  */
/* ========================================================================== */

class _Stats {
  const _Stats({this.activeJobs = 0, this.today = 0, this.upcoming = 0, this.monthRevenue = 0, this.monthJobs = 0});
  final int activeJobs;
  final int today;
  final int upcoming;
  final double monthRevenue;
  final int monthJobs;
}

bool _belongs(String name, AppBranch b) {
  final n = name.trim().toLowerCase();
  if (n.isEmpty) return b.isDefault;
  return n == b.name.trim().toLowerCase();
}

Future<_Stats> _loadIsolatedBranchStats(String mid, AppBranch branch) async {
  final root = branch.isCenter || branch.isDefault
      ? 'merchants/$mid'
      : 'merchants/$mid/branchData/${branch.id}';
  final db = FirebaseDatabase.instance;
  final results = await Future.wait([
    db.ref('$root/jobOrders').get(),
    db.ref('$root/bookings').get(),
  ]);
  final jobs = <AppJobOrder>[];
  final appts = <AppAppointment>[];
  final jv = results[0].value;
  if (jv is Map) {
    for (final e in jv.entries) {
      if (e.value is Map) {
        try { jobs.add(AppJobOrder.fromMap(e.key.toString(), Map<dynamic, dynamic>.from(e.value as Map))); } catch (_) {}
      }
    }
  }
  final av = results[1].value;
  if (av is Map) {
    for (final e in av.entries) {
      if (e.value is Map) {
        try { appts.add(AppAppointment.fromMap(e.key.toString(), Map<dynamic, dynamic>.from(e.value as Map))); } catch (_) {}
      }
    }
  }
  return _statsFor(branch, jobs, appts, isolated: true);
}

_Stats _statsFor(AppBranch b, List<AppJobOrder> jobs, List<AppAppointment> appts, {bool isolated = false}) {
  final now = DateTime.now();
  final monthStart = DateTime(now.year, now.month).millisecondsSinceEpoch;
  var active = 0;
  var monthJobs = 0;
  var rev = 0.0;
  for (final j in jobs) {
    if (!isolated && !_belongs(j.branch, b)) continue;
    if (j.closedAt <= 0) {
      active++;
    } else if (j.closedAt >= monthStart) {
      monthJobs++;
      rev += j.price;
    }
  }
  var today = 0;
  var up = 0;
  for (final a in appts) {
    if (!isolated && !_belongs(a.branch, b)) continue;
    if (a.status == 'cancelled') continue;
    if (_sameDay(a.start, now)) today++;
    if (a.isActive && a.start.isAfter(now)) up++;
  }
  return _Stats(activeJobs: active, today: today, upcoming: up, monthRevenue: rev, monthJobs: monthJobs);
}

class _Task {
  const _Task(this.id, this.title, this.hint, this.icon, this.step, {this.required = true});
  final String id;
  final String title;
  final String hint;
  final IconData icon;
  final int step;
  final bool required;
}

class _Completion {
  const _Completion(this.missing, this.total);
  final List<_Task> missing;
  final int total;

  int get done => total - missing.length;
  double get progress => total == 0 ? 1.0 : done / total;
  bool get complete => missing.isEmpty;
  int get requiredLeft => missing.where((t) => t.required).length;

  _Task? get next {
    if (missing.isEmpty) return null;
    final sorted = [...missing]..sort((a, b) {
      if (a.required != b.required) return a.required ? -1 : 1;
      return a.step.compareTo(b.step);
    });
    return sorted.first;
  }
}

_Completion _completionOf(AppBranch b) {
  bool has(String s) => s.trim().isNotEmpty;
  final c = b.isCenter;
  final contact = c ? _toSettings : 1;
  const inSettings = ' Set in Settings → Center profile.';
  final t = <_Task>[
    if (!has(b.managerName))
      const _Task('manager', 'Add a branch manager', 'Who customers and your team can reach on site.', LucideIcons.user, 0),
    if (!has(b.address))
      _Task('address', 'Add the street address', 'Helps customers find and navigate to your branch.${c ? inSettings : ''}', LucideIcons.mapPin, contact),
    if (!has(b.city)) const _Task('city', 'Add the city', 'Shown on your branch card and booking page.', LucideIcons.map, 1),
    if (!has(b.phone))
      _Task('phone', 'Add a branch phone number', 'Customers call this number to reach the branch.${c ? inSettings : ''}', LucideIcons.phone, contact),
    if (b.hours.values.every((h) => h.closed))
      _Task('hours', 'Set opening hours', 'Bookings only open during your working hours.${c ? ' Set in Settings → Working hours.' : ''}', LucideIcons.clock, c ? _toSettings : 2),
    if (b.services.isEmpty)
      const _Task('services', 'Pick the services you offer', 'Customers see these when they book.', LucideIcons.wrench, 3),
    if (!has(b.whatsapp))
      _Task('whatsapp', 'Add a WhatsApp number', 'A one-tap way for customers to message you.${c ? inSettings : ''}', LucideIcons.messageCircle, contact, required: false),
    if (!has(b.mapsUrl))
      _Task('maps', 'Add your Google Maps link', 'Gives customers turn-by-turn directions.${c ? inSettings : ''}', LucideIcons.link, contact, required: false),
    if (b.technicians <= 0)
      const _Task('techs', 'Add your technician count', 'Used to plan capacity and workload.', LucideIcons.users, 2, required: false),
  ];
  return _Completion(t, 9);
}

/* ========================================================================== */
/* Dialog & Route Navigation Helpers                                          */
/* ========================================================================== */

bool _narrow(BuildContext c) => MediaQuery.of(c).size.width < 640;

Future<T?> _showGlassDialog<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 460),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final narrow = _narrow(ctx);
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: _sheetCurve, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18 * fade.value, sigmaY: 18 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          if (narrow)
            SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero).animate(move),
              child: child,
            )
          else
            FadeTransition(
              opacity: fade,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.93, end: 1).animate(move),
                child: SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, 0.03), end: Offset.zero).animate(move),
                  child: child,
                ),
              ),
            ),
        ],
      );
    },
  );
}

Future<void> _showDrawer(BuildContext context, String id) {
  final sheet = MediaQuery.of(context).size.width < 760;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 520),
    pageBuilder: (ctx, _, __) => _BranchDrawer(id: id, host: context, sheet: sheet),
    transitionBuilder: (ctx, anim, _, child) {
      final c = CurvedAnimation(parent: anim, curve: _sheetCurve, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18 * c.value, sigmaY: 18 * c.value),
              child: const SizedBox.expand(),
            ),
          ),
          SlideTransition(
            position: Tween<Offset>(begin: sheet ? const Offset(0, 1) : const Offset(1, 0), end: Offset.zero).animate(c),
            child: child,
          ),
        ],
      );
    },
  );
}

Future<void> _openWizard(
    BuildContext context, {
      AppBranch? initial,
      int startStep = 0,
      bool isMain = false,
    }) =>
    _showGlassDialog<void>(
      context,
          (_) => _BranchWizard(initial: initial, startStep: startStep, isMain: isMain),
    );

Future<void> _continueSetup(BuildContext context, AppBranch b, int step) {
  if (step == _toSettings) {
    context.go(_settingsRoute);
    return Future<void>.value();
  }
  if (_isVirtual(b)) return _openWizard(context, isMain: true, startStep: step);
  return _openWizard(context, initial: b, startStep: step);
}

Future<void> _showLimit(BuildContext context, {required String plan, required int? limit, required bool planLive}) =>
    _showGlassDialog<void>(context, (_) => _LimitDialog(plan: plan, limit: limit, planLive: planLive));

Future<void> _showQrPoster(BuildContext context, AppBranch b) => _showGlassDialog<void>(context, (_) => _QrPoster(b: b));

Future<String?> _pickTime(BuildContext context, String current) {
  final m = AppBranchHours.toMinutes(current);
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => _TimeSheet(hour: (m ~/ 60) % 24, minute: m % 60),
  );
}

/* ========================================================================== */
/* Glass Primitives & Background                                             */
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

class _Glass extends StatefulWidget {
  const _Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.blur = 26,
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
/* Animated UI Micro-Interactions                                             */
/* ========================================================================== */

class _FadeSlide extends StatefulWidget {
  const _FadeSlide({super.key, required this.child, this.delay = Duration.zero, this.dy = 18});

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

class _Press extends StatefulWidget {
  const _Press({required this.child, this.onTap, this.onHover, this.scale = 0.975});
  final Widget child;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onHover;
  final double scale;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => widget.onHover?.call(true),
      onExit: (_) => widget.onHover?.call(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        onTap: enabled
            ? () {
          HapticFeedback.selectionClick();
          widget.onTap!();
        }
            : null,
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: AnimatedOpacity(
            opacity: _down ? 0.86 : 1,
            duration: const Duration(milliseconds: 140),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Main Branches Page View                                                    */
/* ========================================================================== */

class BranchesPage extends ConsumerStatefulWidget {
  const BranchesPage({super.key});

  @override
  ConsumerState<BranchesPage> createState() => _BranchesPageState();
}

class _BranchesPageState extends ConsumerState<BranchesPage> {
  String _q = '';
  String _filter = 'all';
  bool _list = false;
  final Map<String, Future<_Stats>> _futures = {};

  Future<_Stats> _statsFuture(AppBranch b, int sig) => _futures.putIfAbsent(
    '${b.id}|${b.updatedAt}|$sig',
        () => _loadIsolatedBranchStats(ref.read(currentMerchantIdProvider), b),
  );

  bool _matches(AppBranch b) {
    final q = _q.trim().toLowerCase();
    if (q.isNotEmpty) {
      final hay = '${b.name} ${b.city} ${b.area} ${b.address} ${b.code} ${b.managerName}'.toLowerCase();
      if (!hay.contains(q)) return false;
    }
    switch (_filter) {
      case 'open':
        return !_isVirtual(b) && b.active && b.isOpenNow;
      case 'setup':
        return !_completionOf(b).complete;
      case 'paused':
        return !b.active;
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(branchViewProvider);
    final sub = ref.watch(subscriptionInfoProvider).asData?.value;
    final merchant = ref.watch(merchantProvider).asData?.value;
    final center = ref.watch(centerSettingsProvider).asData?.value;
    final jobs = ref.watch(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];
    final appts = ref.watch(appointmentsProvider).asData?.value ?? const <AppAppointment>[];
    final real = async.asData?.value;

    final virtualMain = real != null && real.isEmpty;
    final List<AppBranch>? branches = real == null ? null : (virtualMain ? [_mainFromCenter(center)] : real);

    final plan = sub?.plan ?? merchant?.plan ?? center?.plan ?? 'trial';
    final limit = branchLimitForPlan(plan);
    final planLive = sub?.isLive ?? true;
    final count = branches?.length ?? 0;
    final canAdd = branches != null && !virtualMain && planLive && (limit == null || count < limit);
    final slots = (branches == null || limit == null) ? 0 : math.max(0, limit - count);
    final sig = jobs.length * 1000 + appts.length;

    Future<void> locked() => _showLimit(context, plan: plan, limit: limit, planLive: planLive);
    Future<void> finish(AppBranch b, int step) => _continueSetup(context, b, step);
    Future<void> open(AppBranch b) => _showDrawer(context, b.id);
    Future<void> add() => virtualMain ? finish(branches!.first, 0) : _openWizard(context);

    final incomplete = branches == null ? const <AppBranch>[] : [for (final b in branches) if (!_completionOf(b).complete) b];
    final shown = branches == null ? const <AppBranch>[] : branches.where(_matches).toList();
    final plain = _q.trim().isEmpty && _filter == 'all';
    final wide = MediaQuery.sizeOf(context).width > 1100;

    final mainBranch = branches == null || branches.isEmpty ? null : branches.firstWhere((b) => b.isDefault || b.isCenter, orElse: () => branches.first);

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: _PageBackdrop()),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              _FadeSlide(
                dy: 10,
                child: Row(
                  children: [
                    _ActionPill(
                      label: 'Center Settings',
                      icon: LucideIcons.settings,
                      height: 40,
                      onTap: () => context.go(_settingsRoute),
                    ),
                    const Spacer(),
                    _ActionPill(
                      label: virtualMain ? 'Set up main branch' : 'New branch',
                      icon: virtualMain ? LucideIcons.building2 : (canAdd ? LucideIcons.plus : LucideIcons.lock),
                      primary: true,
                      height: 40,
                      onTap: branches == null ? () {} : (virtualMain ? add : (canAdd ? () => _openWizard(context) : locked)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              _Title(count: count, limit: limit, plan: plan),
              const SizedBox(height: 26),
              if (branches == null)
                (async.hasError ? _ErrorBox(message: '${async.error}') : const _Skeleton())
              else
                LayoutBuilder(
                  builder: (context, c) {
                    final stageWidget = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (mainBranch != null)
                          _MainStageCard(
                            branch: mainBranch,
                            virtualMain: virtualMain,
                            onTap: () => open(mainBranch),
                            onSetup: (s) => finish(mainBranch, s),
                          ),
                        const SizedBox(height: 16),
                        _CapacityStageCard(
                          used: count,
                          limit: limit,
                          plan: plan,
                          planLive: planLive,
                          virtualMain: virtualMain,
                          onPlans: () => context.go('/app/subscription'),
                        ),
                        const SizedBox(height: 16),
                        _Toolbar(
                          total: count,
                          query: _q,
                          filter: _filter,
                          list: _list,
                          onQuery: (v) => setState(() => _q = v),
                          onFilter: (v) => setState(() => _filter = v),
                          onView: (v) => setState(() => _list = v),
                          counts: {
                            'all': branches.length,
                            'open': branches.where((b) => !_isVirtual(b) && b.active && b.isOpenNow).length,
                            'setup': incomplete.length,
                            'paused': branches.where((b) => !b.active).length,
                          },
                        ),
                        const SizedBox(height: 14),
                        if (shown.isEmpty && !plain)
                          const _NoMatch()
                        else
                          LayoutBuilder(builder: (context, box) {
                            final cols = _list ? 1 : (box.maxWidth >= 720 ? 2 : 1);
                            const gap = 12.0;
                            final w = cols == 1 ? box.maxWidth : (box.maxWidth - gap * (cols - 1)) / cols;
                            return Wrap(
                              spacing: gap,
                              runSpacing: gap,
                              children: [
                                for (var i = 0; i < shown.length; i++)
                                  SizedBox(
                                    width: w,
                                    child: _FadeSlide(
                                      key: ValueKey('${shown[i].id}-${_list ? 'l' : 'g'}'),
                                      delay: Duration(milliseconds: 140 + i * 60),
                                      child: FutureBuilder<_Stats>(
                                        future: _statsFuture(shown[i], sig),
                                        builder: (context, snapshot) => _list
                                            ? _BranchRow(
                                          b: shown[i],
                                          stats: snapshot.data ?? const _Stats(),
                                          completion: _completionOf(shown[i]),
                                          onTap: () => open(shown[i]),
                                        )
                                            : _BranchCard(
                                          b: shown[i],
                                          stats: snapshot.data ?? const _Stats(),
                                          completion: _completionOf(shown[i]),
                                          onTap: () => open(shown[i]),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (plain)
                                  for (var i = 0; i < slots; i++)
                                    SizedBox(
                                      width: w,
                                      child: _FadeSlide(
                                        delay: Duration(milliseconds: 180 + (shown.length + i) * 60),
                                        child: _EmptySlot(
                                          locked: !planLive,
                                          pending: virtualMain,
                                          onTap: canAdd ? () async => _openWizard(context) : (virtualMain ? add : locked),
                                        ),
                                      ),
                                    ),
                              ],
                            );
                          }),
                      ],
                    );

                    final telemetryWidget = Column(
                      children: [
                        _KpiRailGroup(branches: branches, limit: limit, plan: plan),
                        const SizedBox(height: 16),
                        _NetworkHealthCard(branches: branches),
                        if (incomplete.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          _TasksRailCard(
                            incomplete: incomplete,
                            onFinish: (b, s) => finish(b, s),
                          ),
                        ],
                      ],
                    );

                    if (wide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 58, child: stageWidget),
                          const SizedBox(width: 16),
                          Expanded(flex: 42, child: telemetryWidget),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        stageWidget,
                        const SizedBox(height: 16),
                        telemetryWidget,
                      ],
                    );
                  },
                ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ],
    );
  }
}

/* ========================================================================== */
/* Title & Stage Header                                                       */
/* ========================================================================== */

class _Title extends StatelessWidget {
  const _Title({required this.count, required this.limit, required this.plan});

  final int count;
  final int? limit;
  final String plan;

  @override
  Widget build(BuildContext context) {
    final style = _pj(40, c: const Color(0xFFF5F2F4), w: FontWeight.w700, ls: -1.4, h: 1.05);
    final limitStr = limit == null ? '$count locations' : '$count / $limit locations';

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
              Text('Center ', style: style),
              _ShineText('branches', style),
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
              'Manage every location of your center · $limitStr · ${_planName(plan)} plan',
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
/* Main Stage & Capacity Cards                                                */
/* ========================================================================== */

class _MainStageCard extends StatelessWidget {
  const _MainStageCard({
    required this.branch,
    required this.virtualMain,
    required this.onTap,
    required this.onSetup,
  });

  final AppBranch branch;
  final bool virtualMain;
  final VoidCallback onTap;
  final ValueChanged<int> onSetup;

  @override
  Widget build(BuildContext context) {
    final st = _statusOf(branch);
    final comp = _completionOf(branch);
    final hasCode = branch.code.isNotEmpty;
    final centerName = branch.name.trim().isEmpty ? 'Main Center' : branch.name.trim();

    return _Glass(
      radius: 26,
      tint: const Color(0xFF8A1030),
      delay: const Duration(milliseconds: 120),
      onTap: onTap,
      child: Stack(
        children: [
          PositionedDirectional(top: -90, end: -70, child: _BreathingGlow(color: _red, size: 340)),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _StatusPill(label: st.label, color: st.color, pulse: branch.active && branch.isOpenNow),
                    const Spacer(),
                    Text(
                      'MAIN CENTER',
                      style: _mono(10, c: Colors.white.withValues(alpha: 0.45), ls: 3),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [_fillRedTop, _fillRedBot],
                        ),
                        boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.35), blurRadius: 16)],
                      ),
                      child: const Icon(LucideIcons.building2, size: 24, color: Colors.white),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(centerName, style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5)),
                          const SizedBox(height: 4),
                          Text(
                            branch.address.isNotEmpty ? branch.address : (virtualMain ? 'Main location requiring setup' : 'Primary operating branch'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _pj(12, c: Colors.white.withValues(alpha: 0.55), w: FontWeight.w400),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Text('CENTER CODE', style: _mono(10, c: Colors.white.withValues(alpha: 0.45), ls: 1.5)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          hasCode ? branch.code : 'Setup required',
                          style: _mono(15, c: hasCode ? Colors.white : Colors.white.withValues(alpha: 0.4), w: FontWeight.w700, ls: 2),
                        ),
                      ),
                      if (hasCode)
                        _ActionPill(
                          label: 'Copy',
                          icon: LucideIcons.copy,
                          height: 32,
                          onTap: () => _copy(context, branch.code, 'Center code ${branch.code} copied.'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Text(_todayLine(branch), style: _pj(11.5, c: Colors.white.withValues(alpha: 0.6))),
                    const Spacer(),
                    if (!comp.complete)
                      _ActionPill(
                        label: virtualMain ? 'Finish setup' : '${comp.missing.length} steps left',
                        icon: LucideIcons.arrowRight,
                        primary: true,
                        height: 34,
                        onTap: () => onSetup(comp.next?.step ?? 0),
                      )
                    else
                      Text('${branch.bays} bays · ${branch.technicians} techs', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.6))),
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

class _CapacityStageCard extends StatelessWidget {
  const _CapacityStageCard({
    required this.used,
    required this.limit,
    required this.plan,
    required this.planLive,
    required this.virtualMain,
    required this.onPlans,
  });

  final int used;
  final int? limit;
  final String plan;
  final bool planLive;
  final bool virtualMain;
  final VoidCallback onPlans;

  @override
  Widget build(BuildContext context) {
    final lim = limit;
    final full = lim != null && used >= lim;
    final segs = lim ?? math.max(used + 1, 4);

    return _Glass(
      radius: 26,
      delay: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.pieChart, size: 18, color: _redHi),
              const SizedBox(width: 10),
              Text('Network Capacity', style: _pj(14, c: Colors.white, w: FontWeight.w600)),
              const Spacer(),
              _StatusPill(label: _planName(plan), color: _gold),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _CountUp(
                value: used.toDouble(),
                format: (v) => '${v.round()}',
                style: _pj(32, c: Colors.white, w: FontWeight.w700, ls: -0.8),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 5, start: 6),
                child: Text(
                  lim == null ? '/ unlimited' : '/ $lim branch${lim == 1 ? '' : 'es'}',
                  style: _pj(13, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (var i = 0; i < segs; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 6),
                    child: _Segment(filled: i < used, warn: full, index: i),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(full || !planLive ? LucideIcons.info : LucideIcons.checkCircle2, size: 13, color: full || !planLive ? _gold : _up),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  !planLive
                      ? 'Subscription inactive. Renew to add branches.'
                      : (lim == null
                      ? 'No branch limits on your plan.'
                      : (full ? _upgradeHint(plan) : '${lim - used} available slot(s) remaining.')),
                  style: _pj(11.5, c: Colors.white.withValues(alpha: 0.55)),
                ),
              ),
              _ActionPill(label: 'Upgrade', height: 32, onTap: onPlans),
            ],
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.filled, required this.warn, required this.index});

  final bool filled;
  final bool warn;
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = warn ? _gold : _red;
    return Container(
      height: 6,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(4)),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: filled ? 1 : 0),
        duration: Duration(milliseconds: 700 + index * 160),
        curve: _ease,
        builder: (_, v, __) => FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: v,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [c, _redHi]),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Telemetry Rail Widgets                                                    */
/* ========================================================================== */

class _KpiRailGroup extends StatelessWidget {
  const _KpiRailGroup({required this.branches, required this.limit, required this.plan});

  final List<AppBranch> branches;
  final int? limit;
  final String plan;

  @override
  Widget build(BuildContext context) {
    final open = branches.where((b) => !_isVirtual(b) && b.active && b.isOpenNow).length;
    final todo = branches.fold<int>(0, (a, b) => a + _completionOf(b).requiredLeft);
    final techs = branches.fold<int>(0, (a, b) => a + b.technicians);

    final item1 = _StatCard(
      icon: LucideIcons.building2,
      label: 'Locations',
      delay: const Duration(milliseconds: 260),
      value: _CountUp(
        value: branches.length.toDouble(),
        format: (v) => limit == null ? '${v.round()}' : '${v.round()} / $limit',
        style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5),
      ),
    );

    final item2 = _StatCard(
      icon: LucideIcons.clock,
      label: 'Open now',
      delay: const Duration(milliseconds: 340),
      value: _CountUp(
        value: open.toDouble(),
        format: (v) => '${v.round()}',
        style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5),
      ),
    );

    final item3 = _StatCard(
      icon: LucideIcons.alertTriangle,
      label: 'Setup steps',
      delay: const Duration(milliseconds: 420),
      value: _CountUp(
        value: todo.toDouble(),
        format: (v) => '${v.round()}',
        style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5),
      ),
    );

    final item4 = _StatCard(
      icon: LucideIcons.users,
      label: 'Total Technicians',
      delay: const Duration(milliseconds: 500),
      value: _CountUp(
        value: techs.toDouble(),
        format: (v) => '${v.round()}',
        style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.5),
      ),
    );

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 460) {
        return Column(
          children: [
            Row(children: [Expanded(child: item1), const SizedBox(width: 14), Expanded(child: item2)]),
            const SizedBox(height: 14),
            Row(children: [Expanded(child: item3), const SizedBox(width: 14), Expanded(child: item4)]),
          ],
        );
      }
      return Column(
        children: [
          item1, const SizedBox(height: 12),
          item2, const SizedBox(height: 12),
          item3, const SizedBox(height: 12),
          item4,
        ],
      );
    });
  }
}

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

class _NetworkHealthCard extends StatelessWidget {
  const _NetworkHealthCard({required this.branches});

  final List<AppBranch> branches;

  @override
  Widget build(BuildContext context) {
    final total = branches.length;
    final open = branches.where((b) => !_isVirtual(b) && b.active && b.isOpenNow).length;
    final complete = branches.where((b) => _completionOf(b).complete).length;
    final pct = total == 0 ? 0.0 : (open + complete) / (total * 2);

    final color = pct >= 0.75 ? _up : (pct >= 0.5 ? _gold : _down);
    final headline = pct >= 0.8 ? 'Network Operational' : (pct >= 0.5 ? 'Partial Operational' : 'Attention Needed');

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

    return _Glass(
      radius: 26,
      delay: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.activity, size: 18, color: _redHi),
              const SizedBox(width: 10),
              Text('Network Health', style: _pj(14, c: Colors.white, w: FontWeight.w600)),
              const Spacer(),
              _StatusPill(label: open > 0 ? 'Active' : 'Idle', color: open > 0 ? _up : _down, pulse: open > 0),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              ring,
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(headline, style: _pj(14.5, c: Colors.white, w: FontWeight.w700, ls: -0.2)),
                    const SizedBox(height: 4),
                    Text('$open of $total branches open now', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.5))),
                    const SizedBox(height: 2),
                    Text('$complete of $total fully set up', style: _pj(11, c: Colors.white.withValues(alpha: 0.4))),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TasksRailCard extends StatelessWidget {
  const _TasksRailCard({required this.incomplete, required this.onFinish});

  final List<AppBranch> incomplete;
  final Function(AppBranch, int) onFinish;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 26,
      delay: const Duration(milliseconds: 380),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.checkSquare, size: 18, color: _redHi),
              const SizedBox(width: 10),
              Text('Setup Tasks', style: _pj(14, c: Colors.white, w: FontWeight.w600)),
              const Spacer(),
              _StatusPill(label: '${incomplete.length} Pending', color: _gold),
            ],
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < incomplete.length; i++) ...[
            _TaskBranchRow(
              branch: incomplete[i],
              onTap: (step) => onFinish(incomplete[i], step),
            ),
            if (i < incomplete.length - 1)
              Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: Colors.white.withValues(alpha: 0.06)),
          ],
        ],
      ),
    );
  }
}

class _TaskBranchRow extends StatelessWidget {
  const _TaskBranchRow({required this.branch, required this.onTap});

  final AppBranch branch;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final comp = _completionOf(branch);
    final next = comp.next;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: _red.withValues(alpha: 0.15)),
            child: Text('${comp.missing.length}', style: _pj(11, c: _redHi, w: FontWeight.w700)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(branch.name, style: _pj(12.5, c: Colors.white, w: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(next?.title ?? 'Complete details', style: _pj(10.5, c: Colors.white.withValues(alpha: 0.45))),
              ],
            ),
          ),
          _ActionPill(
            label: 'Fix',
            height: 30,
            onTap: () => onTap(next?.step ?? 0),
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Toolbar & Cards                                                            */
/* ========================================================================== */

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.total,
    required this.query,
    required this.filter,
    required this.list,
    required this.onQuery,
    required this.onFilter,
    required this.onView,
    required this.counts,
  });

  final int total;
  final String query;
  final String filter;
  final bool list;
  final ValueChanged<String> onQuery;
  final ValueChanged<String> onFilter;
  final ValueChanged<bool> onView;
  final Map<String, int> counts;

  @override
  Widget build(BuildContext context) {
    const items = [('all', 'All'), ('open', 'Open'), ('setup', 'Needs setup'), ('paused', 'Paused')];

    // Not: Spacer (Flexible) bir Wrap içinde kullanılamaz. Release derlemede Flutter bunu gri
    // ErrorWidget kutusuyla değiştiriyordu (arama/filtrelerin altında, liste öncesindeki boş gri alan).
    // Arama + filtreler Wrap'ta akar, görünüm düğmesi satırın sonunda kalır.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _SearchPill(width: 240, hint: 'Search location, city, code…', onChanged: onQuery),
              for (final it in items)
                _FilterPill(
                  label: '${it.$2} (${counts[it.$1] ?? 0})',
                  active: filter == it.$1,
                  onTap: () => onFilter(it.$1),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(10)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ViewBtn(icon: LucideIcons.grid, active: !list, onTap: () => onView(false)),
              _ViewBtn(icon: LucideIcons.list, active: list, onTap: () => onView(true)),
            ],
          ),
        ),
      ],
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.width, required this.hint, required this.onChanged});

  final double width;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(LucideIcons.search, size: 14, color: Colors.white.withValues(alpha: 0.45)),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              onChanged: onChanged,
              cursorColor: _redHi,
              style: _pj(11.5, c: Colors.white),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: tr(hint),
                hintStyle: _pj(11, c: Colors.white.withValues(alpha: 0.35)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({required this.label, required this.active, required this.onTap});

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: _fast,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? _red.withValues(alpha: 0.25) : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? _redHi.withValues(alpha: 0.5) : Colors.transparent),
        ),
        child: Text(label, style: _pj(11.5, c: active ? Colors.white : Colors.white.withValues(alpha: 0.6), w: active ? FontWeight.w600 : FontWeight.w500)),
      ),
    );
  }
}

class _ViewBtn extends StatelessWidget {
  const _ViewBtn({required this.icon, required this.active, required this.onTap});

  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 28,
        decoration: BoxDecoration(color: active ? Colors.white.withValues(alpha: 0.12) : Colors.transparent, borderRadius: BorderRadius.circular(8)),
        child: Icon(icon, size: 14, color: active ? Colors.white : Colors.white.withValues(alpha: 0.4)),
      ),
    );
  }
}

class _BranchCard extends StatelessWidget {
  const _BranchCard({required this.b, required this.stats, required this.completion, required this.onTap});

  final AppBranch b;
  final _Stats stats;
  final _Completion completion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final st = _statusOf(b);
    final place = [b.area, b.city].where((e) => e.trim().isNotEmpty).join(', ');

    return _Glass(
      radius: 22,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _StatusPill(label: st.label, color: st.color, pulse: b.active && b.isOpenNow),
                const Spacer(),
                if (b.isCenter || b.isDefault)
                  Text('MAIN', style: _mono(9.5, c: _gold, w: FontWeight.w700, ls: 1)),
              ],
            ),
            const SizedBox(height: 14),
            Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(16, c: Colors.white, w: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(place.isEmpty ? 'Address pending' : place, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.5))),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _MiniStat('Active jobs', '${stats.activeJobs}')),
                Expanded(child: _MiniStat('Today', '${stats.today}')),
                Expanded(child: _MiniStat('Month', Fmt.egpCompact(stats.monthRevenue))),
              ],
            ),
            const SizedBox(height: 14),
            Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(LucideIcons.clock, size: 12, color: Colors.white.withValues(alpha: 0.4)),
                const SizedBox(width: 6),
                Expanded(child: Text(_todayLine(b), maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(11, c: Colors.white.withValues(alpha: 0.5)))),
                if (!completion.complete)
                  Text('${completion.missing.length} setup left', style: _pj(10.5, c: _gold, w: FontWeight.w600)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BranchRow extends StatelessWidget {
  const _BranchRow({required this.b, required this.stats, required this.completion, required this.onTap});

  final AppBranch b;
  final _Stats stats;
  final _Completion completion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final st = _statusOf(b);

    return _Glass(
      radius: 18,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          _StatusPill(label: st.label, color: st.color, pulse: b.active && b.isOpenNow),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.name, style: _pj(13.5, c: Colors.white, w: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(_todayLine(b), style: _pj(10.5, c: Colors.white.withValues(alpha: 0.45))),
              ],
            ),
          ),
          Text('${stats.activeJobs} jobs', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.6))),
          const SizedBox(width: 12),
          Icon(LucideIcons.chevronRight, size: 16, color: Colors.white.withValues(alpha: 0.4)),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(14, c: Colors.white, w: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(10, c: Colors.white.withValues(alpha: 0.4))),
      ],
    );
  }
}

class _EmptySlot extends StatelessWidget {
  const _EmptySlot({required this.locked, required this.pending, required this.onTap});

  final bool locked;
  final bool pending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 22,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Row(
        children: [
          Icon(locked ? LucideIcons.lock : LucideIcons.plus, size: 18, color: Colors.white.withValues(alpha: 0.5)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              locked ? 'Slot Locked' : (pending ? 'Set up main branch first' : 'Add new branch location'),
              style: _pj(12.5, c: Colors.white.withValues(alpha: 0.6), w: FontWeight.w500),
            ),
          ),
          Icon(LucideIcons.chevronRight, size: 16, color: Colors.white.withValues(alpha: 0.3)),
        ],
      ),
    );
  }
}

class _NoMatch extends StatelessWidget {
  const _NoMatch();

  @override
  Widget build(BuildContext context) {
    return _Glass(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            Icon(LucideIcons.search, size: 24, color: Colors.white.withValues(alpha: 0.4)),
            const SizedBox(height: 10),
            Text('No branches match search', style: _pj(14, c: Colors.white, w: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Clear filters to see all locations.', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.45))),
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
    return _Glass(
      tint: const Color(0xFF3A0F1E),
      padding: const EdgeInsets.all(20),
      child: Text('Could not load branches: $message', style: _pj(12.5, c: _down)),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(height: 140, child: _Glass(child: const SizedBox.expand())),
        const SizedBox(height: 14),
        SizedBox(height: 180, child: _Glass(child: const SizedBox.expand())),
      ],
    );
  }
}

/* ========================================================================== */
/* FULL ORIGINAL WIZARD (All 5 Steps, Inputs, Pickers, Validations)           */
/* ========================================================================== */

enum _Phase { form, creating }

class _BranchWizard extends ConsumerStatefulWidget {
  const _BranchWizard({this.initial, this.startStep = 0, this.isMain = false});
  final AppBranch? initial;
  final int startStep;
  final bool isMain;

  @override
  ConsumerState<_BranchWizard> createState() => _BranchWizardState();
}

class _BranchWizardState extends ConsumerState<_BranchWizard> with SingleTickerProviderStateMixin {
  static const _titles = ['Identity', 'Location & contact', 'Operations', 'Services & amenities', 'Review'];
  static const _subs = [
    'Name your branch and who runs it.',
    'Where customers find and reach you.',
    'Capacity and opening hours.',
    'What you offer and what is on site.',
    'Double-check everything before saving.',
  ];
  static const _icons = <IconData>[LucideIcons.building2, LucideIcons.mapPin, LucideIcons.clock, LucideIcons.layers, LucideIcons.checkCircle2];
  static const _defaultServices = [
    'Oil & Filter Change',
    'Full Inspection',
    'Brake Service',
    'Diagnostics',
    'AC Service',
    'Tire & Alignment',
    'Battery & Electrical',
    'Detailing',
    'Body & Paint',
  ];
  static const _defaultAmenities = [
    'Waiting lounge',
    'Free Wi-Fi',
    'Coffee & drinks',
    'Car wash',
    'Pickup & delivery',
    'Prayer room',
    'Kids area',
    'EV charging',
  ];
  static const _cities = ['Cairo', 'Giza', 'Alexandria', 'New Cairo', 'Sheikh Zayed', '6th of October'];

  late final bool _edit = widget.initial != null;
  late final bool _center = widget.isMain || (widget.initial?.isCenter ?? false);
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 440));

  int _step = 0;
  int _dir = 1;
  _Phase _phase = _Phase.form;
  String? _error;
  String? _code;

  final _name = TextEditingController();
  final _manager = TextEditingController();
  final _managerPhone = TextEditingController();
  final _address = TextEditingController();
  final _area = TextEditingController();
  final _city = TextEditingController();
  final _maps = TextEditingController();
  final _phone = TextEditingController();
  final _whatsapp = TextEditingController();
  final _email = TextEditingController();
  final _notes = TextEditingController();
  final _custom = TextEditingController();

  int _bays = 4;
  int _techs = 4;
  late Map<String, AppBranchHours> _hours;
  late Set<String> _services;
  late Set<String> _amenities;
  late List<String> _serviceOptions;
  late List<String> _amenityOptions;
  bool _makeDefault = false;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    if (i != null) {
      _name.text = i.name;
      _manager.text = i.managerName;
      _managerPhone.text = i.managerPhone;
      _address.text = i.address;
      _area.text = i.area;
      _city.text = i.city;
      _maps.text = i.mapsUrl;
      _phone.text = i.phone;
      _whatsapp.text = i.whatsapp;
      _email.text = i.email;
      _notes.text = i.notes;
      _bays = i.bays > 0 ? i.bays : 1;
      _techs = i.technicians;
    }
    final c = ref.read(centerSettingsProvider).asData?.value;
    if (i == null && widget.isMain && c != null) {
      _name.text = c.name.trim();
      _manager.text = c.ownerName.trim();
      _address.text = c.address.trim();
      _phone.text = c.phone.trim();
      _whatsapp.text = c.whatsapp.trim();
      _maps.text = c.mapsUrl.trim();
    }
    _step = widget.startStep.clamp(0, 3);
    _makeDefault = widget.isMain;
    _hours = i != null
        ? {for (final e in i.hours.entries) e.key: e.value}
        : {for (final d in kBranchDays) d: AppBranchHours.fromDay(c?.hours[d] ?? AppDayHours.defaultFor(d))};
    _services = Set<String>.from(i?.services ?? const <String>[]);
    _amenities = Set<String>.from(i?.amenities ?? const <String>[]);
    _serviceOptions = [..._defaultServices, ..._services.where((s) => !_defaultServices.contains(s))];
    _amenityOptions = [..._defaultAmenities, ..._amenities.where((s) => !_defaultAmenities.contains(s))];
  }

  @override
  void dispose() {
    _shake.dispose();
    for (final c in [_name, _manager, _managerPhone, _address, _area, _city, _maps, _phone, _whatsapp, _email, _notes, _custom]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _okPhone(String s) => RegExp(r'\d').allMatches(s).length >= 8;

  void _setError(String e) {
    HapticFeedback.mediumImpact();
    setState(() => _error = e);
    _shake.forward(from: 0);
  }

  String? _validate(int step) {
    switch (step) {
      case 0:
        if (_name.text.trim().length < 2) return 'Enter a branch name (at least 2 characters).';
        if (!_edit) {
          final existing = ref.read(branchViewProvider).asData?.value ?? const <AppBranch>[];
          final n = _name.text.trim().toLowerCase();
          if (existing.any((b) => b.name.trim().toLowerCase() == n)) return 'A branch with this name already exists.';
        }
        if (_manager.text.trim().isEmpty) return 'Enter the branch manager’s name.';
        if (_managerPhone.text.trim().isNotEmpty && !_okPhone(_managerPhone.text)) return 'The manager’s phone number looks incomplete.';
        return null;
      case 1:
        if (!_center && _address.text.trim().length < 4) return 'Enter the street address.';
        if (_city.text.trim().isEmpty) return 'Enter the city.';
        if (!_center && !_okPhone(_phone.text)) return 'Enter a valid branch phone number.';
        if (_whatsapp.text.trim().isNotEmpty && !_okPhone(_whatsapp.text)) return 'The WhatsApp number looks incomplete.';
        final mail = _email.text.trim();
        if (mail.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(mail)) return 'Enter a valid email address.';
        final maps = _maps.text.trim();
        if (maps.isNotEmpty && !maps.toLowerCase().startsWith('http')) return 'The map link must start with http.';
        return null;
      case 2:
        if (!_center && _hours.values.every((h) => h.closed)) return 'Open the branch on at least one day.';
        return null;
      case 3:
        if (_services.isEmpty) return 'Pick at least one service this branch offers.';
        return null;
      default:
        return null;
    }
  }

  void _next() {
    final e = _validate(_step);
    if (e != null) {
      _setError(e);
      return;
    }
    setState(() {
      _error = null;
      _dir = 1;
      _step++;
    });
  }

  void _back() {
    setState(() {
      _error = null;
      _dir = -1;
      _step--;
    });
  }

  BranchInput _input() => BranchInput(
    name: _name.text.trim(),
    managerName: _manager.text.trim(),
    managerPhone: _managerPhone.text.trim(),
    address: _address.text.trim(),
    area: _area.text.trim(),
    city: _city.text.trim(),
    mapsUrl: _maps.text.trim(),
    phone: _phone.text.trim(),
    whatsapp: _whatsapp.text.trim(),
    email: _email.text.trim(),
    notes: _notes.text.trim(),
    bays: _bays,
    technicians: _techs,
    services: _serviceOptions.where(_services.contains).toList(),
    amenities: _amenityOptions.where(_amenities.contains).toList(),
    hours: _hours,
    makeDefault: _makeDefault,
  );

  Future<void> _submit() async {
    for (var s = 0; s < 4; s++) {
      final e = _validate(s);
      if (e != null) {
        setState(() {
          _step = s;
          _dir = -1;
        });
        _setError(e);
        return;
      }
    }
    final actions = ref.read(branchActionsProvider);

    if (_edit) {
      try {
        await actions.update(widget.initial!.id, _input(), center: _center);
        if (!mounted) return;
        Toast.show(context, title: 'Branch updated', message: _name.text.trim());
        Navigator.of(context).pop();
      } catch (e) {
        if (mounted) _setError(_msg(e));
      }
      return;
    }

    final sub = ref.read(subscriptionInfoProvider).asData?.value;
    final merchant = ref.read(merchantProvider).asData?.value;
    final limit = branchLimitForPlan(sub?.plan ?? merchant?.plan ?? 'trial');

    setState(() {
      _phase = _Phase.creating;
      _error = null;
      _code = null;
    });
    final started = DateTime.now();
    try {
      final code = await actions.create(_input(), limit: limit);
      final left = const Duration(milliseconds: 1200) - DateTime.now().difference(started);
      if (!left.isNegative) await Future<void>.delayed(left);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _code = code);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.form;
        _step = 4;
      });
      _setError(_msg(e));
    }
  }

  void _addCustom() {
    final v = _custom.text.trim();
    if (v.isEmpty) return;
    setState(() {
      final i = _serviceOptions.indexWhere((s) => s.toLowerCase() == v.toLowerCase());
      if (i == -1) {
        _serviceOptions.add(v);
        _services.add(v);
      } else {
        _services.add(_serviceOptions[i]);
      }
      _custom.clear();
    });
  }

  void _toggle(Set<String> set, String v) => setState(() => set.contains(v) ? set.remove(v) : set.add(v));

  Widget _row2(Widget a, Widget b) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)],
  );

  Widget _labeled(String label, Widget child) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_Label(label), child]);
  Widget _lock(Widget w) => _center ? Opacity(opacity: 0.5, child: IgnorePointer(child: w)) : w;

  void _openSettings() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(_settingsRoute);
  }

  Widget _centerBanner(String text) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
    decoration: BoxDecoration(
      color: _red.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _redHi.withValues(alpha: 0.3)),
    ),
    child: Row(
      children: [
        const Icon(LucideIcons.link, size: 14, color: _redHi),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.8), h: 1.4))),
        _MiniLink('Settings', _openSettings, color: _redHi),
      ],
    ),
  );

  Widget _stepIdentity() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _labeled('Branch name', _Field(controller: _name, hint: 'e.g. Smouha', icon: LucideIcons.building2, enabled: !_edit)),
        if (_edit)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 6, start: 4),
            child: Text('The name links jobs and bookings to this branch, so it can’t be changed.', style: _pj(11, c: Colors.white.withValues(alpha: 0.4))),
          ),
        const SizedBox(height: 14),
        _row2(
          _labeled('Branch manager', _Field(controller: _manager, hint: 'Full name', icon: LucideIcons.user)),
          _labeled(
            'Manager phone (optional)',
            _Field(
              controller: _managerPhone,
              hint: '+20 100 000 0000',
              icon: LucideIcons.phone,
              keyboard: TextInputType.phone,
              formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
            ),
          ),
        ),
      ],
    );
  }

  Widget _stepLocation() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_center) _centerBanner('Address, phone, WhatsApp and map link come from Settings → Center profile.'),
        _lock(_labeled('Street address', _Field(controller: _address, hint: 'Building, street', icon: LucideIcons.mapPin))),
        const SizedBox(height: 14),
        _row2(
          _labeled('Area (optional)', _Field(controller: _area, hint: 'e.g. Zayed', icon: LucideIcons.map)),
          _labeled('City', _Field(controller: _city, hint: 'e.g. Giza', icon: LucideIcons.building2, onChanged: (_) => setState(() {}))),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final c in _cities) _PickChip(label: c, selected: _city.text.trim() == c, onTap: () => setState(() => _city.text = c)),
          ],
        ),
        const SizedBox(height: 14),
        _lock(_labeled('Google Maps link (optional)', _Field(controller: _maps, hint: 'https://maps.google.com/…', icon: LucideIcons.link, keyboard: TextInputType.url))),
        const SizedBox(height: 14),
        _lock(_row2(
          _labeled(
            'Branch phone',
            _Field(
              controller: _phone,
              hint: '+20 2 0000 0000',
              icon: LucideIcons.phone,
              keyboard: TextInputType.phone,
              formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
            ),
          ),
          _labeled(
            'WhatsApp (optional)',
            _Field(
              controller: _whatsapp,
              hint: '+20 100 000 0000',
              icon: LucideIcons.messageCircle,
              keyboard: TextInputType.phone,
              formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
            ),
          ),
        )),
        const SizedBox(height: 14),
        _labeled('Email (optional)', _Field(controller: _email, hint: 'branch@yourcenter.com', icon: LucideIcons.mail, keyboard: TextInputType.emailAddress)),
      ],
    );
  }

  Widget _stepOperations() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _row2(
          _NumStepper(label: 'Service bays', value: _bays, min: 1, max: 40, onChanged: (v) => setState(() => _bays = v)),
          _NumStepper(label: 'Technicians', value: _techs, min: 0, max: 80, onChanged: (v) => setState(() => _techs = v)),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(child: _Label('Opening hours')),
            if (!_center) _MiniLink('Copy first open day to all', () {
              final src = _hours.values.firstWhere((h) => !h.closed, orElse: () => const AppBranchHours());
              setState(() => _hours = {for (final d in kBranchDays) d: _hours[d]!.closed ? _hours[d]! : src});
            }, icon: LucideIcons.copy),
          ],
        ),
        if (_center) _centerBanner('Opening hours follow your center’s working hours in Settings.'),
        _lock(_HoursEditor(hours: _hours, onChanged: (h) => setState(() => _hours = h))),
      ],
    );
  }

  Widget _stepServices() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Label('Services offered'),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final s in _serviceOptions) _PickChip(label: s, selected: _services.contains(s), onTap: () => _toggle(_services, s)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _Field(controller: _custom, hint: 'Add a custom service', icon: LucideIcons.plus, onSubmitted: (_) => _addCustom())),
            const SizedBox(width: 8),
            _Btn(label: 'Add', onTap: () async => _addCustom()),
          ],
        ),
        const SizedBox(height: 18),
        const _Label('Amenities'),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final s in _amenityOptions) _PickChip(label: s, selected: _amenities.contains(s), onTap: () => _toggle(_amenities, s)),
          ],
        ),
        const SizedBox(height: 18),
        _labeled('Internal notes (optional)', _Field(controller: _notes, hint: 'Parking, access, anything the team should know', maxLines: 3)),
      ],
    );
  }

  String _hoursSummary() {
    final open = _hours.values.where((h) => !h.closed).toList();
    if (open.isEmpty) return 'Closed every day';
    final first = open.first;
    final uniform = open.every((h) => h.open == first.open && h.close == first.close);
    return uniform ? '${open.length} days · ${first.open} – ${first.close}' : '${open.length} days open';
  }

  Widget _stepReview() {
    final existing = ref.watch(branchViewProvider).asData?.value ?? const <AppBranch>[];
    final sub = ref.watch(subscriptionInfoProvider).asData?.value;
    final merchant = ref.watch(merchantProvider).asData?.value;
    final plan = sub?.plan ?? merchant?.plan ?? 'trial';
    final limit = branchLimitForPlan(plan);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(title: 'Summary', children: [
          _InfoRow(icon: LucideIcons.building2, label: 'Branch', value: _name.text.trim()),
          _InfoRow(icon: LucideIcons.user, label: 'Manager', value: _manager.text.trim()),
          _InfoRow(icon: LucideIcons.mapPin, label: 'Address', value: [_address.text.trim(), _area.text.trim(), _city.text.trim()].where((e) => e.isNotEmpty).join(', ')),
          _InfoRow(icon: LucideIcons.phone, label: 'Phone', value: _phone.text.trim(), mono: true),
          _InfoRow(icon: LucideIcons.wrench, label: 'Capacity', value: '$_bays bays · $_techs techs'),
          _InfoRow(icon: LucideIcons.clock, label: 'Hours', value: _hoursSummary()),
          _InfoRow(icon: LucideIcons.layers, label: 'Services', value: '${_services.length} selected'),
        ]),
        if (!_edit) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(18)),
            child: existing.isEmpty
                ? Row(
              children: [
                const Icon(LucideIcons.star, size: 15, color: _gold),
                const SizedBox(width: 10),
                Expanded(child: Text('This will be your main branch.', style: _pj(12.5, c: Colors.white))),
              ],
            )
                : Row(
              children: [
                Icon(LucideIcons.gitBranch, size: 15, color: Colors.white.withValues(alpha: 0.5)),
                const SizedBox(width: 10),
                Expanded(child: Text('Added as an extra location.', style: _pj(12.5, c: Colors.white))),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.info, size: 13, color: Colors.white.withValues(alpha: 0.4)),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _center
                      ? 'Your center is branch 1 of ${limit ?? 'unlimited'} on your ${_planName(plan)} plan.'
                      : 'Uses branch ${existing.length + 1} of ${limit ?? 'unlimited'} on your ${_planName(plan)} plan.',
                  style: _pj(11.5, c: Colors.white.withValues(alpha: 0.45), h: 1.4),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _form() {
    final last = _step == 4;
    Widget body;
    switch (_step) {
      case 0:
        body = _stepIdentity();
        break;
      case 1:
        body = _stepLocation();
        break;
      case 2:
        body = _stepOperations();
        break;
      case 3:
        body = _stepServices();
        break;
      default:
        body = _stepReview();
    }

    final head = _edit ? 'Edit branch' : (widget.isMain ? 'Set up main branch' : 'New branch');

    return Column(
      key: const ValueKey('form'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Row(
            children: [
              SizedBox(
                width: 32,
                height: 32,
                child: AnimatedSwitcher(
                  duration: _fast,
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                  child: _step > 0
                      ? _CircleBtn(key: const ValueKey('back'), icon: LucideIcons.chevronLeft, onTap: _back)
                      : const SizedBox(key: ValueKey('nb')),
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(head, style: _pj(15, c: Colors.white, w: FontWeight.w700)),
                    const SizedBox(height: 1),
                    AnimatedSwitcher(
                      duration: _fast,
                      child: Text('Step ${_step + 1} of 5', key: ValueKey(_step), style: _pj(11.5, c: Colors.white.withValues(alpha: 0.45))),
                    ),
                  ],
                ),
              ),
              const _CloseX(),
            ],
          ),
        ),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _StepBar(step: _step, total: 5)),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: AnimatedBuilder(
              animation: _shake,
              builder: (_, child) {
                final v = _shake.value;
                return Transform.translate(offset: Offset(math.sin(v * math.pi * 5) * (1 - v) * 9, 0), child: child);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AnimatedSwitcher(
                        duration: _med,
                        switchInCurve: Curves.easeOutBack,
                        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                        child: Container(
                          key: ValueKey(_step),
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [_fillRedTop, _fillRedBot]),
                            borderRadius: BorderRadius.circular(13),
                            boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.3), blurRadius: 14, offset: const Offset(0, 5))],
                          ),
                          child: Icon(_icons[_step], size: 19, color: Colors.white),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: _med,
                          transitionBuilder: (c, a) => FadeTransition(
                            opacity: a,
                            child: SlideTransition(position: Tween<Offset>(begin: Offset(0.08 * _dir, 0), end: Offset.zero).animate(a), child: c),
                          ),
                          layoutBuilder: (cur, prev) => Stack(alignment: AlignmentDirectional.centerStart, children: [...prev, if (cur != null) cur]),
                          child: Column(
                            key: ValueKey('t$_step'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_titles[_step], style: _pj(18, c: Colors.white, w: FontWeight.w700)),
                              const SizedBox(height: 2),
                              Text(_subs[_step], style: _pj(12, c: Colors.white.withValues(alpha: 0.5))),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  AnimatedSize(
                    duration: _med,
                    curve: _ease,
                    alignment: Alignment.topCenter,
                    child: AnimatedSwitcher(
                      duration: _med,
                      switchInCurve: _ease,
                      switchOutCurve: Curves.easeIn,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.topCenter,
                        children: [...previous, if (current != null) current],
                      ),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(begin: Offset(0.07 * _dir, 0), end: Offset.zero).animate(anim),
                          child: child,
                        ),
                      ),
                      child: KeyedSubtree(key: ValueKey(_step), child: body),
                    ),
                  ),
                  AnimatedSize(
                    duration: _med,
                    curve: _ease,
                    alignment: Alignment.topCenter,
                    child: _error == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: _down.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _down.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(padding: EdgeInsets.only(top: 1), child: Icon(LucideIcons.alertTriangle, size: 13, color: _down)),
                            const SizedBox(width: 8),
                            Expanded(child: Text(_error!, style: _pj(12, c: _down, h: 1.35))),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + (_narrow(context) ? MediaQuery.of(context).padding.bottom : 0)),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: _sep))),
          child: Row(
            children: [
              if (_step > 0) ...[
                _Btn(label: 'Back', onTap: () async => _back()),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: _Btn(
                  label: last ? (_edit ? 'Save changes' : (widget.isMain ? 'Save main branch' : 'Create branch')) : 'Continue',
                  icon: last ? LucideIcons.check : LucideIcons.chevronRight,
                  filled: true,
                  expand: true,
                  onTap: last ? _submit : () async => _next(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return _GlassShell(
      maxWidth: 560,
      child: AnimatedSize(
        duration: _med,
        curve: _ease,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: _med,
          switchInCurve: _ease,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, if (current != null) current],
          ),
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(scale: Tween<double>(begin: 0.97, end: 1).animate(a), child: child),
          ),
          child: _phase == _Phase.form
              ? _form()
              : _SuccessView(key: const ValueKey('success'), name: _name.text.trim(), code: _code, onDone: () => Navigator.of(context).pop()),
        ),
      ),
    );
  }
}

class _StepBar extends StatelessWidget {
  const _StepBar({required this.step, required this.total});
  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < total; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.only(end: i == total - 1 ? 0 : 5),
              child: Container(
                height: 4,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(4)),
                child: AnimatedFractionallySizedBox(
                  duration: const Duration(milliseconds: 560),
                  curve: _ease,
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: i <= step ? 1 : 0,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [_red, _redHi]),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _NumStepper extends StatelessWidget {
  const _NumStepper({required this.label, required this.value, required this.min, required this.max, required this.onChanged});
  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(label),
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              _RoundBtn(icon: LucideIcons.minus, enabled: value > min, onTap: () => onChanged(value - 1)),
              Expanded(
                child: Center(
                  child: AnimatedSwitcher(
                    duration: _fast,
                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                    child: Text('$value', key: ValueKey(value), style: _pj(18, c: Colors.white, w: FontWeight.w700)),
                  ),
                ),
              ),
              _RoundBtn(icon: LucideIcons.plus, enabled: value < max, onTap: () => onChanged(value + 1)),
            ],
          ),
        ),
      ],
    );
  }
}

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({required this.icon, required this.enabled, required this.onTap});
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: _fast,
      opacity: enabled ? 1 : 0.3,
      child: _Press(
        onTap: enabled ? onTap : null,
        scale: 0.86,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.09), shape: BoxShape.circle),
          child: Icon(icon, size: 14, color: Colors.white),
        ),
      ),
    );
  }
}

class _HoursEditor extends StatelessWidget {
  const _HoursEditor({required this.hours, required this.onChanged});
  final Map<String, AppBranchHours> hours;
  final ValueChanged<Map<String, AppBranchHours>> onChanged;

  void _set(String d, AppBranchHours h) => onChanged({...hours, d: h});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < 7; i++) {
      final key = kBranchDays[i];
      final h = hours[key] ?? const AppBranchHours();
      if (i > 0) rows.add(Container(height: 1, color: Colors.white.withValues(alpha: 0.06)));
      rows.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              SizedBox(width: 92, child: Text(_daysFull[i], style: _pj(12.5, c: h.closed ? Colors.white.withValues(alpha: 0.35) : Colors.white))),
              _Toggle(value: !h.closed, onChanged: (v) => _set(key, h.copyWith(closed: !v))),
              const Spacer(),
              AnimatedSwitcher(
                duration: _fast,
                child: h.closed
                    ? Text('Closed', key: const ValueKey('c'), style: _pj(12, c: Colors.white.withValues(alpha: 0.35)))
                    : Row(
                  key: const ValueKey('o'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _TimePill(value: h.open, onChanged: (v) => _set(key, h.copyWith(open: v))),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('–', style: _pj(12, c: Colors.white.withValues(alpha: 0.4)))),
                    _TimePill(value: h.close, onChanged: (v) => _set(key, h.copyWith(close: v))),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(18)),
      child: Column(children: rows),
    );
  }
}

class _TimePill extends StatelessWidget {
  const _TimePill({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return _Press(
      onTap: () async {
        final v = await _pickTime(context, value);
        if (v != null) onChanged(v);
      },
      scale: 0.93,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
        child: Text(value, style: _mono(12)),
      ),
    );
  }
}

class _TimeSheet extends StatefulWidget {
  const _TimeSheet({required this.hour, required this.minute});
  final int hour;
  final int minute;

  @override
  State<_TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<_TimeSheet> {
  late int _hr = widget.hour;
  late int _mn = widget.minute;
  late final FixedExtentScrollController _hc = FixedExtentScrollController(initialItem: widget.hour);
  late final FixedExtentScrollController _mc = FixedExtentScrollController(initialItem: widget.minute);

  @override
  void dispose() {
    _hc.dispose();
    _mc.dispose();
    super.dispose();
  }

  Widget _wheel(FixedExtentScrollController c, int count, ValueChanged<int> on) {
    return Expanded(
      child: CupertinoPicker(
        scrollController: c,
        itemExtent: 38,
        looping: true,
        magnification: 1.08,
        useMagnifier: true,
        squeeze: 1.1,
        selectionOverlay: DecoratedBox(
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(12)),
        ),
        onSelectedItemChanged: (i) {
          HapticFeedback.selectionClick();
          on(i % count);
        },
        children: [for (var i = 0; i < count; i++) Center(child: Text(_two(i), style: _mono(22, c: Colors.white, w: FontWeight.w500)))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Material(
          color: _wine.withValues(alpha: 0.95),
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 18, 16 + bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 36, height: 5, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(3))),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _MiniLink('Cancel', () => Navigator.of(context).pop(), color: Colors.white.withValues(alpha: 0.5)),
                    Expanded(child: Text('Select time', textAlign: TextAlign.center, style: _pj(15, c: Colors.white, w: FontWeight.w600))),
                    _MiniLink('Done', () => Navigator.of(context).pop('${_two(_hr)}:${_two(_mn)}'), color: _redHi),
                  ],
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 190,
                  child: Row(
                    children: [
                      _wheel(_hc, 24, (v) => _hr = v),
                      Text(':', style: _mono(22, c: Colors.white.withValues(alpha: 0.5))),
                      _wheel(_mc, 60, (v) => _mn = v),
                    ],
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

class _Toggle extends StatelessWidget {
  const _Toggle({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return _Press(
      onTap: () => onChanged(!value),
      scale: 0.94,
      child: AnimatedContainer(
        duration: _med,
        curve: _ease,
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          color: value ? _up : Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
        ),
        child: AnimatedAlign(
          duration: _med,
          curve: Curves.easeOutBack,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 21,
            height: 21,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 1))],
            ),
          ),
        ),
      ),
    );
  }
}

class _SuccessView extends StatelessWidget {
  const _SuccessView({super.key, required this.name, required this.code, required this.onDone});
  final String name;
  final String? code;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final ready = code != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 28, 22, 22 + (_narrow(context) ? MediaQuery.of(context).padding.bottom : 0)),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 64,
              child: AnimatedSwitcher(
                duration: _med,
                child: ready
                    ? const _CheckBadge(key: ValueKey('ok'))
                    : const SizedBox(
                  key: ValueKey('wait'),
                  width: 36,
                  height: 36,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: _redHi),
                ),
              ),
            ),
            const SizedBox(height: 16),
            AnimatedSwitcher(
              duration: _fast,
              child: Text(ready ? '$name is live' : 'Creating $name…', key: ValueKey(ready), textAlign: TextAlign.center, style: _pj(20, c: Colors.white, w: FontWeight.w700)),
            ),
            const SizedBox(height: 5),
            Text(
              ready ? 'Share this code or QR so customers can connect to this branch.' : 'Reserving a unique branch code',
              textAlign: TextAlign.center,
              style: _pj(12, c: Colors.white.withValues(alpha: 0.5)),
            ),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [_red.withValues(alpha: 0.2), _fillRedBot],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _redHi.withValues(alpha: 0.3)),
              ),
              child: Column(
                children: [
                  Text('BRANCH CODE', style: _mono(9.5, c: Colors.white.withValues(alpha: 0.5), ls: 1.5)),
                  const SizedBox(height: 10),
                  _ScrambleCode(code: code, size: 28, center: true),
                ],
              ),
            ),
            if (ready) ...[
              const SizedBox(height: 18),
              _FadeSlide(
                delay: const Duration(milliseconds: 1500),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.3), blurRadius: 30, offset: const Offset(0, 10))],
                      ),
                      child: QrImageView(
                        data: _branchLink(code!),
                        size: 112,
                        backgroundColor: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(_branchLink(code!), maxLines: 1, overflow: TextOverflow.ellipsis, style: _mono(10.5, c: Colors.white.withValues(alpha: 0.5))),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _Btn(label: 'Copy code', icon: LucideIcons.copy, dense: true, onTap: () => _copy(context, code!, 'Branch code copied.')),
                        const SizedBox(width: 8),
                        _Btn(label: 'Copy link', icon: LucideIcons.link, dense: true, onTap: () => _copy(context, _branchLink(code!), 'Branch link copied.')),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _Btn(label: 'Done', icon: LucideIcons.check, filled: true, expand: true, onTap: () async => onDone()),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CheckBadge extends StatefulWidget {
  const _CheckBadge({super.key});

  @override
  State<_CheckBadge> createState() => _CheckBadgeState();
}

class _CheckBadgeState extends State<_CheckBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..forward();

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
        final t = _c.value;
        final pop = Curves.easeOutBack.transform((t * 1.6).clamp(0.0, 1.0));
        return SizedBox(
          width: 64,
          height: 64,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: (1 - t).clamp(0.0, 1.0) * 0.5,
                child: Container(
                  width: 56 + 40 * t,
                  height: 56 + 40 * t,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _up, width: 1.5)),
                ),
              ),
              Transform.scale(
                scale: pop,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _up.withValues(alpha: 0.14),
                    boxShadow: [BoxShadow(color: _up.withValues(alpha: 0.3), blurRadius: 24)],
                  ),
                  child: CustomPaint(painter: _CheckPainter(t, _up)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final ring = (t / 0.55).clamp(0.0, 1.0);
    final tick = ((t - 0.5) / 0.5).clamp(0.0, 1.0);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    canvas.drawArc((Offset.zero & s).deflate(2), -math.pi / 2, math.pi * 2 * ring, false, p);
    if (tick > 0) {
      final path = Path()
        ..moveTo(s.width * 0.30, s.height * 0.52)
        ..lineTo(s.width * 0.44, s.height * 0.66)
        ..lineTo(s.width * 0.72, s.height * 0.37);
      for (final m in path.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * Curves.easeOut.transform(tick)), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CheckPainter old) => old.t != t;
}

class _ScrambleCode extends StatefulWidget {
  const _ScrambleCode({required this.code, this.animateInitially = true, this.size = 26, this.placeholderLength = 10, this.center = false});
  final String? code;
  final bool animateInitially;
  final double size;
  final int placeholderLength;
  final bool center;

  @override
  State<_ScrambleCode> createState() => _ScrambleCodeState();
}

class _ScrambleCodeState extends State<_ScrambleCode> {
  static const _chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final _rnd = math.Random();
  Timer? _timer;
  int _resolved = 0;
  int _ticks = 0;
  String _shown = '';

  int get _len => widget.code?.length ?? widget.placeholderLength;

  @override
  void initState() {
    super.initState();
    if (widget.code != null && !widget.animateInitially) {
      _resolved = widget.code!.length;
      _shown = widget.code!;
    } else {
      _shown = _compose();
      _start();
    }
  }

  @override
  void didUpdateWidget(covariant _ScrambleCode old) {
    super.didUpdateWidget(old);
    if (widget.code != old.code) {
      _resolved = 0;
      _ticks = 0;
      _start();
    }
  }

  String _compose() {
    final code = widget.code;
    final b = StringBuffer();
    for (var i = 0; i < _len; i++) {
      if (code != null && i < _resolved) {
        b.write(code[i]);
      } else if (code != null && code[i] == '-') {
        b.write('-');
      } else if (code == null && i == 5) {
        b.write('-');
      } else {
        b.write(_chars[_rnd.nextInt(_chars.length)]);
      }
    }
    return b.toString();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 55), (_) {
      if (!mounted) return;
      _ticks++;
      if (widget.code != null && _ticks % 3 == 0 && _resolved < _len) _resolved++;
      setState(() => _shown = _compose());
      if (widget.code != null && _resolved >= _len) _timer?.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.code;
    final text = _shown.length == _len ? _shown : _compose();
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: widget.center ? Alignment.center : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < text.length; i++)
            SizedBox(
              width: widget.size * 0.74,
              child: AnimatedDefaultTextStyle(
                duration: _fast,
                textAlign: TextAlign.center,
                style: _mono(
                  widget.size,
                  w: FontWeight.w600,
                  c: (code != null && i < _resolved) ? _redHi : Colors.white.withValues(alpha: 0.4),
                ),
                child: Text(text[i], textAlign: TextAlign.center),
              ),
            ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* FULL ORIGINAL DRAWER (Hero, Details, Services, Contact, Operations, QR)   */
/* ========================================================================== */

class _BranchDrawer extends ConsumerStatefulWidget {
  const _BranchDrawer({required this.id, required this.host, required this.sheet});
  final String id;
  final BuildContext host;
  final bool sheet;

  @override
  ConsumerState<_BranchDrawer> createState() => _BranchDrawerState();
}

class _BranchDrawerState extends ConsumerState<_BranchDrawer> {
  AppBranch? _last;
  final ScrollController _sc = ScrollController();
  final ValueNotifier<double> _off = ValueNotifier<double>(0);
  double _dy = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _sc.addListener(() {
      if (_sc.hasClients) _off.value = _sc.offset;
    });
  }

  @override
  void dispose() {
    _sc.dispose();
    _off.dispose();
    super.dispose();
  }

  void _dragUpdate(DragUpdateDetails d) {
    setState(() {
      _dragging = true;
      _dy = math.max(0, _dy + d.delta.dy);
    });
  }

  void _dragEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond.dy;
    if (_dy > 140 || v > 800) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _dragging = false;
      _dy = 0;
    });
  }

  void _fail(Object e) {
    if (!mounted) return;
    Toast.show(context, title: 'Something went wrong', message: _msg(e), tone: StatusTone.warning);
  }

  Future<void> _edit(AppBranch b, {int step = 0}) async {
    final host = widget.host;
    Navigator.of(context).pop();
    if (!host.mounted) return;
    await _continueSetup(host, b, step);
  }

  Future<void> _toggleActive(AppBranch b) async {
    try {
      await ref.read(branchActionsProvider).setActive(b.id, !b.active);
      if (!mounted) return;
      if (b.active) {
        Toast.show(context, title: 'Bookings paused', message: b.name, tone: StatusTone.warning);
      } else {
        Toast.show(context, title: 'Bookings resumed', message: b.name);
      }
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _regen(AppBranch b, List<AppBranch> all) async {
    try {
      final code = await ref.read(branchActionsProvider).regenerateCode(b, all.map((x) => x.code));
      if (!mounted) return;
      Toast.show(context, title: 'New branch code', message: code);
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _delete(AppBranch b, List<AppBranch> all, _Stats s) async {
    if (s.activeJobs > 0) {
      Toast.show(
        context,
        title: 'Branch still has active jobs',
        message: 'Close or move ${s.activeJobs} job order${s.activeJobs == 1 ? '' : 's'} first.',
        tone: StatusTone.warning,
      );
      return;
    }
    final actions = ref.read(branchActionsProvider);
    final activeBranch = ref.read(activeBranchIdProvider.notifier);
    final host = widget.host;
    Navigator.of(context).pop();
    try {
      await actions.delete(b, all);
      // L-02: silinen şube açıksa ana şubeye dön (silinmiş şubenin köküne yazılmasın).
      if (activeBranch.state == b.id) activeBranch.state = null;
      if (host.mounted) Toast.show(host, title: 'Branch deleted', message: b.name, tone: StatusTone.warning);
    } catch (e) {
      if (host.mounted) Toast.show(host, title: 'Could not delete', message: _msg(e), tone: StatusTone.warning);
    }
  }

  @override
  Widget build(BuildContext context) {
    final real = ref.watch(branchViewProvider).asData?.value ?? const <AppBranch>[];
    final center = ref.watch(centerSettingsProvider).asData?.value;
    final jobs = ref.watch(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];
    final appts = ref.watch(appointmentsProvider).asData?.value ?? const <AppAppointment>[];

    AppBranch? found;
    if (widget.id == _mainId) {
      found = real.isEmpty ? _mainFromCenter(center) : real.firstWhere((e) => e.isCenter, orElse: () => real.first);
    } else {
      for (final e in real) {
        if (e.id == widget.id) {
          found = e;
          break;
        }
      }
    }
    if (found != null) _last = found;
    final b = _last;
    if (b == null) return const SizedBox.shrink();

    final virtual = _isVirtual(b);
    final list = virtual ? [b] : real;
    final stats = _statsFor(b, jobs, appts);
    final comp = _completionOf(b);
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final st = _statusOf(b);
    final today = DateTime.now().weekday - 1;
    final sheet = widget.sheet;

    void edit(int s) => _edit(b, step: s);
    final contactStep = b.isCenter ? _toSettings : 1;

    final sections = <Widget>[
      _DrawerHero(b: b, st: st),
      if (!comp.complete) _SetupCard(key: ValueKey('drawer-setup-${b.id}'), branch: b, completion: comp, onContinue: (s) => _edit(b, step: s)),
      if (b.isCenter) _CenterLink(onOpen: () => edit(_toSettings)),
      _QrCard(b: b, canRegen: !virtual && !b.isCenter, onRegen: () => _regen(b, list)),
      _StatGrid(stats: stats),
      _Group(title: 'Contact', children: [
        _InfoRow(icon: LucideIcons.phone, label: 'Phone', value: b.phone, mono: true, copyable: true, onFill: () => edit(contactStep)),
        _InfoRow(icon: LucideIcons.messageCircle, label: 'WhatsApp', value: b.whatsapp, mono: true, copyable: true, onFill: () => edit(contactStep)),
        _InfoRow(icon: LucideIcons.mail, label: 'Email', value: b.email, copyable: true, onFill: () => edit(1)),
      ]),
      _Group(title: 'Location', children: [
        _InfoRow(icon: LucideIcons.mapPin, label: 'Address', value: b.address, onFill: () => edit(contactStep)),
        _InfoRow(icon: LucideIcons.map, label: 'Area', value: b.area, onFill: () => edit(1)),
        _InfoRow(icon: LucideIcons.building2, label: 'City', value: b.city, onFill: () => edit(1)),
        _InfoRow(icon: LucideIcons.link, label: 'Map link', value: b.mapsUrl, copyable: true, onFill: () => edit(contactStep)),
      ]),
      _Group(title: 'Operations', children: [
        _InfoRow(icon: LucideIcons.user, label: 'Manager', value: b.managerName, onFill: () => edit(0)),
        _InfoRow(icon: LucideIcons.phone, label: 'Manager phone', value: b.managerPhone, mono: true, copyable: true, onFill: () => edit(0)),
        _InfoRow(icon: LucideIcons.wrench, label: 'Service bays', value: '${b.bays}', mono: true),
        _InfoRow(
          icon: LucideIcons.users,
          label: 'Technicians',
          value: '${b.technicians}',
          mono: true,
          onFill: b.technicians <= 0 ? () => edit(2) : null,
          fillWhenValue: b.technicians <= 0,
        ),
      ]),
      _Group(title: b.isCenter ? 'Opening hours · from Settings' : 'Opening hours', children: [
        for (var i = 0; i < 7; i++) _HoursRow(day: _daysFull[i], h: b.hours[kBranchDays[i]] ?? const AppBranchHours(), isToday: i == today),
      ]),
      if (b.services.isNotEmpty)
        _TagSection(title: 'Services', tags: b.services)
      else
        _Group(title: 'Services', children: [
          _InfoRow(icon: LucideIcons.layers, label: 'Services', value: '', onFill: () => edit(3)),
        ]),
      if (b.amenities.isNotEmpty) _TagSection(title: 'Amenities', tags: b.amenities),
      if (b.notes.isNotEmpty)
        _Group(title: 'Internal notes', children: [
          Padding(padding: const EdgeInsets.all(14), child: Text(b.notes, style: _pj(13, c: Colors.white, h: 1.5))),
        ]),
      Center(
        child: Text(
          b.createdAt > 0 ? 'Created ${Fmt.dateTime(DateTime.fromMillisecondsSinceEpoch(b.createdAt))}' : '',
          style: _pj(11, c: Colors.white.withValues(alpha: 0.3)),
        ),
      ),
    ];

    final panel = ClipRRect(
      borderRadius: sheet ? const BorderRadius.vertical(top: Radius.circular(30)) : BorderRadius.circular(30),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Material(
          color: _wine.withValues(alpha: 0.94),
          shape: RoundedRectangleBorder(
            borderRadius: sheet ? const BorderRadius.vertical(top: Radius.circular(30)) : BorderRadius.circular(30),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: sheet ? _dragUpdate : null,
                onVerticalDragEnd: sheet ? _dragEnd : null,
                child: Column(
                  children: [
                    if (sheet) const _Grabber(),
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, sheet ? 4 : 14, 12, 6),
                      child: Row(
                        children: [
                          const SizedBox(width: 32),
                          Expanded(
                            child: ValueListenableBuilder<double>(
                              valueListenable: _off,
                              builder: (_, o, __) => AnimatedOpacity(
                                opacity: o > 80 ? 1 : 0,
                                duration: _fast,
                                child: Text(b.name, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(14.5, c: Colors.white, w: FontWeight.w600)),
                              ),
                            ),
                          ),
                          const _CloseX(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _sc,
                  physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < sections.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _FadeSlide(delay: Duration(milliseconds: 40 + i * 45), dy: 12, child: sections[i]),
                        ),
                    ],
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), border: const Border(top: BorderSide(color: _sep))),
                padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + (sheet ? mq.padding.bottom : 0)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Btn(
                      label: virtual ? 'Complete setup' : 'Edit details',
                      icon: LucideIcons.pencil,
                      filled: true,
                      expand: true,
                      onTap: () async => _edit(b),
                    ),
                    if (!virtual) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _Btn(
                              label: b.active ? 'Pause bookings' : 'Resume bookings',
                              icon: b.active ? LucideIcons.pause : LucideIcons.play,
                              color: b.active ? _gold : _up,
                              expand: true,
                              onTap: () => _toggleActive(b),
                            ),
                          ),
                        ],
                      ),
                      if (!b.isCenter) ...[
                        const SizedBox(height: 4),
                        Center(
                          child: _InlineConfirm(
                            icon: LucideIcons.trash2,
                            label: 'Delete branch',
                            prompt: 'Delete ${b.name}?',
                            confirmLabel: 'Delete',
                            onConfirm: () => _delete(b, list, stats),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Align(
      alignment: sheet ? Alignment.bottomCenter : Alignment.centerRight,
      child: Padding(
        padding: sheet ? EdgeInsets.zero : const EdgeInsets.all(12),
        child: AnimatedContainer(
          duration: _dragging ? Duration.zero : _med,
          curve: _ease,
          transform: Matrix4.translationValues(0, _dy, 0),
          width: sheet ? double.infinity : math.min(500.0, size.width - 24),
          height: sheet ? size.height * 0.93 : size.height - 24,
          child: panel,
        ),
      ),
    );
  }
}

class _CenterLink extends StatelessWidget {
  const _CenterLink({required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _red.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _redHi.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.link, size: 15, color: _redHi),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'This is your center. Address, phone, WhatsApp and map link are managed in Settings.',
              style: _pj(12, c: Colors.white, h: 1.45),
            ),
          ),
          const SizedBox(width: 8),
          _Btn(label: 'Open Settings', dense: true, onTap: () async => onOpen()),
        ],
      ),
    );
  }
}

class _Grabber extends StatelessWidget {
  const _Grabber();

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 5,
    margin: const EdgeInsets.only(top: 9, bottom: 2),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(3)),
  );
}

class _DrawerHero extends StatelessWidget {
  const _DrawerHero({required this.b, required this.st});
  final AppBranch b;
  final ({String label, Color color}) st;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_fillRedTop, _fillRedBot],
        ),
        border: Border.all(color: _redHi.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _red.withValues(alpha: 0.3),
            ),
            child: Icon(b.isDefault ? LucideIcons.star : LucideIcons.building2, size: 24, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: _pj(20, c: Colors.white, w: FontWeight.w700)),
                const SizedBox(height: 7),
                Row(
                  children: [
                    if (b.isDefault)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: _StatusPill(label: 'Main', color: _gold),
                      ),
                    _StatusPill(label: st.label, color: st.color, pulse: b.active && b.isOpenNow),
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

class _QrCard extends StatefulWidget {
  const _QrCard({required this.b, required this.onRegen, required this.canRegen});
  final AppBranch b;
  final Future<void> Function() onRegen;
  final bool canRegen;

  @override
  State<_QrCard> createState() => _QrCardState();
}

class _QrCardState extends State<_QrCard> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.b;
    final has = b.code.isNotEmpty;
    final link = _branchLink(b.code);
    final virtual = _isVirtual(b);

    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) => Container(
        padding: const EdgeInsets.all(1.4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: SweepGradient(
            transform: GradientRotation(_c.value * 2 * math.pi),
            colors: [_redHi.withValues(alpha: 0.9), _redHi.withValues(alpha: 0.08), _redHi.withValues(alpha: 0.08), _redHi.withValues(alpha: 0.9)],
            stops: const [0, 0.35, 0.7, 1],
          ),
        ),
        child: child,
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(27),
          color: _wine,
        ),
        child: Column(
          children: [
            Text(virtual ? 'CENTER CODE' : 'BRANCH CODE', style: _mono(10, c: Colors.white.withValues(alpha: 0.45), ls: 1.6)),
            const SizedBox(height: 12),
            if (has) ...[
              _Press(
                onTap: () => _showQrPoster(context, b),
                scale: 0.96,
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.28), blurRadius: 32, offset: const Offset(0, 10))],
                  ),
                  child: QrImageView(data: link, size: 140, backgroundColor: Colors.white),
                ),
              ),
              const SizedBox(height: 6),
              Text('Tap QR to enlarge', style: _pj(10.5, c: Colors.white.withValues(alpha: 0.4))),
              const SizedBox(height: 12),
              _ScrambleCode(code: b.code, animateInitially: false, size: 24, center: true),
              const SizedBox(height: 4),
              Text(link, maxLines: 1, overflow: TextOverflow.ellipsis, style: _mono(10.5, c: Colors.white.withValues(alpha: 0.45))),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _Btn(label: 'Copy code', icon: LucideIcons.copy, dense: true, onTap: () => _copy(context, b.code, 'Code copied.')),
                  const SizedBox(width: 8),
                  _Btn(label: 'Copy link', icon: LucideIcons.link, dense: true, onTap: () => _copy(context, link, link)),
                ],
              ),
              if (widget.canRegen) ...[
                const SizedBox(height: 4),
                _InlineConfirm(
                  icon: LucideIcons.refreshCw,
                  label: 'Generate new code',
                  prompt: 'The old code stops working. Continue?',
                  confirmLabel: 'Regenerate',
                  color: _gold,
                  onConfirm: widget.onRegen,
                ),
              ],
            ] else ...[
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(18)),
                child: Icon(LucideIcons.layers, size: 24, color: Colors.white.withValues(alpha: 0.3)),
              ),
              const SizedBox(height: 10),
              Text('No code yet', style: _pj(14, c: Colors.white, w: FontWeight.w600)),
              const SizedBox(height: 3),
              Text('Your code and QR appear here once setup is complete.', textAlign: TextAlign.center, style: _pj(12, c: Colors.white.withValues(alpha: 0.45))),
            ],
          ],
        ),
      ),
    );
  }
}

class _QrPoster extends StatelessWidget {
  const _QrPoster({required this.b});
  final AppBranch b;

  @override
  Widget build(BuildContext context) {
    final link = _branchLink(b.code);
    return _GlassShell(
      maxWidth: 380,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(17, c: Colors.white, w: FontWeight.w700))),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 18),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.85, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutBack,
              builder: (_, t, child) => Transform.scale(scale: t, child: child),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.35), blurRadius: 48, offset: const Offset(0, 16))],
                ),
                child: QrImageView(data: link, size: 224, backgroundColor: Colors.white),
              ),
            ),
            const SizedBox(height: 20),
            _ScrambleCode(code: b.code, size: 28, center: true),
            const SizedBox(height: 6),
            Text(link, maxLines: 1, overflow: TextOverflow.ellipsis, style: _mono(11, c: Colors.white.withValues(alpha: 0.45))),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(child: _Btn(label: 'Copy code', icon: LucideIcons.copy, expand: true, onTap: () => _copy(context, b.code, 'Code copied.'))),
                const SizedBox(width: 8),
                Expanded(child: _Btn(label: 'Copy link', icon: LucideIcons.link, filled: true, expand: true, onTap: () => _copy(context, link, link))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.stats});
  final _Stats stats;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _StatTile(icon: LucideIcons.wrench, label: 'Active jobs', value: stats.activeJobs.toDouble(), color: _redHi)),
            const SizedBox(width: 10),
            Expanded(child: _StatTile(icon: LucideIcons.calendar, label: 'Bookings today', value: stats.today.toDouble(), color: _gold)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _StatTile(icon: LucideIcons.clock, label: 'Upcoming', value: stats.upcoming.toDouble(), color: _redHi)),
            const SizedBox(width: 10),
            Expanded(
              child: _StatTile(
                icon: LucideIcons.trendingUp,
                label: 'Revenue this month',
                value: stats.monthRevenue,
                color: _up,
                fmt: (v) => Fmt.egpCompact(v),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.icon, required this.label, required this.value, required this.color, this.fmt});
  final IconData icon;
  final String label;
  final double value;
  final Color color;
  final String Function(double)? fmt;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Colors.white.withValues(alpha: 0.04),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(height: 10),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: value),
            duration: const Duration(milliseconds: 800),
            curve: _ease,
            builder: (_, v, __) => Text(
              fmt != null ? fmt!(v) : '${v.round()}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _pj(20, c: Colors.white, w: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 1),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(11, c: Colors.white.withValues(alpha: 0.45))),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) items.add(Container(height: 1, color: Colors.white.withValues(alpha: 0.06)));
      items.add(children[i]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 6, bottom: 7),
          child: Text(title.toUpperCase(), style: _mono(10, c: Colors.white.withValues(alpha: 0.45), ls: 1.2)),
        ),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(18)),
          child: Column(children: items),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.mono = false,
    this.copyable = false,
    this.onFill,
    this.fillWhenValue = false,
  });
  final IconData icon;
  final String label;
  final String value;
  final bool mono;
  final bool copyable;
  final VoidCallback? onFill;
  final bool fillWhenValue;

  @override
  Widget build(BuildContext context) {
    final empty = value.trim().isEmpty;
    final fill = onFill != null && (empty || fillWhenValue);
    final canCopy = copyable && !empty;

    return _Press(
      onTap: fill ? onFill : (canCopy ? () => _copy(context, value, '$label copied.') : null),
      scale: 0.99,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(color: _red.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
              child: Icon(icon, size: 13, color: _redHi),
            ),
            const SizedBox(width: 11),
            Text(label, style: _pj(13, c: Colors.white)),
            const SizedBox(width: 12),
            Expanded(
              child: fill
                  ? Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(empty ? 'Add' : value, style: _pj(12.5, c: _redHi, w: FontWeight.w600)),
                  const SizedBox(width: 2),
                  const Icon(LucideIcons.chevronRight, size: 13, color: _redHi),
                ],
              )
                  : Text(
                empty ? '—' : value,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: mono
                    ? _mono(12, c: empty ? Colors.white.withValues(alpha: 0.3) : Colors.white.withValues(alpha: 0.7))
                    : _pj(12.5, c: empty ? Colors.white.withValues(alpha: 0.3) : Colors.white.withValues(alpha: 0.7)),
              ),
            ),
            if (canCopy && !fill) ...[
              const SizedBox(width: 8),
              Icon(LucideIcons.copy, size: 12, color: Colors.white.withValues(alpha: 0.3)),
            ],
          ],
        ),
      ),
    );
  }
}

class _HoursRow extends StatelessWidget {
  const _HoursRow({required this.day, required this.h, required this.isToday});
  final String day;
  final AppBranchHours h;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: isToday ? _red.withValues(alpha: 0.12) : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(right: 11),
            decoration: BoxDecoration(color: isToday ? _redHi : Colors.transparent, shape: BoxShape.circle),
          ),
          Text(day, style: _pj(13, c: isToday ? Colors.white : Colors.white.withValues(alpha: 0.6), w: isToday ? FontWeight.w600 : FontWeight.w400)),
          const Spacer(),
          Text(
            h.closed ? 'Closed' : '${h.open} – ${h.close}',
            style: h.closed ? _pj(12.5, c: Colors.white.withValues(alpha: 0.35)) : _mono(12, c: isToday ? _redHi : Colors.white),
          ),
        ],
      ),
    );
  }
}

class _TagSection extends StatelessWidget {
  const _TagSection({required this.title, required this.tags});
  final String title;
  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 6, bottom: 7),
          child: Text(title.toUpperCase(), style: _mono(10, c: Colors.white.withValues(alpha: 0.45), ls: 1.2)),
        ),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final t in tags)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(20)),
                child: Text(t, style: _pj(12, c: Colors.white)),
              ),
          ],
        ),
      ],
    );
  }
}

/* ========================================================================== */
/* Setup Card Tasks Section                                                   */
/* ========================================================================== */

class _SetupCard extends StatefulWidget {
  const _SetupCard({super.key, required this.branch, required this.completion, required this.onContinue});
  final AppBranch branch;
  final _Completion completion;
  final Future<void> Function(int step) onContinue;

  @override
  State<_SetupCard> createState() => _SetupCardState();
}

class _SetupCardState extends State<_SetupCard> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat(reverse: true);
  Timer? _timer;
  int _tip = 0;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 4200), (_) {
      final n = widget.completion.missing.length;
      if (!mounted || n < 2 || _open) return;
      setState(() => _tip = (_tip + 1) % n);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.branch;
    final c = widget.completion;
    final missing = c.missing;
    if (missing.isEmpty) return const SizedBox.shrink();
    final idx = _tip % missing.length;
    final tip = missing[idx];
    final next = c.next!;
    final req = c.requiredLeft;
    final virtual = _isVirtual(b);

    final title = req > 0 ? (virtual ? 'Set up main branch' : 'Finish setting up ${b.name}') : 'Polish ${b.name}';
    final eyebrow = req > 0
        ? '$req required step${req == 1 ? '' : 's'} left'
        : '${missing.length} optional touch${missing.length == 1 ? '' : 'es'} left';

    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_red.withValues(alpha: 0.20), _wine],
          ),
          border: Border.all(color: _redHi.withValues(alpha: 0.18 + 0.12 * _pulse.value)),
          boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.04 + 0.07 * _pulse.value), blurRadius: 28, offset: const Offset(0, 10))],
        ),
        child: child,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _Ring(value: c.progress, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(eyebrow, style: _pj(11.5, c: _redHi, w: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: _pj(15, c: Colors.white, w: FontWeight.w700)),
                    ],
                  ),
                ),
                _Btn(label: 'Continue', dense: true, filled: true, onTap: () => widget.onContinue(next.step)),
              ],
            ),
            const SizedBox(height: 12),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 460),
                switchInCurve: _ease,
                switchOutCurve: Curves.easeIn,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  children: [...previous, if (current != null) current],
                ),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(a),
                    child: child,
                  ),
                ),
                child: _TaskTile(key: ValueKey(tip.id), task: tip, onTap: () => widget.onContinue(tip.step), bubble: true),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (var i = 0; i < missing.length; i++)
                  AnimatedContainer(
                    duration: _med,
                    curve: _ease,
                    width: i == idx ? 16 : 5,
                    height: 5,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: i == idx ? _redHi : Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                const Spacer(),
                _Press(
                  onTap: () => setState(() => _open = !_open),
                  scale: 0.95,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_open ? 'Hide tasks' : 'All tasks · ${missing.length}', style: _pj(12, c: Colors.white.withValues(alpha: 0.6), w: FontWeight.w500)),
                        const SizedBox(width: 3),
                        AnimatedRotation(
                          turns: _open ? 0.5 : 0,
                          duration: _med,
                          curve: _ease,
                          child: Icon(LucideIcons.chevronDown, size: 14, color: Colors.white.withValues(alpha: 0.4)),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _open
                  ? Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    children: [
                      for (var i = 0; i < missing.length; i++) ...[
                        if (i > 0) Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
                        _TaskTile(task: missing[i], onTap: () => widget.onContinue(missing[i].step)),
                      ],
                    ],
                  ),
                ),
              )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({super.key, required this.task, required this.onTap, this.bubble = false});
  final _Task task;
  final VoidCallback onTap;
  final bool bubble;

  @override
  Widget build(BuildContext context) {
    final c = task.required ? _redHi : Colors.white.withValues(alpha: 0.5);
    return _Press(
      onTap: onTap,
      scale: 0.985,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: bubble ? BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(16)) : null,
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: c.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
              child: Icon(task.icon, size: 14, color: c),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(task.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(13, c: Colors.white, w: FontWeight.w600)),
                  const SizedBox(height: 1),
                  Text(task.hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(11, c: Colors.white.withValues(alpha: 0.45))),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (!task.required) Text('Optional', style: _pj(10.5, c: Colors.white.withValues(alpha: 0.3))),
            const SizedBox(width: 4),
            Icon(LucideIcons.chevronRight, size: 14, color: Colors.white.withValues(alpha: 0.3)),
          ],
        ),
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.value, this.size = 44, this.stroke = 4.5, this.color});
  final double value;
  final double size;
  final double stroke;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? (value >= 1 ? _up : _redHi);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 1000),
      curve: _ease,
      builder: (_, v, __) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingProgressPainter(v, stroke, c),
          child: Center(child: Text('${(v * 100).round()}%', style: _pj(size * 0.26, c: Colors.white, w: FontWeight.w700))),
        ),
      ),
    );
  }
}

class _RingProgressPainter extends CustomPainter {
  _RingProgressPainter(this.v, this.stroke, this.color);
  final double v;
  final double stroke;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(stroke / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white.withValues(alpha: 0.09);
    canvas.drawArc(r, 0, math.pi * 2, false, track);
    if (v > 0) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color;
      canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v, false, p);
    }
  }

  @override
  bool shouldRepaint(covariant _RingProgressPainter old) => old.v != v || old.color != color || old.stroke != stroke;
}

/* ========================================================================== */
/* Utility UI Shell & Custom Buttons                                         */
/* ========================================================================== */

class _GlassShell extends StatelessWidget {
  const _GlassShell({required this.child, required this.maxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final sheet = mq.size.width < 640;
    final inset = mq.viewInsets.bottom;
    final radius = sheet ? const BorderRadius.vertical(top: Radius.circular(30)) : BorderRadius.circular(30);
    final avail = mq.size.height - inset - (sheet ? 0 : 48);
    final maxH = math.max(260.0, math.min(avail, mq.size.height * (sheet ? 0.94 : 0.9)));

    final body = ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Material(
          color: _wine.withValues(alpha: 0.94),
          shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: Colors.white.withValues(alpha: 0.09))),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sheet) const Center(child: _Grabber()),
                Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    );

    return AnimatedPadding(
      duration: _fast,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(sheet ? 0 : 16, sheet ? 0 : 24, sheet ? 0 : 16, sheet ? inset : 24 + inset),
      child: Align(
        alignment: sheet ? Alignment.bottomCenter : Alignment.center,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: sheet ? double.infinity : maxWidth),
          child: body,
        ),
      ),
    );
  }
}

class _CircleBtn extends StatelessWidget {
  const _CircleBtn({super.key, required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Press(
      onTap: onTap,
      scale: 0.88,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.09), shape: BoxShape.circle),
        child: Icon(icon, size: 15, color: Colors.white.withValues(alpha: 0.6)),
      ),
    );
  }
}

class _CloseX extends StatelessWidget {
  const _CloseX();

  @override
  Widget build(BuildContext context) => _CircleBtn(icon: LucideIcons.x, onTap: () => Navigator.of(context).pop());
}

class _Btn extends StatefulWidget {
  const _Btn({required this.label, required this.onTap, this.icon, this.color, this.filled = false, this.dense = false, this.expand = false});
  final String label;
  final Future<void> Function()? onTap;
  final IconData? icon;
  final Color? color;
  final bool filled;
  final bool dense;
  final bool expand;

  @override
  State<_Btn> createState() => _BtnState();
}

class _BtnState extends State<_Btn> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onTap!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null && !_busy;
    final accent = widget.color ?? _red;
    final fg = widget.filled ? Colors.white : (widget.color ?? Colors.white);
    final pad = widget.dense ? const EdgeInsets.symmetric(horizontal: 13, vertical: 8) : const EdgeInsets.symmetric(horizontal: 18, vertical: 12);
    final r = widget.dense ? 12.0 : 15.0;

    return _Press(
      onTap: enabled ? _run : null,
      scale: 0.96,
      child: AnimatedOpacity(
        duration: _fast,
        opacity: widget.onTap == null ? 0.45 : 1,
        child: Container(
          padding: pad,
          decoration: BoxDecoration(
            gradient: widget.filled ? LinearGradient(colors: [accent, _redHi]) : null,
            color: widget.filled ? null : (widget.color != null ? widget.color!.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.08)),
            borderRadius: BorderRadius.circular(r),
            boxShadow: widget.filled ? [BoxShadow(color: accent.withValues(alpha: 0.32), blurRadius: 16, offset: const Offset(0, 6))] : null,
          ),
          child: Row(
            mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: _fast,
                child: _busy
                    ? SizedBox(key: const ValueKey('b'), width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                    : (widget.icon != null ? Icon(widget.icon, key: const ValueKey('i'), size: 14, color: fg) : const SizedBox.shrink(key: ValueKey('n'))),
              ),
              if (widget.icon != null || _busy) const SizedBox(width: 7),
              Flexible(
                child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(widget.dense ? 12 : 13.5, c: fg, w: FontWeight.w600)),
              ),
            ],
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
    child: Text(text, style: _pj(12, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w500)),
  );
}

class _Field extends StatefulWidget {
  const _Field({
    required this.controller,
    required this.hint,
    this.icon,
    this.maxLines = 1,
    this.keyboard,
    this.formatters,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
  });
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final int maxLines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focus = f),
      child: AnimatedContainer(
        duration: _fast,
        curve: _ease,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: widget.enabled ? (_focus ? 0.09 : 0.06) : 0.03),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _focus ? _redHi.withValues(alpha: 0.8) : Colors.transparent, width: 1.4),
          boxShadow: _focus ? [BoxShadow(color: _red.withValues(alpha: 0.18), blurRadius: 14)] : null,
        ),
        child: TextField(
          controller: widget.controller,
          enabled: widget.enabled,
          maxLines: widget.maxLines,
          keyboardType: widget.keyboard,
          inputFormatters: widget.formatters,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          cursorColor: _redHi,
          style: _pj(14, c: widget.enabled ? Colors.white : Colors.white.withValues(alpha: 0.4)),
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            hintText: tr(widget.hint),
            hintStyle: _pj(14, c: Colors.white.withValues(alpha: 0.3)),
            prefixIcon: widget.icon == null
                ? null
                : Icon(widget.icon, size: 16, color: _focus ? _redHi : Colors.white.withValues(alpha: 0.4)),
            prefixIconConstraints: const BoxConstraints(minWidth: 40),
            contentPadding: EdgeInsets.symmetric(horizontal: widget.icon == null ? 14 : 0, vertical: 13),
            border: InputBorder.none,
          ),
        ),
      ),
    );
  }
}

class _PickChip extends StatelessWidget {
  const _PickChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Press(
      onTap: onTap,
      scale: 0.93,
      child: AnimatedContainer(
        duration: _fast,
        curve: _ease,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          gradient: selected
              ? LinearGradient(colors: [_red.withValues(alpha: 0.38), _red.withValues(alpha: 0.16)])
              : null,
          color: selected ? null : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: selected ? _redHi.withValues(alpha: 0.6) : Colors.transparent),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: _fast,
              curve: _ease,
              child: selected
                  ? const Padding(padding: EdgeInsetsDirectional.only(end: 6), child: Icon(LucideIcons.check, size: 12, color: _redHi))
                  : const SizedBox.shrink(),
            ),
            Text(label, style: _pj(12.5, c: selected ? Colors.white : Colors.white.withValues(alpha: 0.6), w: selected ? FontWeight.w600 : FontWeight.w400)),
          ],
        ),
      ),
    );
  }
}

class _InlineConfirm extends StatefulWidget {
  const _InlineConfirm({
    required this.icon,
    required this.label,
    required this.prompt,
    required this.confirmLabel,
    required this.onConfirm,
    this.color = _down,
  });
  final IconData icon;
  final String label;
  final String prompt;
  final String confirmLabel;
  final Color color;
  final Future<void> Function() onConfirm;

  @override
  State<_InlineConfirm> createState() => _InlineConfirmState();
}

class _InlineConfirmState extends State<_InlineConfirm> {
  bool _ask = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: _med,
      curve: _ease,
      child: AnimatedSwitcher(
        duration: _fast,
        child: _ask
            ? Wrap(
          key: const ValueKey('ask'),
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(widget.prompt, style: _pj(11.5, c: widget.color)),
            const SizedBox(width: 6),
            _MiniLink('Keep', () => setState(() => _ask = false)),
            _MiniLink(widget.confirmLabel, () {
              setState(() => _ask = false);
              widget.onConfirm();
            }, color: widget.color),
          ],
        )
            : Align(
          key: const ValueKey('btn'),
          alignment: Alignment.center,
          widthFactor: 1,
          child: _MiniLink(widget.label, () => setState(() => _ask = true), icon: widget.icon, color: widget.color),
        ),
      ),
    );
  }
}

class _MiniLink extends StatelessWidget {
  const _MiniLink(this.label, this.onTap, {this.color, this.icon});
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Colors.white.withValues(alpha: 0.5);
    return _Press(
      onTap: onTap,
      scale: 0.94,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 13, color: c), const SizedBox(width: 6)],
            Text(label, style: _pj(12, c: c, w: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

class _LimitDialog extends StatelessWidget {
  const _LimitDialog({required this.plan, required this.limit, required this.planLive});
  final String plan;
  final int? limit;
  final bool planLive;

  @override
  Widget build(BuildContext context) {
    final current = plan.trim().toLowerCase();
    const tiers = <(String, String, int?)>[('standard', 'Standard', 1), ('premium', 'Premium', 2), ('enterprise', 'Enterprise', 4)];
    return _GlassShell(
      maxWidth: 420,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 18 + (_narrow(context) ? MediaQuery.of(context).padding.bottom : 0)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _gold.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(LucideIcons.lock, size: 18, color: _gold),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(planLive ? 'Branch limit reached' : 'Subscription inactive', style: _pj(18, c: Colors.white, w: FontWeight.w700))),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              planLive
                  ? 'Your ${_planName(plan)} plan includes ${limit ?? 'unlimited'} branch${limit == 1 ? '' : 'es'}. ${_upgradeHint(plan)}'
                  : 'Renew your subscription from the Subscription page to add or change branches.',
              style: _pj(12.5, c: Colors.white.withValues(alpha: 0.6), h: 1.5),
            ),
            const SizedBox(height: 16),
            for (final t in tiers)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: t.$1 == current ? _red.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: t.$1 == current ? _redHi.withValues(alpha: 0.45) : Colors.transparent),
                ),
                child: Row(
                  children: [
                    Text(t.$2, style: _pj(13, c: Colors.white, w: FontWeight.w500)),
                    const Spacer(),
                    Text(t.$3 == null ? 'Unlimited' : '${t.$3} branch${t.$3 == 1 ? '' : 'es'}', style: _mono(11.5)),
                    if (t.$1 == current) ...[
                      const SizedBox(width: 8),
                      const Icon(LucideIcons.checkCircle2, size: 14, color: _redHi),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 8),
            _Btn(label: 'Got it', filled: true, expand: true, onTap: () async => Navigator.of(context).pop()),
          ],
        ),
      ),
    );
  }
}
