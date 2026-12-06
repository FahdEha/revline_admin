import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A breath of 35mm grain over the entire app.
///
/// The noise field is generated once (a few thousand normalised points) and
/// re-projected every few frames — cheaper than regenerating a texture and
/// visually indistinguishable from true per-frame noise at 2% opacity.
class FilmGrainOverlay extends StatefulWidget {
  const FilmGrainOverlay({
    super.key,
    this.opacity = 0.035,
    this.fps = 12,
    this.density = 3000,
  });

  final double opacity;
  final int fps;
  final int density;

  @override
  State<FilmGrainOverlay> createState() => _FilmGrainOverlayState();
}

class _FilmGrainOverlayState extends State<FilmGrainOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 1000 ~/ widget.fps),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _GrainPainter(_c, widget.opacity, widget.density),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _GrainPainter extends CustomPainter {
  _GrainPainter(this.animation, this.opacity, this.density) : super(repaint: animation);

  final Animation<double> animation;
  final double opacity;
  final int density;

  static List<Offset>? _points;
  static List<double>? _sizes;

  void _seed() {
    if (_points != null) return;
    final r = math.Random(7);
    _points = List.generate(density, (_) => Offset(r.nextDouble(), r.nextDouble()));
    _sizes = List.generate(density, (_) => r.nextDouble() * 1.5 + 0.4);
  }

  @override
  void paint(Canvas canvas, Size size) {
    _seed();
    final points = _points!;
    final sizes = _sizes!;
    final step = (animation.value * 37).floor();

    final white = Paint()..color = Colors.white.withValues(alpha: opacity);
    final black = Paint()..color = Colors.black.withValues(alpha: opacity * 1.6);

    // Two passes (light and dark specks) give the grain contrast instead of haze.
    for (var i = 0; i < points.length; i++) {
      final jitter = ((i * 31 + step * 17) % 100) / 100;
      final p = Offset(points[i].dx * size.width, points[i].dy * size.height);
      final p2 = Offset((p.dx + jitter * 4) % size.width, (p.dy + jitter * 3) % size.height);
      canvas.drawRect(
        Rect.fromLTWH(p2.dx, p2.dy, sizes[i], sizes[i]),
        i.isEven ? white : black,
      );
    }
  }

  @override
  bool shouldRepaint(_GrainPainter old) => true;
}
