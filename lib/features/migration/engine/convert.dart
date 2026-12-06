// lib/features/migration/engine/convert.dart
//
// Tür dönüştürme ve normalizasyon katmanı. Belirsiz değerler SESSİZCE dönüştürülmez:
//  - 01/02/2025 gibi gün/ay sırası belirsiz tarihler, sütun için biçim seçilene kadar hata verir.
//  - 1.234 / 1,234 gibi ondalık/binlik ayırıcısı belirsiz sayılar, sütun stili seçilene kadar uyarı verir.
//  - Bilinmeyen durum etiketleri "inceleme gerekli" olarak işaretlenir.
// Saf Dart.

import 'normalize.dart';
import 'schema.dart';

class Conv<T> {
  const Conv.ok(this.value, {this.warning})
      : error = null,
        review = false;
  const Conv.err(this.error, {this.review = false})
      : value = null,
        warning = null;
  const Conv.empty()
      : value = null,
        error = null,
        warning = null,
        review = false;

  final T? value;
  final String? error;
  final String? warning;

  /// Hata değil, kullanıcı kararı gerekiyor (bilinmeyen durum etiketi, belirsiz tarih).
  final bool review;
  bool get isEmpty => value == null && error == null;
}

bool isBlankValue(Object? v) => v == null || (v is String && v.trim().isEmpty) || (v is List && v.isEmpty);

