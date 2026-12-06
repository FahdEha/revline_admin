import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../animations/gradient_blobs.dart';
import 'car_stage.dart';

/// Bridge to `window.OtoCar` (see `web/car/car.js`).
@JS('OtoCar')
external JSObject? get _otoCar;

const _viewType = 'oto-car-stage';
bool _factoryRegistered = false;

class CarStageView extends StatefulWidget {
  const CarStageView({super.key, required this.progress, this.reducedMotion = false});

  final double progress;
  final bool reducedMotion;

  @override
  State<CarStageView> createState() => _CarStageViewState();
}

class _CarStageViewState extends State<CarStageView> {
  JSObject? _element;
  Timer? _poll;
  bool _mounted = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (!_factoryRegistered) {
      _factoryRegistered = true;
      ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
        final el = web.document.createElement('div') as web.HTMLDivElement;
        el.id = 'oto-stage-$viewId';
        el.style
          ..width = '100%'
          ..height = '100%'
          ..pointerEvents = 'none';
        _element = el;
        return el;
      });
    }
    _tryMount();
  }

  /// The module may still be compiling when Flutter paints its first frame, so
  /// we poll for the global for a few seconds before falling back gracefully.
  void _tryMount() {
    var attempts = 0;
    _poll = Timer.periodic(const Duration(milliseconds: 120), (timer) {
      attempts++;
      final el = _element;
      final api = _otoCar;
      if (el != null && api != null && mounted) {
        try {
          api.callMethodVarArgs('mount'.toJS, [el]);
          api.callMethodVarArgs('setProgress'.toJS, [widget.progress.toJS]);
          api.callMethodVarArgs('setReduced'.toJS, [widget.reducedMotion.toJS]);
          timer.cancel();
          setState(() => _mounted = true);
          return;
        } catch (_) {
          // fall through to retry
        }
      }
      if (attempts > 60) {
        timer.cancel();
        CarStageDiagnostics.lastMountFailed = true;
        if (mounted) setState(() => _failed = true);
      }
    });
  }

  @override
  void didUpdateWidget(covariant CarStageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final api = _otoCar;
    if (api == null) return;
    if (oldWidget.progress != widget.progress) {
      api.callMethodVarArgs('setProgress'.toJS, [widget.progress.toJS]);
    }
    if (oldWidget.reducedMotion != widget.reducedMotion) {
      api.callMethodVarArgs('setReduced'.toJS, [widget.reducedMotion.toJS]);
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    // Stop the WebGL render loop — otherwise it keeps running (and keeps a GL
    // context alive) after the page that hosts the stage is gone.
    if (_mounted) {
      try {
        _otoCar?.callMethodVarArgs('unmount'.toJS, const <JSAny>[]);
      } catch (_) {
        // The module may already be torn down; nothing to release.
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      // Graceful degradation: ambient light instead of a dead rectangle.
      return const ColoredBox(
        color: Color(0xFF06070A),
        child: Stack(children: [Positioned.fill(child: GradientBlobs(opacity: 0.22))]),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF06070A)),
        const HtmlElementView(viewType: _viewType),
        if (!_mounted)
          const Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 1.2, color: Color(0x55D9A76A)),
            ),
          ),
      ],
    );
  }
}
