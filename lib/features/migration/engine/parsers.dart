// lib/features/migration/engine/parsers.dart
//
// Yerel dosya ayrıştırıcıları: XLSX (çok sayfalı), CSV (UTF-8/BOM, ayırıcı tespiti), JSON (iç içe).
// Dosyalar hiçbir sunucuya gönderilmez; tamamı tarayıcıda işlenir. Saf Dart (VM testlerinde çalışır).

import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import 'source.dart';

/// Dosya adına göre biçimi seçer ve ayrıştırır. Anlaşılır [SourceParseException] fırlatır.
ParsedFile parseSourceFile(String fileName, Uint8List bytes, {String? idPrefix}) {
  final format = formatFromFileName(fileName);
  if (format == null) {
    throw SourceParseException('"$fileName" is not supported. Upload an Excel (.xlsx), CSV (.csv) or JSON (.json) file.');
  }
  if (bytes.isEmpty) throw SourceParseException('"$fileName" is empty.');
  if (bytes.length > MigrationLimits.maxFileBytes) {
    throw SourceParseException(
        '"$fileName" is ${(bytes.length / 1048576).toStringAsFixed(1)} MB. The limit is ${MigrationLimits.maxFileBytes ~/ 1048576} MB per file — split it into smaller files.');
  }
  final prefix = idPrefix ?? fileName;
  switch (format) {
    case SourceFormat.csv:
      return parseCsvFile(fileName, bytes, idPrefix: prefix);
    case SourceFormat.json:
      return parseJsonFile(fileName, bytes, idPrefix: prefix);
    case SourceFormat.xlsx:
      return parseXlsxFile(fileName, bytes, idPrefix: prefix);
  }
}

// ───────────────────────── Metin çözme ─────────────────────────

/// UTF-8 (BOM'lu/BOM'suz) ve UTF-16 LE/BE (BOM'lu). Başka kodlamalar açık bir hatayla reddedilir:
/// Arapça metnin bozulmuş halde içeri alınmasındansa kullanıcıya "UTF-8 olarak kaydet" denir.
String decodeText(Uint8List bytes, String fileName) {
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return _utf16(bytes.sublist(2), littleEndian: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return _utf16(bytes.sublist(2), littleEndian: false);
  }
  var start = 0;
  if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) start = 3;
  try {
    return utf8.decode(bytes.sublist(start));
  } on FormatException {
    throw SourceParseException(
        '"$fileName" is not saved as UTF-8, so Arabic text would be damaged. In Excel choose "Save As → CSV UTF-8 (Comma delimited)" and upload again.');
  }
}

String _utf16(Uint8List b, {required bool littleEndian}) {
  final units = <int>[];
  for (var i = 0; i + 1 < b.length; i += 2) {
    units.add(littleEndian ? (b[i] | (b[i + 1] << 8)) : ((b[i] << 8) | b[i + 1]));
  }
  return String.fromCharCodes(units);
}

// ───────────────────────── CSV ─────────────────────────

/// İlk satırlarda (tırnak dışında) en tutarlı ayırıcıyı seçer: , ; TAB |
String detectDelimiter(String text) {
  const candidates = [',', ';', '\t', '|'];
  final lines = <String>[];
  var inQ = false;
  final cur = StringBuffer();
  for (var i = 0; i < text.length && lines.length < 12; i++) {
    final c = text[i];
    if (c == '"') inQ = !inQ;
    if (!inQ && (c == '\n' || c == '\r')) {
      if (cur.isNotEmpty) lines.add(cur.toString());
      cur.clear();
      continue;
    }
    cur.write(c);
  }
  if (cur.isNotEmpty && lines.length < 12) lines.add(cur.toString());
  if (lines.isEmpty) return ',';

  int countOutsideQuotes(String line, String d) {
    var n = 0;
    var q = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') q = !q;
      if (!q && c == d) n++;
    }
    return n;
  }

  var best = ',';
  var bestScore = -1.0;
  for (final d in candidates) {
    final counts = lines.map((l) => countOutsideQuotes(l, d)).toList();
    final first = counts.first;
    if (first == 0) continue;
    final consistent = counts.where((c) => c == first).length / counts.length;
    final score = consistent * 10 + first.clamp(0, 50) / 50;
    if (score > bestScore) {
      bestScore = score;
      best = d;
    }
  }
  return best;
}

