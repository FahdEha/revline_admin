import 'package:flutter/material.dart' hide Text;
import 'package:flutter_animate/flutter_animate.dart';

import '../../core/animations.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/i18n/i18n.dart';

/// Headline reveal.
///
/// Splits a string into lines (on `\n`), then into words and characters. Each
/// word is one [Row] so a word can never break in half, and lines are stacked
/// in a [Column] so an authored line break survives the reveal. Word spacing
/// is explicit rather than a literal space glyph, which keeps the rhythm
/// identical before, during and after the animation.
class SplitText extends StatelessWidget {
  const SplitText(
    this.text, {
    super.key,
    this.style,
    this.perCharacter = true,
    this.playing = true,
    this.delay = Duration.zero,
    this.step = const Duration(milliseconds: 16),
    this.beginOffset = const Offset(0, 0.55),
    this.textAlign = TextAlign.start,
    this.maxLines,
  });

  final String text;
  final TextStyle? style;
  final bool perCharacter;
  final bool playing;
  final Duration delay;
  final Duration step;
  final Offset beginOffset;
  final TextAlign textAlign;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final s = style ?? AppTextStyles.display;
    final fontSize = s.fontSize ?? 16;
    final wordGap = fontSize * 0.24;
    final lines = text.split('\n').map(_words).toList();
    final crossAxis = switch (textAlign) {
      TextAlign.center => CrossAxisAlignment.center,
      TextAlign.end || TextAlign.end => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.start,
    };

    // Character offsets are precomputed so the stagger runs continuously from
    // the first glyph of the first line to the last glyph of the last one.
    var running = 0;
    final starts = <List<int>>[];
    for (final line in lines) {
      final lineStarts = <int>[];
      for (final word in line) {
        lineStarts.add(running);
        running += word.length;
      }
      starts.add(lineStarts);
    }

    return Semantics(
      label: text,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: crossAxis,
        children: [
          for (var l = 0; l < lines.length; l++)
            Wrap(
              alignment: textAlign == TextAlign.center ? WrapAlignment.center : WrapAlignment.start,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: fontSize * 0.04,
              children: [
                for (var w = 0; w < lines[l].length; w++)
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: w == lines[l].length - 1 ? 0 : wordGap),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: _units(lines[l][w], starts[l][w], s),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  List<String> _words(String line) => line.split(' ').where((e) => e.isNotEmpty).toList();

  List<Widget> _units(String word, int startIndex, TextStyle s) {
    if (!perCharacter) return [_unit(word, startIndex, s)];
    return [
      for (var c = 0; c < word.length; c++) _unit(word[c], startIndex + c, s),
    ];
  }

  Widget _unit(String char, int i, TextStyle s) {
    final child = Text(char, style: s, maxLines: 1, softWrap: false);
    if (!playing) return child;
    return child
        .animate(delay: delay + step * i)
        .fadeIn(duration: const Duration(milliseconds: 520), curve: Motion.out)
        .slideY(begin: beginOffset.dy, end: 0, duration: const Duration(milliseconds: 640), curve: Motion.out)
        .blur(begin: const Offset(0, 2.5), end: Offset.zero, duration: const Duration(milliseconds: 520));
  }
}
