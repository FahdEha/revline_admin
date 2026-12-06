// lib/features/migration/engine/plan.dart
//
// Taşıma planı: veri kümesi atamaları + eşlemeler → dönüştürülmüş, doğrulanmış, ilişkileri
// çözülmüş "staged" kayıtlar. Bu aşamada VERİTABANINA HİÇBİR ŞEY YAZILMAZ.
// Saf Dart.

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'convert.dart';
import 'mapper.dart';
import 'normalize.dart';
import 'schema.dart';
import 'source.dart';

// ───────────────────────── Plan girdileri ─────────────────────────

class DatasetPlan {
  DatasetPlan({
    required this.ds,
    this.entity,
    this.include = true,
    List<FieldMapping>? mappings,
    this.guessReason = '',
  }) : mappings = mappings ?? <FieldMapping>[];

  final SourceDataset ds;
  MEntity? entity;
  bool include;
  List<FieldMapping> mappings;
  String guessReason;

  /// Kaynak sütun -> seçilen tarih biçimi (parça sırası). Seçilmemişse değerlerden çıkarılır.
  final Map<String, DateFmt> dateFormats = {};

  /// Kaynak sütun -> seçilen sayı biçimi.
  final Map<String, NumberStyle> numberStyles = {};

  /// Hedef alan -> (enumKey(kaynak değer) -> kanonik değer; '' = boş bırak).
  final Map<String, Map<String, String>> valueMaps = {};

  String? profileId;
  String? profileName;

  bool get active => include && entity != null;

  void remap(MEntity e) {
    entity = e;
    mappings = suggestMappings(e, ds);
    dateFormats.clear();
    numberStyles.clear();
    valueMaps.clear();
    profileId = null;
    profileName = null;
  }
}

/// Mevcut REVLINE verisi (aktif veri kökü, sağlayıcılardan zaten yüklü listeler) — tarama yok.
class ExistingCustomer {
  const ExistingCustomer(this.id, this.name, this.phone, {this.linked = false});
  final String id;
  final String name;
  final String phone;

  /// Şube görünümünde müşteri uygulamasından bağlı mı (verisi customers/{uid} altında).
  final bool linked;
}

class ExistingVehicle {
  const ExistingVehicle(this.id, this.ownerId, this.plate, this.vin, {this.label = ''});
  final String id;
  final String ownerId;
  final String plate;
  final String vin;
  final String label;
}

class ExistingSupplier {
  const ExistingSupplier(this.id, this.name, this.phone);
  final String id;
  final String name;
  final String phone;
}

class ExistingProduct {
  const ExistingProduct(this.id, this.name, this.sku, this.barcode);
  final String id;
  final String name;
  final String sku;
  final String barcode;
}

class ExistingAppointment {
  const ExistingAppointment(this.id, this.customerId, this.startMs);
  final String id;
  final String customerId;
  final int startMs;
}

/// Mevcut personel profili (merchants/{mid}/staff/{id}).
class ExistingStaff {
  const ExistingStaff(this.id, this.name, {this.phone = '', this.email = '', this.active = true});
  final String id;
  final String name;
  final String phone;
  final String email;
  final bool active;
}

class RefEntry {
  const RefEntry(this.id, this.batchId, this.path);
  final String id;
  final String batchId;
  final String path;
}

class ExistingSnapshot {
  ExistingSnapshot({
    this.customers = const [],
    this.vehicles = const [],
    this.suppliers = const [],
    this.products = const [],
    this.invoiceNumbers = const {},
    this.jobCodes = const [],
    this.appointments = const [],
    this.staff = const [],
    Map<String, Map<String, RefEntry>>? refs,
  }) : refs = refs ?? {};

  final List<ExistingCustomer> customers;
  final List<ExistingVehicle> vehicles;
  final List<ExistingSupplier> suppliers;
  final List<ExistingProduct> products;
  final Set<String> invoiceNumbers;
  final List<String> jobCodes;
  final List<ExistingAppointment> appointments;

  /// Personel profilleri ("Staff member" alanını mevcut kayıtlara bağlamak için).
  final List<ExistingStaff> staff;

  /// Önceki içe aktarımların referans haritası: ad alanı -> refKey -> REVLINE kaydı.
  final Map<String, Map<String, RefEntry>> refs;
}

enum DuplicatePolicy { review, useExisting, importNew }

extension DuplicatePolicyInfo on DuplicatePolicy {
  String get label => switch (this) {
        DuplicatePolicy.review => 'Let me review each',
        DuplicatePolicy.useExisting => 'Skip — keep the existing record',
        DuplicatePolicy.importNew => 'Import as a new record',
      };
}

class AnalysisOptions {
  /// Varlık başına yinelenen kaydı ne yapalım (varsayılan: incele).
  final Map<MEntity, DuplicatePolicy> duplicatePolicy = {};

  /// Kayıt bazlı kullanıcı kararları: recordUid -> karar.
  final Map<String, Decision> overrides = {};
}

// ───────────────────────── Çıktı ─────────────────────────

enum Severity { error, review, warning }

class Issue {
  const Issue(this.severity, this.code, this.message, {this.field = ''});
  final Severity severity;

  /// Kararlı kod (ör. "required", "invalid_phone", "ref_not_found") — kişisel veri içermez.
  final String code;
  final String message;
  final String field;
}

enum Decision {
  /// Yeni REVLINE kaydı olarak oluşturulacak.
  create,

  /// İçe aktarılmayacak; ilişkiler mevcut REVLINE kaydına bağlanır.
  useExisting,

  /// Kullanıcı kararı bekliyor (yinelenen olasılığı / belirsiz değer).
  needsReview,

  /// Hata nedeniyle içe aktarılamaz.
  blocked,
}

extension DecisionInfo on Decision {
  String get label => switch (this) {
        Decision.create => 'Will be imported',
        Decision.useExisting => 'Skipped — existing record used',
        Decision.needsReview => 'Needs your review',
        Decision.blocked => 'Cannot be imported',
      };
}

class DuplicateMatch {
  const DuplicateMatch(this.existingId, this.reason, {this.definitive = false, this.label = ''});
  final String existingId;
  final String reason;
  final String label;

  /// Aynı kaynak kaydı daha önce içe aktarılmış (migration refs) — kesin.
  final bool definitive;
}

/// Bir ilişki bağlantısı: ya aynı plandaki bir kayda ya da mevcut bir REVLINE kaydına.
class Link {
  Link.staged(StagedRecord this.staged, this.how)
      : existingId = null,
        existingLinked = false;
  Link.existing(String this.existingId, this.how, {this.existingLinked = false}) : staged = null;
  final StagedRecord? staged;
  final String? existingId;
  final String how;