/// RFC 4180 CSV ayrıştırıcı: tırnaklı alanlar, kaçışlı "" ve tırnak içindeki satır sonları.
List<List<String>> parseCsvText(String text, {String? delimiter}) {
  final d = delimiter ?? detectDelimiter(text);
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var quoteStartLine = 0;
  var line = 1;
  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        inQuotes = false;
        i++;
        continue;
      }
      if (c == '\n') line++;
      field.write(c);
      i++;
      continue;
    }
    if (c == '"' && field.isEmpty) {
      inQuotes = true;
      quoteStartLine = line;
      i++;
      continue;
    }
    if (c == d) {
      row.add(field.toString());
      field.clear();
      i++;
      continue;
    }
    if (c == '\r' || c == '\n') {
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <String>[];
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      line++;
      i++;
      continue;
    }
    field.write(c);
    i++;
  }
  if (inQuotes) {
    throw SourceParseException('The file has an opening quote (") on line $quoteStartLine that is never closed. Check that line in the file.');
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

ParsedFile parseCsvFile(String fileName, Uint8List bytes, {required String idPrefix}) {
  final text = decodeText(bytes, fileName);
  if (text.trim().isEmpty) throw SourceParseException('"$fileName" has no data.');
  final delimiter = detectDelimiter(text);
  final rows = parseCsvText(text, delimiter: delimiter);
  final ds = tableDataset(
    id: '$idPrefix::csv',
    fileName: fileName,
    format: SourceFormat.csv,
    label: fileName,
    rows: rows.map((r) => r.map<Object?>((v) => v).toList()).toList(),
  );
  final dname = switch (delimiter) { ';' => 'semicolon', '\t' => 'tab', '|' => 'pipe', _ => 'comma' };
  ds.warnings.insert(0, 'Columns separated by $dname.');
  if (ds.headers.length <= 1 && rows.length > 1) {
    ds.warnings.add('Only one column was found. If your data has several columns, check the separator used in the file.');
  }
  return ParsedFile(fileName: fileName, format: SourceFormat.csv, sizeBytes: bytes.length, datasets: [ds]);
}

// ───────────────────────── Tablo → veri kümesi ─────────────────────────

bool _blank(Object? v) => v == null || (v is String && v.trim().isEmpty);

bool _numericLike(Object? v) {
  if (v is num) return true;
  if (v is DateTime) return true;
  if (v is String) return RegExp(r'^[\s\d.,:/\-+]+$').hasMatch(v.trim());
  return false;
}

/// İlk 15 satırda, dolu ve çoğunlukla metin hücreli ilk satır = başlık satırı.
int detectHeaderRow(List<List<Object?>> rows) {
  var maxCols = 0;
  for (final r in rows.take(30)) {
    final n = r.where((v) => !_blank(v)).length;
    if (n > maxCols) maxCols = n;
  }
  if (maxCols == 0) return 0;
  for (var i = 0; i < rows.length && i < 15; i++) {
    final cells = rows[i].where((v) => !_blank(v)).toList();
    if (cells.length < (maxCols * 0.5).ceil() || cells.isEmpty) continue;
    final texty = cells.where((v) => !_numericLike(v)).length / cells.length;
    if (texty >= 0.6) return i;
  }
  return 0;
}

String _columnLetter(int i) {
  var n = i + 1;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

/// Satırlardan veri kümesi kurar. Başlıklar tekilleştirilir; boş başlık "Column C" olur;
/// tamamen boş satırlar atlanır; konumlar elektronik tablo satır numarasıyla verilir.
SourceDataset tableDataset({
  required String id,
  required String fileName,
  required SourceFormat format,
  required String label,
  required List<List<Object?>> rows,
  int? headerRow,
}) {
  final warnings = <String>[];
  if (rows.isEmpty) {
    return SourceDataset(id: id, fileName: fileName, format: format, label: label, headers: const [], records: const [], warnings: ['No rows.']);
  }
  final h = headerRow ?? detectHeaderRow(rows);
  final headerCells = rows[h];
  var width = 0;
  for (final r in rows) {
    if (r.length > width) width = r.length;
  }
  final headers = <String>[];
  final seen = <String, int>{};
  for (var c = 0; c < width; c++) {
    final raw = c < headerCells.length ? headerCells[c] : null;
    var name = _blank(raw) ? 'Column ${_columnLetter(c)}' : _cellText(raw).trim();
    final k = name.toLowerCase();
    if (seen.containsKey(k)) {
      seen[k] = seen[k]! + 1;
      name = '$name (${seen[k]})';
      warnings.add('Two columns are named "${name.replaceAll(RegExp(r' \(\d+\)$'), '')}"; the second is shown as "$name".');
    } else {
      seen[k] = 1;
    }
    headers.add(name);
  }
  final records = <SourceRecord>[];
  var truncated = 0;
  for (var i = h + 1; i < rows.length; i++) {
    final r = rows[i];
    if (r.every(_blank)) continue;
    if (records.length >= MigrationLimits.maxRowsPerDataset) {
      throw SourceParseException(
          '"$label" has more than ${MigrationLimits.maxRowsPerDataset} rows. Split it into smaller files (for example by year) and import them one after another.');
    }
    final values = <String, Object?>{};
    for (var c = 0; c < headers.length; c++) {
      var v = c < r.length ? r[c] : null;
      if (v is String) {
        if (v.length > MigrationLimits.maxCellChars) {
          v = v.substring(0, MigrationLimits.maxCellChars);
          truncated++;
        }
        if (v.trim().isEmpty) v = null;
      }
      values[headers[c]] = v;
    }
    records.add(SourceRecord(index: records.length, location: 'Row ${i + 1}', values: values));
  }
  if (h > 0) warnings.add('Header row detected on row ${h + 1}; rows above it were skipped.');
  if (truncated > 0) warnings.add('$truncated very long cell(s) were shortened to ${MigrationLimits.maxCellChars} characters.');
  return SourceDataset(
    id: id,
    fileName: fileName,
    format: format,
    label: label,
    headers: headers,
    records: records,
    warnings: warnings,
    headerRow: h,
  );
}

String _cellText(Object? v) {
  if (v == null) return '';
  if (v is double && v == v.roundToDouble()) return v.toInt().toString();
  return v.toString();
}

// ───────────────────────── XLSX ─────────────────────────

ParsedFile parseXlsxFile(String fileName, Uint8List bytes, {required String idPrefix}) {
  // XLSX bir ZIP arşividir: "PK" imzası yoksa (ör. eski .xls yeniden adlandırılmış) açık hata.
  if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
    throw SourceParseException(
        '"$fileName" is not a valid .xlsx workbook. Older .xls files are not supported — open the file in Excel and save it as .xlsx.');
  }
  final Excel book;
  try {
    book = Excel.decodeBytes(bytes);
  } catch (e) {
    throw SourceParseException('"$fileName" could not be opened as an Excel workbook. It may be damaged or password protected.');
  }
  final datasets = <SourceDataset>[];
  final fileWarnings = <String>[];
  for (final entry in book.tables.entries) {
    final sheetName = entry.key;
    final sheet = entry.value;
    var formulas = 0;
    final rows = <List<Object?>>[];
    for (final r in sheet.rows) {
      rows.add([
        for (final cell in r)
          () {
            final v = cell?.value;
            if (v is FormulaCellValue) {
              formulas++;
              return null;
            }
            return xlsxCellValue(v);
          }(),
      ]);
    }
    if (rows.every((r) => r.every(_blank))) continue; // boş sayfa
    final ds = tableDataset(
      id: '$idPrefix::sheet::$sheetName',
      fileName: fileName,
      format: SourceFormat.xlsx,
      label: sheetName,
      rows: rows,
    );
    if (formulas > 0) {
      ds.warnings.add(
          '$formulas formula cell(s) on sheet "$sheetName" have no stored value and were read as empty. In Excel select the sheet, Copy, then Paste Special → Values, and upload again.');
    }
    datasets.add(ds);
  }
  if (datasets.isEmpty) throw SourceParseException('"$fileName" has no sheets with data.');
  return ParsedFile(fileName: fileName, format: SourceFormat.xlsx, sizeBytes: bytes.length, datasets: datasets, warnings: fileWarnings);
}

/// excel paketinin hücre değerini sade Dart değerine çevirir (tarihler DateTime olarak korunur:
/// Excel'in yazılı tarih hücreleri gün/ay sırası belirsizliği taşımaz).
Object? xlsxCellValue(CellValue? v) {
  switch (v) {
    case null:
      return null;
    case TextCellValue():
      return v.toString();
    case IntCellValue():
      return v.value;
    case DoubleCellValue():
      return v.value;
    case BoolCellValue():
      return v.value;
    case DateCellValue():
      return DateTime(v.year, v.month, v.day);
    case DateTimeCellValue():
      return DateTime(v.year, v.month, v.day, v.hour, v.minute, v.second);
    case TimeCellValue():
      return '${v.hour.toString().padLeft(2, '0')}:${v.minute.toString().padLeft(2, '0')}';
    case FormulaCellValue():
      return null;
  }
}

// ───────────────────────── JSON ─────────────────────────

const _maxJsonDepth = 8;

ParsedFile parseJsonFile(String fileName, Uint8List bytes, {required String idPrefix}) {
  final text = decodeText(bytes, fileName);
  if (text.trim().isEmpty) throw SourceParseException('"$fileName" has no data.');
  final Object? root;
  try {
    root = jsonDecode(text);
  } on FormatException catch (e) {
    final off = e.offset;
    var where = '';
    if (off != null && off <= text.length) {
      final before = text.substring(0, off);
      final line = '\n'.allMatches(before).length + 1;
      final col = off - (before.lastIndexOf('\n') + 1) + 1;
      where = ' near line $line, column $col';
    }
    throw SourceParseException('"$fileName" is not valid JSON$where. Check for a missing comma, quote or bracket.');
  }
  final datasets = <SourceDataset>[];
  final warnings = <String>[];
  _discoverCollections(root, path: '', fileName: fileName, idPrefix: idPrefix, out: datasets, warnings: warnings, depth: 0);
  if (datasets.isEmpty) {
    throw SourceParseException(
        '"$fileName" does not contain a list of records. REVLINE expects an array of objects, e.g. [{"name": "..."}] or {"customers": [{...}]}.');
  }
  return ParsedFile(fileName: fileName, format: SourceFormat.json, sizeBytes: bytes.length, datasets: datasets, warnings: warnings);
}

bool _isRecordList(Object? v) => v is List && v.isNotEmpty && v.any((e) => e is Map);

/// {"id1": {...}, "id2": {...}} — Firebase / anahtarlı dışa aktarımlar.
bool _isKeyedCollection(Object? v) => v is Map && v.length >= 2 && v.values.every((e) => e is Map);

void _discoverCollections(
  Object? node, {
  required String path,
  required String fileName,
  required String idPrefix,
  required List<SourceDataset> out,
  required List<String> warnings,
  required int depth,
}) {
  if (depth > 4) return;
  if (_isRecordList(node)) {
    _buildCollection(node as List, path: path, fileName: fileName, idPrefix: idPrefix, out: out, warnings: warnings);
    return;
  }
  if (node is Map) {
    if (depth > 0 && _isKeyedCollection(node)) {
      final items = <Object?>[
        for (final e in node.entries) <String, Object?>{'_key': e.key.toString(), ...Map<String, Object?>.from(e.value as Map)},
      ];
      _buildCollection(items, path: path, fileName: fileName, idPrefix: idPrefix, out: out, warnings: warnings);
      return;
    }
    for (final e in node.entries) {
      final k = e.key.toString();
      if (k.startsWith('_')) continue; // "_instructions" gibi açıklama alanları
      _discoverCollections(e.value,
          path: path.isEmpty ? k : '$path.$k', fileName: fileName, idPrefix: idPrefix, out: out, warnings: warnings, depth: depth + 1);
    }
  }
}

void _buildCollection(
  List<dynamic> items, {
  required String path,
  required String fileName,
  required String idPrefix,
  required List<SourceDataset> out,
  required List<String> warnings,
}) {
  final label = path.isEmpty ? '[]' : '$path[]';
  final builder = _CollectionBuilder(label: label, displayBase: path.isEmpty ? '' : path);
  var skipped = 0;
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    if (it is! Map) {
      skipped++;
      continue;
    }
    if (builder.records.length >= MigrationLimits.maxRowsPerDataset) {
      throw SourceParseException('"$label" has more than ${MigrationLimits.maxRowsPerDataset} records. Split the file and import it in parts.');
    }
    builder.add(Map<dynamic, dynamic>.from(it), location: '${path.isEmpty ? '' : path}[$i]', parentIndex: null);
  }
  if (skipped > 0) warnings.add('$skipped item(s) in "$label" are not objects and were skipped.');
  builder.emit(fileName: fileName, idPrefix: idPrefix, out: out, parentId: null);
}

