// lib/shared/widgets/rv_kit.dart
//
// Invoices sayfasının görsel dili (arka plan, gerçek backdrop-blur cam, eğimli kenar, yalnızca
// dışa düşen gölge, giriş / hover / basma animasyonları, kırmızı-şarap paleti) yeni modüller için
// paylaşılan, herkese açık bileşenler olarak. Invoices dosyasına dokunulmadan aynı tasarım
// dili Expenses ve Staff sayfalarında kullanılır.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';

// ───────────────────────── Tokens ─────────────────────────
abstract final class RvC {
  static const ease = Curves.easeOutCubic;
  static const fast = Duration(milliseconds: 180);
  static const med = Duration(milliseconds: 320);
  static const surface = Color(0xFF130A0F);
  static const bgAsset = 'assets/images/admin_bg_revline.png';
  static const red = Color(0xFFE0123F);
  static const redHi = Color(0xFFFF2E5F);
  static const wine = Color(0xFF0A0508);
  static const fillRedTop = Color(0xD0731030);
  static const fillRedBot = Color(0xE03A0A1B);
  static const mint = Color(0xFF7FD6B2);
  static const up = Color(0xFF34D17A);
  static const down = Color(0xFFFF3B62);
  static const gold = Color(0xFFF2C46C);
  static const sky = Color(0xFF74C8FF);
  static const amber = Color(0xFFF2BE62);
  static const grey = Color(0xFFBDBAC4);

  /// Grafikler için mor içermeyen, ayırt edilebilir palet.
  static const chart = <Color>[redHi, sky, up, gold, Color(0xFFFF8A5B), Color(0xFF4FD8E8), Color(0xFFB4BCC8), Color(0xFFE6A6B8)];
}

TextStyle rvPj(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) =>
    GoogleFonts.plusJakartaSans(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls, height: h);
TextStyle rvInter(double s, {Color? c, FontWeight w = FontWeight.w400, double? ls, double? h}) =>
    GoogleFonts.inter(fontSize: s, color: c ?? AppColors.textSecondary, fontWeight: w, letterSpacing: ls, height: h);
TextStyle rvMono(double s, {Color? c, FontWeight w = FontWeight.w500}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? AppColors.textPrimary, fontWeight: w);

// ───────────────────────── Backdrop ─────────────────────────
class RvBackdrop extends StatelessWidget {
  const RvBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth.isFinite ? c.maxWidth : 1200.0;
          final imgH = math.min(820.0, math.max(380.0, w * 0.56));
          return Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: RvC.wine),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: RtlMirror(child: Image.asset(
                  RvC.bgAsset,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                )),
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
                      colors: [RvC.wine.withValues(alpha: 0.0), RvC.wine.withValues(alpha: 0.22), RvC.wine.withValues(alpha: 0.78), RvC.wine],
                      stops: const [0, 0.42, 0.82, 1],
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
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [RvC.wine.withValues(alpha: 0.72), RvC.wine.withValues(alpha: 0.28), RvC.wine.withValues(alpha: 0.0)],
                      stops: const [0, 0.38, 0.72],
                    ),
                  ),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(center: Alignment(0.95, 1.0), radius: 0.95, colors: [Color(0x40B10E36), Color(0x00B10E36)]),
                  ),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(center: Alignment(-1.0, -0.1), radius: 0.6, colors: [Color(0x18E0123F), Color(0x00E0123F)]),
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

// ───────────────────────── Glass ─────────────────────────
Color _fade(Color c, double k) => c.withValues(alpha: math.min(1.0, math.max(0.0, c.a * k)));

class RvGlass extends StatefulWidget {
  const RvGlass({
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
    this.focused = false,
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
  final bool focused;
  final bool enter;

  @override
  State<RvGlass> createState() => _RvGlassState();
}

class _RvGlassState extends State<RvGlass> with TickerProviderStateMixin {
  late final AnimationController _in;
  late final Animation<double> _enter;
  late final AnimationController _hv;
  late final AnimationController _pr;
  late final AnimationController _ac;
  late final AnimationController _fc;

  @override
  void initState() {
    super.initState();
    final total = 640 + widget.delay.inMilliseconds;
    _in = AnimationController(vsync: this, duration: Duration(milliseconds: total));
    _enter = CurvedAnimation(parent: _in, curve: Interval(widget.delay.inMilliseconds / total, 1, curve: Curves.easeOutCubic));
    _hv = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
    _pr = AnimationController(vsync: this, duration: const Duration(milliseconds: 120));
    _ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 400), value: widget.active ? 1 : 0);
    _fc = AnimationController(vsync: this, duration: const Duration(milliseconds: 300), value: widget.focused ? 1 : 0);
    if (widget.enter) {
      _in.forward();
    } else {
      _in.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant RvGlass old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) widget.active ? _ac.forward() : _ac.reverse();
    if (old.focused != widget.focused) widget.focused ? _fc.forward() : _fc.reverse();
  }