  /// Mevcut müşteri şubede müşteri uygulamasından bağlı mı (araç yolu için).
  final bool existingLinked;
}

class StagedRecord {
  StagedRecord({required this.entity, required this.plan, required this.src});
  final MEntity entity;
  final DatasetPlan plan;
  final SourceRecord src;

  String key = '';
  String? externalId;
  final Map<String, Object?> values = {};
  final Map<String, Object?> raw = {};

  /// Eşlenmemiş / desteklenmeyen / yok sayılan kaynak alanları (arşive gider).
  final Map<String, Object?> extras = {};
  final List<Issue> issues = [];

  final Map<MEntity, Link> links = {};
  final List<StagedRecord> children = [];
  DuplicateMatch? duplicate;
  Decision decision = Decision.create;
  String decisionReason = '';

  // Yürütme sırasında atanır
  String? newId;
  String? path;

  /// "Staff member" alanı mevcut bir personel profiline bağlandıysa.
  String? staffId;
  String? staffName;

  String get uid => '${plan.ds.id}#${src.index}';
  String get location => '${plan.ds.fileName}${plan.ds.format == SourceFormat.csv ? '' : ' › ${plan.ds.label}'} › ${src.location}';

  bool get hasErrors => issues.any((i) => i.severity == Severity.error);
  bool get hasReview => issues.any((i) => i.severity == Severity.review);

  String text(String k) => values[k] is String ? values[k] as String : '';
  double? num_(String k) => values[k] is num ? (values[k] as num).toDouble() : null;

  void error(String code, String message, {String field = ''}) => issues.add(Issue(Severity.error, code, message, field: field));
  void review(String code, String message, {String field = ''}) => issues.add(Issue(Severity.review, code, message, field: field));
  void warn(String code, String message, {String field = ''}) => issues.add(Issue(Severity.warning, code, message, field: field));

  /// Kısa insan etiketi (önizleme listeleri).
  String get title {
    switch (entity) {
      case MEntity.customers:
        return text('name').isNotEmpty ? text('name') : '(no name)';
      case MEntity.vehicles:
        final s = '${text('brand')} ${text('model')}'.trim();
        return [if (s.isNotEmpty) s, if (text('plate').isNotEmpty) text('plate')].join(' · ').ifEmpty('(vehicle)');
      case MEntity.invoices:
        return text('number').ifEmpty(externalId ?? '(invoice)');
      case MEntity.jobOrders:
      case MEntity.serviceHistory:
        return [text('job_number'), text('service')].where((s) => s.isNotEmpty).join(' · ').ifEmpty('(job)');
      case MEntity.appointments:
        return [text('customer_name'), text('service')].where((s) => s.isNotEmpty).join(' · ').ifEmpty('(appointment)');
      case MEntity.invoiceLines:
        return text('title').ifEmpty('(line)');
      default:
        return text('name').ifEmpty('(record)');
    }
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class EntitySummary {
  int total = 0;
  int create = 0;
  int useExisting = 0;
  int needsReview = 0;
  int blocked = 0;
  int duplicates = 0;
  int alreadyImported = 0;
  int warnings = 0;
  int unresolved = 0;
}

class UnmappedField {
  const UnmappedField(this.dataset, this.field, this.status, this.reason, this.samples);
  final SourceDataset dataset;
  final String field;
  final MapStatus status;
  final String reason;
  final List<Object?> samples;
}

class MigrationAnalysis {
  MigrationAnalysis(this.records, this.unmapped);
  final List<StagedRecord> records;
  final List<UnmappedField> unmapped;

  Iterable<StagedRecord> of(MEntity e) => records.where((r) => r.entity == e);

  Map<MEntity, EntitySummary> get summary {
    final out = <MEntity, EntitySummary>{};
    for (final r in records) {
      final s = out.putIfAbsent(r.entity, EntitySummary.new);
      s.total++;
      switch (r.decision) {
        case Decision.create:
          s.create++;
        case Decision.useExisting:
          s.useExisting++;
        case Decision.needsReview:
          s.needsReview++;
        case Decision.blocked:
          s.blocked++;
      }
      if (r.duplicate != null) {
        s.duplicates++;
        if (r.duplicate!.definitive) s.alreadyImported++;
      }
      s.warnings += r.issues.where((i) => i.severity == Severity.warning).length;
      if (r.issues.any((i) => i.code.startsWith('ref_'))) s.unresolved++;
    }
    return out;
  }

  int get totalRecords => records.length;
  int get toCreate => records.where((r) => r.decision == Decision.create && r.entity != MEntity.invoiceLines).length;
  int get needsReview => records.where((r) => r.decision == Decision.needsReview).length;
  int get blocked => records.where((r) => r.decision == Decision.blocked).length;
  bool get readyToImport => needsReview == 0 && toCreate > 0;
}

// ───────────────────────── Yardımcılar ─────────────────────────

/// Referans ad alanı: iş emirleri ve servis geçmişi aynı düğüme (jobOrders) yazılır.
String refNamespace(MEntity e) => switch (e) {
      MEntity.serviceHistory => 'jobOrders',
      _ => e.name,
    };

String idKey(String id) => cleanText(id).toLowerCase();

/// RTDB anahtarı olarak güvenli, kişisel veri sızdırmayan referans anahtarı.
String refKeyFor(MEntity e, String naturalKey) =>
    sha1.convert(utf8.encode('${refNamespace(e)}|$naturalKey')).toString().substring(0, 24);

String _canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return '{${keys.map((k) => '$k:${_canon(v[k])}').join(',')}}';
  }
  if (v is List) return '[${v.map(_canon).join(',')}]';
  if (v is DateTime) return v.millisecondsSinceEpoch.toString();
  if (v is double && v == v.roundToDouble()) return v.toInt().toString();
  return v?.toString() ?? '';
}

// ───────────────────────── Analiz ─────────────────────────

MigrationAnalysis analyzePlan(List<DatasetPlan> plans, ExistingSnapshot existing, AnalysisOptions opts) {
  final records = <StagedRecord>[];
  final byDataset = <String, List<StagedRecord>>{};
  final unmapped = <UnmappedField>[];

  for (final p in plans.where((p) => p.active)) {
    final e = p.entity!;
    final list = _convertDataset(p, e);
    byDataset[p.ds.id] = list;
    records.addAll(list);
    for (final m in p.mappings) {
      if (!m.status.isActive) {
        unmapped.add(UnmappedField(p.ds, m.source, m.status, m.reason, p.ds.samples(m.source)));
      }
    }
  }

  _dedupeWithinPlan(records);
  _detectExistingDuplicates(records, existing);
  _resolveLinks(records, byDataset, plans, existing);
  _resolveStaff(records, existing);
  _deriveAndCheck(records);
  _applyDecisions(records, opts);
  return MigrationAnalysis(records, unmapped);
}

