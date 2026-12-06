import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Money, dates and byte formatting — everything Egyptian-market aware.
/// NOT: Web (Chrome/Safari) uyumluluğu için intl paketi bağımlılığı
/// tamamen kaldırılmış ve saf Dart ile formatlama yapılmıştır.
abstract final class Fmt {

  // =========================================================================
  // NUMBER & MONEY FORMATTING (Saf Dart, intl gerektirmez)
  // =========================================================================

  static String _formatDecimals(num value, int decimals) {
    final str = value.toStringAsFixed(decimals);
    final parts = str.split('.');
    final intPart = parts[0];
    final decPart = parts.length > 1 ? parts[1] : '';

    final buffer = StringBuffer();
    final isNegative = intPart.startsWith('-');
    final digits = isNegative ? intPart.substring(1) : intPart;

    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }

    final formattedInt = (isNegative ? '-' : '') + buffer.toString();
    return decimals > 0 ? '$formattedInt.$decPart' : formattedInt;
  }

  /// "EGP 24,500" — the canonical money string in the product.
  static String egp(num value, {bool symbol = true, int decimals = 0}) {
    return '${symbol ? 'EGP ' : ''}${_formatDecimals(value, decimals)}';
  }

  /// "24.5K" / "1.2M" for dense chart axes and KPI side notes.
  static String compact(num value) {
    final abs = value.abs();
    if (abs >= 1e9) return '${_formatDecimals(value / 1e9, 1)}B';
    if (abs >= 1e6) return '${_formatDecimals(value / 1e6, 1)}M';
    if (abs >= 1e3) return '${_formatDecimals(value / 1e3, 1)}K';
    return _formatDecimals(value, 0);
  }

  static String egpCompact(num value) => 'EGP ${compact(value)}';

  static String number(num v) => _formatDecimals(v, 0);

  static String percent(double v, {int decimals = 0}) =>
      '${(v * 100).toStringAsFixed(decimals)}%';

  static String signed(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}%';

  // =========================================================================
  // DATE FORMATTING (Saf Dart, intl gerektirmez)
  // =========================================================================

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  static const _days = [
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'
  ];

  static String _h12(DateTime d) {
    final h = d.hour == 0 ? 12 : (d.hour > 12 ? d.hour - 12 : d.hour);
    final m = d.minute.toString().padLeft(2, '0');
    final ampm = d.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ampm';
  }

  static String _h24(DateTime d) {
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  static String _dmy(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
  static String _dmyShort(DateTime d) => '${d.day} ${_months[d.month - 1]}';
  static String _dow(DateTime d) => _days[d.weekday - 1];
  static String _iso(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }
  static String _monthYear(DateTime d) => '${_months[d.month - 1]} ${d.year}';
  static String _monthShort(DateTime d) => _months[d.month - 1];

  static String date(DateTime d) => _dmy(d);
  static String dayMonth(DateTime d) => _dmyShort(d);
  static String weekday(DateTime d) => _dow(d);
  static String time(DateTime d) => _h12(d);
  static String time24(DateTime d) => _h24(d);
  static String iso(DateTime d) => _iso(d);
  static String monthYear(DateTime d) => _monthYear(d);
  static String month(DateTime d) => _monthShort(d);
  static String monthShort(DateTime d) => _monthShort(d);

  static String dateTime(DateTime d) => '${_dmy(d)} · ${_h12(d)}';

  /// Hiring-manager-friendly relative time: "just now", "14m", "3h", "2d".
  static String ago(DateTime d, {DateTime? now}) {
    final diff = (now ?? DateTime.now()).difference(d);
    if (diff.inSeconds < 45) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    if (diff.inDays < 30) return '${(diff.inDays / 7).floor()}w ago';
    return _dmyShort(d);
  }

  static String duration(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    final h = d.inHours;
    final m = d.inMinutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  static String daysLeft(int days) => days <= 0 ? 'expired' : '$days day${days == 1 ? '' : 's'}';
}

/// Initials for avatar chips: "Karim El-Sayed" -> "KE".
String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, math.min(2, parts.first.length)).toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

/// Deterministic pseudo-random helper so mock data looks designed, not random.
double seeded(int seed, [int salt = 0]) {
  final r = math.Random(seed * 7919 + salt * 104729);
  return r.nextDouble();
}

/// Maps a name to a stable hue for avatars.
Color hueFor(String name) {
  var h = 0;
  for (final code in name.codeUnits) {
    h = (h * 31 + code) & 0xffffff;
  }
  return HSLColor.fromAHSL(1, (h % 360).toDouble(), 0.38, 0.55).toColor();
}

String greetingFor(DateTime now) {
  final h = now.hour;
  if (h < 5) return 'Working late';
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}

/// Egyptian mobile formatting: 0101 234 5678.
String prettyPhone(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length != 11) return raw;
  return '${digits.substring(0, 4)} ${digits.substring(4, 7)} ${digits.substring(7)}';
}

/// Triggers a browser download for generated PDF/Excel bytes.
void downloadBytes(Uint8List bytes, String filename, String mime) {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mime),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = filename
    ..style.display = 'none';
  web.document.body!.appendChild(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
}

Future<void> copyToClipboard(String text) async {
  await web.window.navigator.clipboard.writeText(text).toDart;
}