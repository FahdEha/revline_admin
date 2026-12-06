// lib/features/migration/engine/store.dart
//
// Veritabanı erişim soyutlaması. Üretimde Firebase RTDB uygulaması (data/migration_store.dart),
// testlerde bellek içi uygulama kullanılır — içe aktarma mantığının kendisi iki durumda da aynıdır.

import 'dart:convert';

import 'package:crypto/crypto.dart';

abstract class MigrationStore {
  /// Bir yolu okur (yoksa null).
  Future<Object?> read(String path);

  /// Kökten çok-yollu atomik güncelleme (değer null = sil).
  Future<void> update(Map<String, Object?> updates);

  /// Firebase push() biçiminde yeni, çakışmasız anahtar.
  String newKey();

  /// Sayaçtan [count] numaralık blok ayırır, ilk numarayı döndürür. Sayaç en az [floor] kabul edilir.
  Future<int> reserveCounter(String path, int count, {int floor = 0});
}

/// Yeniden denenebilir mi? (yetki hatası yeniden denemeyle düzelmez)
bool isPermissionError(Object e) {
  final s = e.toString().toLowerCase();
  return s.contains('permission') || s.contains('denied') || s.contains('unauthorized');
}

// ───────────────────────── Parmak izi ─────────────────────────

/// RTDB'nin geri döndürdüğü biçimle uyumlu kanonik biçim: null / boş harita / boş liste düşer,
/// tam sayıya eşit double'lar tam sayı yazılır, harita anahtarları sıralanır, sıralı tam sayı
/// anahtarlı haritalar (RTDB'nin listeye çevirdiği) liste gibi ele alınır.
Object? canonicalValue(Object? v) {
  if (v is Map) {
    final out = <String, Object?>{};
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    for (final k in keys) {
      final c = canonicalValue(v[k]);
      if (c == null) continue;
      out[k] = c;
    }
    if (out.isEmpty) return null;
    // {"0":a,"1":b} == [a,b]
    final allIdx = out.keys.every((k) => int.tryParse(k) != null);
    if (allIdx) {
      final sorted = out.keys.map(int.parse).toList()..sort();
      var seq = true;
      for (var i = 0; i < sorted.length; i++) {
        if (sorted[i] != i) seq = false;
      }
      if (seq) return [for (final i in sorted) out['$i']];
    }
    return out;
  }
  if (v is List) {
    final l = v.map(canonicalValue).toList();
    while (l.isNotEmpty && l.last == null) {
      l.removeLast();
    }
    return l.isEmpty ? null : l;
  }
  if (v is double) {
    if (v == v.roundToDouble() && v.abs() < 9e15) return v.toInt();
    return double.parse(v.toStringAsFixed(6));
  }
  return v;
}

String _encodeCanonical(Object? v) {
  if (v is Map) return '{${v.entries.map((e) => '${jsonEncode(e.key)}:${_encodeCanonical(e.value)}').join(',')}}';
  if (v is List) return '[${v.map(_encodeCanonical).join(',')}]';
  return jsonEncode(v);
}

/// Bir kaydın parmak izi. [exclude] = kaydın içinde bağımsız izlenen alt koleksiyonlar (ör. araçlar).
String fingerprint(Object? record, {Set<String> exclude = const {}}) {
  Object? r = record;
  if (r is Map && exclude.isNotEmpty) {
    r = Map<String, Object?>.fromEntries(r.entries.where((e) => !exclude.contains(e.key.toString())).map((e) => MapEntry(e.key.toString(), e.value)));
  }
  return sha1.convert(utf8.encode(_encodeCanonical(canonicalValue(r)))).toString();
}

// ───────────────────────── Bellek içi uygulama ─────────────────────────

/// Testler ve kuru çalıştırma için: RTDB yol anlambilimiyle (çok-yollu güncelleme, null = sil).
class MemoryMigrationStore implements MigrationStore {
  MemoryMigrationStore([Map<String, Object?>? seed]) : data = <String, Object?>{} {
    // Tohum veri, yazılabilir Map<String, Object?> ağacına dönüştürülür (tipli literal'lar güvenli olsun).
    final n = seed == null ? null : _normalize(seed);
    if (n is Map<String, Object?>) data.addAll(n);
  }
  final Map<String, Object?> data;
  int _seq = 0;
  int writes = 0;

  /// Testler için: belirtilen sayıda sonraki update çağrısını başarısız yap.
  int failNextUpdates = 0;
  Object failWith = Exception('network error');

  /// Testler için: bu öneklerden birine yazım yetki hatası verir.
  final Set<String> deniedPrefixes = {};

  List<String> _split(String p) => p.split('/').where((s) => s.isNotEmpty).toList();

  @override
  Future<Object?> read(String path) async {
    Object? cur = data;
    for (final s in _split(path)) {
      if (cur is! Map) return null;
      cur = cur[s];
    }
    return _deepCopy(cur);
  }

  @override
  Future<void> update(Map<String, Object?> updates) async {
    if (failNextUpdates > 0) {
      failNextUpdates--;
      throw failWith;
    }
    for (final p in updates.keys) {
      for (final d in deniedPrefixes) {
        if (p.startsWith(d)) throw Exception('PERMISSION_DENIED: $p');
      }
    }
    writes++;
    updates.forEach((path, value) {
      final segs = _split(path);
      final norm = _normalize(value);
      if (norm == null) {
        _remove(segs);
      } else {
        Map<String, Object?> cur = data;
        for (var i = 0; i < segs.length - 1; i++) {
          final n = cur[segs[i]];
          if (n is Map<String, Object?>) {
            cur = n;
          } else {
            final m = <String, Object?>{};
            cur[segs[i]] = m;
            cur = m;
          }
        }
        cur[segs.last] = norm;
      }
    });
  }

  void _remove(List<String> segs) {
    final chain = <Map<String, Object?>>[data];
    Map<String, Object?> cur = data;
    for (var i = 0; i < segs.length - 1; i++) {
      final n = cur[segs[i]];
      if (n is! Map<String, Object?>) return;
      cur = n;
      chain.add(cur);
    }
    cur.remove(segs.last);
    // RTDB gibi: boşalan ara düğümler kaybolur
    for (var i = chain.length - 1; i > 0; i--) {
      if (chain[i].isEmpty) chain[i - 1].remove(segs[i - 1]);
    }
  }

  Object? _normalize(Object? v) {
    if (v is Map) {
      final m = <String, Object?>{};
      v.forEach((k, x) {
        final n = _normalize(x);
        if (n != null) m[k.toString()] = n;
      });
      return m.isEmpty ? null : m;
    }
    if (v is List) {
      final m = <String, Object?>{};
      for (var i = 0; i < v.length; i++) {
        final n = _normalize(v[i]);
        if (n != null) m['$i'] = n;
      }
      return m.isEmpty ? null : m;
    }
    return v;
  }

  Object? _deepCopy(Object? v) {
    if (v is Map) return v.map((k, x) => MapEntry(k, _deepCopy(x)));
    if (v is List) return v.map(_deepCopy).toList();
    return v;
  }

  @override
  String newKey() {
    _seq++;
    return '-Mig${_seq.toString().padLeft(8, '0')}';
  }

  @override
  Future<int> reserveCounter(String path, int count, {int floor = 0}) async {
    final cur = await read(path);
    final c = cur is int ? cur : (int.tryParse('$cur') ?? 0);
    final base = c > floor ? c : floor;
    await update({path: base + count});
    return base + 1;
  }
}
