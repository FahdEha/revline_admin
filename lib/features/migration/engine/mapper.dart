// lib/features/migration/engine/mapper.dart
//
// Kural tabanlı alan eşleme motoru — yapay zekâ / LLM / dış servis YOK.
//
//  Seviye 1  Tam şema eşleşmesi     başlık == alan anahtarı/etiketi             → otomatik
//  Seviye 2  Tam takma ad eşleşmesi başlık ∈ çok dilli takma ad sözlüğü         → otomatik
//  Seviye 3  Normalize eşleşme      dolgu + varlığın kendi öneki atılarak       → otomatik
//  Seviye 4  Benzerlik önerisi      düzenleme mesafesi + sözcük Dice            → onay gerekir
//  Seviye 5  Bağlam kuralları       örnek değer türü (e-posta, telefon, VIN, tarih) → onay gerekir
//  Seviye 6  Elle eşleme            kullanıcı seçer
//
// Bir hedef alan en fazla bir kaynak alana bağlanır (bire bir). Çakışmada daha güçlü eşleşme kalır,
// diğeri "çakışma — inceleyin" olur. Birden çok alana eşit uyan başlık "belirsiz" olarak bırakılır.

import 'aliases.dart';
import 'convert.dart';
import 'normalize.dart';
import 'schema.dart';
import 'similarity.dart';
import 'source.dart';

enum MapStatus {
  /// Seviye 1-3: otomatik eşlendi.
  auto,

  /// Seviye 4-5: önerildi, kullanıcı onayı gerekir.
  suggested,

  /// Kullanıcı onayladı veya elle seçti.
  confirmed,

  /// Birden çok olası alan — kullanıcı seçmeli.
  ambiguous,

  /// Bilinen ama REVLINE şemasında karşılığı olmayan alan (arşivlenir).
  unsupported,

  /// Hiçbir eşleşme yok (arşivlenir; elle eşlenebilir).
  unmapped,

  /// Kullanıcı yok saydı (yine de arşivlenir).
  ignored,
}

extension MapStatusInfo on MapStatus {
  String get label => switch (this) {
        MapStatus.auto => 'Automatically matched',
        MapStatus.suggested => 'Suggested — confirm',
        MapStatus.confirmed => 'Confirmed',
        MapStatus.ambiguous => 'Ambiguous — choose',
        MapStatus.unsupported => 'Not supported (archived)',
        MapStatus.unmapped => 'Unmapped (archived)',
        MapStatus.ignored => 'Ignored (archived)',
      };

  /// Bu durumdaki eşleme içe aktarmada kullanılır mı?
  bool get isActive => this == MapStatus.auto || this == MapStatus.confirmed;

  bool get needsAttention => this == MapStatus.suggested || this == MapStatus.ambiguous;
}

class FieldMapping {
  FieldMapping({
    required this.source,
    this.target,
    required this.status,
    this.level = 6,
    this.confidence = 0,
    this.reason = '',
    this.candidates = const [],
    this.unsupportedKey,
  });

  final String source;
  String? target;
  MapStatus status;

  /// 1..6 (bkz. dosya başı).
  int level;
  double confidence;
  String reason;

  /// Belirsiz / öneri durumunda olası hedefler (güçlüden zayıfa).
  List<String> candidates;

  /// [MapStatus.unsupported] ise bilinen alanın anahtarı (açıklama için).
  String? unsupportedKey;

  FieldMapping copy() => FieldMapping(
        source: source,
        target: target,
        status: status,
        level: level,
        confidence: confidence,
        reason: reason,
        candidates: List.of(candidates),
        unsupportedKey: unsupportedKey,
      );

  String get confidenceLabel {
    if (!status.isActive && status != MapStatus.suggested) return '—';
    if (confidence >= 0.95) return 'High';
    if (confidence >= 0.85) return 'Good';
    return 'Low';
  }
}

