import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/theme/app_colors.dart';

/// Slow-drifting radial light pools.
///
/// Drawn with blurred radial gradients on a single layer; the blur is applied
/// by [MaskFilter] rather than a [BackdropFilter] so it never forces the parent
/// to re-composite. Three distinct orbit speeds make the field feel organic.
///
/// The drift takes 26 seconds to complete one loop, so it is sampled at ~18fps
/// rather than every frame: a full-screen masked blur at 60fps is one of the
/// most expensive things this app can do, and nobody can see the difference.
class GradientBlobs extends StatefulWidget {
  const GradientBlobs({
    super.key,
    this.colors = const [AppColors.aurum, AppColors.plasma, Color(0xFF2B4A6F)],
    this.opacity = 0.16,
    this.speed = 1,
    this.blur = 90,
  });

  final List<Color> colors;
  final double opacity;
  final double speed;
  final double blur;

  @override
  State<GradientBlobs> createState() => _GradientBlobsState();
}

class _GradientBlobsState extends State<GradientBlobs> with SingleTickerProviderStateMixin {
  static const _loop = Duration(seconds: 26);
  static const _sampleEvery = Duration(milliseconds: 55);

  late final Ticker _ticker;
  final ValueNotifier<double> _phase = ValueNotifier<double>(0);
  Duration _lastSample = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration elapsed) {
    if (elapsed - _lastSample < _sampleEvery) return;
    _lastSample = elapsed;
    _phase.value = (elapsed.inMicroseconds % _loop.inMicroseconds) / _loop.inMicroseconds;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _BlobPainter(_phase, widget.colors, widget.opacity, widget.blur, widget.speed),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.animation, this.colors, this.opacity, this.blur, this.speed)
      : super(repaint: animation);

  final ValueListenable<double> animation;
  final List<Color> colors;
  final double opacity;
  final double blur;
  final double speed;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value * math.pi * 2 * speed;
    final blobPaint = Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

    final specs = [
      (0.24, 0.28, 0.40, 1.0, 0.0),
      (0.78, 0.22, 0.34, 0.8, 2.1),
      (0.58, 0.82, 0.44, 0.9, 4.3),
    ];

    for (var i = 0; i < specs.length; i++) {
      final (cx, cy, r, amp, phase) = specs[i];
      final x = size.width * cx + math.cos(t * 0.6 + phase) * size.width * 0.09 * amp;
      final y = size.height * cy + math.sin(t * 0.45 + phase) * size.height * 0.11 * amp;
      final radius = size.shortestSide * r * (1 + 0.09 * math.sin(t + phase));
      final color = colors[i % colors.length];

      blobPaint.shader = ui.Gradient.radial(
        Offset(x, y),
        radius,
        [color.withValues(alpha: opacity), color.withValues(alpha: 0)],
      );
      canvas.drawCircle(Offset(x, y), radius, blobPaint);
    }
  }

  @override
  bool shouldRepaint(_BlobPainter old) => true;
}
