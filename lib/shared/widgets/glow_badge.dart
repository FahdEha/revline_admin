import 'package:flutter/material.dart' hide Text;

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/i18n/i18n.dart';

/// Compact status chip: tinted glass, hairline, optional pulsing dot.
class GlowBadge extends StatelessWidget {
  const GlowBadge({
    super.key,
    required this.label,
    this.tone = StatusTone.neutral,
    this.pulse = false,
    this.icon,
    this.dense = false,
  });

  final String label;
  final StatusTone tone;
  final bool pulse;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = tone.color;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 7 : 9, vertical: dense ? 3 : 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: c.withValues(alpha: 0.26)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse) ...[
            PulsingDot(color: c, size: dense ? 5 : 6),
            const SizedBox(width: 6),
          ] else if (icon != null) ...[
            Icon(icon, size: dense ? 10 : 11, color: c),
            const SizedBox(width: 5),
          ],
          Text(
            label.toUpperCase(),
            style: AppTextStyles.monoSmall.copyWith(
              color: c,
              fontSize: dense ? 8.5 : 9.5,
              letterSpacing: 0.9,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// A dot with a breathing halo — the universal "this is live" signal.
class PulsingDot extends StatefulWidget {
  const PulsingDot({super.key, this.color = AppColors.jade, this.size = 7, this.duration = const Duration(milliseconds: 1800)});

  final Color color;
  final double size;
  final Duration duration;

  @override
  State<PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<PulsingDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration)..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size * 2.6,
      height: widget.size * 2.6,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_c.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: widget.size * (1 + t * 1.5),
                height: widget.size * (1 + t * 1.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.30 * (1 - t)),
                ),
              ),
              Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                  boxShadow: [
                    BoxShadow(color: widget.color.withValues(alpha: 0.7), blurRadius: 8, spreadRadius: 1),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Thin animated meter used for trial days, quota usage and progress.
class MeterBar extends StatelessWidget {
  const MeterBar({
    super.key,
    required this.value,
    this.color = AppColors.aurum,
    this.height = 6,
    this.background = AppColors.hairline,
    this.glow = true,
    this.animate = true,
  });

  final double value;
  final Color color;
  final double height;
  final Color background;
  final bool glow;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final v = value.clamp(0.0, 1.0);
    final bar = Container(
      height: height,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: v == 0 ? 0.0001 : v,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: LinearGradient(colors: [color.withValues(alpha: 0.75), color]),
              boxShadow: glow
                  ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 12, spreadRadius: -1)]
                  : null,
            ),
          ),
        ),
      ),
    );

    if (!animate) return bar;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: v),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => Container(
        height: height,
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(99)),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: t == 0 ? 0.0001 : t,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: LinearGradient(colors: [color.withValues(alpha: 0.75), color]),
                boxShadow: glow ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 12, spreadRadius: -1)] : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