  @override
  void dispose() {
    _in.dispose();
    _hv.dispose();
    _pr.dispose();
    _ac.dispose();
    _fc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tappable = widget.onTap != null;
    Widget out = AnimatedBuilder(
      animation: Listenable.merge([_enter, _hv, _pr, _ac, _fc]),
      builder: (context, _) {
        final t = math.min(1.0, math.max(0.0, _enter.value));
        final h = Curves.easeOut.transform(_hv.value);
        final p = _pr.value;
        final ac = Curves.easeOutCubic.transform(_ac.value);
        final fc = Curves.easeOutCubic.transform(_fc.value);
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
        top = _fade(Color.lerp(top, RvC.fillRedTop, ac)!, t);
        bottom = _fade(Color.lerp(bottom, RvC.fillRedBot, ac)!, t);
        final sigma = math.max(0.001, widget.blur * t);
        Widget body = DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom])),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: const Alignment(0, -0.1),
                colors: [Colors.white.withValues(alpha: 0.05 * t), Colors.white.withValues(alpha: 0)],
              ),
            ),
            child: Padding(padding: widget.padding, child: Opacity(opacity: t, child: widget.child)),
          ),
        );
        if (widget.useBlur) body = BackdropFilter(filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: body);
        body = ClipRRect(borderRadius: r, child: body);
        body = CustomPaint(
          painter: RvShadowPainter(radius: widget.radius, alpha: widget.shadow ? 0.26 * t * (1 + 0.25 * h) : 0, color: Color.lerp(Colors.black, RvC.red, ac * 0.55)!),
          foregroundPainter: RvBevelPainter(radius: widget.radius, alpha: t, tint: tint, mix: math.max(ac, fc * 0.9), boost: h),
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

class RvShadowPainter extends CustomPainter {
  const RvShadowPainter({required this.radius, required this.alpha, required this.color});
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
  bool shouldRepaint(covariant RvShadowPainter o) => o.radius != radius || o.alpha != alpha || o.color != color;
}

class RvBevelPainter extends CustomPainter {
  const RvBevelPainter({required this.radius, required this.alpha, this.tint, this.mix = 0, this.boost = 0});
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
    base = Color.lerp(base, RvC.redHi, math.min(1.0, math.max(0.0, mix)))!;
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
          colors: [base.withValues(alpha: strong), base.withValues(alpha: 0.045 * alpha), base.withValues(alpha: 0.03 * alpha), base.withValues(alpha: strong * 0.5)],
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
          colors: [Colors.white.withValues(alpha: 0.085 * alpha), Colors.white.withValues(alpha: 0), Colors.black.withValues(alpha: 0.09 * alpha)],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant RvBevelPainter o) => o.radius != radius || o.alpha != alpha || o.mix != mix || o.boost != boost || o.tint != tint;
}

class RvVDivider extends StatelessWidget {
  const RvVDivider({super.key});
  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 1, height: 22, child: DecoratedBox(decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.10))));
}

class RvFadeSlide extends StatelessWidget {
  const RvFadeSlide({super.key, required this.child, this.delay = Duration.zero, this.dy = 14});
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  Widget build(BuildContext context) {
    final total = 480 + delay.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay.inMilliseconds / total, 1, curve: RvC.ease),
      builder: (_, t, c) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * dy), child: c)),
      child: child,
    );
  }
}

// ───────────────────────── Hero / buttons ─────────────────────────
class RvHero extends StatelessWidget {
  const RvHero({super.key, required this.eyebrow, required this.title, required this.subtitle, required this.actions});
  final String eyebrow;
  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final left = RvFadeSlide(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text(eyebrow, style: rvPj(10.5, c: RvC.red, w: FontWeight.w700, ls: 2.2)),
            const SizedBox(width: 10),
            Container(width: 24, height: 1, color: RvC.red.withValues(alpha: 0.55)),
          ]),
          const SizedBox(height: 8),
          Text(title, style: rvPj(36, c: const Color(0xFFF5F2F4), w: FontWeight.w700, ls: -1.2, h: 1.05)),
          const SizedBox(height: 6),
          Text(subtitle, style: rvPj(13, c: Colors.white.withValues(alpha: 0.58), w: FontWeight.w400)),
        ],
      ),
    );
    final bar = actions.isEmpty
        ? const SizedBox.shrink()
        : RvGlass(
            radius: 20,
            blur: 28,
            padding: const EdgeInsets.all(6),
            delay: const Duration(milliseconds: 120),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 6), actions[i]],
            ]),
          );
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 760) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: left), const SizedBox(width: 16), bar]);
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        left,
        const SizedBox(height: 16),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: bar),
      ]);
    });
  }
}

class RvBarButton extends StatefulWidget {
  const RvBarButton({super.key, required this.icon, required this.label, required this.onTap, this.soft = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool soft;
  @override
  State<RvBarButton> createState() => _RvBarButtonState();
}

class _RvBarButtonState extends State<RvBarButton> {
  bool _hover = false;
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    final base = widget.soft ? 0.055 : 0.0;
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
          curve: RvC.ease,
          child: AnimatedContainer(
            duration: RvC.fast,
            curve: RvC.ease,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: _hover ? 0.11 : base), borderRadius: BorderRadius.circular(14)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(widget.icon, size: 15, color: Colors.white.withValues(alpha: _hover ? 1 : 0.84)),
              const SizedBox(width: 8),
              Text(widget.label, style: rvPj(12, c: Colors.white.withValues(alpha: _hover ? 1 : 0.9), w: FontWeight.w500)),
            ]),
          ),
        ),
      ),
    );
  }
}

