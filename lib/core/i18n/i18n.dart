import 'package:flutter/material.dart' as m;
import 'package:flutter/widgets.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:shared_preferences/shared_preferences.dart';

import 'ar_dictionary.dart';

/// ─────────────────────────────────────────────────────────────────────────
///  Revline bilingual (English / Arabic) engine
///
///  * The selected language is persisted with SharedPreferences.
///  * UI strings stay English in the source code; they are translated at
///    render time (see [Text] below and [tr]) using `ar_dictionary.dart`.
///    Data coming from the backend is never touched – only strings that
///    exactly match a dictionary entry / template are translated.
///  * RTL is handled by the framework: `MaterialApp.locale` is switched to
///    `ar`, which flips `Directionality` for the whole tree.
/// ─────────────────────────────────────────────────────────────────────────
abstract final class I18n {
  static const String _prefsKey = 'revline_language';

  static String _code = 'en';
  static bool _loaded = false;

  static final Map<String, String> _cache = <String, String>{};
  static List<_Pattern>? _patterns;
  static Map<String, String>? _lowerIndex;

  static bool get loaded => _loaded;
  static String get code => _code;
  static bool get isArabic => _code == 'ar';
  static Locale get locale => Locale(_code);

  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ar'),
  ];

  /// Loads the persisted language. Call once before `runApp`.
  static Future<void> init() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey);
      if (saved == 'ar' || saved == 'en') _code = saved!;
    } catch (_) {
      // Storage unavailable → stay on English.
    }
    try {
      await initializeDateFormatting('en_US');
      await initializeDateFormatting('ar_AE');
    } catch (_) {}
    _applyIntl();
    _loaded = true;
  }

  static void _applyIntl() {
    // ar_AE keeps Latin digits (0-9), which matches the rest of the UI.
    Intl.defaultLocale = _code == 'ar' ? 'ar_AE' : 'en_US';
  }

  /// Switches the active language (in memory) and persists it.
  static Future<void> apply(String code) async {
    if (code != 'ar' && code != 'en') return;
    _code = code;
    _cache.clear();
    _applyIntl();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, code);
    } catch (_) {}
  }

  // ───────────────────────────── translation ─────────────────────────────

  static String translate(String s) {
    if (_code != 'ar' || s.isEmpty) return s;
    final cached = _cache[s];
    if (cached != null) return cached;
    final out = _translate(s, 0);
    if (_cache.length > 6000) _cache.clear();
    _cache[s] = out;
    return out;
  }

  static String _translate(String s, int depth) {
    if (depth > 3) return s;

    // 1) exact
    final exact = kArExact[s];
    if (exact != null) return exact;

    // 2) surrounding whitespace preserved ("Trial ends in ")
    final trimmed = s.trim();
    if (trimmed.isEmpty) return s;
    if (trimmed.length != s.length) {
      final lead = s.substring(0, s.indexOf(trimmed));
      final trail = s.substring(lead.length + trimmed.length);
      final t = _translate(trimmed, depth + 1);
      return t == trimmed ? s : '$lead$t$trail';
    }

    // 3) case-insensitive (UPPERCASE labels, Title Case vs sentence case)
    final lowerIndex = _lowerIndex ??= () {
      final map = <String, String>{};
      kArExact.forEach((k, v) => map.putIfAbsent(k.toLowerCase(), () => v));
      return map;
    }();
    final ci = lowerIndex[s.toLowerCase()];
    if (ci != null) return ci;

    // 4) trailing punctuation variants ("Name:", "Loading…")
    final tail = RegExp(r'(\s*(?:\.\.\.|…|:|\.|!|\?|،))$').firstMatch(s);
    if (tail != null && tail.start > 0) {
      final core = s.substring(0, tail.start);
      final t = _translate(core, depth + 1);
      if (t != core) {
        final p = tail.group(1)!
            .replaceAll('?', '؟')
            .replaceAll('...', '…');
        return '$t$p';
      }
    }

    // 5) templates with interpolated values ("Add vehicle to {0}")
    final patterns = _patterns ??= _compilePatterns();
    for (final p in patterns) {
      final match = p.regex.firstMatch(s);
      if (match == null) continue;
      var result = p.template;
      for (var i = 1; i <= match.groupCount; i++) {
        final raw = match.group(i) ?? '';
        final value = RegExp(r'^[\d\s.,:%+\-/$€£¥]*$').hasMatch(raw)
            ? raw
            : _translate(raw, depth + 1);
        result = result.replaceAll('{${i - 1}}', value);
      }
      return _fixDates(result);
    }

    // 6) dates / times (e.g. "12 Jan 2026", "3:30 PM")
    return _fixDates(s);
  }

  static List<_Pattern> _compilePatterns() {
    final out = <_Pattern>[];
    final ph = RegExp(r'\{(\d+)\}');
    kArPatterns.forEach((key, template) {
      final buf = StringBuffer('^');
      var last = 0;
      var literal = 0;
      for (final mt in ph.allMatches(key)) {
        final seg = key.substring(last, mt.start);
        literal += seg.length;
        buf.write(RegExp.escape(seg));
        buf.write('(.+?)');
        last = mt.end;
      }
      final seg = key.substring(last);
      literal += seg.length;
      buf.write(RegExp.escape(seg));
      buf.write(r'$');
      try {
        out.add(_Pattern(RegExp(buf.toString(), dotAll: true), template, literal));
      } catch (_) {}
    });
    out.sort((a, b) => b.literal.compareTo(a.literal));
    return out;
  }

  static const Map<String, String> _months = <String, String>{
    'January': 'يناير', 'February': 'فبراير', 'March': 'مارس',
    'April': 'أبريل', 'May': 'مايو', 'June': 'يونيو', 'July': 'يوليو',
    'August': 'أغسطس', 'September': 'سبتمبر', 'October': 'أكتوبر',
    'November': 'نوفمبر', 'December': 'ديسمبر',
    'Jan': 'يناير', 'Feb': 'فبراير', 'Mar': 'مارس', 'Apr': 'أبريل',
    'Jun': 'يونيو', 'Jul': 'يوليو', 'Aug': 'أغسطس', 'Sep': 'سبتمبر',
    'Sept': 'سبتمبر', 'Oct': 'أكتوبر', 'Nov': 'نوفمبر', 'Dec': 'ديسمبر',
  };

  static const Map<String, String> _days = <String, String>{
    'Monday': 'الاثنين', 'Tuesday': 'الثلاثاء', 'Wednesday': 'الأربعاء',
    'Thursday': 'الخميس', 'Friday': 'الجمعة', 'Saturday': 'السبت',
    'Sunday': 'الأحد',
    'Mon': 'الاثنين', 'Tue': 'الثلاثاء', 'Wed': 'الأربعاء',
    'Thu': 'الخميس', 'Fri': 'الجمعة', 'Sat': 'السبت', 'Sun': 'الأحد',
  };

  static final RegExp _monthRe = RegExp(
      r'\b(January|February|March|April|May|June|July|August|September|October|November|December|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sept|Sep|Oct|Nov|Dec)\b');
  static final RegExp _dayRe = RegExp(
      r'\b(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday|Mon|Tue|Wed|Thu|Fri|Sat|Sun)\b');
  static final RegExp _ampmRe = RegExp(r'(\d)\s?(AM|PM|am|pm)\b');
  static final RegExp _digit = RegExp(r'\d');

  static String _fixDates(String s) {
    if (!_digit.hasMatch(s)) return s;
    var out = s;
    if (_ampmRe.hasMatch(out)) {
      out = out.replaceAllMapped(
        _ampmRe,
        (mt) => '${mt.group(1)} ${mt.group(2)!.toUpperCase() == 'AM' ? 'ص' : 'م'}',
      );
    }
    // Month / weekday names are only swapped next to a number, so ordinary
    // words ("May", "Sat") in sentences without digits are never touched.
    out = out.replaceAllMapped(_monthRe, (mt) => _months[mt.group(1)] ?? mt.group(0)!);
    out = out.replaceAllMapped(_dayRe, (mt) => _days[mt.group(1)] ?? mt.group(0)!);
    return out;
  }
}

