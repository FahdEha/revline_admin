// lib/features/migration/engine/normalize.dart
//
// Başlık / değer normalizasyonu. Saf Dart.

/// Arapça-Hint ve Farsça rakamları ASCII'ye çevirir; Arapça ondalık/binlik ayırıcıları da.
String asciiDigits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + r - 0x0660);
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + r - 0x06F0);
    } else if (r == 0x066B) {
      b.write('.'); // Arapça ondalık ayırıcı
    } else if (r == 0x066C) {
      b.write(','); // Arapça binlik ayırıcı
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// Güvenli Arapça normalizasyonu (yalnızca EŞLEME için; kayıt değerleri değişmez):
///  - hareke / tenvin ve tatvil kaldırılır
///  - elif varyantları (أ إ آ ٱ) -> ا
///  - ى -> ي, ة -> ه, ؤ -> و, ئ -> ي
/// Kelimeler birleştirilmez veya kısaltılmaz; anlam ayrımı korunur.
String normalizeArabic(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x064B && r <= 0x065F) continue; // harekeler
    if (r == 0x0670 || r == 0x0640) continue; // üst elif, tatvil
    switch (r) {
      case 0x0623: // أ
      case 0x0625: // إ
      case 0x0622: // آ
      case 0x0671: // ٱ
        b.writeCharCode(0x0627);
        break;
      case 0x0649: // ى
      case 0x0626: // ئ
        b.writeCharCode(0x064A);
        break;
      case 0x0629: // ة
        b.writeCharCode(0x0647);
        break;
      case 0x0624: // ؤ
        b.writeCharCode(0x0648);
        break;
      default:
        b.writeCharCode(r);
    }
  }
  return b.toString();
}

bool _isLetterOrDigit(int r) {
  if (r >= 0x30 && r <= 0x39) return true;
  if (r >= 0x61 && r <= 0x7A) return true;
  if (r >= 0x41 && r <= 0x5A) return true;
  if (r >= 0x0600 && r <= 0x06FF) return r != 0x060C && r != 0x061B && r != 0x061F && r != 0x066A && r != 0x06D4;
  if (r >= 0x00C0 && r <= 0x024F) return true; // Latin-1 harfleri
  return false;
}

/// "CustomerFullName", "customer_full-name", " Customer  Full Name * " -> "customer full name".
/// camelCase bölünür, ayırıcılar ve noktalama boşluğa dönüşür, Arapça güvenli biçimde normalize edilir.
String normalizeHeader(String raw) {
  var s = asciiDigits(raw.trim());
  // Excel/CSV formül koruması için eklenmiş baştaki apostrof
  if (s.startsWith("'")) s = s.substring(1);
  // camelCase / PascalCase: "customerFullName" -> "customer Full Name", "VINNumber" -> "VIN Number"
  s = s.replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}');
  s = s.replaceAllMapped(RegExp(r'([A-Z]+)([A-Z][a-z])'), (m) => '${m[1]} ${m[2]}');
  s = normalizeArabic(s.toLowerCase());
  final b = StringBuffer();
  for (final r in s.runes) {
    b.write(_isLetterOrDigit(r) ? String.fromCharCode(r) : ' ');
  }
  return b.toString().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).join(' ');
}

List<String> headerTokens(String normalized) => normalized.split(' ').where((t) => t.isNotEmpty).toList();

/// Gevşek eşleme için dolgu sözcükleri (anlam taşımayan).
const _filler = <String>{'the', 'of', 'a', 'an', 'no', 'nbr', 'num', 'nr', 'field', 'col', 'column', 'value', 'txt', 'str'};

/// Bir varlığın kendi adını taşıyan önekler ("customer_phone" bir müşteri dosyasında "phone" demektir).
const Map<String, Set<String>> entityWords = {
  'customers': {'customer', 'customers', 'client', 'clients', 'cust', 'cus', 'clt', 'عميل', 'العميل', 'زبون', 'الزبون', 'عملاء'},
  'vehicles': {'vehicle', 'vehicles', 'car', 'cars', 'veh', 'auto', 'سياره', 'السياره', 'مركبه', 'المركبه', 'عربيه', 'العربيه'},
  'suppliers': {'supplier', 'suppliers', 'vendor', 'vendors', 'sup', 'مورد', 'المورد', 'موردين'},
  'inventory': {'item', 'items', 'product', 'products', 'stock', 'part', 'parts', 'inventory', 'صنف', 'الصنف', 'منتج', 'المنتج', 'قطعه'},
  'appointments': {'appointment', 'appointments', 'booking', 'bookings', 'appt', 'reservation', 'موعد', 'الموعد', 'حجز', 'الحجز'},
  'jobOrders': {'job', 'jobs', 'order', 'work', 'wo', 'ro', 'repair', 'امر', 'شغل', 'الشغل'},
  'serviceHistory': {'service', 'record', 'history', 'خدمه', 'سجل'},
  'invoices': {'invoice', 'invoices', 'inv', 'bill', 'فاتوره', 'الفاتوره'},
  'invoiceLines': {'line', 'item', 'detail', 'بند', 'البند'},
};