class RvPrimaryButton extends StatefulWidget {
  const RvPrimaryButton({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  State<RvPrimaryButton> createState() => _RvPrimaryButtonState();
}

class _RvPrimaryButtonState extends State<RvPrimaryButton> {
  bool _hover = false;
  bool _down = false;
  @override
  Widget build(BuildContext context) {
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
          curve: RvC.ease,
          child: AnimatedContainer(
            duration: RvC.med,
            curve: RvC.ease,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _hover ? const [Color(0xFFD9174A), Color(0xFF93102E)] : const [Color(0xFFC4153F), Color(0xFF7E0D29)],
              ),
              boxShadow: [BoxShadow(color: RvC.red.withValues(alpha: _hover ? 0.42 : 0.28), blurRadius: _hover ? 22 : 16, offset: const Offset(0, 5), spreadRadius: -3)],
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(begin: Alignment.topCenter, end: const Alignment(0, 0.1), colors: [Colors.white.withValues(alpha: 0.20), Colors.white.withValues(alpha: 0)]),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(widget.icon, size: 15, color: Colors.white),
              const SizedBox(width: 8),
              Text(widget.label, style: rvPj(12, c: Colors.white, w: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Search / chips / tabs ─────────────────────────
class RvSearchBox extends StatefulWidget {
  const RvSearchBox({super.key, required this.controller, required this.onChanged, required this.hint});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hint;
  @override
  State<RvSearchBox> createState() => _RvSearchBoxState();
}

class _RvSearchBoxState extends State<RvSearchBox> {
  final FocusNode _focus = FocusNode();
  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_rebuild);
    widget.controller.addListener(_rebuild);
  }

  @override
  void dispose() {
    _focus.removeListener(_rebuild);
    widget.controller.removeListener(_rebuild);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.controller.text.isNotEmpty;
    return SizedBox(
      height: 36,
      child: RvGlass(
        radius: 18,
        focused: _focus.hasFocus,
        delay: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [
          Icon(LucideIcons.search, size: 15, color: Colors.white.withValues(alpha: _focus.hasFocus ? 0.9 : 0.55)),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              onChanged: widget.onChanged,
              cursorColor: RvC.red,
              cursorWidth: 1.4,
              style: rvPj(12.5, c: Colors.white, w: FontWeight.w500),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: tr(widget.hint),
                hintStyle: rvPj(12.5, c: Colors.white.withValues(alpha: 0.38), w: FontWeight.w400),
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: RvC.fast,
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: has
                ? GestureDetector(
                    key: const ValueKey('x'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      widget.controller.clear();
                      widget.onChanged('');
                    },
                    child: Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: Icon(LucideIcons.x, size: 14, color: Colors.white.withValues(alpha: 0.6))),
                  )
                : const SizedBox.shrink(key: ValueKey('n')),
          ),
        ]),
      ),
    );
  }
}

class RvGlassChip extends StatelessWidget {
  const RvGlassChip({super.key, required this.label, required this.selected, required this.onTap, this.delay = Duration.zero, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Duration delay;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return RvGlass(
      radius: 18,
      active: selected,
      delay: delay,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 15),
      child: SizedBox(
        height: 36,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: RvC.ease,
            child: (selected && icon != null) ? Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: Icon(icon, size: 14, color: Colors.white)) : const SizedBox.shrink(),
          ),
          AnimatedDefaultTextStyle(
            duration: RvC.fast,
            style: rvPj(12, c: Colors.white.withValues(alpha: selected ? 1 : 0.66), w: selected ? FontWeight.w600 : FontWeight.w500),
            child: Text(label, maxLines: 1),
          ),
        ]),
      ),
    );
  }
}

class RvGlassTabs extends StatelessWidget {
  const RvGlassTabs({
    super.key,
    required this.items,
    required this.labels,
    required this.value,
    required this.onChanged,
    this.counts,
    this.selectedIcon,
    this.minItem = 84,
    this.expand = false,
    this.delay = Duration.zero,
  });
  final List<String> items;
  final Map<String, String> labels;
  final String value;
  final ValueChanged<String> onChanged;
  final Map<String, int>? counts;
  final IconData? selectedIcon;
  final double minItem;
  final bool expand;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    const pad = 4.0;
    const innerH = 28.0;
    return LayoutBuilder(builder: (context, c) {
      final avail = c.hasBoundedWidth ? c.maxWidth - pad * 2 : minItem * items.length;
      final itemW = expand ? math.max(minItem, avail / items.length) : minItem;
      final total = itemW * items.length;
      final idx = math.max(0, items.indexOf(value));
      final inner = SizedBox(
        width: total,
        height: innerH,
        child: Stack(children: [
          AnimatedPositionedDirectional(
            duration: const Duration(milliseconds: 460),
            curve: Curves.easeOutCubic,
            start: idx * itemW,
            top: 0,
            bottom: 0,
            width: itemW,
            child: CustomPaint(
              foregroundPainter: const RvBevelPainter(radius: 14, alpha: 1, mix: 1),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7A1131), Color(0xFF3F0B1C)]),
                  boxShadow: [BoxShadow(color: RvC.red.withValues(alpha: 0.30), blurRadius: 18, spreadRadius: -3)],
                ),
              ),
            ),
          ),
          Row(children: [
            for (final it in items)
              SizedBox(
                width: itemW,
                height: innerH,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(it),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          AnimatedSize(
                            duration: const Duration(milliseconds: 260),
                            curve: RvC.ease,
                            child: (selectedIcon != null && it == value)
                                ? Padding(padding: const EdgeInsetsDirectional.only(end: 7), child: Icon(selectedIcon, size: 13, color: Colors.white))
                                : const SizedBox.shrink(),
                          ),
                          AnimatedDefaultTextStyle(
                            duration: RvC.fast,
                            style: rvPj(12, c: Colors.white.withValues(alpha: it == value ? 1 : 0.64), w: it == value ? FontWeight.w600 : FontWeight.w500),
                            child: Text(labels[it] ?? it, maxLines: 1),
                          ),
                          if (counts != null && counts!.containsKey(it)) ...[
                            const SizedBox(width: 6),
                            AnimatedDefaultTextStyle(
                              duration: RvC.fast,
                              style: rvPj(10.5, c: Colors.white.withValues(alpha: it == value ? 0.78 : 0.36), w: FontWeight.w500),
                              child: Text('${counts![it]}', maxLines: 1),
                            ),
                          ],
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ]),
      );
      return RvGlass(
        radius: 18,
        delay: delay,
        padding: const EdgeInsets.all(pad),
        child: total > avail + 0.5 ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: inner) : inner,
      );
    });
  }
}

