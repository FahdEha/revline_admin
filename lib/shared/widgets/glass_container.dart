import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Frosted glass surface.
///
/// [BackdropFilter] is expensive, so it is opt-in ([blur] > 0) and the widget
/// clips to a rounded rect first — an unclipped backdrop blur forces the whole
/// layer tree above it to re-render every frame.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.radius = 18,
    this.blur = 18,
    this.color = const Color(0x0AFFFFFF),
    this.border = AppColors.hairline,
    this.padding,
    this.borderHighlight = true,
  });

  final Widget child;
  final double radius;
  final double blur;
  final Color color;
  final Color border;
  final EdgeInsetsGeometry? padding;
  final bool borderHighlight;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border, width: 1),
        gradient: borderHighlight
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color, color.withValues(alpha: color.a * 0.4)],
              )
            : null,
      ),
      padding: padding,
      child: child,
    );

    if (blur <= 0) {
      return ClipRRect(borderRadius: BorderRadius.circular(radius), child: content);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: content,
      ),
    );
  }
}
