import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/scheduler.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';

/// The morphing pointer.
///
/// A hairline ring trails the pointer with a soft spring; a small solid dot
/// tracks it exactly so the pointer never feels laggy. Zones across the app
/// register a [CursorMode] and the ring expands into a glass puck carrying a
/// micro-label ("VIEW", "DRAG", "OPEN").
enum CursorMode { idle, view, drag, click, type, hidden }

class CursorIntent extends ChangeNotifier {
  CursorIntent._();
  static final CursorIntent instance = CursorIntent._();

  CursorMode _mode = CursorMode.idle;
  String? _label;
  int _depth = 0;

  CursorMode get mode => _mode;
  String? get label => _label;

  void push(CursorMode mode, [String? label]) {
    _depth++;
    _mode = mode;
    _label = label;
    notifyListeners();
  }

  void pop() {
    _depth = math.max(0, _depth - 1);
    if (_depth == 0) {
      _mode = CursorMode.idle;
      _label = null;
      notifyListeners();
    }
  }
}

/// Wrap any interactive surface so the cursor announces what it does.
class CursorZone extends StatefulWidget {
  const CursorZone({
    super.key,
    required this.child,
    this.mode = CursorMode.view,
    this.label,
  });

  final Widget child;
  final CursorMode mode;
  final String? label;

  @override
  State<CursorZone> createState() => _CursorZoneState();
}

class _CursorZoneState extends State<CursorZone> {
  bool _inside = false;

  @override
  void dispose() {
    if (_inside) CursorIntent.instance.pop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        if (_inside) return;
        _inside = true;
        CursorIntent.instance.push(widget.mode, widget.label);
      },
      onExit: (_) {
        if (!_inside) return;
        _inside = false;
        CursorIntent.instance.pop();
      },
      child: widget.child,
    );
  }
}

/// Root wrapper. Place once, directly above the router.
class PremiumCursor extends StatefulWidget {
  const PremiumCursor({super.key, required this.child});

  final Widget child;

  @override
  State<PremiumCursor> createState() => _PremiumCursorState();
}

class _PremiumCursorState extends State<PremiumCursor> with SingleTickerProviderStateMixin {
  final _pos = ValueNotifier<Offset>(-Offset.infinite);
  Offset _ring = -Offset.infinite;
  double _hover = 0;
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
    CursorIntent.instance.addListener(_onMode);
  }

  @override
  void dispose() {
    CursorIntent.instance.removeListener(_onMode);
    _ticker.dispose();
    _pos.dispose();
    super.dispose();
  }

  /// Cursor zones push/pop from hover callbacks, which are dispatched while the
  /// widget tree is locked. Calling `setState` there throws and aborts the
  /// gesture that triggered the hover, so the rebuild is deferred to the end of
  /// the frame (the painter re-renders on the next tick either way).
  void _onMode() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle || phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    final target = _pos.value;
    if (target == -Offset.infinite) {
      _ticker.stop();
      return;
    }

    if (_ring == -Offset.infinite) {
      _ring = target;
    } else {
      // exponential smoothing keeps the trail frame-rate independent
      final k = 1 - math.exp(-16 * dt);
      _ring = Offset.lerp(_ring, target, k)!;
    }

    final wanted = CursorIntent.instance.mode == CursorMode.idle ? 0.0 : 1.0;
    _hover += (wanted - _hover) * (1 - math.exp(-13 * dt));

    // Park the ticker once the ring has caught up: an always-on ticker keeps
    // rebuilding the root of the app at 60fps while the pointer sits still.
    final settled = (_ring - target).distance < 0.25 && (wanted - _hover).abs() < 0.004;
    if (settled) {
      _ring = target;
      _hover = wanted;
      setState(() {});
      _ticker.stop();
      _last = Duration.zero;
      return;
    }
    setState(() {});
  }

  void _track(Offset position) {
    _pos.value = position;
    if (!_ticker.isTicking) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _pos.value != -Offset.infinite;
    return MouseRegion(
      cursor: SystemMouseCursors.none,
      opaque: false,
      child: Listener(
        onPointerHover: (e) => _track(e.localPosition),
        onPointerMove: (e) {
          // only track real mice — a touch drag shouldn't leave a puck behind
          if (e.kind == PointerDeviceKind.mouse) _track(e.localPosition);
        },
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.mouse) _track(e.localPosition);
        },
        child: Stack(
          children: [
            widget.child,
            if (visible)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _CursorPainter(
                        point: _pos.value,
                        ring: _ring,
                        hover: _hover,
                        mode: CursorIntent.instance.mode,
                        label: CursorIntent.instance.label,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CursorPainter extends CustomPainter {
  _CursorPainter({
    required this.point,
    required this.ring,
    required this.hover,
    required this.mode,
    required this.label,
  });

  final Offset point;
  final Offset ring;
  final double hover;
  final CursorMode mode;
  final String? label;

  @override
  void paint(Canvas canvas, Size size) {
    if (point == -Offset.infinite) return;

    final accent = AppColors.aurum;
    final baseR = 13.0;
    final r = baseR + 13 * hover;

    // trailing ring
    canvas.drawCircle(
      ring,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 + hover * 0.2
        ..color = accent.withValues(alpha: 0.55 - 0.2 * hover),
    );
    if (hover > 0.02) {
      canvas.drawCircle(
        ring,
        r,
        Paint()..color = accent.withValues(alpha: 0.09 * hover),
      );
      canvas.drawCircle(
        ring,
        r * 0.42,
        Paint()..color = Colors.black.withValues(alpha: 0.22 * hover),
      );
      final l = label;
      if (l != null) {
        final tp = TextPainter(
          text: TextSpan(text: l, style: AppTextStyles.eyebrow.copyWith(fontSize: 8, letterSpacing: 1.4)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: r * 2);
        tp.paint(canvas, ring + Offset(-tp.width / 2, -tp.height / 2));
      }
    }

    // precise dot
    canvas.drawCircle(
      point,
      mode == CursorMode.hidden ? 0 : 2.1,
      Paint()..color = AppColors.textPrimary,
    );
  }

  @override
  bool shouldRepaint(_CursorPainter old) =>
      old.point != point ||
      old.ring != ring ||
      old.hover != hover ||
      old.mode != mode ||
      old.label != label;
}