// ───────────────────────── Overlays ─────────────────────────
Future<T?> showRvSheet<T>(BuildContext context, Widget Function(BuildContext) builder, {bool dismissible = true}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: tr('Close'),
    barrierColor: Colors.black.withValues(alpha: 0.6),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (ctx, _, _) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: RvC.ease, reverseCurve: Curves.easeInCubic);
      final pop = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return Stack(children: [
        Positioned.fill(child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 8 * fade.value, sigmaY: 8 * fade.value), child: const SizedBox.expand())),
        FadeTransition(
          opacity: fade,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero).animate(move),
            child: ScaleTransition(scale: Tween<double>(begin: 0.95, end: 1).animate(pop), child: child),
          ),
        ),
      ]);
    },
  );
}

Future<T?> showRvDrawer<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Close'),
    barrierColor: Colors.black.withValues(alpha: 0.5),
    transitionDuration: const Duration(milliseconds: 440),
    pageBuilder: (ctx, _, _) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);
      final rtl = Directionality.of(ctx) == TextDirection.rtl;
      return Stack(children: [
        Positioned.fill(child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 6 * fade.value, sigmaY: 6 * fade.value), child: const SizedBox.expand())),
        SlideTransition(
          position: Tween<Offset>(begin: Offset(rtl ? -1 : 1, 0), end: Offset.zero).animate(move),
          child: FadeTransition(opacity: fade, child: child),
        ),
      ]);
    },
  );
}

class RvDrawerShell extends StatelessWidget {
  const RvDrawerShell({super.key, required this.child, this.maxWidth = 600});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = math.min(maxWidth, mq.size.width - 24);
    return AnimatedPadding(
      duration: RvC.fast,
      curve: RvC.ease,
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: w,
            height: double.infinity,
            child: Material(
              color: RvC.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: const BorderSide(color: AppColors.hairline)),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class RvDialogShell extends StatelessWidget {
  const RvDialogShell({super.key, required this.child, required this.maxWidth});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.of(context).viewInsets;
    return AnimatedPadding(
      duration: RvC.fast,
      curve: RvC.ease,
      padding: EdgeInsets.fromLTRB(16, 24, 16, 24 + insets.bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Material(
            color: RvC.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: const BorderSide(color: AppColors.hairline)),
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    );
  }
}

class RvTap extends StatelessWidget {
  const RvTap({super.key, required this.child, this.onTap, this.radius = 12});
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
        splashColor: Colors.white.withValues(alpha: 0.05),
        highlightColor: Colors.transparent,
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class RvCloseX extends StatelessWidget {
  const RvCloseX({super.key});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tr('Close'),
        child: RvTap(radius: 12, onTap: () => Navigator.of(context).pop(), child: const SizedBox(width: 34, height: 34, child: Icon(LucideIcons.x, size: 16, color: AppColors.textTertiary))),
      );
}

/// Diyalog başlığı: ikon + başlık + alt başlık + kapat.
class RvSheetHeader extends StatelessWidget {
  const RvSheetHeader({super.key, required this.icon, required this.title, this.subtitle, this.color = RvC.redHi});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color color;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 20, 14, 6),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.32), color.withValues(alpha: 0.10)]),
          ),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: rvPj(17, c: Colors.white, w: FontWeight.w700, ls: -0.3)),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: rvInter(12, c: AppColors.textTertiary)),
            ],
          ]),
        ),
        const RvCloseX(),
      ]),
    );
  }
}

// ───────────────────────── Small parts ─────────────────────────
class RvBadge extends StatelessWidget {
  const RvBadge({super.key, required this.label, required this.color, this.icon});
  final String label;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20), border: Border.all(color: color.withValues(alpha: 0.3))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 10, color: color), const SizedBox(width: 4)],
        Text(label, style: rvInter(10, c: color, w: FontWeight.w500)),
      ]),
    );
  }
}

class RvPanel extends StatelessWidget {
  const RvPanel({super.key, required this.title, required this.icon, required this.child, this.trailing});
  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.hairline)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 14, color: AppColors.textTertiary),
          const SizedBox(width: 8),
          Expanded(child: Text(tr(title).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: rvInter(10, c: AppColors.textTertiary, ls: I18n.isArabic ? 0 : 1.2, w: FontWeight.w500))),
          ?trailing,
        ]),
        const SizedBox(height: 12),
        child,
      ]),
    );
  }
}

class RvMetric extends StatelessWidget {
  const RvMetric({super.key, required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: 0.2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(label).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: rvInter(9, c: AppColors.textTertiary, ls: I18n.isArabic ? 0 : 1)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: AnimatedSwitcher(duration: RvC.fast, child: Text(value, key: ValueKey(value), style: rvMono(14.5, c: color, w: FontWeight.w600))),
        ),
      ]),
    );
  }
}

class RvMiniNote extends StatelessWidget {
  const RvMiniNote({super.key, required this.icon, required this.text, this.color});
  final IconData icon;
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.textTertiary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: (color ?? Colors.white).withValues(alpha: color == null ? 0.025 : 0.07), borderRadius: BorderRadius.circular(16), border: Border.all(color: color == null ? AppColors.hairline : c.withValues(alpha: 0.25))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 15, color: c),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: rvInter(11.5, c: color == null ? AppColors.textTertiary : c, h: 1.45))),
      ]),
    );
  }
}