List<StagedRecord> _convertDataset(DatasetPlan p, MEntity e) {
  final schema = schemaOf(e);
  final active = p.mappings.where((m) => m.status.isActive && m.target != null).toList();
  final activeSources = active.map((m) => m.source).toSet();

  // Aynı hedef alana birden çok kaynak sütun eşlenebilir (ör. "Mobile" ve "Phone" → Telefon).
  // Sütun sırası korunur: ilk geçerli değer kullanılır, diğerleri arşivlenir (uzun metin / listeler birleştirilir).
  final byTarget = <String, List<FieldMapping>>{};
  for (final m in active) {
    byTarget.putIfAbsent(m.target!, () => []).add(m);
  }

  // Sütun düzeyinde biçim çıkarımı (tüm değerler üzerinden, bir kez).
  final dateOrder = <String, DateOrder?>{};
  final numStyle = <String, NumberStyle?>{};
  for (final m in active) {
    final f = schema.field(m.target!)!;
    final col = p.ds.records.map((r) => r.values[m.source]);
    if (f.type == FType.date || f.type == FType.dateTime) {
      dateOrder[m.source] = p.dateFormats[m.source]?.order ?? inferDateOrder(col);
    }
    if (f.type == FType.integer || f.type == FType.decimal || f.type == FType.money) {
      numStyle[m.source] = p.numberStyles[m.source] ?? inferNumberStyle(col);
    }
  }

  Conv<Object?> convert(FieldDef f, FieldMapping m, Object? v) => switch (f.type) {
        FType.integer => f.key == 'payment_terms' ? parsePaymentTermsDays(v) : parseInteger(v, style: numStyle[m.source]),
        FType.decimal || FType.money => parseDecimal(v, style: numStyle[m.source]),
        FType.date || FType.dateTime => parseDateValue(v, order: dateOrder[m.source]),
        FType.time => parseTimeOfDay(v),
        FType.boolean => parseBool(v),
        FType.phone => parsePhone(v),
        FType.email => parseEmail(v),
        FType.enumeration => parseEnum(v, f, userMap: p.valueMaps[f.key] ?? const {}),
        FType.list => parseList(v),
        _ => () {
            final s = cleanText(v);
            return s.isEmpty ? const Conv<String>.empty() : Conv<String>.ok(s);
          }(),
      };

  final out = <StagedRecord>[];
  for (final src in p.ds.records) {
    final r = StagedRecord(entity: e, plan: p, src: src);
    byTarget.forEach((key, maps) {
      final f = schema.field(key)!;
      final got = <(FieldMapping, Object?, Conv<Object?>)>[];
      for (final m in maps) {
        final v = src.values[m.source];
        if (isBlankValue(v)) continue;
        got.add((m, v, convert(f, m, v)));
      }
      if (got.isEmpty) return;
      final ok = got.where((g) => g.$3.error == null && g.$3.value != null).toList();

      if (ok.isEmpty) {
        // Hiçbir sütun geçerli değer vermedi: ilk hatayı raporla.
        final (m, v, c) = got.firstWhere((g) => g.$3.error != null, orElse: () => got.first);
        r.raw[f.key] = v;
        if (c.error == null) return;
        final msg = '${f.label}: ${c.error}';
        if (c.review) {
          r.review(f.type == FType.enumeration ? 'unknown_value' : 'ambiguous_date', msg, field: f.key);
        } else if (f.required) {
          r.error('invalid_${f.type.name}', msg, field: f.key);
        } else {
          r.warn('invalid_${f.type.name}', '$msg — left empty; the original value is kept in the migration archive.', field: f.key);
        }
        for (final g in got) {
          r.extras[g.$1.source] = g.$2;
        }
        return;
      }

      final (m0, v0, c0) = ok.first;
      r.raw[f.key] = v0;
      if (c0.warning != null) r.warn('converted', '${f.label}: ${c0.warning}', field: f.key);
      Object? val = c0.value;
      if (f.type == FType.time && val is ({int h, int m})) val = val.h * 60 + val.m; // gün içi dakika

      final others = got.where((g) => !identical(g, ok.first)).toList();
      if (f.type == FType.list) {
        final merged = <String>[...(val as List).map((x) => '$x')];
        for (final g in ok.skip(1)) {
          for (final x in g.$3.value as List) {
            if (!merged.contains('$x')) merged.add('$x');
          }
        }
        val = merged;
      } else if (f.type == FType.longText) {
        final parts = <String>['$val'];
        for (final g in ok.skip(1)) {
          final s = '${g.$3.value}';
          if (!parts.contains(s)) parts.add(s);
        }
        val = parts.join('\n');
      } else {
        final distinct = <String>{};
        for (final g in ok.skip(1)) {
          final same = _sameValue(g.$3.value, c0.value);
          if (!same) distinct.add(g.$1.source);
          r.extras[g.$1.source] = g.$2; // ikinci değerler arşivde kalır
        }
        if (distinct.isNotEmpty) {
          r.warn('multiple_values',
              '${f.label}: several columns have different values. Used "${m0.source}"; the others (${distinct.map((x) => '"$x"').join(', ')}) are kept in the migration archive.',
              field: f.key);
        }
      }
      for (final g in others.where((g) => g.$3.error != null)) {
        r.extras[g.$1.source] = g.$2;
      }
      r.values[f.key] = val;
    });
    // Eşlenmemiş / desteklenmeyen / yok sayılan sütunlar: kaybolmaz, arşive gider.
    src.values.forEach((k, v) {
      if (!activeSources.contains(k) && !isBlankValue(v)) r.extras[k] = v is DateTime ? v.toIso8601String() : v;
    });
    _postProcess(r);
    out.add(r);
  }
  return out;
}

