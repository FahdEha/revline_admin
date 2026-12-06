// lib/features/migration/engine/profiles.dart
//
// Yeniden kullanılabilir eşleme profilleri (işletmeye özel): aynı eski sistemden gelen dosyalar
// için kullanıcının onayladığı sütun eşlemeleri, tarih/sayı biçimleri ve değer eşlemeleri.
// Yol: merchants/{mid}/migration/profiles/{profileId}. Saf Dart.

import 'convert.dart';
import 'mapper.dart';
import 'normalize.dart';
import 'plan.dart';
import 'schema.dart';

class MappingProfile {
  MappingProfile({
    required this.id,
    required this.name,
    required this.entity,
    required this.columns,
    this.dateOrders = const {},
    this.numberStyles = const {},
    this.valueMaps = const {},
    this.createdAt = 0,
    this.updatedAt = 0,
    this.uses = 0,
  });

  final String id;
  final String name;
  final MEntity entity;

  /// normalizeHeader(kaynak başlık) -> hedef alan anahtarı ('' = bilinçli olarak yok sayıldı).
  final Map<String, String> columns;
  final Map<String, String> dateOrders; // normalize başlık -> DateFmt adı (eski: dmy|mdy)
  final Map<String, String> numberStyles; // normalize başlık -> dotDecimal|commaDecimal
  final Map<String, Map<String, String>> valueMaps; // hedef alan -> (enumKey -> kanonik)
  final int createdAt;
  final int updatedAt;
  final int uses;

  /// Başlık imzası (sıra bağımsız).
  Set<String> get signature => columns.keys.toSet();

  Map<String, Object?> toJson() => {
        'name': name,
        'entity': entity.name,
        // RTDB anahtarlarında . # $ [ ] / yasak: başlıkları liste olarak saklarız.
        'columns': [for (final e in columns.entries) {'h': e.key, 't': e.value}],
        if (dateOrders.isNotEmpty) 'dateOrders': [for (final e in dateOrders.entries) {'h': e.key, 'v': e.value}],
        if (numberStyles.isNotEmpty) 'numberStyles': [for (final e in numberStyles.entries) {'h': e.key, 'v': e.value}],
        if (valueMaps.isNotEmpty)
          'valueMaps': [
            for (final f in valueMaps.entries)
              for (final v in f.value.entries) {'f': f.key, 'k': v.key, 'v': v.value},
          ],
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'uses': uses,
      };

  static MappingProfile? fromJson(String id, Object? raw) {
    if (raw is! Map) return null;
    final entity = MEntity.values.where((e) => e.name == raw['entity']).firstOrNull;
    if (entity == null) return null;
    List<Map> list(Object? v) {
      if (v is List) return v.whereType<Map>().toList();
      if (v is Map) return v.values.whereType<Map>().toList();
      return const [];
    }

    final cols = <String, String>{
      for (final c in list(raw['columns']))
        if (c['h'] is String) c['h'] as String: (c['t'] ?? '').toString(),
    };
    final vm = <String, Map<String, String>>{};
    for (final v in list(raw['valueMaps'])) {
      final f = v['f']?.toString();
      final k = v['k']?.toString();
      if (f == null || k == null) continue;
      vm.putIfAbsent(f, () => {})[k] = (v['v'] ?? '').toString();
    }
    int i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    return MappingProfile(
      id: id,
      name: (raw['name'] ?? 'Profile').toString(),
      entity: entity,
      columns: cols,
      dateOrders: {for (final d in list(raw['dateOrders'])) if (d['h'] is String) d['h'] as String: '${d['v']}'},
      numberStyles: {for (final d in list(raw['numberStyles'])) if (d['h'] is String) d['h'] as String: '${d['v']}'},
      valueMaps: vm,
      createdAt: i(raw['createdAt']),
      updatedAt: i(raw['updatedAt']),
      uses: i(raw['uses']),
    );
  }
}

