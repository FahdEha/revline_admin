import 'package:flutter/material.dart' hide Text;
import 'package:intl/intl.dart';

import '../../core/animations.dart';
import '../widgets/visibility_once.dart';
import '../../core/i18n/i18n.dart';

/// Counts up to [value] with an ease-out, once, when it scrolls into view.
///
/// Formatting is delegated so EGP, percentages, counts and durations all share
/// one implementation. `compact` renders 1.2M / 84.5K for tight KPI cards.
class AnimatedCounter extends StatelessWidget {
  const AnimatedCounter({
    super.key,
    required this.value,
    this.style,
    this.duration = const Duration(milliseconds: 1250),
    this.prefix = '',
    this.suffix = '',
    this.decimals = 0,
    this.compact = false,
    this.currency,
    this.align = TextAlign.start,
  });

  final num value;
  final TextStyle? style;
  final Duration duration;
  final String prefix;
  final String suffix;
  final int decimals;
  final bool compact;

  /// When set (e.g. "EGP") the number is rendered with that unit prefix.
  final String? currency;
  final TextAlign align;

  String _format(double v) {
    if (compact && v.abs() >= 1000) {
      final units = [
        (1e9, 'B'),
        (1e6, 'M'),
        (1e3, 'K'),
      ];
      for (final (div, sym) in units) {
        if (v.abs() >= div) {
          final n = v / div;
          return '${n.toStringAsFixed(n.abs() >= 100 ? 0 : 1)}$sym';
        }
      }
    }
    final f = NumberFormat.decimalPatternDigits(locale: 'en', decimalDigits: decimals);
    return f.format(v);
  }

  @override
  Widget build(BuildContext context) {
    return VisibilityOnce(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.toDouble()),
        duration: duration,
        curve: Motion.out,
        builder: (context, v, _) {
          final text = '${currency != null ? '$currency ' : ''}$prefix${_format(v)}$suffix';
          return Text(text, style: style, textAlign: align);
        },
      ),
    );
  }
}
