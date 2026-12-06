// lib/providers/subscription_gate.dart
//
// Abonelik kilidi: deneme süresi biten, aboneliği süresi dolan veya pasife
// çekilen merkez, /app/subscription dışındaki hiçbir sayfayı kullanamaz.
//
// Kural kaynağı AppSubscription.state'tir (Subscription sayfasıyla aynı kural):
//   trial_expired · expired · inactive  -> KİLİTLİ
//   trial · active · verifying · cancelling -> AÇIK
//
// Güvenlik notu: Bu kilit arayüz katmanıdır. Gerçek zorlama için Realtime DB
// kurallarında da subscription durumunu kontrol etmen gerekir.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'provider1.dart';

/// Ücretli abonelik süresi bitince yenilenmezse hesap 3 gün sonra donar.
/// (Deneme süresi bitince ek süre YOK: hesap anında donar.)
const int kSubscriptionGraceMs = 3 * 24 * 60 * 60 * 1000;

/// Kilitliyken bile açık kalan sayfalar.
const List<String> kSubscriptionOpenPaths = ['/app/subscription'];

enum SubGateState { checking, open, locked }

enum SubLockReason { none, trialEnded, expired, inactive }

class SubscriptionGate {
  const SubscriptionGate._(this.state, this.reason, this.plan, this.endedAt, [this.graceUntil = 0]);

  const SubscriptionGate.checking() : this._(SubGateState.checking, SubLockReason.none, '', 0);

  const SubscriptionGate.open() : this._(SubGateState.open, SubLockReason.none, '', 0);

  /// Ücretli abonelik süresi bitti ama 3 günlük yenileme süresi içinde: panel açık, uyarı gösterilir.
  const SubscriptionGate.grace({required int until, String plan = '', int endedAt = 0})
      : this._(SubGateState.open, SubLockReason.none, plan, endedAt, until);

  const SubscriptionGate.locked({required SubLockReason reason, String plan = '', int endedAt = 0})
      : this._(SubGateState.locked, reason, plan, endedAt);

  final SubGateState state;
  final SubLockReason reason;

  /// trial | standard | premium | enterprise
  final String plan;

  /// Süre bitiş zamanı (ms). 0 ise bilinmiyor.
  final int endedAt;

  /// > 0 ise abonelik bitti ve hesap bu zamanda (ms) donacak.
  final int graceUntil;

  bool get inGrace => graceUntil > 0;

  bool get isLocked => state == SubGateState.locked;
  bool get isChecking => state == SubGateState.checking;

  /// [location] kilitliyken de erişilebilir mi?
  static bool isOpenPath(String location) {
    final path = Uri.tryParse(location)?.path ?? location;
    for (final p in kSubscriptionOpenPaths) {
      if (path == p || path.startsWith('$p/')) return true;
    }
    return false;
  }
}

/// Tarayıcı zamanlayıcıları ~24.8 günden büyük gecikmede hemen tetiklenir.
/// Bu yüzden zamanlayıcıyı en fazla 12 saatlik adımlarla kuruyoruz.
const int _maxTimerMs = 12 * 60 * 60 * 1000;

final subscriptionGateProvider = Provider<SubscriptionGate>((ref) {
  final async = ref.watch(subscriptionInfoProvider);
  final sub = async.asData?.value;

  if (sub == null) {
    // Hata (ör. okuma izni yok) durumunda paneli kilitleme; yükleniyorsa bekle.
    return async.hasError ? const SubscriptionGate.open() : const SubscriptionGate.checking();
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  final end = sub.endMs;

  // Deneme bitince ek süre yok; ücretli abonelikte 3 günlük yenileme süresi var.
  final grace = sub.isTrial ? 0 : kSubscriptionGraceMs;

  // Süre, panel açıkken dolabilir: bitişte kendini yeniden değerlendir.
  if (end > 0 && now <= end + grace) {
    final wait = end + grace - now + 500;
    final timer = Timer(Duration(milliseconds: wait > _maxTimerMs ? _maxTimerMs : wait), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }

  switch (sub.state) {
    case 'trial_expired':
      return SubscriptionGate.locked(reason: SubLockReason.trialEnded, plan: 'trial', endedAt: sub.trialEnd);
    case 'expired':
      if (grace > 0 && now <= end + grace) {
        return SubscriptionGate.grace(until: end + grace, plan: sub.plan, endedAt: sub.periodEnd);
      }
      return SubscriptionGate.locked(reason: SubLockReason.expired, plan: sub.plan, endedAt: sub.periodEnd);
    case 'inactive':
      return SubscriptionGate.locked(reason: SubLockReason.inactive, plan: sub.plan, endedAt: sub.periodEnd);
    default:
      return const SubscriptionGate.open();
  }
});
