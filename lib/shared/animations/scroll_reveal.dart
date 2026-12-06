import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../core/animations.dart';

/// Reveals its child the first time it enters the viewport.
///
/// Uses [VisibilityDetector] instead of a scroll listener so reveals stay
/// correct no matter which scrollable the content lives in (page, drawer,
/// kanban column). Animations are one-shot by default — re-triggering content
/// on every pass feels cheap.
class ScrollReveal extends StatefulWidget {
  const ScrollReveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = const Offset(0, 26),
    this.index = 0,
    this.distance,
    this.duration = const Duration(milliseconds: 780),
    this.once = true,
    this.threshold = 0.08,
    this.fadeOnly = false,
  });

  final Widget child;
  final Duration delay;
  final Offset offset;

  /// Position in a list — used to stagger the reveal by 55ms per item.
  final int index;

  /// Optional vertical distance, overriding [offset].
  final double? distance;
  final Duration duration;
  final bool once;
  final double threshold;
  final bool fadeOnly;

  @override
  State<ScrollReveal> createState() => _ScrollRevealState();
}

class _ScrollRevealState extends State<ScrollReveal> {
  bool _shown = false;
  late final String _key = 'reveal-${identityHashCode(this)}';

  @override
  Widget build(BuildContext context) {
    final rise = widget.distance == null ? widget.offset : Offset(0, widget.distance!);
    final child = _shown
        ? widget.child
            .animate()
            .fadeIn(duration: widget.duration * 0.7, curve: Motion.out)
            .move(
              begin: widget.fadeOnly ? Offset.zero : rise,
              end: Offset.zero,
              duration: widget.duration,
              curve: Motion.out,
            )
        : Opacity(opacity: 0, child: widget.child);

    return VisibilityDetector(
      key: Key(_key),
      onVisibilityChanged: (info) {
        if (info.visibleFraction >= widget.threshold && (!_shown || !widget.once)) {
          // Stagger by list position: 55ms per item, capped at 440ms so a
          // long grid still finishes revealing in under half a second.
          final stagger = widget.index == 0
              ? Duration.zero
              : Duration(milliseconds: (widget.index * 55).clamp(0, 440));
          Future<void>.delayed(widget.delay + stagger, () {
            if (mounted) setState(() => _shown = true);
          });
        } else if (!widget.once && info.visibleFraction < 0.01 && _shown) {
          setState(() => _shown = false);
        }
      },
      child: child,
    );
  }
}

/// Staggered variant for lists and grids: index-based delay, capped so long
/// lists don't keep the user waiting.
class RevealList extends StatelessWidget {
  const RevealList({
    super.key,
    required this.children,
    this.step = const Duration(milliseconds: 55),
    this.maxDelay = const Duration(milliseconds: 440),
    this.offset = const Offset(0, 18),
  });

  final List<Widget> children;
  final Duration step;
  final Duration maxDelay;
  final Offset offset;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < children.length; i++)
          ScrollReveal(
            delay: step * i > maxDelay ? maxDelay : step * i,
            offset: offset,
            child: children[i],
          ),
      ],
    );
  }
}