/// "Staff member" değerini mevcut personel profiline bağlar: e-posta, telefon veya tam ad eşleşmesi.
/// Teknisyen alanına asla dokunmaz; eşleşme yoksa ad metin olarak kayıtta kalır (uyarı ile).
void _resolveStaff(List<StagedRecord> records, ExistingSnapshot existing) {
  final byEmail = <String, List<ExistingStaff>>{};
  final byPhone = <String, List<ExistingStaff>>{};
  final byName = <String, List<ExistingStaff>>{};
  for (final s in existing.staff) {
    if (s.email.trim().isNotEmpty) byEmail.putIfAbsent(s.email.trim().toLowerCase(), () => []).add(s);
    final pk = phoneKey(s.phone);
    if (pk.length >= 8) byPhone.putIfAbsent(pk, () => []).add(s);
    if (s.name.trim().isNotEmpty) byName.putIfAbsent(textKey(s.name), () => []).add(s);
  }
  for (final r in records) {
    final v = r.text('staff_name');
    if (v.isEmpty) continue;
    List<ExistingStaff>? hits;
    if (v.contains('@')) {
      hits = byEmail[v.toLowerCase()];
    } else if (phoneKey(v).length >= 8 && RegExp(r'^[+\d\s\-()]+$').hasMatch(asciiDigits(v))) {
      hits = byPhone[phoneKey(v)];
    } else {
      hits = byName[textKey(v)];
    }
    hits ??= const [];
    if (hits.length > 1) {
      final active = hits.where((s) => s.active).toList();
      if (active.length == 1) hits = active;
    }
    if (hits.length == 1) {
      r.staffId = hits.first.id;
      r.staffName = hits.first.name;
    } else if (hits.length > 1) {
      r.staffName = v;
      r.warn('staff_ambiguous', 'Staff member: several REVLINE staff profiles match "$v". The name is saved on the record without a staff link.', field: 'staff_name');
    } else {
      r.staffName = v;
      r.warn('staff_not_found', 'Staff member: no REVLINE staff profile matches "$v". The name is saved on the record without a staff link.', field: 'staff_name');
    }
  }
}

bool _sameValue(Object? a, Object? b) {
  if (a is String && b is String) return textKey(a) == textKey(b) || (phoneKey(a).length >= 8 && phoneKey(a) == phoneKey(b));
  if (a is num && b is num) return (a - b).abs() < 1e-9;
  return a == b;
}

void _postProcess(StagedRecord r) {
  final e = r.entity;
  final schema = schemaOf(e);
  if (e == MEntity.customers && r.text('name').isEmpty) {
    final n = '${r.text('first_name')} ${r.text('last_name')}'.trim();
    if (n.isNotEmpty) r.values['name'] = n;
  }
  r.externalId = r.values['external_id'] is String ? r.values['external_id'] as String : null;
  if (e == MEntity.invoices && r.externalId == null && r.text('number').isNotEmpty) {
    r.externalId = r.text('number'); // fatura numarası kaynak kimliği olarak da kullanılabilir
  }
  if ((e == MEntity.jobOrders || e == MEntity.serviceHistory) && r.externalId == null && r.text('job_number').isNotEmpty) {
    r.externalId = r.text('job_number');
  }

  for (final f in schema.requiredFields) {
    if (f.type == FType.ref) continue; // ilişkiler çözümlemede denetlenir
    if (r.values[f.key] == null && !r.issues.any((i) => i.field == f.key)) {
      r.error('required', '${f.label} is required but empty.', field: f.key);
    }
  }
  if (e == MEntity.vehicles && r.text('plate').isEmpty && r.text('vin').isEmpty) {
    r.warn('no_identifier', 'Vehicle has no plate or VIN, so duplicates cannot be detected.');
  }
  if (e == MEntity.vehicles) {
    final y = r.values['year'];
    if (y is int && (y < 1950 || y > DateTime.now().year + 1)) {
      r.warn('invalid_year', 'Model year $y looks wrong — left empty.', field: 'year');
      r.values.remove('year');
    }
  }
  if (e == MEntity.suppliers) {
    final rt = r.num_('rating');
    if (rt != null && (rt < 0 || rt > 5)) {
      r.warn('invalid_rating', 'Rating must be between 0 and 5 — left empty.', field: 'rating');
      r.values.remove('rating');
    }
  }
  for (final k in ['loyalty_points', 'visits', 'stock', 'mileage', 'mileage_in', 'year', 'qty']) {
    final v = r.values[k];
    if (v is num && v < 0) {
      r.error('negative', '${schema.field(k)?.label ?? k} cannot be negative.', field: k);
    }
  }

  // İdempotent anahtar: kaynak kimliği; yoksa kaydın içeriği.
  if (r.externalId != null && e != MEntity.invoiceLines) {
    r.key = refKeyFor(e, 'id:${idKey(r.externalId!)}');
  } else {
    final content = Map<String, Object?>.of(r.values)..remove('external_id');
    final parent = r.src.parentIndex == null ? '' : '|p${r.src.parentIndex}';
    r.key = refKeyFor(e, 'h:${_canon(content)}$parent');
  }
}

/// Aynı plan içinde aynı kaynak kimliği iki kez: ikincisi engellenir (ilk konumu gösterilir).
void _dedupeWithinPlan(List<StagedRecord> records) {
  final seen = <String, StagedRecord>{};
  for (final r in records) {
    if (r.entity == MEntity.invoiceLines) continue;
    final k = '${refNamespace(r.entity)}|${r.key}';
    final first = seen[k];
    if (first == null) {
      seen[k] = r;
      continue;
    }
    if (r.externalId != null) {
      r.error('duplicate_in_file', 'Source ID "${r.externalId}" appears twice (first at ${first.location}). Only the first is imported.');
    } else {
      r.error('duplicate_in_file', 'Identical to the record at ${first.location}. Only the first is imported.');
    }
  }
}