/// Gevşek biçim: dolgu ve (yalnızca bu varlığın) kendi önek sözcükleri atılır, "ال" öneki kırpılır.
String looseHeader(String normalized, String entityName) {
  final own = entityWords[entityName] ?? const <String>{};
  final toks = headerTokens(normalized)
      .where((t) => !_filler.contains(t))
      .map((t) => t.length > 3 && t.startsWith('ال') ? t.substring(2) : t)
      .toList();
  final stripped = toks.where((t) => !own.contains(t) && !own.contains('ال$t')).toList();
  // Yalnızca önek kaldıysa (ör. "customer") bunu koru: "customer" -> müşteri adı olabilir.
  return (stripped.isEmpty ? toks : stripped).join(' ');
}

// ───────────────────────── Telefon ─────────────────────────

class PhoneResult {
  const PhoneResult(this.value, {this.warning, this.error});
  final String value;
  final String? warning;
  final String? error;
  bool get ok => error == null;
}

/// Mısır numaraları yerel biçime (01XXXXXXXXX / 0XXXXXXXX) çevrilir.
///  +20 / 0020 / 20 önekleri kaldırılır; Excel'in sildiği baştaki 0 geri eklenir (uyarıyla).
///  Mısır dışı uluslararası numaralar '+' ile korunur (uyarıyla). Geçersizler hata döndürür, atılmaz.
PhoneResult normalizePhone(Object? raw) {
  var s = asciiDigits(raw?.toString() ?? '').trim();
  if (raw is num) s = raw is double && raw == raw.roundToDouble() ? raw.toInt().toString() : raw.toString();
  if (s.isEmpty) return const PhoneResult('');
  if (s.startsWith("'")) s = s.substring(1);
  final plus = s.startsWith('+');
  var d = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.isEmpty) return const PhoneResult('', error: 'not a phone number');
  if (d.startsWith('0020')) {
    d = '0${d.substring(4)}';
  } else if ((plus || d.length == 12) && d.startsWith('20') && d.length >= 11) {
    d = '0${d.substring(2)}';
  } else if (plus) {
    if (d.length < 8 || d.length > 15) return PhoneResult(s, error: 'international number has an invalid length');
    return PhoneResult('+$d', warning: 'non-Egyptian number kept as entered');
  }
  String? warning;
  if (d.length == 10 && RegExp(r'^1[0125]\d{8}$').hasMatch(d)) {
    d = '0$d';
    warning = 'leading 0 restored (removed by the spreadsheet)';
  }
  if (RegExp(r'^01[0125]\d{8}$').hasMatch(d)) return PhoneResult(d, warning: warning);
  if (RegExp(r'^0[2-9]\d{7,8}$').hasMatch(d)) return PhoneResult(d, warning: warning);
  return PhoneResult(d, error: 'not a valid Egyptian phone number');
}

/// Yinelenen kontrolü için anahtar: son 10 rakam (ülke kodu ve baştaki 0 farkını yok sayar).
String phoneKey(String phone) {
  final d = asciiDigits(phone).replaceAll(RegExp(r'[^0-9]'), '');
  return d.length < 8 ? '' : (d.length > 10 ? d.substring(d.length - 10) : d);
}

/// Plaka anahtarı — customers_page.dart normPlate ile aynı kural (+ Arapça normalize, rakamlar ASCII).
String plateKey(String plate) =>
    normalizeArabic(asciiDigits(plate)).toUpperCase().replaceAll(RegExp(r'[\s\-_.·|/]'), '');

String vinKey(String vin) => vin.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Eşleştirmede metinleri karşılaştırmak için (ad, SKU vb.)
String textKey(String s) => normalizeArabic(asciiDigits(s)).toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
