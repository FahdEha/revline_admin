import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/i18n/i18n.dart';

/// The OtoGaraj mark: a road converging to a vanishing point, cut out of a
/// brushed-metal tile. Drawn rather than shipped as an asset so it stays crisp
/// at every size and can be tinted by the surrounding theme.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32, this.glow = true});

  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.aurumSoft, AppColors.aurum, AppColors.aurumDeep],
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: AppColors.aurum.withValues(alpha: 0.32),
                  blurRadius: size * 0.9,
                  spreadRadius: -size * 0.2,
                ),
              ]
            : null,
      ),
      child: CustomPaint(painter: _MarkPainter()),
    );
  }
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final dark = Paint()
      ..color = const Color(0xFF0A0806)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.075
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.24, h * 0.76)
      ..lineTo(w * 0.42, h * 0.24)
      ..lineTo(w * 0.58, h * 0.24)
      ..lineTo(w * 0.76, h * 0.76);
    canvas.drawPath(path, dark);

    // centre dashes
    final dash = Paint()
      ..color = const Color(0xFF0A0806)
      ..strokeWidth = size.width * 0.055
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final t = 0.34 + i * 0.2;
      canvas.drawLine(
        Offset(w * (0.5 - (t - 0.34) * 0.12), h * t),
        Offset(w * (0.5 - (t - 0.34) * 0.12), h * (t + 0.07)),
        dash,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.compact = false, this.subtitle});

  final bool compact;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'REVLINE',
          style: AppTextStyles.h3.copyWith(
            fontSize: compact ? 12 : 13.5,
            letterSpacing: compact ? 2.6 : 3.2,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 3),
          Text(
            subtitle!.toUpperCase(),
            style: AppTextStyles.monoSmall.copyWith(fontSize: 8, letterSpacing: 1.6, color: AppColors.aurum),
          ),
        ],
      ],
    );
  }
}

/// Thin vertical rule with a gradient — used as a divider in the shell.
class GradientRule extends StatelessWidget {
  const GradientRule({super.key, this.height, this.width = 1, this.colors});

  final double? height;
  final double width;
  final List<Color>? colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors ??
              [
                Colors.transparent,
                Colors.white.withValues(alpha: 0.09),
                Colors.white.withValues(alpha: 0.04),
                Colors.transparent,
              ],
        ),
      ),
    );
  }
}

/// Rotating dashed ring used by the analytics empty/loading states.
class OrbitSpinner extends StatefulWidget {
  const OrbitSpinner({super.key, this.size = 18, this.color = AppColors.aurum});

  final double size;
  final Color color;

  @override
  State<OrbitSpinner> createState() => _OrbitSpinnerState();
}

class _OrbitSpinnerState extends State<OrbitSpinner> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Transform.rotate(
          angle: _c.value * math.pi * 2,
          child: CustomPaint(painter: _OrbitPainter(widget.color)),
        ),
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = color;
    final rect = Offset.zero & size;
    canvas.drawArc(rect.deflate(1), 0, math.pi * 1.1, false, paint);
    canvas.drawArc(rect.deflate(1), math.pi * 1.25, math.pi * 0.35, false, paint..color = color.withValues(alpha: 0.35));
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter old) => old.color != color;
}