class _Pattern {
  const _Pattern(this.regex, this.template, this.literal);
  final RegExp regex;
  final String template;
  final int literal;
}

/// Translates [s] when Arabic is active. Preserves nullability, so it can wrap
/// both `String` and `String?` values (hints, tooltips, labels …).
T tr<T extends String?>(T s) {
  if (s == null) return s;
  if (!I18n.isArabic) return s;
  return I18n.translate(s) as T;
}

final RegExp _arabicChars = RegExp(r'[\u0600-\u06FF]');

/// Drop-in replacement for Flutter's `Text` that translates at render time.
/// All files import `package:flutter/material.dart hide Text` plus this
/// library, so every existing `Text(...)` (const or not) keeps working.
class Text extends StatelessWidget {
  const Text(
    String this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.semanticsIdentifier,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : textSpan = null;

  const Text.rich(
    InlineSpan this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.semanticsIdentifier,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : data = null;

  final String? data;
  final InlineSpan? textSpan;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final String? semanticsIdentifier;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final Color? selectionColor;

  static InlineSpan _span(InlineSpan s) {
    if (s is TextSpan) {
      return TextSpan(
        text: s.text == null ? null : I18n.translate(s.text!),
        children: s.children?.map(_span).toList(),
        style: s.style,
        recognizer: s.recognizer,
        mouseCursor: s.mouseCursor,
        onEnter: s.onEnter,
        onExit: s.onExit,
        semanticsLabel: s.semanticsLabel,
        locale: s.locale,
        spellOut: s.spellOut,
      );
    }
    return s;
  }

  @override
  Widget build(BuildContext context) {
    // Subscribing to the locale makes every Text rebuild on language change.
    Localizations.maybeLocaleOf(context);

    if (!I18n.isArabic) {
      if (textSpan != null) {
        return m.Text.rich(
          textSpan!,
          style: style,
          strutStyle: strutStyle,
          textAlign: textAlign,
          textDirection: textDirection,
          locale: locale,
          softWrap: softWrap,
          overflow: overflow,
          textScaler: textScaler,
          maxLines: maxLines,
          semanticsLabel: semanticsLabel,
          semanticsIdentifier: semanticsIdentifier,
          textWidthBasis: textWidthBasis,
          textHeightBehavior: textHeightBehavior,
          selectionColor: selectionColor,
        );
      }
      return m.Text(
        data!,
        style: style,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler,
        maxLines: maxLines,
        semanticsLabel: semanticsLabel,
        semanticsIdentifier: semanticsIdentifier,
        textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior,
        selectionColor: selectionColor,
      );
    }

    if (textSpan != null) {
      return m.Text.rich(
        _span(textSpan!),
        style: _arabicStyle(style),
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler,
        maxLines: maxLines,
        semanticsLabel: semanticsLabel,
        semanticsIdentifier: semanticsIdentifier,
        textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior,
        selectionColor: selectionColor,
      );
    }

    final translated = I18n.translate(data!);
    final hasArabic = _arabicChars.hasMatch(translated);
    return m.Text(
      translated,
      style: hasArabic ? _arabicStyle(style) : style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel == null ? null : I18n.translate(semanticsLabel!),
      semanticsIdentifier: semanticsIdentifier,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }

  /// Arabic script needs an Arabic-capable face and must never be letter-spaced
  /// (tracking breaks the cursive joins).
  static TextStyle _arabicStyle(TextStyle? base) {
    final styled = GoogleFonts.cairo(textStyle: base);
    return styled.copyWith(letterSpacing: 0);
  }
}

/// Persisted app language, exposed to Riverpod so `MaterialApp` rebuilds.
class LocaleNotifier extends Notifier<Locale> {
  @override
  Locale build() {
    if (!I18n.loaded) {
      I18n.init().then((_) {
        if (ref.mounted && state.languageCode != I18n.code) {
          state = I18n.locale;
          _rebuildEverything();
        }
      });
    }
    return I18n.locale;
  }

  bool get isArabic => state.languageCode == 'ar';

  Future<void> setLanguage(String code) async {
    if (code == state.languageCode) return;
    await I18n.apply(code);
    state = I18n.locale;
    _rebuildEverything();
  }

  Future<void> toggle() => setLanguage(isArabic ? 'en' : 'ar');

  /// Widgets that call [tr] directly (hints, tooltips, labels …) are not
  /// inherited-widget dependents, so mark the whole tree dirty once after the
  /// new locale has been applied.
  void _rebuildEverything() {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      void visit(Element e) {
        e.markNeedsBuild();
        e.visitChildren(visit);
      }

      binding.rootElement?.visitChildren(visit);
    });
    binding.scheduleFrame();
  }
}

final localeProvider = NotifierProvider<LocaleNotifier, Locale>(LocaleNotifier.new);

/// True when the current language is written right-to-left.
bool isRtl(BuildContext context) => Directionality.of(context) == TextDirection.rtl;

/// Mirrors decorative page backgrounds horizontally when the active language
/// is right-to-left, so the artwork follows the layout direction.
///
/// Reads the existing [Directionality] (driven by [localeProvider]), so it
/// rebuilds the moment the language changes. Only the paint of [child] is
/// flipped — its box, clipping and any sibling overlays/foreground content are
/// untouched. Wrap the background `Image` itself, never page content.
class RtlMirror extends StatelessWidget {
  const RtlMirror({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Transform.flip(flipX: isRtl(context), child: child);
  }
}
