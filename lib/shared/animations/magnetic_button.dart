import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/animations.dart';
import 'custom_cursor.dart';

/// Magnetic pull.
///
/// The child is translated toward the pointer by up to [strength] pixels —
/// small enough to feel like gravity rather than a bug. On exit it springs
/// back through [Motion.spring].
class Magnetic extends StatefulWidget {
  const Magnetic({
    super.key,
    required this.child,
    this.strength = 7,
    this.scaleOnHover = 1.015,
    this.cursorMode = CursorMode.click,
    this.cursorLabel,
  });

  final Widget child;
  final double strength;
  final double scaleOnHover;
  final CursorMode cursorMode;
  final String? cursorLabel;

  @override
  State<Magnetic> createState() => _MagneticState();
}

class _MagneticState extends State<Magnetic> {
  Offset _offset = Offset.zero;
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() {
        _hovering = false;
        _offset = Offset.zero;
      }),
      onHover: (event) {
        final box = context.findRenderObject() as RenderBox?;
        if (box == null) return;
        final center = box.size.center(Offset.zero);
        final delta = event.localPosition - center;
        final len = delta.distance;
        if (len < 1) return;
        final pull = math.min(len, box.size.shortestSide * 0.9) / len;
        setState(() {
          _offset = delta * (widget.strength / 100) * pull;
        });
      },
      child: CursorZone(
        mode: widget.cursorMode,
        label: widget.cursorLabel,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 420),
          curve: Motion.spring,
          transform: Matrix4.identity()
            ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
            ..scaleByDouble(_hovering ? widget.scaleOnHover : 1, _hovering ? widget.scaleOnHover : 1, 1, 1),
          child: widget.child,
        ),
      ),
    );
  }
}