/// Önceden hesaplanmış, normalize takma ad dizini.
class _AliasIndex {
  _AliasIndex(this.entity) {
    final schema = schemaOf(entity);
    final aliases = kAliases[entity] ?? const <String, List<String>>{};
    final supported = schema.fields.map((f) => f.key).toSet();
    final unsupported = schema.unsupported.map((u) => u.key).toSet();
    for (final f in schema.fields) {
      _exact.putIfAbsent(normalizeHeader(f.key), () => <String>{}).add(f.key);
      _exact.putIfAbsent(normalizeHeader(f.label), () => <String>{}).add(f.key);
    }
    aliases.forEach((key, list) {
      if (!supported.contains(key) && !unsupported.contains(key)) return;
      for (final a in [key, ...list]) {
        final n = normalizeHeader(a);
        if (n.isEmpty) continue;
        _alias.putIfAbsent(n, () => <String>{}).add(key);
        final l = looseHeader(n, entity.name);
        if (l.isNotEmpty) _loose.putIfAbsent(l, () => <String>{}).add(key);
        _all.add(MapEntry(n, key));
      }
    });
  }

  final MEntity entity;
  final _exact = <String, Set<String>>{};
  final _alias = <String, Set<String>>{};
  final _loose = <String, Set<String>>{};
  final _all = <MapEntry<String, String>>[];
}

final _indexes = <MEntity, _AliasIndex>{};
_AliasIndex _indexOf(MEntity e) => _indexes.putIfAbsent(e, () => _AliasIndex(e));

bool _isSupportedKey(MEntity e, String key) => schemaOf(e).field(key) != null;

UnsupportedField? unsupportedOf(MEntity e, String key) {
  for (final u in schemaOf(e).unsupported) {
    if (u.key == key) return u;
  }
  return null;
}

/// Tek bir başlık için eşleme önerisi (çakışma çözümü öncesi).
/// Tek başına anlamı belirsiz genel başlıklar.
const kGenericHeaders = {'status', 'state', 'type', 'kind', 'category', 'value', 'amount', 'date', 'الحاله', 'حاله', 'النوع', 'نوع', 'التاريخ', 'القيمه', 'المبلغ', 'الحالة', 'حالة', 'القيمة'};

