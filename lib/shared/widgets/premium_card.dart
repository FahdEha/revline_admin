import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/animations.dart';
import '../../core/theme/app_colors.dart';
import '../animations/custom_cursor.dart';

/// The base panel of the product.
///
/// A card is never a flat rectangle: it has a vertical fill gradient, a top
/// light catch, a hairline border, an optional pointer spotlight and — when
/// [tilt] is enabled — a perspective rotation that tops out at 4°, which is
/// just enough to imply depth without turning into a toy.
class PremiumCard extends StatefulWidget {
  const PremiumCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 18,
    this.onTap,
    this.tilt = false,
    this.spotlight = true,
    this.borderColor = AppColors.hairline,
    this.glow,
    this.cursorMode = CursorMode.view,
    this.cursorLabel,
    this.background,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final bool tilt;
  final bool spotlight;
  final Color borderColor;

  /// Optional accent colour bleeding from the top-left corner.
  final Color? glow;
  final CursorMode cursorMode;
  final String? cursorLabel;
  final Gradient? background;

  @override
  State<PremiumCard> createState() => _PremiumCardState();
}

class _PremiumCardState extends State<PremiumCard> {
  Offset _pointer = const Offset(0.5, 0);
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final glow = widget.glow ?? AppColors.aurum;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _pointer = const Offset(0.5, 0);
      }),
      onHover: (e) {
        final box = context.findRenderObject() as RenderBox?;
        if (box == null || box.size.width == 0) return;
        setState(() => _pointer = Offset(
              (e.localPosition.dx / box.size.width).clamp(0.0, 1.0),
              (e.localPosition.dy / box.size.height).clamp(0.0, 1.0),
            ));
      },
      child: CursorZone(
        mode: widget.onTap != null ? widget.cursorMode : CursorMode.idle,
        label: widget.cursorLabel,
        child: AnimatedContainer(
          duration: Motion.normal,
          curve: Motion.out,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateX(widget.tilt ? (_pointer.dy - 0.5) * -0.07 : 0)
            ..rotateY(widget.tilt ? (_pointer.dx - 0.5) * 0.09 : 0),
          transformAlignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: widget.background ??
                const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF11151C), Color(0xFF0A0C11)],
                ),
            border: Border.all(
              color: _hover ? widget.borderColor.withValues(alpha: 0.22) : widget.borderColor,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: _hover ? 0.45 : 0.28),
                blurRadius: _hover ? 34 : 20,
                offset: Offset(0, _hover ? 16 : 8),
              ),
              if (widget.glow != null)
                BoxShadow(color: glow.withValues(alpha: _hover ? 0.10 : 0.05), blurRadius: 48, spreadRadius: -8),
            ],
          ),
          child: Stack(
            children: [
              // top light catch
              Positioned(
                top: 0,
                left: widget.radius,
                right: widget.radius,
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [
                      Colors.white.withValues(alpha: 0),
                      Colors.white.withValues(alpha: _hover ? 0.20 : 0.11),
                      Colors.white.withValues(alpha: 0),
                    ]),
                  ),
                ),
              ),
              if (widget.spotlight)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(widget.radius),
                      child: AnimatedOpacity(
                        duration: Motion.normal,
                        opacity: _hover ? 1 : 0,
                        child: CustomPaint(
                          painter: _SpotlightPainter(_pointer, glow),
                        ),
                      ),
                    ),
                  ),
                ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: widget.onTap,
                  borderRadius: BorderRadius.circular(widget.radius),
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  hoverColor: Colors.transparent,
                  child: Padding(padding: widget.padding, child: widget.child),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter(this.pointer, this.color);
  final Offset pointer;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(pointer.dx * size.width, pointer.dy * size.height);
    final radius = math.max(size.width, size.height) * 0.62;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color.withValues(alpha: 0.10), color.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) => old.pointer != pointer || old.color != color;
}