/// Bir koleksiyonun kayıtlarını düzleştirir; nesne listeleri alt koleksiyon olur (ilişki korunur).
class _CollectionBuilder {
  _CollectionBuilder({required this.label, required this.displayBase});
  final String label;
  final String displayBase;
  final headers = <String>[];
  final _headerSet = <String>{};
  final records = <SourceRecord>[];
  final warnings = <String>[];
  final children = <String, _CollectionBuilder>{};
  var _deepNesting = 0;

  void _header(String h) {
    if (_headerSet.add(h)) headers.add(h);
  }

  void add(Map<dynamic, dynamic> obj, {required String location, required int? parentIndex}) {
    final values = <String, Object?>{};
    final myIndex = records.length;
    void flatten(Map<dynamic, dynamic> m, String prefix, int depth) {
      for (final e in m.entries) {
        final key = '$prefix${e.key}';
        final v = e.value;
        if (v is Map) {
          if (depth >= _maxJsonDepth) {
            _deepNesting++;
            _header(key);
            values[key] = jsonEncode(v);
          } else {
            flatten(v, '$key.', depth + 1);
          }
        } else if (v is List) {
          if (v.any((x) => x is Map)) {
            final child = children.putIfAbsent(key, () => _CollectionBuilder(label: '$label.$key[]', displayBase: '$label.$key'));
            for (var j = 0; j < v.length; j++) {
              final x = v[j];
              if (x is Map) child.add(Map<dynamic, dynamic>.from(x), location: '$location.$key[$j]', parentIndex: myIndex);
            }
          } else {
            _header(key);
            values[key] = v.where((x) => x != null).toList();
          }
        } else {
          _header(key);
          var val = v;
          if (val is String && val.length > MigrationLimits.maxCellChars) val = val.substring(0, MigrationLimits.maxCellChars);
          values[key] = val is String && val.trim().isEmpty ? null : val;
        }
      }
    }

    flatten(obj, '', 0);
    records.add(SourceRecord(index: myIndex, location: location, values: values, parentIndex: parentIndex));
  }

  void emit({required String fileName, required String idPrefix, required List<SourceDataset> out, required String? parentId}) {
    final id = '$idPrefix::json::$label';
    if (_deepNesting > 0) warnings.add('$_deepNesting deeply nested value(s) were kept as text.');
    out.add(SourceDataset(
      id: id,
      fileName: fileName,
      format: SourceFormat.json,
      label: label,
      headers: headers,
      records: records,
      parentId: parentId,
      pathPrefix: '$label.',
      warnings: warnings,
    ));
    for (final c in children.values) {
      c.emit(fileName: fileName, idPrefix: idPrefix, out: out, parentId: id);
    }
  }
}
