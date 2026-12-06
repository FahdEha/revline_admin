// lib/features/migration/engine/similarity.dart
//
// Deterministik, yerel benzerlik ölçüleri (yapay zekâ / dış servis yok).

import 'dart:math' as math;

/// Levenshtein düzenleme mesafesi (iki satırlı DP, O(n·m) zaman, O(m) bellek).
int levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    final ca = a.codeUnitAt(i - 1);
    for (var j = 1; j <= b.length; j++) {
      final cost = ca == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
    }
    final t = prev;
    prev = cur;
    cur = t;
  }
  return prev[b.length];
}

/// 1 - mesafe / uzun uzunluk  (0..1)
double editSimilarity(String a, String b) {
  if (a.isEmpty && b.isEmpty) return 1;
  final m = math.max(a.length, b.length);
  return 1 - levenshtein(a, b) / m;
}

/// Sözcük kümeleri üzerinde Dice katsayısı; sözcükler arasında küçük yazım farkları
/// (düzenleme benzerliği >= 0.8) eşleşme sayılır.
double tokenDice(List<String> a, List<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final used = List<bool>.filled(b.length, false);
  var hits = 0.0;
  for (final x in a) {
    var best = 0.0;
    var bi = -1;
    for (var j = 0; j < b.length; j++) {
      if (used[j]) continue;
      final s = x == b[j] ? 1.0 : editSimilarity(x, b[j]);
      if (s > best) {
        best = s;
        bi = j;
      }
    }
    if (bi >= 0 && best >= 0.8) {
      used[bi] = true;
      hits += best;
    }
  }
  return 2 * hits / (a.length + b.length);
}

/// Birleşik başlık benzerliği: bitişik yazım ("customerfullname") için karakter düzeyi,
/// sözcük sırası farkı için sözcük düzeyi; büyük olan alınır.
double headerSimilarity(String normA, String normB) {
  if (normA == normB) return 1;
  final joinedA = normA.replaceAll(' ', '');
  final joinedB = normB.replaceAll(' ', '');
  final ed = editSimilarity(joinedA, joinedB);
  final td = tokenDice(normA.split(' '), normB.split(' '));
  // Biri diğerini tam kapsıyorsa ("client mobile" ⊃ "mobile") kısmi kredi
  var contain = 0.0;
  if (joinedA.length >= 4 && joinedB.length >= 4 && (joinedA.contains(joinedB) || joinedB.contains(joinedA))) {
    final short = math.min(joinedA.length, joinedB.length);
    final long = math.max(joinedA.length, joinedB.length);
    contain = 0.6 + 0.35 * short / long;
  }
  return math.max(ed, math.max(td, contain));
}
