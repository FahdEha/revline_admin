import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import '../../core/i18n/i18n.dart';

/// Decodes a string out of random glyphs.
///
/// Each character resolves at a different tick, producing the "telemetry lock"
/// effect used on page titles. Runs once on mount; [trigger] replays it when
/// the value changes.
class ScrambleText extends StatefulWidget {
  const ScrambleText(
    this.text, {
    super.key,
    this.style,
    this.trigger,
    this.duration = const Duration(milliseconds: 900),
    this.characters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/\\-+',
    this.maxLines,
  });

  final String text;
  final TextStyle? style;
  final Object? trigger;
  final Duration duration;
  final String characters;
  final int? maxLines;

  @override
  State<ScrambleText> createState() => _ScrambleTextState();
}

class _ScrambleTextState extends State<ScrambleText> {
  static const _tick = Duration(milliseconds: 26);
  final _rand = math.Random();
  late String _display;
  Timer? _timer;
  int _frame = 0;

  @override
  void initState() {
    super.initState();
    _display = widget.text;
    _start();
  }

  @override
  void didUpdateWidget(covariant ScrambleText old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger || old.text != widget.text) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    _timer?.cancel();
    final total = widget.duration.inMilliseconds ~/ _tick.inMilliseconds;
    _frame = 0;
    final chars = widget.text.split('');
    _timer = Timer.periodic(_tick, (t) {
      _frame++;
      final progress = _frame / total;
      final out = <String>[];
      for (var i = 0; i < chars.length; i++) {
        final threshold = (i / math.max(1, chars.length)) * 0.55 + 0.15;
        if (chars[i] == ' ') {
          out.add(' ');
        } else if (progress > threshold + 0.35) {
          out.add(chars[i]);
        } else {
          out.add(widget.characters[_rand.nextInt(widget.characters.length)]);
        }
      }
      if (!mounted) return;
      setState(() => _display = out.join());
      if (_frame >= total) {
        t.cancel();
        setState(() => _display = widget.text);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Text(_display, style: widget.style, maxLines: widget.maxLines, overflow: TextOverflow.ellipsis);
  }
}
