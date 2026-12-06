import 'package:flutter/material.dart';

import '../animations/gradient_blobs.dart';

/// Non-web fallback: an ambient poster in place of the WebGL showroom.
class CarStageView extends StatelessWidget {
  const CarStageView({super.key, required this.progress, this.reducedMotion = false});

  final double progress;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFF06070A),
      child: Stack(
        fit: StackFit.expand,
        children: [GradientBlobs(opacity: 0.25)],
      ),
    );
  }
}
