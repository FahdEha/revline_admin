import 'package:flutter/widgets.dart';

import 'car_stage_stub.dart' if (dart.library.js_interop) 'car_stage_web.dart' as impl;

/// The live 3D showroom.
///
/// The scene itself is a module (`web/car/car.js`) rendering into a real DOM
/// canvas via [HtmlElementView]; Flutter only feeds it a normalised scroll
/// progress value. That keeps the render loop at full frame rate independently
/// of Flutter's raster thread — the difference between a "3D widget" and a
/// showroom.
///
/// On non-web targets this resolves to a static poster so the project still
/// compiles everywhere.
class CarStage extends StatelessWidget {
  const CarStage({
    super.key,
    required this.progress,
    this.reducedMotion = false,
  });

  /// 0..1 — drives explosion, orbit and camera dive.
  final double progress;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    return impl.CarStageView(progress: progress, reducedMotion: reducedMotion);
  }
}

/// Diagnostic flag surfaced to the UI so a failed WebGL context can show a
/// graceful fallback instead of an empty black rectangle.
abstract final class CarStageDiagnostics {
  static bool lastMountFailed = false;
}