/// Formül koruması için başa eklenmiş apostrofu ve boşlukları kaldırır.
String cleanText(Object? v) {
  if (v == null) return '';
  if (v is double && v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
  if (v is List) return v.map(cleanText).where((s) => s.isNotEmpty).join(', ');
  var s = v.toString().trim();
  if (s.length > 1 && s.startsWith("'") && RegExp(r"^'[=+\-@]").hasMatch(s)) s = s.substring(1);
  return s;
}

// ───────────────────────── Sayılar ─────────────────────────

enum NumberStyle {
  /// 1,234.56 (uluslararası; Mısır ihracatlarının çoğu)
  dotDecimal,

  /// 1.234,56 (Avrupa tarzı)
  commaDecimal,
}

const _currencyTokens = [
  'egp', 'le', 'l.e', 'l.e.', 'ج.م', 'ج م', 'جم', 'جنيه', 'جنيها', 'جنيهاً', 'جنية', 'usd', 'us\$', '\$', 'e£', '£', 'eur', '€',
  'sar', 'aed', 'ر.س', 'درهم',
];

/// Bir sütundaki örneklerden ayırıcı stilini çıkarır. null = kanıt yok (belirsiz olabilir).
NumberStyle? inferNumberStyle(Iterable<Object?> samples) {
  var dot = 0;
  var comma = 0;
  for (final v in samples) {
    if (v is num || v == null) continue;
    final s = _stripCurrency(asciiDigits(v.toString()));
    final lastDot = s.lastIndexOf('.');
    final lastComma = s.lastIndexOf(',');
    if (lastDot >= 0 && lastComma >= 0) {
      if (lastDot > lastComma) {
        dot++;
      } else {
        comma++;
      }
      continue;
    }
    final sep = lastDot >= 0 ? '.' : (lastComma >= 0 ? ',' : null);
    if (sep == null) continue;
    final parts = s.split(sep);
    final tail = parts.last.replaceAll(RegExp(r'[^0-9]'), '');
    // Birden çok aynı ayırıcı (1.234.567) => binlik ayırıcı
    if (parts.length > 2) {
      if (sep == '.') {
        comma++;
      } else {
        dot++;
      }
      continue;
    }
    if (tail.length != 3) {
      // 12.5 / 12,50 => ondalık ayırıcı
      if (sep == '.') {
        dot++;
      } else {
        comma++;
      }
    }
  }
  if (dot == 0 && comma == 0) return null;
  if (dot > 0 && comma > 0) return dot >= comma ? NumberStyle.dotDecimal : NumberStyle.commaDecimal;
  return dot > 0 ? NumberStyle.dotDecimal : NumberStyle.commaDecimal;
}

/// Sütunda tek ayırıcı + tam 3 basamak dışında örnek yoksa (1.234 / 1,234) belirsizdir.
bool numberStyleAmbiguous(Iterable<Object?> samples) {
  var hasAmbiguous = false;
  for (final v in samples) {
    if (v is num || v == null) continue;
    final s = _stripCurrency(asciiDigits(v.toString()));
    if (RegExp(r'^-?\d{1,3}[.,]\d{3}$').hasMatch(s)) hasAmbiguous = true;
  }
  return hasAmbiguous && inferNumberStyle(samples) == null;
}

String _stripCurrency(String s) {
  var t = s.toLowerCase().trim();
  for (final c in _currencyTokens) {
    t = t.replaceAll(c, '');
  }
  return t.replaceAll(RegExp(r'[\s  ‏‎]'), '');
}

Conv<double> parseDecimal(Object? v, {NumberStyle? style}) {
  if (isBlankValue(v)) return const Conv.empty();
  if (v is num) return Conv.ok(v.toDouble());
  if (v is bool || v is DateTime) return const Conv.err('not a number');
  var s = _stripCurrency(asciiDigits(cleanText(v)));
  var negative = false;
  if (s.startsWith('(') && s.endsWith(')')) {
    negative = true;
    s = s.substring(1, s.length - 1);
  }
  if (s.endsWith('-')) {
    negative = true;
    s = s.substring(0, s.length - 1);
  }
  if (s.startsWith('-')) {
    negative = !negative;
    s = s.substring(1);
  } else if (s.startsWith('+')) {
    s = s.substring(1);
  }
  if (s.endsWith('%')) s = s.substring(0, s.length - 1);
  if (s.isEmpty || !RegExp(r'^[\d.,]+$').hasMatch(s)) return const Conv.err('not a number');

  String? warning;
  final hasDot = s.contains('.');
  final hasComma = s.contains(',');
  var st = style;
  if (st == null) {
    if (hasDot && hasComma) {
      st = s.lastIndexOf('.') > s.lastIndexOf(',') ? NumberStyle.dotDecimal : NumberStyle.commaDecimal;
    } else if (hasDot || hasComma) {
      final sep = hasDot ? '.' : ',';
      final parts = s.split(sep);
      if (parts.length > 2) {
        st = sep == '.' ? NumberStyle.commaDecimal : NumberStyle.dotDecimal;
      } else if (parts.last.length == 3) {
        // 1,234 ya da 1.234: belirsiz. Uluslararası varsayım + uyarı; sütun stili seçilirse kesinleşir.
        st = NumberStyle.dotDecimal;
        warning = 'separator in "$s" is ambiguous; read as ${hasComma ? 'thousands' : 'decimal'} — choose the number format for this column if wrong';
      } else {
        st = sep == '.' ? NumberStyle.dotDecimal : NumberStyle.commaDecimal;
      }
    } else {
      st = NumberStyle.dotDecimal;
    }
  }
  final normalized = st == NumberStyle.dotDecimal ? s.replaceAll(',', '') : s.replaceAll('.', '').replaceAll(',', '.');
  final d = double.tryParse(normalized);
  if (d == null) return const Conv.err('not a number');
  return Conv.ok(negative ? -d : d, warning: warning);
}

Conv<int> parseInteger(Object? v, {NumberStyle? style}) {
  final d = parseDecimal(v, style: style);
  if (d.value == null) return d.error == null ? const Conv.empty() : Conv.err(d.error);
  final x = d.value!;
  if ((x - x.roundToDouble()).abs() > 1e-9) return Conv.ok(x.round(), warning: 'rounded $x to a whole number');
  return Conv.ok(x.round(), warning: d.warning);
}

// ───────────────────────── Tarihler ─────────────────────────

/// Tarih parçalarının sırası (gün / ay / yıl). Ay sayı ya da ad olabilir.
enum DateOrder {
  /// 31/12/2025 — Mısır'da yaygın
  dmy,

  /// 12/31/2025 — ABD tarzı
  mdy,

  /// 2025-12-31 — ISO
  ymd,

  /// 2025-31-12 — nadir
  ydm,
}

/// Kullanıcının seçebildiği tarih biçimleri. Ayırıcı (/ - . boşluk) ve ayın sayı/ad yazımı
/// otomatik tanınır; belirleyici olan parçaların sırasıdır.
enum DateFmt {
  ddMmYyyy('DD-MM-YYYY', DateOrder.dmy, '31-12-2025'),
  mmDdYyyy('MM-DD-YYYY', DateOrder.mdy, '12-31-2025'),
  yyyyMmDd('YYYY-MM-DD', DateOrder.ymd, '2025-12-31'),
  yyyyDdMm('YYYY-DD-MM', DateOrder.ydm, '2025-31-12'),
  ddMmmYyyy('DD-MMM-YYYY', DateOrder.dmy, '31-Dec-2025'),
  mmmDdYyyy('MMM-DD-YYYY', DateOrder.mdy, 'Dec-31-2025'),
  yyyyMmmDd('YYYY-MMM-DD', DateOrder.ymd, '2025-Dec-31'),
  yyyyDdMmm('YYYY-DD-MMM', DateOrder.ydm, '2025-31-Dec');

  const DateFmt(this.pattern, this.order, this.example);
  final String pattern;
  final DateOrder order;
  final String example;

  bool get monthName => pattern.contains('MMM');

  /// Bir sıra için varsayılan (sayısal ay) biçim.
  static DateFmt ofOrder(DateOrder o) => DateFmt.values.firstWhere((f) => f.order == o && !f.monthName);

  /// Kayıtlı ad (eski profiller "dmy"/"mdy" saklıyordu).
  static DateFmt? byName(String n) {
    for (final f in DateFmt.values) {
      if (f.name == n) return f;
    }
    for (final o in DateOrder.values) {
      if (o.name == n) return ofOrder(o);
    }
    return null;
  }
}

const _months = <String, int>{
  'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3, 'apr': 4, 'april': 4, 'may': 5, 'jun': 6, 'june': 6,
  'jul': 7, 'july': 7, 'aug': 8, 'august': 8, 'sep': 9, 'sept': 9, 'september': 9, 'oct': 10, 'october': 10, 'nov': 11,
  'november': 11, 'dec': 12, 'december': 12,
  // Arapça (Mısır) — normalizeArabic sonrası biçimleriyle
  'يناير': 1, 'فبراير': 2, 'مارس': 3, 'ابريل': 4, 'ابرىل': 4, 'مايو': 5, 'يونيو': 6, 'يونيه': 6, 'يوليو': 7, 'يوليه': 7, 'اغسطس': 8,
  'سبتمبر': 9, 'اكتوبر': 10, 'نوفمبر': 11, 'ديسمبر': 12, 'دىسمبر': 12, 'ىناىر': 1, 'ىونىو': 6, 'ىونىه': 6, 'ىولىو': 7, 'ىولىه': 7,
  // Levant / Irak (tek kelimelik adlar)
  'شباط': 2, 'اذار': 3, 'نيسان': 4, 'نىسان': 4, 'ايار': 5, 'اىار': 5, 'حزيران': 6, 'حزىران': 6, 'تموز': 7, 'اب': 8, 'ايلول': 9, 'اىلول': 9,
};

int? monthFromName(String w) {
  final k = normalizeArabic(w.toLowerCase().replaceAll('.', '').trim());
  return _months[k];
}

/// Bir tarih parçası: sayı (basamak sayısıyla) veya ay adı.
class _Part {
  const _Part.num(this.n, this.digits) : month = null;
  const _Part.month(this.month)
      : n = null,
        digits = 0;
  final int? n;
  final int digits;
  final int? month;
  bool get isNum => n != null;
}

class _DateParts {
  _DateParts(this.parts, this.time, this.isoDash);
  final List<_Part> parts;
  final String? time;

  /// YYYY-MM-DD (tire ayırıcılı, yıl başta) — ISO 8601 standardı.
  final bool isoDash;
}

final _dateSplit = RegExp(r'^([^\s/\-.,،]+)[\s/\-.,،]+([^\s/\-.,،]+)[\s/\-.,،]+([^\s/\-.,،]+)(?:[\s,،]+(.+))?$');

_DateParts? _splitDate(String raw) {
  var s = raw.replaceAll(RegExp('[‎‏؜]'), '').toLowerCase().trim();
  s = s.replaceFirstMapped(RegExp(r'(\d)t(\d)'), (m) => '${m[1]} ${m[2]}');
  final m = _dateSplit.firstMatch(s);
  if (m == null) return null;
  final parts = <_Part>[];
  for (var i = 1; i <= 3; i++) {
    final tok = m[i]!.replaceAll(RegExp(r'(st|nd|rd|th)$'), '');
    if (RegExp(r'^\d{1,4}$').hasMatch(tok)) {
      parts.add(_Part.num(int.parse(tok), tok.length));
    } else {
      final mo = monthFromName(m[i]!);
      if (mo == null) return null;
      parts.add(_Part.month(mo));
    }
  }
  if (parts.where((p) => !p.isNum).length > 1) return null;
  final isoDash = RegExp(r'^\d{4}-\d{1,2}-\d{1,2}$').hasMatch('${m[1]}-${m[2]}-${m[3]}') && RegExp(r'^\d{4}-\d{1,2}-\d{1,2}').hasMatch(s);
  return _DateParts(parts, m[4], isoDash);
}

/// (yıl, ay, gün) indeksleri.
(int, int, int) _positions(DateOrder o) => switch (o) {
      DateOrder.dmy => (2, 1, 0),
      DateOrder.mdy => (2, 0, 1),
      DateOrder.ymd => (0, 1, 2),
      DateOrder.ydm => (0, 2, 1),
    };

/// Bu sırayla okunduğunda geçerli tarih (saatsiz) — değilse null.
({int y, int m, int d})? _readAs(_DateParts dp, DateOrder o) {
  final (yi, mi, di) = _positions(o);
  final y = dp.parts[yi];
  final mo = dp.parts[mi];
  final d = dp.parts[di];
  if (!y.isNum || !d.isNum) return null;
  final yearFirst = yi == 0;
  if (yearFirst && y.digits != 4) return null;
  if (!yearFirst && !(y.digits == 4 || y.digits == 2)) return null;
  if (d.digits > 2 || (mo.isNum && mo.digits > 2)) return null;
  final month = mo.month ?? mo.n!;
  if (_validDate(y.n!, month, d.n!) == null) return null;
  return (y: y.n!, m: month, d: d.n!);
}

Set<DateOrder> _candidates(_DateParts dp) => {
      for (final o in DateOrder.values)
        if (_readAs(dp, o) != null) o,
    };

/// Farklı sıralar farklı tarihler veriyor mu? (01/02/2025 → evet; 05/05/2025 → hayır)
bool _reallyAmbiguous(_DateParts dp, Set<DateOrder> c) {
  final dates = {for (final o in c) _readAs(dp, o)};
  return dates.length > 1;
}

Iterable<_DateParts> _textDates(Iterable<Object?> samples) sync* {
  for (final v in samples) {
    if (v is! String) continue;
    final dp = _splitDate(normalizeArabic(asciiDigits(v.trim())));
    if (dp != null) yield dp;
  }
}

/// Sütun örneklerinden parça sırasını çıkarır (tüm değerlerle uyumlu tek sıra). null = kanıt yok / çelişki.
DateOrder? inferDateOrder(Iterable<Object?> samples) {
  Set<DateOrder>? common;
  var anyAmbiguous = false;
  var allIso = true;
  var n = 0;
  for (final dp in _textDates(samples)) {
    final c = _candidates(dp);
    if (c.isEmpty) continue;
    n++;
    if (!dp.isoDash) allIso = false;
    if (_reallyAmbiguous(dp, c)) anyAmbiguous = true;
    common = common == null ? c : common.intersection(c);
  }
  if (common == null || n == 0) return null;
  if (common.length == 1) return common.first;
  if (allIso && common.contains(DateOrder.ymd)) return DateOrder.ymd;
  if (!anyAmbiguous) {
    // Hiçbir değer sıraya bağlı değil (ör. 05/05/2025): sıra fark etmez.
    return null;
  }
  return null;
}

/// Sütunda sıraya bağlı (farklı okunabilen) bir tarih var ve sıra kanıtlanamıyor mu?
bool dateOrderNeeded(Iterable<Object?> samples) {
  if (inferDateOrder(samples) != null) return false;
  for (final dp in _textDates(samples)) {
    final c = _candidates(dp);
    if (dp.isoDash && c.contains(DateOrder.ymd)) continue;
    if (c.length > 1 && _reallyAmbiguous(dp, c)) return true;
  }
  return false;
}

/// Bir biçimin sütundaki değerlerle uyumlu olup olmadığı (önizleme ve "tüm sütunlara uygula" için).
bool dateOrderFits(DateOrder o, Iterable<Object?> samples) {
  for (final dp in _textDates(samples)) {
    if (_candidates(dp).isNotEmpty && _readAs(dp, o) == null) return false;
  }
  return true;
}

({int h, int m, int s})? _parseTime(String raw) {
  var t = normalizeArabic(asciiDigits(raw)).toLowerCase().trim();
  var pm = false;
  var am = false;
  if (RegExp(r'(pm|p\.m\.|م|مساء|مساءا)$').hasMatch(t)) pm = true;
  if (RegExp(r'(am|a\.m\.|ص|صباحا|صباحاً)$').hasMatch(t)) am = true;
  t = t.replaceAll(RegExp(r'(pm|am|p\.m\.|a\.m\.|مساءا|مساء|صباحا|م|ص)$'), '').trim();
  t = t.replaceAll(RegExp(r'(z|[+\-]\d{2}:?\d{2})$'), '').trim();
  final m = RegExp(r'^(\d{1,2})(?::(\d{2}))?(?::(\d{2}))?(?:\.\d+)?$').firstMatch(t);
  if (m == null) return null;
  var h = int.parse(m[1]!);
  final mi = int.parse(m[2] ?? '0');
  final s = int.parse(m[3] ?? '0');
  if (m[2] == null && !pm && !am) return null; // "10" tek başına saat değildir
  if (pm && h < 12) h += 12;
  if (am && h == 12) h = 0;
  if (h > 23 || mi > 59 || s > 59) return null;
  return (h: h, m: mi, s: s);
}

Conv<({int h, int m})> parseTimeOfDay(Object? v) {
  if (isBlankValue(v)) return const Conv.empty();
  if (v is DateTime) return Conv.ok((h: v.hour, m: v.minute));
  if (v is num && v >= 0 && v < 1) {
    final mins = (v * 24 * 60).round();
    return Conv.ok((h: mins ~/ 60, m: mins % 60));
  }
  final t = _parseTime(cleanText(v));
  if (t == null) return const Conv.err('not a valid time');
  return Conv.ok((h: t.h, m: t.m));
}

DateTime? _validDate(int y, int mo, int d, [int h = 0, int mi = 0, int s = 0]) {
  if (y < 100) y += y >= 70 ? 1900 : 2000;
  if (mo < 1 || mo > 12 || d < 1 || d > 31 || y < 1900 || y > 2100) return null;
  final dt = DateTime(y, mo, d, h, mi, s);
  if (dt.month != mo || dt.day != d) return null; // 31/02 gibi
  return dt;
}

/// Tarih / tarih-saat dönüşümü. [order] seçiliyse kesin olarak o sırayla okunur (asla takas edilmez);
/// seçili değilse yalnızca tek olası okuma varsa kabul edilir, birden çok farklı okuma varsa "review" döner.
Conv<DateTime> parseDateValue(Object? v, {DateOrder? order}) {
  if (isBlankValue(v)) return const Conv.empty();
  if (v is DateTime) return Conv.ok(v);
  if (v is num) {
    final n = v.toDouble();
    // Excel seri tarihi (1954 – 2119 aralığı)
    if (n > 20000 && n < 80000) {
      final base = DateTime(1899, 12, 30);
      final days = n.floor();
      final ms = ((n - days) * 86400000).round();
      return Conv.ok(base.add(Duration(days: days, milliseconds: ms)), warning: 'read as an Excel serial date');
    }
    if (n > 1e11 && n < 5e12) return Conv.ok(DateTime.fromMillisecondsSinceEpoch(n.round()));
    if (n > 3e8 && n < 5e9) return Conv.ok(DateTime.fromMillisecondsSinceEpoch((n * 1000).round()));
    return const Conv.err('not a valid date');
  }
  final raw = normalizeArabic(asciiDigits(cleanText(v))).trim();
  if (raw.isEmpty) return const Conv.empty();

  // Saat dilimli tam ISO (2025-01-09T10:00:00+02:00)
  if (RegExp(r'^\d{4}-\d{2}-\d{2}[t ]\d{2}:\d{2}.*(z|[+\-]\d{2}:?\d{2})$', caseSensitive: false).hasMatch(raw)) {
    final p = DateTime.tryParse(raw.toUpperCase());
    if (p != null) return Conv.ok(p.isUtc ? p.toLocal() : p.toLocal());
  }

  final dp = _splitDate(raw);
  if (dp != null) {
    final t = dp.time == null ? null : _parseTime(dp.time!);
    if (dp.time != null && t == null) return const Conv.err('not a valid date/time');
    final cands = _candidates(dp);
    if (cands.isEmpty) return const Conv.err('not a valid date');
    DateOrder ord;
    if (order != null) {
      if (!cands.contains(order)) {
        return Conv.err('does not match the chosen date format (${DateFmt.ofOrder(order).pattern})');
      }
      ord = order;
    } else if (cands.length == 1 || !_reallyAmbiguous(dp, cands)) {
      ord = cands.first;
    } else if (dp.isoDash && cands.contains(DateOrder.ymd)) {
      ord = DateOrder.ymd; // YYYY-MM-DD: ISO standardı
    } else {
      return const Conv.err('date order is ambiguous (for example day/month or month/day) — choose the date format for this column', review: true);
    }
    final r = _readAs(dp, ord)!;
    final d = _validDate(r.y, r.m, r.d, t?.h ?? 0, t?.m ?? 0, t?.s ?? 0);
    return d == null ? const Conv.err('not a valid date') : Conv.ok(d);
  }

  // Serbest metin: "Jan 12 2025 10:30 am", "12 يناير 2025"
  final words = raw.toLowerCase().replaceAll(RegExp('[,،]'), ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  int? day;
  int? month;
  int? year;
  final rest = <String>[];
  for (final w in words) {
    final mo = month == null ? monthFromName(w) : null;
    if (mo != null) {
      month = mo;
    } else if (RegExp(r'^\d{4}$').hasMatch(w) && year == null) {
      year = int.parse(w);
    } else if (RegExp(r'^\d{1,2}(st|nd|rd|th)?$').hasMatch(w) && day == null) {
      day = int.parse(w.replaceAll(RegExp(r'[a-z]'), ''));
    } else {
      rest.add(w);
    }
  }
  if (day != null && month != null && year != null) {
    final t = rest.isEmpty ? null : _parseTime(rest.join(' '));
    final d = _validDate(year, month, day, t?.h ?? 0, t?.m ?? 0, t?.s ?? 0);
    if (d != null) return Conv.ok(d);
  }
  final p = DateTime.tryParse(raw);
  if (p != null) return Conv.ok(p.isUtc ? p.toLocal() : p);
  return const Conv.err('not a valid date');
}

// ───────────────────────── Diğer ─────────────────────────

const _trueWords = {'true', 'yes', 'y', '1', 'on', 'active', 'enabled', 'high', 'urgent', 'rush', 'نعم', 'اه', 'ايوه', 'صح', 'نشط', 'فعال', 'مفعل', 'عاجل', 'مستعجل', 'عالي', 'عاليه'};
const _falseWords = {'false', 'no', 'n', '0', 'off', 'inactive', 'disabled', 'normal', 'low', 'medium', 'لا', 'خطا', 'غير نشط', 'غير فعال', 'معطل', 'عادي', 'عاديه', 'منخفض', 'متوسط'};

Conv<bool> parseBool(Object? v) {
  if (isBlankValue(v)) return const Conv.empty();
  if (v is bool) return Conv.ok(v);
  if (v is num) return v == 1 ? const Conv.ok(true) : (v == 0 ? const Conv.ok(false) : const Conv.err('not yes/no'));
  final s = normalizeArabic(cleanText(v)).toLowerCase().trim();
  if (_trueWords.contains(s)) return const Conv.ok(true);
  if (_falseWords.contains(s)) return const Conv.ok(false);
  return const Conv.err('not a yes/no value', review: true);
}

final _emailRx = RegExp(r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$");

Conv<String> parseEmail(Object? v) {
  if (isBlankValue(v)) return const Conv.empty();
  final s = cleanText(v).toLowerCase();
  if (!_emailRx.hasMatch(s)) return const Conv.err('not a valid email address');
  return Conv.ok(s);
}

Conv<String> parsePhone(Object? v) {
  if (isBlankValue(v)) return const Conv.empty();
  final r = normalizePhone(v);
  if (!r.ok) return Conv.err(r.error);
  return Conv.ok(r.value, warning: r.warning);
}

Conv<List<String>> parseList(Object? v) {
  if (isBlankValue(v)) return const Conv.empty();
  if (v is List) {
    final l = v.map(cleanText).where((s) => s.isNotEmpty).toList();
    return l.isEmpty ? const Conv.empty() : Conv.ok(l);
  }
  final l = cleanText(v).split(RegExp(r'[,;|\n،؛]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  return l.isEmpty ? const Conv.empty() : Conv.ok(l);
}

/// Enum değeri: önce kullanıcı değer eşlemesi, sonra sözlük. Bilinmeyen değer = inceleme gerekli.
Conv<String> parseEnum(Object? v, FieldDef f, {Map<String, String> userMap = const {}}) {
  if (isBlankValue(v)) return const Conv.empty();
  final raw = cleanText(v);
  final key = enumKey(raw);
  final mapped = userMap[key];
  if (mapped != null) {
    if (mapped.isEmpty) return const Conv.empty(); // kullanıcı "boş bırak" dedi
    return Conv.ok(mapped);
  }
  final c = matchEnum(raw, f);
  if (c != null) return Conv.ok(c);
  return Conv.err('unknown ${f.label.toLowerCase()} "$raw" — choose what it means', review: true);
}

String enumKey(String raw) => normalizeArabic(asciiDigits(raw)).toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), ' ').trim();

String? matchEnum(String raw, FieldDef f) {
  final k = enumKey(raw);
  for (final e in f.enumValues.entries) {
    if (enumKey(e.key) == k) return e.key;
    for (final a in e.value) {
      if (enumKey(a) == k) return e.key;
    }
  }
  return null;
}

/// "Net 30", "30 days", "cash" -> gün sayısı.
Conv<int> parsePaymentTermsDays(Object? v) {
  if (isBlankValue(v)) return const Conv.empty();
  if (v is num) return Conv.ok(v.round());
  final s = normalizeArabic(asciiDigits(cleanText(v))).toLowerCase();
  if (RegExp(r'^(cash|cod|immediate|on receipt|نقدي|كاش|فوري|نقدا)$').hasMatch(s.trim())) return const Conv.ok(0);
  final m = RegExp(r'(\d{1,3})').firstMatch(s);
  if (m != null) return Conv.ok(int.parse(m[1]!));
  return const Conv.err('payment terms must be a number of days');
}

/// Kullanıcı arayüzünde örnek değerin bu alan türüne uyup uymadığı (tür uyumluluğu göstergesi).
({bool ok, String note}) typeCompatibility(FieldDef f, List<Object?> samples, {DateOrder? order, NumberStyle? style}) {
  if (samples.isEmpty) return (ok: true, note: 'No sample values');
  var bad = 0;
  for (final s in samples) {
    final Conv<Object?> c = switch (f.type) {
      FType.integer => parseInteger(s, style: style),
      FType.decimal || FType.money => parseDecimal(s, style: style),
      FType.date || FType.dateTime => parseDateValue(s, order: order),
      FType.time => parseTimeOfDay(s),
      FType.boolean => parseBool(s),
      FType.phone => parsePhone(s),
      FType.email => parseEmail(s),
      _ => const Conv.ok(''),
    };
    if (c.error != null && !c.review) bad++; // belirsiz tarih hata değildir: kullanıcıya sorulur
  }
  if (bad == 0) return (ok: true, note: 'Values fit ${f.type.label.toLowerCase()}');
  return (ok: false, note: '$bad of ${samples.length} sample value(s) are not a valid ${f.type.label.toLowerCase()}');
}