void _detectExistingDuplicates(List<StagedRecord> records, ExistingSnapshot ex) {
  final custByPhone = <String, List<ExistingCustomer>>{};
  for (final c in ex.customers) {
    final k = phoneKey(c.phone);
    if (k.isNotEmpty) custByPhone.putIfAbsent(k, () => []).add(c);
  }
  final vehByPlate = <String, List<ExistingVehicle>>{};
  final vehByVin = <String, ExistingVehicle>{};
  for (final v in ex.vehicles) {
    final pk = plateKey(v.plate);
    if (pk.isNotEmpty) vehByPlate.putIfAbsent(pk, () => []).add(v);
    final vk = vinKey(v.vin);
    if (vk.length >= 11) vehByVin[vk] = v;
  }
  final custName = {for (final c in ex.customers) c.id: c.name};

  for (final r in records) {
    if (r.entity == MEntity.invoiceLines) continue;
    final ref = ex.refs[refNamespace(r.entity)]?[r.key];
    if (ref != null) {
      r.duplicate = DuplicateMatch(ref.id, 'Already imported earlier (batch ${shortBatch(ref.batchId)}).', definitive: true);
      continue;
    }
    switch (r.entity) {
      case MEntity.customers:
        final pk = phoneKey(r.text('phone'));
        final hits = pk.isEmpty ? const <ExistingCustomer>[] : (custByPhone[pk] ?? const []);
        if (hits.isNotEmpty) {
          final sameName = hits.where((c) => textKey(c.name) == textKey(r.text('name'))).toList();
          final c = sameName.isNotEmpty ? sameName.first : hits.first;
          r.duplicate = DuplicateMatch(
            c.id,
            sameName.isNotEmpty
                ? 'An existing customer has the same phone and name ("${c.name}").'
                : 'An existing customer ("${c.name}") has the same phone number. It may be a different person.',
            label: c.name,
          );
        }
      case MEntity.vehicles:
        final vk = vinKey(r.text('vin'));
        final byVin = vk.length >= 11 ? vehByVin[vk] : null;
        final pk = plateKey(r.text('plate'));
        final byPlate = pk.isEmpty ? const <ExistingVehicle>[] : (vehByPlate[pk] ?? const []);
        final v = byVin ?? (byPlate.isNotEmpty ? byPlate.first : null);
        if (v != null) {
          r.duplicate = DuplicateMatch(
            v.id,
            '${byVin != null ? 'Same VIN' : 'Same plate'} as an existing vehicle${v.label.isEmpty ? '' : ' (${v.label})'} owned by "${custName[v.ownerId] ?? 'another customer'}".',
            label: v.label,
          );
        }
      case MEntity.suppliers:
        final nk = textKey(r.text('name'));
        final pk = phoneKey(r.text('phone'));
        for (final s in ex.suppliers) {
          if (textKey(s.name) != nk) continue;
          if (pk.isNotEmpty && phoneKey(s.phone) == pk) {
            r.duplicate = DuplicateMatch(s.id, 'An existing supplier has the same name and phone.', label: s.name);
            break;
          }
          r.warn('similar_name', 'A supplier named "${s.name}" already exists (different or no phone) — imported as a separate supplier.');
          break;
        }
      case MEntity.inventory:
        final sku = textKey(r.text('sku'));
        final bc = textKey(r.text('barcode'));
        for (final p in ex.products) {
          if ((sku.isNotEmpty && textKey(p.sku) == sku) || (bc.isNotEmpty && textKey(p.barcode) == bc)) {
            r.duplicate = DuplicateMatch(p.id, 'An existing item has the same ${sku.isNotEmpty && textKey(p.sku) == sku ? 'SKU' : 'barcode'} ("${p.name}").', label: p.name);
            break;
          }
        }
        if (r.duplicate == null && ex.products.any((p) => textKey(p.name) == textKey(r.text('name')))) {
          r.warn('similar_name', 'An item with the same name already exists (no matching SKU/barcode) — imported as a separate item.');
        }
      case MEntity.invoices:
        final n = r.text('number');
        if (n.isNotEmpty && ex.invoiceNumbers.contains(n.trim())) {
          r.duplicate = DuplicateMatch('', 'An invoice numbered "$n" already exists in REVLINE.', label: n);
        }
      default:
        break;
    }
  }
}

String shortBatch(String id) => id.length > 8 ? id.substring(id.length - 8) : id;