class RvBtn extends StatefulWidget {
  const RvBtn({super.key, required this.label, required this.onTap, this.icon, this.color, this.filled = false});
  final String label;
  final FutureOr<void> Function()? onTap;
  final IconData? icon;
  final Color? color;
  final bool filled;
  @override
  State<RvBtn> createState() => _RvBtnState();
}

class _RvBtnState extends State<RvBtn> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? RvC.red;
    final fg = widget.filled ? Colors.white : c;
    final enabled = widget.onTap != null && !_busy;
    return AnimatedOpacity(
      duration: RvC.fast,
      opacity: widget.onTap == null ? 0.4 : 1,
      child: Material(
        color: widget.filled ? c : c.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13), side: BorderSide(color: widget.filled ? Colors.transparent : c.withValues(alpha: 0.35))),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          hoverColor: Colors.white.withValues(alpha: widget.filled ? 0.12 : 0.04),
          splashColor: Colors.white.withValues(alpha: 0.12),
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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              AnimatedSwitcher(
                duration: RvC.fast,
                child: _busy
                    ? SizedBox(key: const ValueKey('b'), width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                    : (widget.icon != null ? Icon(widget.icon, key: const ValueKey('i'), size: 14, color: fg) : const SizedBox.shrink(key: ValueKey('n'))),
              ),
              if (widget.icon != null || _busy) const SizedBox(width: 7),
              Flexible(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: rvInter(12.5, c: fg, w: FontWeight.w600))),
            ]),
          ),
        ),
      ),
    );
  }
}

class RvIconAction extends StatelessWidget {
  const RvIconAction({super.key, required this.icon, required this.tooltip, required this.onTap, this.color = AppColors.textSecondary});
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(tooltip),
      child: Opacity(
        opacity: onTap == null ? 0.35 : 1,
        child: Material(
          color: color.withValues(alpha: 0.1),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: InkWell(borderRadius: BorderRadius.circular(12), hoverColor: color.withValues(alpha: 0.2), onTap: onTap, child: SizedBox(width: 34, height: 34, child: Icon(icon, size: 15, color: color))),
        ),
      ),
    );
  }
}

class RvLabel extends StatelessWidget {
  const RvLabel(this.text, {super.key, this.required = false});
  final String text;
  final bool required;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Text('${tr(text).toUpperCase()}${required ? ' *' : ''}', style: rvInter(9.5, c: AppColors.textTertiary, ls: I18n.isArabic ? 0 : 1, w: FontWeight.w500)),
      );
}

OutlineInputBorder _ob(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: c));

class RvField extends StatelessWidget {
  const RvField({
    super.key,
    required this.controller,
    required this.hint,
    this.icon,
    this.prefix,
    this.suffix,
    this.maxLines = 1,
    this.keyboard,
    this.formatters,
    this.onChanged,
    this.obscure = false,
    this.error,
    this.focusNode,
    this.onSubmitted,
    this.autofocus = false,
    this.enabled = true,
    this.autofillHints,
    this.trailing,
  });
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final String? prefix;
  final String? suffix;
  final int maxLines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final bool obscure;
  final String? error;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool enabled;
  final Iterable<String>? autofillHints;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      maxLines: obscure ? 1 : maxLines,
      keyboardType: keyboard,
      inputFormatters: formatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      obscureText: obscure,
      autofocus: autofocus,
      enabled: enabled,
      autofillHints: autofillHints,
      cursorColor: RvC.red,
      style: rvInter(13, c: enabled ? AppColors.textPrimary : AppColors.textTertiary),
      decoration: InputDecoration(
        isDense: true,
        hintText: tr(hint),
        hintStyle: rvInter(13, c: AppColors.textDisabled),
        errorText: error == null ? null : tr(error),
        errorStyle: rvInter(11, c: RvC.down),
        prefixIcon: icon == null ? null : Icon(icon, size: 16, color: AppColors.textTertiary),
        prefixIconConstraints: const BoxConstraints(minWidth: 42),
        prefixText: prefix == null ? null : tr(prefix),
        prefixStyle: rvMono(12, c: AppColors.textTertiary),
        suffixText: suffix == null ? null : tr(suffix),
        suffixStyle: rvInter(11.5, c: AppColors.textTertiary),
        suffixIcon: trailing,
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.03),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: _ob(AppColors.hairline),
        enabledBorder: _ob(AppColors.hairline),
        disabledBorder: _ob(AppColors.hairline),
        focusedBorder: _ob(RvC.red.withValues(alpha: 0.6)),
        errorBorder: _ob(RvC.down.withValues(alpha: 0.6)),
        focusedErrorBorder: _ob(RvC.down.withValues(alpha: 0.8)),
      ),
    );
  }
}

/// Yalnızca pozitif para girişi (rakam + tek nokta, 2 ondalık).
final moneyInputFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
  TextInputFormatter.withFunction((oldV, newV) {
    final t = newV.text.replaceAll(',', '.');
    if (t.isEmpty) return newV.copyWith(text: '');
    if (!RegExp(r'^\d{0,10}(\.\d{0,2})?$').hasMatch(t)) return oldV;
    return newV.copyWith(text: t);
  }),
];