FieldMapping suggestField(MEntity entity, String header, List<Object?> samples, {bool quick = false}) {
  final idx = _indexOf(entity);
  final norm = normalizeHeader(header);
  if (norm.isEmpty) return FieldMapping(source: header, status: MapStatus.unmapped, reason: 'Empty column name');

  // Kiracı / şube kimlikleri asla güvenilmez.
  if (kNeverTrustedSourceKeys.contains(norm) || kNeverTrustedSourceKeys.contains(norm.replaceAll(' ', ''))) {
    return FieldMapping(
      source: header,
      status: MapStatus.unsupported,
      unsupportedKey: 'branch_id',
      reason: 'Merchant and branch IDs from files are never used. Records always go to your signed-in center and current branch.',
    );
  }

  FieldMapping fromSet(Set<String> keys, int level, double conf, String why) {
    final sup = keys.where((k) => _isSupportedKey(entity, k)).toList();
    final uns = keys.where((k) => !_isSupportedKey(entity, k)).toList();
    if (sup.length == 1) {
      return FieldMapping(source: header, target: sup.first, status: MapStatus.auto, level: level, confidence: conf, reason: why);
    }
    if (sup.length > 1) {
      return FieldMapping(
        source: header,
        status: MapStatus.ambiguous,
        level: level,
        confidence: conf,
        candidates: sup,
        reason: '"$header" can mean ${sup.map((k) => schemaOf(entity).field(k)!.label).join(' or ')} — choose one.',
      );
    }
    final u = unsupportedOf(entity, uns.first)!;
    return FieldMapping(source: header, status: MapStatus.unsupported, level: level, unsupportedKey: u.key, reason: u.reason);
  }

  // Seviye 1
  final exact = idx._exact[norm];
  if (exact != null && exact.isNotEmpty) return fromSet(exact, 1, 1.0, 'Column name matches the REVLINE field name.');
  // Seviye 2
  final alias = idx._alias[norm];
  if (alias != null && alias.isNotEmpty) {
    final m = fromSet(alias, 2, 0.97, 'Known column name from the alias dictionary.');
    // "Status", "Type", "الحالة" gibi genel başlıklar farklı sistemlerde farklı anlamlara gelir:
    // otomatik eşlenmez, kullanıcı onayı istenir.
    if (m.status == MapStatus.auto && kGenericHeaders.contains(norm)) {
      final f = schemaOf(entity).field(m.target!)!;
      return FieldMapping(
        source: header,
        target: f.key,
        status: MapStatus.suggested,
        level: 2,
        confidence: 0.6,
        candidates: [f.key],
        reason: '"$header" is a generic column name. It most likely means "${f.label}" — check the sample values and confirm.',
      );
    }
    return m;
  }
  // Seviye 3
  final loose = looseHeader(norm, entity.name);
  final ls = idx._loose[loose];
  if (ls != null && ls.isNotEmpty) {
    return fromSet(ls, 3, 0.9, 'Matches a known name after removing "${entity.singular}" prefixes and filler words.');
  }

  if (quick) return FieldMapping(source: header, status: MapStatus.unmapped);

  // Seviye 4 — benzerlik
  final scores = <String, double>{};
  for (final e in idx._all) {
    final s = headerSimilarity(norm, e.key);
    final ls2 = loose.isEmpty ? 0.0 : headerSimilarity(loose, looseHeader(e.key, entity.name));
    final best = s > ls2 ? s : ls2;
    if (best > (scores[e.value] ?? 0)) scores[e.value] = best;
  }
  final ranked = scores.entries.where((e) => e.value >= 0.78).toList()..sort((a, b) => b.value.compareTo(a.value));
  if (ranked.isNotEmpty) {
    final top = ranked.first;
    final close = ranked.where((e) => e.key != top.key && top.value - e.value < 0.04).map((e) => e.key).toList();
    if (!_isSupportedKey(entity, top.key) && close.isEmpty) {
      final u = unsupportedOf(entity, top.key)!;
      return FieldMapping(
          source: header, status: MapStatus.unsupported, level: 4, confidence: top.value, unsupportedKey: u.key, reason: 'Looks like "${u.label}". ${u.reason}');
    }
    final supportedClose = [top.key, ...close].where((k) => _isSupportedKey(entity, k)).toList();
    if (supportedClose.length > 1) {
      return FieldMapping(
        source: header,
        status: MapStatus.ambiguous,
        level: 4,
        confidence: top.value,
        candidates: supportedClose,
        reason: 'Similar to several fields (${supportedClose.map((k) => schemaOf(entity).field(k)!.label).join(', ')}).',
      );
    }
    if (supportedClose.length == 1) {
      final f = schemaOf(entity).field(supportedClose.first)!;
      return FieldMapping(
        source: header,
        target: f.key,
        status: MapStatus.suggested,
        level: 4,
        confidence: top.value,
        candidates: [f.key],
        reason: 'Similar to "${f.label}" (${(top.value * 100).round()}% name similarity). Please confirm.',
      );
    }
  }

  // Seviye 5 — bağlam: örnek değerlerin biçimi
  final ctx = _contextGuess(entity, samples);
  if (ctx != null) return ctx.copyWithSource(header);

  return FieldMapping(source: header, status: MapStatus.unmapped, reason: 'No matching REVLINE field. Choose one or leave it to be archived.');
}

extension on FieldMapping {
  FieldMapping copyWithSource(String s) => FieldMapping(
      source: s, target: target, status: status, level: level, confidence: confidence, reason: reason, candidates: candidates, unsupportedKey: unsupportedKey);
}

FieldMapping? _contextGuess(MEntity entity, List<Object?> samples) {
  final vals = samples.where((v) => !isBlankValue(v)).toList();
  if (vals.length < 2) return null;
  bool all(bool Function(Object?) t) => vals.every(t);
  final schema = schemaOf(entity);

  FieldMapping? to(String key, String why, double conf) {
    final f = schema.field(key);
    if (f == null) return null;
    return FieldMapping(source: '', target: key, status: MapStatus.suggested, level: 5, confidence: conf, candidates: [key], reason: '$why Please confirm.');
  }

  if (all((v) => parseEmail(v).value != null)) return to(entity == MEntity.invoices ? 'customer_email' : 'email', 'All sample values are email addresses.', 0.8);
  if (all((v) => RegExp(r'^[A-HJ-NPR-Z0-9]{17}$').hasMatch(cleanText(v).toUpperCase()))) {
    return to('vin', 'Sample values look like 17-character VIN numbers.', 0.8);
  }
  if (all((v) {
    final p = normalizePhone(v);
    return p.ok && p.value.startsWith('01') && p.value.length == 11;
  })) {
    final key = switch (entity) {
      MEntity.customers || MEntity.suppliers => 'phone',
      MEntity.vehicles => 'owner_phone',
      _ => 'customer_phone',
    };
    return to(key, 'All sample values are Egyptian mobile numbers.', 0.8);
  }
  return null;
}