void _resolveLinks(List<StagedRecord> records, Map<String, List<StagedRecord>> byDataset, List<DatasetPlan> plans, ExistingSnapshot ex) {
  // Kaynak kimliği dizinleri (dosyalar arası)
  final byExt = <String, Map<String, StagedRecord>>{};
  for (final r in records) {
    if (r.externalId == null || r.hasErrors && r.issues.any((i) => i.code == 'duplicate_in_file')) continue;
    byExt.putIfAbsent(refNamespace(r.entity), () => {}).putIfAbsent(idKey(r.externalId!), () => r);
  }
  final stagedCustByPhone = <String, List<StagedRecord>>{};
  for (final r in records.where((r) => r.entity == MEntity.customers)) {
    final k = phoneKey(r.text('phone'));
    if (k.isNotEmpty) stagedCustByPhone.putIfAbsent(k, () => []).add(r);
  }
  final exCustByPhone = <String, List<ExistingCustomer>>{};
  for (final c in ex.customers) {
    final k = phoneKey(c.phone);
    if (k.isNotEmpty) exCustByPhone.putIfAbsent(k, () => []).add(c);
  }
  final exCustById = {for (final c in ex.customers) c.id: c};
  final exVehById = {for (final v in ex.vehicles) v.id: v};
  final planById = {for (final p in plans) p.ds.id: p};

  /// Önceki içe aktarımda oluşturulmuş kaydı kaynak kimliğiyle bul.
  RefEntry? priorRef(MEntity target, String ext) => ex.refs[refNamespace(target)]?[refKeyFor(target, 'id:${idKey(ext)}')];

  Link? byId(MEntity target, String ext) {
    final ns = refNamespace(target);
    final s = byExt[ns]?[idKey(ext)];
    if (s != null) return Link.staged(s, 'source ID');
    final p = priorRef(target, ext);
    if (p != null) {
      return Link.existing(p.id, 'source ID (imported earlier)', existingLinked: target == MEntity.customers && (exCustById[p.id]?.linked ?? false));
    }
    if (target == MEntity.jobOrders) {
      final s2 = byExt['serviceHistory']?[idKey(ext)];
      if (s2 != null) return Link.staged(s2, 'source ID');
    }
    return null;
  }

  Link? customerByPhone(StagedRecord r, String phone) {
    final k = phoneKey(phone);
    if (k.isEmpty) return null;
    final st = stagedCustByPhone[k] ?? const [];
    final exl = exCustByPhone[k] ?? const [];
    if (st.length == 1 && exl.isEmpty) return Link.staged(st.first, 'phone number');
    if (st.isEmpty && exl.length == 1) return Link.existing(exl.first.id, 'phone number', existingLinked: exl.first.linked);
    if (st.length + exl.length > 1) {
      r.review('ref_ambiguous', 'More than one customer has phone $phone — add a customer ID to link this record safely.', field: 'customer_id');
    }
    return null;
  }

  StagedRecord? parentOf(StagedRecord r) {
    final pid = r.plan.ds.parentId;
    final pi = r.src.parentIndex;
    if (pid == null || pi == null) return null;
    final parentPlan = planById[pid];
    if (parentPlan == null || !parentPlan.active) return null;
    final list = byDataset[pid];
    if (list == null || pi >= list.length) return null;
    return list[pi];
  }

  void linkCustomer(StagedRecord r, {required bool required, String phoneField = 'customer_phone'}) {
    final parent = parentOf(r);
    if (parent != null && parent.entity == MEntity.customers) {
      r.links[MEntity.customers] = Link.staged(parent, 'nested in customer');
      return;
    }
    final ext = r.text('customer_id');
    if (ext.isNotEmpty) {
      final l = byId(MEntity.customers, ext);
      if (l != null) {
        r.links[MEntity.customers] = l;
        return;
      }
      r.error('ref_not_found', 'Customer ID "$ext" was not found in the uploaded customer data or earlier imports.', field: 'customer_id');
      return;
    }
    final phone = r.text(phoneField);
    if (phone.isNotEmpty) {
      final l = customerByPhone(r, phone);
      if (l != null) {
        r.links[MEntity.customers] = l;
        r.warn('linked_by_phone', 'Linked to the customer by phone number (no customer ID in the file).');
        return;
      }
      if (r.hasReview) return;
    }
    if (required) {
      r.error('ref_missing', 'No customer could be found for this ${r.entity.singular}. Map a customer ID or phone column.', field: 'customer_id');
    } else {
      r.warn('ref_none', 'Not linked to a customer (no customer ID or matching phone).');
    }
  }

  // Bağımlılık sırasıyla
  for (final r in records) {
    switch (r.entity) {
      case MEntity.vehicles:
        linkCustomer(r, required: true, phoneField: 'owner_phone');
      case MEntity.appointments:
        linkCustomer(r, required: true);
      case MEntity.jobOrders:
      case MEntity.serviceHistory:
      case MEntity.invoices:
        linkCustomer(r, required: r.entity != MEntity.invoices);
      case MEntity.inventory:
        final ext = r.text('supplier_id');
        if (ext.isNotEmpty) {
          final l = byId(MEntity.suppliers, ext);
          if (l != null) {
            r.links[MEntity.suppliers] = l;
          } else {
            r.error('ref_not_found', 'Supplier ID "$ext" was not found in the uploaded supplier data or earlier imports.', field: 'supplier_id');
          }
        } else if (r.text('supplier_name').isNotEmpty) {
          final nk = textKey(r.text('supplier_name'));
          final st = records.where((s) => s.entity == MEntity.suppliers && textKey(s.text('name')) == nk).toList();
          final exs = ex.suppliers.where((s) => textKey(s.name) == nk).toList();
          if (st.length == 1 && exs.isEmpty) {
            r.links[MEntity.suppliers] = Link.staged(st.first, 'supplier name');
          } else if (st.isEmpty && exs.length == 1) {
            r.links[MEntity.suppliers] = Link.existing(exs.first.id, 'supplier name');
          } else if (st.length + exs.length > 1) {
            r.warn('ref_ambiguous', 'Several suppliers are named "${r.text('supplier_name')}" — the item keeps the name but is not linked.');
          }
        }
      default:
        break;
    }
  }

  // Araç bağlantıları (müşteri çözüldükten sonra)
  for (final r in records.where((r) => r.entity == MEntity.appointments || r.entity == MEntity.jobOrders || r.entity == MEntity.serviceHistory || r.entity == MEntity.invoices)) {
    final ext = r.text('vehicle_id');
    Link? vl;
    if (ext.isNotEmpty) {
      vl = byId(MEntity.vehicles, ext);
      if (vl == null) {
        r.error('ref_not_found', 'Vehicle ID "$ext" was not found in the uploaded vehicle data or earlier imports.', field: 'vehicle_id');
        continue;
      }
    } else if (r.text('plate').isNotEmpty) {
      final pk = plateKey(r.text('plate'));
      final cust = r.links[MEntity.customers];
      final st = records.where((v) => v.entity == MEntity.vehicles && plateKey(v.text('plate')) == pk).toList();
      final exv = ex.vehicles.where((v) => plateKey(v.plate) == pk).toList();
      // Müşteri biliniyorsa yalnızca onun araçları arasında ara
      List<StagedRecord> stF = st;
      List<ExistingVehicle> exF = exv;
      if (cust != null) {
        stF = st.where((v) => _sameTarget(v.links[MEntity.customers], cust)).toList();
        exF = exv.where((v) => cust.existingId != null && v.ownerId == cust.existingId).toList();
      }
      if (stF.length == 1 && exF.isEmpty) {
        vl = Link.staged(stF.first, 'plate number');
      } else if (stF.isEmpty && exF.length == 1) {
        vl = Link.existing(exF.first.id, 'plate number');
      } else if (stF.length + exF.length > 1) {
        r.warn('ref_ambiguous', 'Several vehicles have plate "${r.text('plate')}" — the plate is kept but no vehicle is linked.');
      }
    }
    if (vl == null) continue;
    // Araç sahibi ile kaydın müşterisi tutarlı olmalı
    final owner = vl.staged != null ? vl.staged!.links[MEntity.customers] : _existingOwnerLink(exVehById[vl.existingId], exCustById);
    final cust = r.links[MEntity.customers];
    if (cust == null && owner != null) {
      r.links[MEntity.customers] = owner;
      r.issues.removeWhere((i) => i.code == 'ref_missing' || i.code == 'ref_none');
      r.warn('customer_from_vehicle', 'Customer taken from the vehicle owner.');
    } else if (cust != null && owner != null && !_sameTarget(cust, owner)) {
      r.error('ref_mismatch', 'The vehicle belongs to a different customer than this ${r.entity.singular}. Check the customer and vehicle IDs.', field: 'vehicle_id');
      continue;
    }
    r.links[MEntity.vehicles] = vl;
  }

  // Fatura → iş emri
  for (final r in records.where((r) => r.entity == MEntity.invoices)) {
    final ext = r.text('job_order_id');
    if (ext.isEmpty) continue;
    final l = byId(MEntity.jobOrders, ext);
    if (l == null) {
      r.error('ref_not_found', 'Job order ID "$ext" was not found in the uploaded job data or earlier imports.', field: 'job_order_id');
    } else {
      r.links[MEntity.jobOrders] = l;
    }
  }

  // Fatura satırları → fatura
  for (final r in records.where((r) => r.entity == MEntity.invoiceLines)) {
    final parent = parentOf(r);
    StagedRecord? inv;
    if (parent != null && parent.entity == MEntity.invoices) {
      inv = parent;
    } else {
      final ext = r.text('invoice_id');
      if (ext.isNotEmpty) inv = byExt['invoices']?[idKey(ext)];
      if (inv == null && ext.isNotEmpty) {
        r.error('ref_not_found', 'Invoice "$ext" is not in the uploaded invoice data. Lines can only be added to invoices imported together with them.', field: 'invoice_id');
        continue;
      }
    }
    if (inv == null) {
      r.error('ref_missing', 'This line is not linked to an invoice. Map the invoice ID column.', field: 'invoice_id');
      continue;
    }
    r.links[MEntity.invoices] = Link.staged(inv, parent != null ? 'nested in invoice' : 'invoice ID');
    inv.children.add(r);
  }
  for (final r in records.where((r) => r.entity == MEntity.customers)) {
    for (final v in records.where((v) => v.entity == MEntity.vehicles && v.links[MEntity.customers]?.staged == r)) {
      r.children.add(v);
    }
  }
}

Link? _existingOwnerLink(ExistingVehicle? v, Map<String, ExistingCustomer> custs) {
  if (v == null || v.ownerId.isEmpty) return null;
  return Link.existing(v.ownerId, 'vehicle owner', existingLinked: custs[v.ownerId]?.linked ?? false);
}