class RvPickChip extends StatelessWidget {
  const RvPickChip({super.key, required this.label, required this.selected, required this.onTap, this.icon, this.color});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? RvC.red;
    return AnimatedContainer(
      duration: RvC.fast,
      curve: RvC.ease,
      decoration: BoxDecoration(
        color: selected ? c.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? c.withValues(alpha: 0.5) : AppColors.hairline),
      ),
      child: RvTap(
        radius: 20,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 12, color: selected ? c : AppColors.textTertiary), const SizedBox(width: 6)],
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: rvInter(11.5, c: selected ? AppColors.textPrimary : AppColors.textSecondary, w: selected ? FontWeight.w500 : FontWeight.w400)),
            ),
          ]),
        ),
      ),
    );
  }
}

class RvSwitchRow extends StatelessWidget {
  const RvSwitchRow({super.key, required this.icon, required this.title, required this.subtitle, required this.value, required this.onChanged, this.color = RvC.up});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: RvC.fast,
      curve: RvC.ease,
      decoration: BoxDecoration(
        color: value ? color.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: value ? color.withValues(alpha: 0.35) : AppColors.hairline),
      ),
      child: RvTap(
        radius: 14,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Icon(icon, size: 15, color: value ? color : AppColors.textTertiary),
            const SizedBox(width: 11),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: rvInter(12.5, c: AppColors.textPrimary, w: FontWeight.w500)),
                if (subtitle.isNotEmpty) Text(subtitle, style: rvInter(10.5, c: AppColors.textTertiary, h: 1.3)),
              ]),
            ),
            const SizedBox(width: 8),
            RvToggle(value: value, color: color),
          ]),
        ),
      ),
    );
  }
}

class RvToggle extends StatelessWidget {
  const RvToggle({super.key, required this.value, this.color = RvC.up, this.small = false});
  final bool value;
  final Color color;
  final bool small;
  @override
  Widget build(BuildContext context) {
    final w = small ? 36.0 : 46.0, h = small ? 21.0 : 27.0, k = small ? 16.0 : 22.0;
    return AnimatedContainer(
      duration: RvC.med,
      curve: RvC.ease,
      width: w,
      height: h,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(color: value ? color : Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: AnimatedAlign(
        duration: RvC.med,
        curve: Curves.easeOutBack,
        alignment: value ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(width: k, height: k, decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 4)])),
      ),
    );
  }
}

/// Cam seçim kutusu (kategori, yöntem, şube…).
class RvSelect<T> extends StatelessWidget {
  const RvSelect({super.key, required this.value, required this.items, required this.labelOf, required this.onChanged, this.icon, this.enabled = true});
  final T value;
  final List<T> items;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;
  final IconData? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<T>(
      enabled: enabled,
      tooltip: '',
      color: const Color(0xFF1A0F14),
      elevation: 14,
      constraints: const BoxConstraints(minWidth: 220, maxHeight: 420),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Colors.white.withValues(alpha: 0.09))),
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final it in items)
          PopupMenuItem<T>(
            value: it,
            height: 38,
            child: Row(children: [
              Expanded(child: Text(labelOf(it), style: rvInter(12.5, c: it == value ? Colors.white : AppColors.textSecondary, w: it == value ? FontWeight.w600 : FontWeight.w400))),
              if (it == value) const Icon(LucideIcons.check, size: 14, color: RvC.redHi),
            ]),
          ),
      ],
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(13), border: Border.all(color: AppColors.hairline)),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 16, color: AppColors.textTertiary), const SizedBox(width: 10)],
          Expanded(child: Text(labelOf(value), maxLines: 1, overflow: TextOverflow.ellipsis, style: rvInter(13, c: enabled ? AppColors.textPrimary : AppColors.textTertiary))),
          Icon(LucideIcons.chevronDown, size: 15, color: AppColors.textTertiary.withValues(alpha: enabled ? 1 : 0.4)),
        ]),
      ),
    );
  }
}

/// Tarih seçici kutu. [ms] 0 ise [placeholder] gösterilir.
class RvDateBox extends StatelessWidget {
  const RvDateBox({super.key, required this.ms, required this.onPick, this.placeholder = 'Select date', this.onClear, this.first, this.last});
  final int ms;
  final ValueChanged<int> onPick;
  final String placeholder;
  final VoidCallback? onClear;
  final DateTime? first;
  final DateTime? last;

  @override
  Widget build(BuildContext context) {
    final d = ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    return RvTap(
      radius: 13,
      onTap: () async {
        final now = DateTime.now();
        final r = await showDatePicker(
          context: context,
          initialDate: d ?? now,
          firstDate: first ?? DateTime(now.year - 10),
          lastDate: last ?? DateTime(now.year + 5, 12, 31),
        );
        if (r != null) onPick(DateTime(r.year, r.month, r.day, 12).millisecondsSinceEpoch);
      },
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(13), border: Border.all(color: AppColors.hairline)),
        child: Row(children: [
          const Icon(LucideIcons.calendar, size: 15, color: AppColors.textTertiary),
          const SizedBox(width: 10),
          Expanded(child: Text(d == null ? placeholder : rvDate(d), style: rvInter(13, c: d == null ? AppColors.textDisabled : AppColors.textPrimary))),
          if (d != null && onClear != null)
            GestureDetector(onTap: onClear, child: const Icon(LucideIcons.x, size: 14, color: AppColors.textTertiary)),
        ]),
      ),
    );
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "12 Jan 2026" — i18n motoru ay adını Arapçaya çevirir.
String rvDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
String rvDateMs(int ms) => ms <= 0 ? '—' : rvDate(DateTime.fromMillisecondsSinceEpoch(ms));