/// Bir veri kümesinin tüm başlıkları için eşleme + bire bir çakışma çözümü.
List<FieldMapping> suggestMappings(MEntity entity, SourceDataset ds) {
  final list = [for (final h in ds.headers) suggestField(entity, h, ds.samples(h, 5))];
  resolveConflicts(list);
  return list;
}

int _rank(FieldMapping m) {
  final base = switch (m.status) {
    MapStatus.confirmed => 1000,
    MapStatus.auto => 500,
    MapStatus.suggested => 200,
    _ => 0,
  };
  return base + ((7 - m.level) * 20) + (m.confidence * 10).round();
}

/// Aynı hedefe otomatik bağlanan birden çok kaynak: hepsi kullanılabilir (bir alan birden çok sütundan
/// beslenebilir), ancak en güçlüsü dışındakiler kullanıcı onayına düşer. İlk geçerli değer kullanılır,
/// farklı değerler arşivde saklanır (bkz. plan.dart).
void resolveConflicts(List<FieldMapping> list) {
  final byTarget = <String, List<FieldMapping>>{};
  for (final m in list) {
    if (m.target != null && m.status == MapStatus.auto) {
      byTarget.putIfAbsent(m.target!, () => []).add(m);
    }
  }
  byTarget.forEach((target, ms) {
    if (ms.length < 2) return;
    ms.sort((a, b) => _rank(b).compareTo(_rank(a)));
    final keep = ms.first;
    for (final other in ms.skip(1)) {
      other.status = MapStatus.suggested;
      other.candidates = [target];
      other.reason = '"${keep.source}" is also mapped to this field. Both columns can be used: the first non-empty value is imported and other values are kept in the migration archive. Please confirm.';
    }
  });
}

/// Kaynak sütunlarının sırası korunarak bu alana eşlenen diğer sütunlar.
List<String> sourcesFor(List<FieldMapping> list, String target) => [
      for (final m in list)
        if (m.target == target && (m.status.isActive || m.status == MapStatus.suggested)) m.source,
    ];

/// Elle değişiklik: hedefi ata (null = yok say). Aynı hedef başka sütunlarda da kalabilir.
void setManualMapping(List<FieldMapping> list, String source, String? target) {
  final m = list.firstWhere((x) => x.source == source);
  if (target == null) {
    m.target = null;
    m.status = MapStatus.ignored;
    m.reason = 'Ignored by you. The values are kept in the migration archive.';
  } else {
    m.target = target;
    m.status = MapStatus.confirmed;
    m.level = m.level < 6 && m.candidates.contains(target) ? m.level : 6;
    m.confidence = 1;
    m.reason = 'Chosen by you.';
  }
}

void confirmSuggestion(FieldMapping m) {
  if (m.status == MapStatus.suggested && m.target != null) {
    m.status = MapStatus.confirmed;
    m.reason = m.reason.replaceAll(' Please confirm.', '');
  }
}

/// Eşlenmiş aktif hedefler.
Set<String> activeTargets(List<FieldMapping> list) => {for (final m in list) if (m.status.isActive && m.target != null) m.target!};

/// Eşleme eksikleri: karşılanmamış zorunlu alanlar.
List<FieldDef> missingRequired(MEntity entity, List<FieldMapping> list, {bool hasParentLink = false}) {
  final targets = activeTargets(list);
  final out = <FieldDef>[];
  for (final f in schemaOf(entity).requiredFields) {
    if (hasParentLink && f.type == FType.ref) continue;
    if (!requiredSatisfied(entity, f.key, targets)) out.add(f);
  }
  return out;
}

// ───────────────────────── Varlık tespiti ─────────────────────────

class EntityGuess {
  const EntityGuess(this.entity, this.score, this.reason);
  final MEntity? entity;
  final double score;
  final String reason;
}