/// Plandaki onaylı / otomatik eşlemelerden profil oluşturur. Belirsiz / onaysız öneriler kaydedilmez.
MappingProfile profileFromPlan(DatasetPlan p, {required String id, required String name, int now = 0, MappingProfile? previous}) {
  final cols = <String, String>{};
  final hdrOf = <String, String>{};
  for (final m in p.mappings) {
    final h = normalizeHeader(m.source);
    if (h.isEmpty) continue;
    hdrOf[m.source] = h;
    if ((m.status == MapStatus.auto || m.status == MapStatus.confirmed) && m.target != null) {
      cols[h] = m.target!;
    } else if (m.status == MapStatus.ignored) {
      cols[h] = '';
    }
  }
  return MappingProfile(
    id: id,
    name: name,
    entity: p.entity!,
    columns: cols,
    dateOrders: {for (final e in p.dateFormats.entries) if (hdrOf[e.key] != null) hdrOf[e.key]!: e.value.name},
    numberStyles: {for (final e in p.numberStyles.entries) if (hdrOf[e.key] != null) hdrOf[e.key]!: e.value.name},
    valueMaps: {for (final e in p.valueMaps.entries) if (e.value.isNotEmpty) e.key: Map.of(e.value)},
    createdAt: previous?.createdAt ?? now,
    updatedAt: now,
    uses: previous?.uses ?? 0,
  );
}

class ProfileMatch {
  const ProfileMatch(this.profile, this.score, this.matched, this.missing, this.extra);
  final MappingProfile profile;

  /// Jaccard benzerliği (0..1).
  final double score;
  final int matched;

  /// Profilde olup dosyada olmayan başlıklar.
  final List<String> missing;

  /// Dosyada olup profilde olmayan başlıklar (öneri motoruyla eşlenir).
  final List<String> extra;

  bool get compatible => score >= 0.6 && matched > 0;
  bool get exact => missing.isEmpty && extra.isEmpty;
}

ProfileMatch matchProfile(MappingProfile profile, SourceHeaders headers) {
  final hs = headers.map(normalizeHeader).where((h) => h.isNotEmpty).toSet();
  final sig = profile.signature;
  final inter = hs.intersection(sig);
  final union = hs.union(sig);
  return ProfileMatch(
    profile,
    union.isEmpty ? 0 : inter.length / union.length,
    inter.length,
    sig.difference(hs).toList()..sort(),
    hs.difference(sig).toList()..sort(),
  );
}

typedef SourceHeaders = Iterable<String>;

/// Bir veri kümesi için en uygun profiller (uyumlu olanlar, güçlüden zayıfa).
List<ProfileMatch> rankProfiles(Iterable<MappingProfile> profiles, DatasetPlan p) {
  final out = [for (final pr in profiles) matchProfile(pr, p.ds.headers)].where((m) => m.compatible).toList()
    ..sort((a, b) => b.score.compareTo(a.score));
  return out;
}

/// Profili plana uygular. Profilde bulunan başlıklar "confirmed" olur (kullanıcı daha önce onayladı);
/// profil dışı başlıklar öneri motorunun sonucunu korur. Artık şemada olmayan alanlar atlanır.
/// Dönüş: uygulanan sütun sayısı.
int applyProfile(DatasetPlan p, MappingProfile profile) {
  if (p.entity != profile.entity) p.remap(profile.entity);
  final schema = schemaOf(profile.entity);
  var applied = 0;
  for (final m in p.mappings) {
    final h = normalizeHeader(m.source);
    final t = profile.columns[h];
    if (t == null) continue;
    if (t.isEmpty) {
      setManualMapping(p.mappings, m.source, null);
      m.reason = 'Ignored by profile "${profile.name}". The values are kept in the migration archive.';
      applied++;
      continue;
    }
    if (schema.field(t) == null) continue;
    setManualMapping(p.mappings, m.source, t);
    m.level = 1;
    m.reason = 'From saved profile "${profile.name}".';
    applied++;
  }
  for (final e in profile.dateOrders.entries) {
    final src = p.ds.headers.where((x) => normalizeHeader(x) == e.key).firstOrNull;
    final v = DateFmt.byName(e.value);
    if (src != null && v != null) p.dateFormats[src] = v;
  }
  for (final e in profile.numberStyles.entries) {
    final src = p.ds.headers.where((x) => normalizeHeader(x) == e.key).firstOrNull;
    final v = NumberStyle.values.where((d) => d.name == e.value).firstOrNull;
    if (src != null && v != null) p.numberStyles[src] = v;
  }
  for (final e in profile.valueMaps.entries) {
    if (schema.field(e.key) == null) continue;
    p.valueMaps.putIfAbsent(e.key, () => {}).addAll(e.value);
  }
  p.profileId = profile.id;
  p.profileName = profile.name;
  return applied;
}