// ───────────────────────── Empty / error / skeleton ─────────────────────────
class RvEmpty extends StatelessWidget {
  const RvEmpty({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    return RvGlass(
      radius: 24,
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [RvC.red.withValues(alpha: 0.30), RvC.red.withValues(alpha: 0.10)]),
            ),
            child: Icon(icon, size: 22, color: RvC.redHi),
          ),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: rvPj(15, c: Colors.white, w: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center, style: rvPj(12, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w400)),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ]),
      ),
    );
  }
}

class RvErrorBox extends StatelessWidget {
  const RvErrorBox({super.key, required this.title, required this.message});
  final String title;
  final String message;
  @override
  Widget build(BuildContext context) {
    return RvGlass(
      radius: 20,
      tint: RvC.down,
      padding: const EdgeInsets.all(18),
      child: SizedBox(
        width: double.infinity,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: rvPj(12.5, c: const Color(0xFFFF8CA2), w: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(message, style: rvPj(11.5, c: const Color(0xFFFF8CA2), w: FontWeight.w400, h: 1.45)),
        ]),
      ),
    );
  }
}

class RvSkeleton extends StatefulWidget {
  const RvSkeleton({super.key, this.rows = 5});
  final int rows;
  @override
  State<RvSkeleton> createState() => _RvSkeletonState();
}

class _RvSkeletonState extends State<RvSkeleton> with SingleTickerProviderStateMixin {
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
      builder: (_, _) {
        final o = 0.03 + 0.045 * Curves.easeInOut.transform(_c.value);
        Widget box(double h, double r) => Container(height: h, decoration: BoxDecoration(color: Colors.white.withValues(alpha: o), borderRadius: BorderRadius.circular(r)));
        return Column(children: [
          box(108, 22),
          const SizedBox(height: 22),
          box(36, 18),
          const SizedBox(height: 18),
          for (var i = 0; i < widget.rows; i++) ...[box(64, 22), const SizedBox(height: 8)],
        ]);
      },
    );
  }
}

// ───────────────────────── KPI card ─────────────────────────
class RvKpiCard extends StatelessWidget {
  const RvKpiCard({
    super.key,
    required this.icon,
    required this.label,
    required this.valueText,
    required this.tint,
    required this.accent,
    required this.sub,
    this.series = const [],
    this.delay = Duration.zero,
    this.hidden = false,
  });
  final IconData icon;
  final String label;
  final String valueText;
  final Color tint;
  final Color accent;
  final String sub;
  final List<double> series;
  final Duration delay;

  /// Hassas finansal veri izni yoksa değer gizlenir.
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 108,
      child: RvGlass(
        radius: 22,
        tint: tint,
        delay: delay,
        child: Stack(children: [
          if (series.length >= 2 && series.any((v) => v > 0) && !hidden)
            Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: AlignmentDirectional.bottomEnd,
                  child: FractionallySizedBox(
                    widthFactor: 0.54,
                    heightFactor: 0.56,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 1400),
                      curve: RvC.ease,
                      builder: (_, t, _) => CustomPaint(painter: RvSparkPainter(values: series, color: accent, t: t)),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [accent.withValues(alpha: 0.32), accent.withValues(alpha: 0.12)]),
                    boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.16), blurRadius: 16, spreadRadius: -2)],
                  ),
                  child: Icon(icon, size: 19, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: rvPj(11, c: Colors.white.withValues(alpha: 0.62), w: FontWeight.w500)),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(hidden ? '••••' : valueText, maxLines: 1, style: rvPj(19, c: Colors.white, w: FontWeight.w700, ls: -0.4)),
                    ),
                    const SizedBox(height: 5),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: rvPj(10.5, c: Colors.white.withValues(alpha: 0.52), w: FontWeight.w400)),
                  ]),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class RvSparkPainter extends CustomPainter {
  const RvSparkPainter({required this.values, required this.color, required this.t});
  final List<double> values;
  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || t <= 0 || values.length < 2) return;
    final v = values;
    final lo = v.reduce(math.min);
    final hi = v.reduce(math.max);
    final span = (hi - lo) == 0 ? 1.0 : (hi - lo);
    final n = v.length;
    final pts = <Offset>[for (var i = 0; i < n; i++) Offset(i / (n - 1) * size.width, size.height * (1 - (0.14 + 0.72 * ((v[i] - lo) / span))))];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < n - 1; i++) {
      final p0 = i > 0 ? pts[i - 1] : pts[i];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i + 2 < n ? pts[i + 2] : p2;
      final c1 = Offset(p1.dx + (p2.dx - p0.dx) / 6, math.min(size.height, math.max(0.0, p1.dy + (p2.dy - p0.dy) / 6)));
      final c2 = Offset(p2.dx - (p3.dx - p1.dx) / 6, math.min(size.height, math.max(0.0, p2.dy - (p3.dy - p1.dy) / 6)));
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * t, size.height));
    canvas.drawPath(fill, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.26), color.withValues(alpha: 0)]).createShader(Offset.zero & size));
    canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..strokeCap = StrokeCap.round..color = color.withValues(alpha: 0.55));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant RvSparkPainter o) => o.t != t || o.color != color || o.values != values;
}

// ───────────────────────── Charts ─────────────────────────
class RvBarDatum {
  const RvBarDatum(this.label, this.a, [this.b = 0]);
  final String label;
  final double a;
  final double b;
}