bool _sameTarget(Link? a, Link? b) {
  if (a == null || b == null) return false;
  if (a.staged != null && b.staged != null) return identical(a.staged, b.staged);
  if (a.existingId != null && b.existingId != null) return a.existingId == b.existingId;
  // Biri planda, biri mevcut: plandaki kayıt mevcut kaydı kullanıyorsa aynıdır
  final st = a.staged ?? b.staged!;
  final id = a.existingId ?? b.existingId!;
  return st.decision == Decision.useExisting && st.duplicate?.existingId == id;
}

void _applyDecisions(List<StagedRecord> records, AnalysisOptions opts) {
  // 1) Her kaydın kendi durumu
  for (final r in records) {
    r.decisionReason = '';
    if (r.hasErrors) {
      r.decision = Decision.blocked;
      r.decisionReason = r.issues.firstWhere((i) => i.severity == Severity.error).message;
      continue;
    }
    final d = r.duplicate;
    if (d != null) {
      if (d.definitive) {
        r.decision = Decision.useExisting;
        r.decisionReason = d.reason;
        continue;
      }
      final over = opts.overrides[r.uid];
      final policy = opts.duplicatePolicy[r.entity] ?? DuplicatePolicy.review;
      final choice = over ??
          switch (policy) {
            DuplicatePolicy.review => Decision.needsReview,
            DuplicatePolicy.useExisting => Decision.useExisting,
            DuplicatePolicy.importNew => Decision.create,
          };
      // Numarası çakışan fatura "mevcudu kullan" olamaz (bağlanacak mevcut kimlik yok): atla = engelle.
      if (choice == Decision.useExisting && d.existingId.isEmpty) {
        r.decision = Decision.blocked;
        r.decisionReason = 'Skipped: ${d.reason}';
        continue;
      }
      r.decision = choice;
      r.decisionReason = choice == Decision.needsReview ? d.reason : (choice == Decision.create ? 'Imported as a new record (you chose to keep both).' : 'Skipped — linked to the existing record.');
      if (choice != Decision.needsReview && !r.hasReview) continue;
    }
    if (r.hasReview) {
      r.decision = Decision.needsReview;
      r.decisionReason = r.issues.firstWhere((i) => i.severity == Severity.review).message;
      continue;
    }
    if (d == null) r.decision = Decision.create;
  }

  // 2) Bağımlılık yayılımı: içe aktarılamayan üst kayda bağlı alt kayıtlar da engellenir.
  var changed = true;
  var guard = 0;
  while (changed && guard++ < 6) {
    changed = false;
    for (final r in records) {
      if (r.decision == Decision.blocked) continue;
      for (final l in r.links.entries) {
        final s = l.value.staged;
        if (s == null) continue;
        if (s.decision == Decision.blocked || s.decision == Decision.needsReview) {
          final required = r.entity == MEntity.invoiceLines ||
              l.key == MEntity.customers && r.entity != MEntity.invoices ||
              l.key == MEntity.vehicles && r.text('vehicle_id').isNotEmpty ||
              l.key == MEntity.suppliers && r.text('supplier_id').isNotEmpty ||
              l.key == MEntity.jobOrders;
          if (!required) continue;
          final wasReview = s.decision == Decision.needsReview;
          if (wasReview && r.decision != Decision.needsReview) {
            r.decision = Decision.needsReview;
            r.decisionReason = 'Waits for your decision on the linked ${s.entity.singular} at ${s.src.location}.';
            changed = true;
          } else if (!wasReview) {
            r.decision = Decision.blocked;
            r.decisionReason = 'The linked ${s.entity.singular} at ${s.location} cannot be imported.';
            r.error('ref_blocked', r.decisionReason);
            changed = true;
          }
        }
      }
    }
  }
}


// ───────────────────────── Türetilmiş değerler ─────────────────────────

const _dayMs = 86400000;

/// Randevu başlangıcı: tarih (+ ayrı saat sütunu).
DateTime? appointmentStart(StagedRecord r) {
  final d = r.values['date'];
  if (d is! DateTime) return null;
  final t = r.values['time'];
  if (t is int && d.hour == 0 && d.minute == 0) return DateTime(d.year, d.month, d.day, t ~/ 60, t % 60);
  return d;
}

/// İş emri maliyetleri — REVLINE modeli: price = laborCost + parça toplamı.
({double labor, double parts, double price}) jobCosts(StagedRecord r) {
  final labor = r.num_('labor_cost');
  final parts = r.num_('parts_cost');
  final total = r.num_('total_cost');
  var l = labor ?? 0.0;
  var p = parts ?? 0.0;
  if (labor == null && total != null) l = (total - p) > 0 ? total - p : 0.0;
  if (labor != null && parts == null && total != null && total - labor > 0.005) p = total - labor;
  return (labor: _r2(l), parts: _r2(p), price: _r2(l + p));
}

double _r2(double v) => (v * 100).roundToDouble() / 100;

/// Kaynakta durum yoksa iş emri aşaması (varsayım her zaman uyarıyla bildirilir).
String jobStage(StagedRecord r) {
  if (r.entity == MEntity.serviceHistory) return 'delivered';
  final s = r.text('status');
  if (s.isNotEmpty) return s;
  if (r.values['delivered_at'] is DateTime) return 'delivered';
  final ci = r.values['check_in_date'];
  final done = r.values['completed_at'];
  final ref = done is DateTime ? done : (ci is DateTime ? ci : null);
  if (ref != null && DateTime.now().difference(ref).inDays > 30) return 'delivered';
  if (done is DateTime) return 'ready';
  return 'received';
}

class InvoiceAmounts {
  InvoiceAmounts(this.lines, this.discountType, this.discountValue, this.taxRate, this.paid, this.status);
  final List<Map<String, Object?>> lines;
  final String discountType;
  final double discountValue;
  final double taxRate;
  final double paid;
  final String status;

  double get subtotal => _r2(lines.fold<double>(0, (s, l) => s + _r2(((l['qty'] as num?) ?? 1).toDouble() * ((l['unitPrice'] as num?) ?? 0).toDouble())));
  double get discountAmount {
    if (discountValue <= 0) return 0;
    if (discountType == 'percent') return _r2(subtotal * (discountValue > 100 ? 100 : discountValue) / 100);
    return _r2(discountValue > subtotal ? subtotal : discountValue);
  }

  double get tax => _r2((subtotal - discountAmount) * taxRate / 100);
  double get total => _r2(subtotal - discountAmount + tax);
}

