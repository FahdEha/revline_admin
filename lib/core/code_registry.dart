// lib/core/code_registry.dart
//
// Tek kod kayıt defteri: platform/branchCodes/{KOD}
//
//   Şube kodu  : {mid, bid}                 (BranchActions._claimCode — değişmedi)
//   Merkez kodu: {mid, center: true}        (YENİ — kayıt, kod yenileme ve oturum açılışında)
//
// Merkez ve şube kodları aynı ad alanını paylaştığı için iki merkez (veya bir merkez ile başka
// bir merkezin şubesi) aynı kodu alamaz; rezervasyon transaction ile yapılır (eşzamanlı kayıtta
// yalnızca biri kazanır). Müşteri uygulaması kodu önce bu kayıttan çözer; eski (henüz kaydı
// olmayan) merkezler için merchants.serviceCode sorgusu geri dönüş olarak kalır.
//
// Eski müşteri uygulaması sürümleri {mid, center:true} kaydında bid boş olduğu için bu kaydı
// "geçersiz" sayar ve merkez sorgusuna devam eder; yani mevcut sürümler bozulmaz.

import 'package:firebase_database/firebase_database.dart';

enum CodeClaim {
  /// Kod bu merkeze ait (yeni rezerve edildi veya zaten bu merkezindi).
  claimed,

  /// Kod başka bir merkeze / şubeye ait.
  taken,

  /// Kayıt defterine yazılamadı (izin / ağ). Çağıran eski davranışa döner.
  unsupported,
}

class CodeRegistry {
  CodeRegistry._();

  static const String path = 'platform/branchCodes';

  /// RTDB anahtarı olarak kullanılabilir mi?
  static bool validKey(String code) =>
      code.trim().isNotEmpty && !RegExp(r'[.#$\[\]/]').hasMatch(code);

  /// Placeholder ('------') veya boş kod mu?
  static bool isPlaceholder(String code) => code.replaceAll('-', '').trim().isEmpty;

  static DatabaseReference _ref(String code) => FirebaseDatabase.instance.ref('$path/$code');

  /// Kayıt bu merkezin merkez kodu kaydı mı?
  static bool isCenterEntryOf(Object? v, String mid) =>
      v is Map && v['mid']?.toString() == mid && v['center'] == true;

  /// Merkez kodunu bu merkez adına rezerve eder (idempotent).
  static Future<CodeClaim> claimCenter(String mid, String code) async {
    if (mid.isEmpty || !validKey(code) || isPlaceholder(code)) return CodeClaim.taken;
    try {
      final res = await _ref(code).runTransaction((cur) {
        if (cur == null) {
          return Transaction.success(<String, Object?>{'mid': mid, 'center': true});
        }
        if (isCenterEntryOf(cur, mid)) return Transaction.success(cur);
        return Transaction.abort();
      });
      if (res.committed) return CodeClaim.claimed;
      // Abort: kayıt başkasına ait — ama sunucu değeri bizimse (yarış) yine bizimdir.
      return isCenterEntryOf(res.snapshot.value, mid) ? CodeClaim.claimed : CodeClaim.taken;
    } catch (_) {
      // İzin / ağ hatası (FirebaseException dahil).
      return CodeClaim.unsupported;
    }
  }

  /// Bu merkeze ait merkez kodu kaydını siler (başkasının kaydına dokunmaz).
  static Future<void> releaseCenter(String mid, String code) async {
    if (mid.isEmpty || !validKey(code) || isPlaceholder(code)) return;
    try {
      await _ref(code).runTransaction((cur) {
        if (isCenterEntryOf(cur, mid)) return Transaction.success(null);
        return Transaction.abort();
      });
    } catch (_) {}
  }

  /// Eski yöntemle (merchants.serviceCode sorgusu) kod başka bir merkezde kullanılıyor mu?
  /// Sorgu yapılamazsa false (kayıt defteri asıl korumadır).
  static Future<bool> usedByOtherMerchant(String mid, String code) async {
    try {
      final snap = await FirebaseDatabase.instance
          .ref('merchants')
          .orderByChild('serviceCode')
          .equalTo(code)
          .limitToFirst(2)
          .get();
      final v = snap.value;
      if (v is! Map) return false;
      return v.keys.any((k) => k.toString() != mid);
    } catch (_) {
      return false;
    }
  }
}