/// İki serili (ör. tahakkuk / ödenen) dikey çubuk grafik. Veri yoksa boş durum gösterir.
class RvBars extends StatefulWidget {
  const RvBars({super.key, required this.data, required this.aColor, required this.bColor, required this.fmt, this.height = 200, this.emptyText = 'No data in this period.'});
  final List<RvBarDatum> data;
  final Color aColor;
  final Color bColor;
  final String Function(double) fmt;
  final double height;
  final String emptyText;
  @override
  State<RvBars> createState() => _RvBarsState();
}

class _RvBarsState extends State<RvBars> {
  int _hover = -1;
  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final maxV = d.fold<double>(0, (m, e) => math.max(m, math.max(e.a, e.b)));
    if (d.isEmpty || maxV <= 0) {
      return SizedBox(height: widget.height, child: Center(child: Text(widget.emptyText, style: rvInter(12, c: AppColors.textTertiary))));
    }
    return SizedBox(
      height: widget.height,
      child: Column(children: [
        SizedBox(
          height: 18,
          child: AnimatedSwitcher(
            duration: RvC.fast,
            child: _hover < 0
                ? const SizedBox.shrink()
                : Text('${d[_hover].label} · ${widget.fmt(d[_hover].a)} / ${widget.fmt(d[_hover].b)}', key: ValueKey(_hover), style: rvMono(11, c: Colors.white.withValues(alpha: 0.85))),
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < d.length; i++)
              Expanded(
                child: MouseRegion(
                  onEnter: (_) => setState(() => _hover = i),
                  onExit: (_) => setState(() => _hover = -1),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Expanded(
                        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Expanded(child: _bar(d[i].a / maxV, widget.aColor, i)),
                          const SizedBox(width: 2),
                          Expanded(child: _bar(d[i].b / maxV, widget.bColor, i)),
                        ]),
                      ),
                      const SizedBox(height: 6),
                      Text(d[i].label, maxLines: 1, overflow: TextOverflow.clip, style: rvInter(9.5, c: AppColors.textTertiary)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _bar(double f, Color c, int i) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: f.clamp(0.0, 1.0)),
      duration: Duration(milliseconds: 700 + i * 30),
      curve: RvC.ease,
      builder: (_, v, _) => FractionallySizedBox(
        heightFactor: math.max(0.004, v),
        alignment: Alignment.bottomCenter,
        child: AnimatedContainer(
          duration: RvC.fast,
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: _hover == i ? 1 : 0.85), c.withValues(alpha: 0.35)]),
          ),
        ),
      ),
    );
  }
}

class RvShare {
  const RvShare(this.label, this.value, this.color);
  final String label;
  final double value;
  final Color color;
}

/// Yatay oran çubukları (kategori kırılımı).
class RvShareBars extends StatelessWidget {
  const RvShareBars({super.key, required this.items, required this.fmt, this.emptyText = 'No data in this period.', this.max = 8});
  final List<RvShare> items;
  final String Function(double) fmt;
  final String emptyText;
  final int max;
  @override
  Widget build(BuildContext context) {
    final list = items.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = list.fold<double>(0, (s, e) => s + e.value);
    if (list.isEmpty || total <= 0) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Center(child: Text(emptyText, style: rvInter(12, c: AppColors.textTertiary))));
    }
    final shown = list.take(max).toList();
    return Column(children: [
      for (var i = 0; i < shown.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: shown[i].color, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(child: Text(shown[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: rvInter(12, c: AppColors.textPrimary))),
              Text(fmt(shown[i].value), style: rvMono(11.5, c: Colors.white)),
              const SizedBox(width: 8),
              SizedBox(width: 40, child: Text('${(shown[i].value / total * 100).toStringAsFixed(0)}%', textAlign: TextAlign.end, style: rvMono(10.5, c: AppColors.textTertiary))),
            ]),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 6,
                child: Stack(children: [
                  Positioned.fill(child: ColoredBox(color: Colors.white.withValues(alpha: 0.05))),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: shown[i].value / total),
                    duration: Duration(milliseconds: 700 + i * 60),
                    curve: RvC.ease,
                    builder: (_, v, _) => FractionallySizedBox(
                      widthFactor: v.clamp(0.0, 1.0),
                      alignment: AlignmentDirectional.centerStart,
                      child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [shown[i].color.withValues(alpha: 0.55), shown[i].color]))),
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
    ]);
  }
}

/// Onay diyaloğu (silme / iptal / erişimi kapatma). true → onaylandı.
Future<bool> rvConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool danger = true,
  IconData icon = LucideIcons.alertTriangle,
}) async {
  final r = await showRvSheet<bool>(
    context,
    (ctx) => RvDialogShell(
      maxWidth: 440,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RvSheetHeader(icon: icon, title: title, color: danger ? RvC.down : RvC.gold),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 18),
          child: Text(message, style: rvInter(13, c: AppColors.textSecondary, h: 1.5)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
          child: Row(children: [
            Expanded(child: RvBtn(label: 'Cancel', color: AppColors.textSecondary, onTap: () => Navigator.of(ctx).pop(false))),
            const SizedBox(width: 10),
            Expanded(child: RvBtn(label: confirmLabel, filled: true, color: danger ? RvC.red : const Color(0xFFB8923A), onTap: () => Navigator.of(ctx).pop(true))),
          ]),
        ),
      ]),
    ),
  );
  return r == true;
}

/// "Bu bölümü görme izniniz yok" kartı.
class RvNoAccess extends StatelessWidget {
  const RvNoAccess({super.key, this.message = 'Your account does not have permission to view this section. Ask the center owner for access.'});
  final String message;
  @override
  Widget build(BuildContext context) {
    return RvEmpty(icon: LucideIcons.lock, title: 'Access restricted', message: message);
  }
}
