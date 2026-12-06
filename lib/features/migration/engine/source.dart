// lib/features/migration/engine/source.dart
//
// Ayrıştırılmış kaynak veri modeli (dosya → veri kümeleri → kayıtlar). Saf Dart.

enum SourceFormat { xlsx, csv, json }

extension SourceFormatInfo on SourceFormat {
  String get label => switch (this) {
        SourceFormat.xlsx => 'Excel',
        SourceFormat.csv => 'CSV',
        SourceFormat.json => 'JSON',
      };
  String get ext => name;
}

SourceFormat? formatFromFileName(String name) {
  final n = name.toLowerCase().trim();
  if (n.endsWith('.xlsx')) return SourceFormat.xlsx;
  if (n.endsWith('.csv')) return SourceFormat.csv;
  if (n.endsWith('.json')) return SourceFormat.json;
  return null;
}

/// Bir kaynak satırı / JSON nesnesi.
class SourceRecord {
  SourceRecord({required this.index, required this.location, required this.values, this.parentIndex});

  /// Veri kümesi içindeki sıra (0'dan).
  final int index;

  /// İnsan tarafından okunur konum: "Row 14" / "customers[3].vehicles[1]".
  final String location;

  /// Alan yolu -> değer (String, num, bool, DateTime, `List<Object?>` ya da null).
  final Map<String, Object?> values;

  /// JSON alt koleksiyonlarında üst veri kümesindeki kaydın sırası.
  final int? parentIndex;
}

/// Eşlenecek tek bir tablo: bir Excel sayfası, bir CSV dosyası veya bir JSON koleksiyonu.
class SourceDataset {
  SourceDataset({
    required this.id,
    required this.fileName,
    required this.format,
    required this.label,
    required this.headers,
    required this.records,
    this.parentId,
    this.pathPrefix = '',
    List<String>? warnings,
    this.headerRow = 0,
  }) : warnings = warnings ?? <String>[];

  /// Oturum içinde benzersiz (dosya + sayfa/yol).
  final String id;
  final String fileName;
  final SourceFormat format;

  /// Sayfa adı / JSON yolu ("customers[]", "customers[].vehicles[]") / CSV için dosya adı.
  final String label;

  /// Kaynak alan adları (JSON'da göreli yollar: "client_name", "address.city").
  final List<String> headers;
  final List<SourceRecord> records;

  /// JSON alt koleksiyonu ise üst veri kümesi kimliği (ör. müşteri altındaki araçlar).
  final String? parentId;

  /// Alan yollarının kullanıcıya gösterilen öneki ("customers[].vehicles[].").
  final String pathPrefix;
  final List<String> warnings;

  /// Tablolarda başlık satırının 0 tabanlı sırası.
  final int headerRow;

  String displayField(String h) => '$pathPrefix$h';

  /// İlk [n] boş olmayan örnek değer (önizleme ve tür tahmini).
  List<Object?> samples(String header, [int n = 3]) {
    final out = <Object?>[];
    for (final r in records) {
      final v = r.values[header];
      if (v == null || (v is String && v.trim().isEmpty)) continue;
      out.add(v);
      if (out.length >= n) break;
    }
    return out;
  }
}

class ParsedFile {
  ParsedFile({
    required this.fileName,
    required this.format,
    required this.sizeBytes,
    required this.datasets,
    List<String>? warnings,
  }) : warnings = warnings ?? <String>[];
  final String fileName;
  final SourceFormat format;
  final int sizeBytes;
  final List<SourceDataset> datasets;
  final List<String> warnings;

  int get recordCount => datasets.fold(0, (s, d) => s + d.records.length);
}

/// Kullanıcıya gösterilecek, anlaşılır ayrıştırma hatası.
class SourceParseException implements Exception {
  SourceParseException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Sınırlar — Firebase RTDB çok-yollu yazım boyutu ve tarayıcı belleği dikkate alınarak.
abstract final class MigrationLimits {
  /// Tek dosya üst sınırı.
  static const int maxFileBytes = 15 * 1024 * 1024;

  /// Bir oturumdaki tüm dosyaların toplamı.
  static const int maxSessionBytes = 40 * 1024 * 1024;

  /// Bir veri kümesindeki (sayfa / CSV / koleksiyon) en fazla kayıt.
  static const int maxRowsPerDataset = 25000;

  /// Bir taşıma oturumundaki en fazla kayıt.
  static const int maxRecordsPerSession = 60000;

  /// Bir oturumdaki en fazla dosya.
  static const int maxFiles = 20;

  /// Tek bir atomik yazımdaki kayıt sayısı.
  static const int writeChunk = 40;

  /// Bir hücre / alan değerinin en uzun hali (fazlası kırpılır, uyarıyla).
  static const int maxCellChars = 4000;
}
