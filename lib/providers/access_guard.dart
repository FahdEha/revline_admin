// lib/providers/access_guard.dart
//
// Veri eylemleri için tek kontrol noktası. Mevcut eylem sınıfları (InvoiceActions vb.) Riverpod
// ref'i taşımadığından, etkin erişim kapsamı burada tutulur ve accessScopeProvider tarafından
// güncellenir. Yalnızca arayüzü gizlemek yetmez: eylem metotları da [AccessGuard.require] çağırır.
//
// ÖNEMLİ: Bu bir UYGULAMA KATMANI korumasıdır. Firebase oturumu sahibin oturumu olduğu için
// veritabanı kuralları personel ayrımını bilmez; bkz. STAFF_ACCESS_NOTES.md.

import '../data/models/finance_models.dart';

abstract final class AccessGuard {
  static AccessScope _scope = const AccessScope.owner();

  static AccessScope get scope => _scope;

  static void update(AccessScope s) => _scope = s;

  static bool can(String perm) => _scope.can(perm);

  /// İzin yoksa [PermissionDeniedException] fırlatır (sayfalar bunu mevcut hata toast'ıyla gösterir).
  static void require(String perm) {
    if (!_scope.can(perm)) {
      throw PermissionDeniedException(
        _scope.locked ? 'Session locked. Sign in to continue.' : 'You do not have permission to perform this action.',
      );
    }
  }

  static void requireOwner() {
    if (!_scope.isOwner) throw PermissionDeniedException('Only the center owner can perform this action.');
  }
}
