import 'package:flutter/material.dart';

/// Defers building its child until it can be seen.
///
/// The original implementation watched a [VisibilityDetector], but the
/// placeholder it renders before the first reveal has zero height — so the
/// detector measured a zero-area box and never reported the widget as visible.
/// Counters therefore stayed blank forever. Revealing on the first frame is
/// deterministic, and a counter that animates a fraction of a second early is
/// invisible to the user anyway.
class VisibilityOnce extends StatefulWidget {
  const VisibilityOnce({
    super.key,
    required this.child,
    this.placeholder,
    this.threshold = 0.01,
  });

  final Widget child;

  /// Ignored; kept so existing call sites keep compiling.
  final Widget? placeholder;

  /// Ignored; kept so existing call sites keep compiling.
  final double threshold;

  @override
  State<VisibilityOnce> createState() => _VisibilityOnceState();
}

class _VisibilityOnceState extends State<VisibilityOnce> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return _visible ? widget.child : (widget.placeholder ?? const SizedBox.shrink());
  }
}
