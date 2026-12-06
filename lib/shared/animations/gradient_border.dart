import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// A slowly rotating conic hairline that wraps its child.
///
/// Implemented as a [CustomPainter] over a rounded rect rather than a shader:
/// one path, one sweep gradient, no texture upload per frame. When [active] is
/// false the gradient is static, so idle cards cost nothing.
class GradientBorder extends StatefulWidget {
  const GradientBorder({
    super.key,
    required this.child,
    this.radius = 18,
    this.colors = const [AppColors.aurum, AppColors.plasma, AppColors.aurumSoft, AppColors.aurum],
    this.width = 1.1,
    this.period = const Duration(seconds: 9),
    this.active = true,
    this.opacity = 0.55,
    this.padding,
  });

  final Widget child;
  final double radius;
  final List<Color> colors;
  final double width;
  final Duration period;
  final bool active;
  final double opacity;
  final EdgeInsetsGeometry? padding;

  @override
  State<GradientBorder> createState() => _GradientBorderState();
}

class _GradientBorderState extends State<GradientBorder> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.period);

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant GradientBorder old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.active && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _BorderPainter(_c, widget.radius, widget.colors, widget.width, widget.opacity),
      child: Padding(padding: widget.padding ?? EdgeInsets.zero, child: widget.child),
    );
  }
}

class _BorderPainter extends CustomPainter {
  _BorderPainter(this.animation, this.radius, this.colors, this.width, this.opacity)
      : super(repaint: animation);

  final Animation<double> animation;
  final double radius;
  final List<Color> colors;
  final double width;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect.deflate(width / 2), Radius.circular(radius));
    final t = animation.value * math.pi * 2;

    // Rotate the sweep by translating the gradient's focal point on a circle.
    final focus = Alignment(math.cos(t) * 0.9, math.sin(t) * 0.9);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: colors.map((c) => c.withValues(alpha: opacity)).toList(),
        stops: const [0.0, 0.35, 0.6, 1.0],
        transform: GradientRotation(t),
      ).createShader(rect);

    canvas.drawRRect(rr, paint);

    // A single bright specular dot travelling the border adds the "lit edge".
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width + 1.2
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5)
      ..shader = RadialGradient(
        center: focus,
        radius: 0.35,
        colors: [colors.first.withValues(alpha: 0.75), colors.first.withValues(alpha: 0)],
      ).createShader(rect);
    canvas.drawRRect(rr, glow);
  }

  @override
  bool shouldRepaint(_BorderPainter old) =>
      old.radius != radius || old.colors != colors || old.width != width || old.opacity != opacity;
}
