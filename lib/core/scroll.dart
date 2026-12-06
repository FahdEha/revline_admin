import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Scroll behaviour for the whole product.
///
/// Web defaults are tuned for documents, not products: they allow bounce on
/// some platforms, ignore mouse dragging and leave the wheel feeling steppy.
/// This clamps the physics, enables drag-to-scroll with a mouse (so the
/// "grab and throw" feel from Dribbble demos actually works) and hides the
/// overscroll glow that would otherwise bleed the accent colour.
class PremiumScrollBehavior extends MaterialScrollBehavior {
  const PremiumScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics(parent: _DampedPhysics());
  }

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;
}

/// Slightly heavier than stock: reduces the post-fling "coast" so long pages
/// settle quickly instead of drifting.
class _DampedPhysics extends ScrollPhysics {
  const _DampedPhysics({super.parent});

  @override
  _DampedPhysics applyTo(ScrollPhysics? ancestor) => _DampedPhysics(parent: buildParent(ancestor));

  @override
  double get minFlingVelocity => 60;

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    return super.createBallisticSimulation(position, velocity * 0.92);
  }
}

/// Wheel interpolation for the landing page.
///
/// Flutter applies raw wheel deltas, which on a 120Hz trackpad reads as a
/// series of steps. This accumulates the delta and eases the controller toward
/// the target every frame — the closest native equivalent to Lenis.
class SmoothWheelScroll extends StatefulWidget {
  const SmoothWheelScroll({
    super.key,
    required this.controller,
    required this.child,
    this.strength = 0.11,
    this.enabled = true,
  });

  final ScrollController controller;
  final Widget child;

  /// 0..1 — how quickly the view catches up with the wheel target.
  final double strength;
  final bool enabled;

  @override
  State<SmoothWheelScroll> createState() => _SmoothWheelScrollState();
}

class _SmoothWheelScrollState extends State<SmoothWheelScroll> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  double? _target;
  double _last = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final c = widget.controller;
    if (!c.hasClients || _target == null) {
      _ticker.stop();
      return;
    }
    final now = elapsed.inMicroseconds / 1e6;
    final dt = _last == 0 ? 1 / 60 : (now - _last).clamp(0.001, 0.05);
    _last = now;

    final current = c.offset;
    final delta = _target! - current;
    final position = c.position;
    final target = _target!.clamp(position.minScrollExtent, position.maxScrollExtent);

    if (delta.abs() < 0.4) {
      c.jumpTo(target);
      _target = null;
      _ticker.stop();
      return;
    }
    // frame-rate independent exponential ease
    final step = delta * (1 - math.exp(-widget.strength * 60 * dt));
    c.jumpTo((current + step).clamp(position.minScrollExtent, position.maxScrollExtent));
  }

  void _onSignal(PointerSignalEvent event) {
    if (!widget.enabled || event is! PointerScrollEvent || !widget.controller.hasClients) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scroll = (e as PointerScrollEvent).scrollDelta.dy;
      final base = _target ?? widget.controller.offset;
      final position = widget.controller.position;
      _target = (base + scroll * 1.15).clamp(position.minScrollExtent, position.maxScrollExtent);
      _last = 0;
      if (!_ticker.isTicking) _ticker.start();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(onPointerSignal: _onSignal, child: widget.child);
  }
}