/// Faturayı REVLINE yapısına (satırlar + indirim + KDV oranı + ödeme) çevirir — AppInvoice
/// hesaplarıyla birebir aynı formül. Kaynak toplamla uyuşmazlık analizde uyarı olur.
InvoiceAmounts invoiceAmounts(StagedRecord r) {
  final lines = <Map<String, Object?>>[];
  for (final c in r.children.where((c) => c.entity == MEntity.invoiceLines && c.decision != Decision.blocked)) {
    final qty = c.num_('qty') ?? 1;
    final q = qty > 0 ? qty : 1.0;
    final unit = c.num_('unit_price') ?? ((c.num_('amount') ?? 0) / q);
    lines.add({
      'title': c.text('title'),
      'description': c.text('description'),
      'qty': q,
      'unitPrice': _r2(unit),
      'kind': c.text('kind').isEmpty ? 'service' : c.text('kind'),
      'productId': '',
      'unit': c.text('unit'),
    });
  }
  final labor = r.num_('labor_amount');
  final parts = r.num_('parts_amount');
  final discAmt = r.num_('discount_amount');
  final discPct = r.num_('discount_percent');
  final taxAmt = r.num_('tax_amount');
  final total = r.num_('total');
  var subtotal = r.num_('subtotal');
  if (subtotal == null && total != null) subtotal = total - (taxAmt ?? 0) + (discAmt ?? 0);

  if (lines.isEmpty) {
    final title = r.text('description').isEmpty ? 'Imported invoice' : r.text('description');
    if ((labor ?? 0) > 0) lines.add({'title': 'Labor', 'description': title, 'qty': 1, 'unitPrice': _r2(labor!), 'kind': 'labor', 'productId': '', 'unit': ''});
    if ((parts ?? 0) > 0) lines.add({'title': 'Parts', 'description': title, 'qty': 1, 'unitPrice': _r2(parts!), 'kind': 'part', 'productId': '', 'unit': ''});
    final covered = (labor ?? 0) + (parts ?? 0);
    if (lines.isEmpty) {
      lines.add({'title': title, 'description': '', 'qty': 1, 'unitPrice': _r2(subtotal ?? 0), 'kind': 'service', 'productId': '', 'unit': ''});
    } else if (subtotal != null && subtotal - covered > 0.005) {
      lines.add({'title': 'Other charges', 'description': title, 'qty': 1, 'unitPrice': _r2(subtotal - covered), 'kind': 'other', 'productId': '', 'unit': ''});
    }
  }
  final base = lines.fold<double>(0, (s, l) => s + ((l['qty'] as num).toDouble() * (l['unitPrice'] as num).toDouble()));
  var dType = 'percent';
  var dVal = 0.0;
  if (discPct != null && discPct > 0) {
    dVal = discPct;
  } else if (discAmt != null && discAmt > 0) {
    dType = 'amount';
    dVal = _r2(discAmt);
  }
  var rate = r.num_('tax_rate') ?? 0;
  if (r.num_('tax_rate') == null && taxAmt != null && taxAmt > 0) {
    final taxable = base - (dType == 'amount' ? dVal : base * dVal / 100);
    rate = taxable > 0 ? (taxAmt / taxable * 100 * 100).roundToDouble() / 100 : 0;
  }
  final probe = InvoiceAmounts(lines, dType, dVal, rate, 0, 'pending');
  final t = probe.total;
  var paid = r.num_('paid_amount');
  final srcStatus = r.text('status');
  if (paid == null && srcStatus == 'paid') paid = t;
  if (paid == null && r.num_('balance') != null) paid = t - r.num_('balance')!;
  final p = _r2((paid ?? 0) < 0 ? 0 : (paid ?? 0));
  String status;
  if (srcStatus == 'void') {
    status = 'void';
  } else if (srcStatus == 'draft') {
    status = 'draft';
  } else if (t > 0 && p >= t - 0.005) {
    status = 'paid';
  } else {
    status = 'pending';
  }
  return InvoiceAmounts(lines, dType, dVal, rate, p > t && t > 0 ? t : p, status);
}

void _deriveAndCheck(List<StagedRecord> records) {
  final now = DateTime.now();
  for (final r in records) {
    switch (r.entity) {
      case MEntity.appointments:
        final start = appointmentStart(r);
        if (start != null && r.text('status').isEmpty && !r.issues.any((i) => i.field == 'status')) {
          final past = start.isBefore(now);
          r.values['status'] = past ? 'completed' : 'confirmed';
          r.warn('default_status', 'No status in the file — ${past ? 'past appointment recorded as completed' : 'upcoming appointment recorded as confirmed'}.');
        }
      case MEntity.jobOrders:
      case MEntity.serviceHistory:
        final c = jobCosts(r);
        final total = r.num_('total_cost');
        if (total != null && (total - c.price).abs() > 0.05 && r.num_('labor_cost') != null && r.num_('parts_cost') != null) {
          r.warn('total_mismatch', 'Total ${total.toStringAsFixed(2)} is not labor + parts (${c.price.toStringAsFixed(2)}). REVLINE uses labor + parts.');
        }
        if (r.entity == MEntity.jobOrders && r.text('status').isEmpty && !r.issues.any((i) => i.field == 'status')) {
          final st = jobStage(r);
          r.warn('default_status', 'No status in the file — recorded as "$st".');
        }
        if (r.entity == MEntity.jobOrders && r.values['check_in_date'] == null) {
          r.warn('no_date', 'No check-in date — the import date is used.');
        }
      case MEntity.invoices:
        final a = invoiceAmounts(r);
        final src = r.num_('total');
        if (src != null && (src - a.total).abs() > 0.05) {
          r.warn('total_mismatch',
              'Source total ${src.toStringAsFixed(2)} differs from the REVLINE calculation ${a.total.toStringAsFixed(2)} (lines − discount + tax). Check the amount columns.');
        }
        final bal = r.num_('balance');
        if (bal != null && (a.total - a.paid - bal).abs() > 0.05) {
          r.warn('balance_mismatch', 'Remaining balance ${bal.toStringAsFixed(2)} does not equal total − paid (${(a.total - a.paid).toStringAsFixed(2)}).');
        }
        if (r.text('status') == 'paid' && r.num_('paid_amount') != null && a.status != 'paid') {
          r.warn('status_amount', 'Marked paid but the paid amount is less than the total — imported as partially paid.');
        }
        if ((r.num_('paid_amount') ?? 0) > a.total + 0.005 && a.total > 0) {
          r.warn('overpaid', 'Paid amount is more than the total — capped at the total.');
        }
      default:
        break;
    }
  }
}

/// Bağlı müşteri/araç bilgisinden görünen değerler (yürütme ve önizleme için).
int dayStart(DateTime d) => DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;
int get kDayMs => _dayMs;