/// Kural tabanlı varlık tahmini: dosya/sayfa/koleksiyon adı + başlıkların takma ad isabeti.
EntityGuess guessEntity(SourceDataset ds, {MEntity? parentEntity}) {
  final name = normalizeHeader('${ds.label} ${ds.format == SourceFormat.csv ? ds.fileName.replaceAll(RegExp(r'\.csv$', caseSensitive: false), '') : ''}');
  final lastSegment = normalizeHeader(ds.label.split('.').last);
  // Ödeme kayıtları ayrı bir varlık olarak içe aktarılmaz (fatura sayfasındaki ödenen tutar / ödeme yöntemi kullanılır).
  final payRx = RegExp(r'(^| )(payments?|transactions|receipts|المدفوعات|مدفوعات|الدفعات|دفعات|سدادات|المقبوضات)$');
  if (payRx.hasMatch(lastSegment) || payRx.hasMatch(name)) {
    return const EntityGuess(null, 0,
        'Looks like a list of payments. Payments are not imported on their own — use the paid amount and payment method columns of your invoices. Choose a type only if this is something else.');
  }
  final scores = <MEntity, double>{};
  final reasons = <MEntity, String>{};
  for (final e in MEntity.values) {
    var s = 0.0;
    for (final hint in kEntityNameHints[e] ?? const <String>[]) {
      final h = normalizeHeader(hint);
      if (h.isEmpty) continue;
      if (lastSegment == h || name == h) {
        s += 3;
        reasons[e] = 'Named "${ds.label}"';
        break;
      }
      if (RegExp('(^| )${RegExp.escape(h)}( |\$)').hasMatch(name)) {
        s += 2;
        reasons[e] = 'Name contains "$hint"';
        break;
      }
    }
    // Başlık isabeti: tam/takma ad eşleşen başlık oranı
    var hits = 0;
    for (final h in ds.headers) {
      final m = suggestField(e, h, const [], quick: true);
      if (m.status == MapStatus.auto && m.level <= 2 && m.target != 'external_id') hits++;
    }
    if (ds.headers.isNotEmpty) {
      final ratio = hits / ds.headers.length;
      s += ratio * 3;
      if (hits > 0 && !reasons.containsKey(e)) reasons[e] = '$hits of ${ds.headers.length} columns match ${e.label.toLowerCase()} fields';
    }
    scores[e] = s;
  }
  // Ayırt edici alan kuralları
  void boost(MEntity e, Iterable<String> keys, double by, String why) {
    for (final h in ds.headers) {
      final m = suggestField(e, h, const [], quick: true);
      if (m.status == MapStatus.auto && keys.contains(m.target)) {
        scores[e] = scores[e]! + by;
        reasons[e] ??= why;
        return;
      }
    }
  }

  boost(MEntity.vehicles, ['vin', 'year', 'brand'], 0.8, 'Has vehicle columns');
  boost(MEntity.invoices, ['paid_amount', 'tax_amount', 'number', 'due_at'], 0.8, 'Has invoice columns');
  boost(MEntity.inventory, ['sku', 'barcode', 'reorder_point', 'sell_price'], 0.8, 'Has stock columns');
  boost(MEntity.appointments, ['time', 'duration_minutes'], 0.6, 'Has appointment columns');
  boost(MEntity.jobOrders, ['complaint', 'job_number', 'labor_cost', 'check_in_date'], 0.6, 'Has job order columns');
  boost(MEntity.suppliers, ['contact_name', 'payment_terms', 'lead_time_days'], 0.8, 'Has supplier columns');
  if (parentEntity == MEntity.customers) scores[MEntity.vehicles] = scores[MEntity.vehicles]! + 1.5;
  if (parentEntity == MEntity.invoices) scores[MEntity.invoiceLines] = scores[MEntity.invoiceLines]! + 2.5;
  if (parentEntity == null) scores[MEntity.invoiceLines] = scores[MEntity.invoiceLines]! - 1;

  final ranked = scores.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final top = ranked.first;
  if (top.value < 1.0) return const EntityGuess(null, 0, 'Could not tell what this data contains — choose a category.');
  final second = ranked[1];
  if (top.value - second.value < 0.3) {
    return EntityGuess(top.key, top.value, '${reasons[top.key] ?? 'Best match'} (could also be ${second.key.label}) — please check.');
  }
  return EntityGuess(top.key, top.value, reasons[top.key] ?? 'Best match');
}
