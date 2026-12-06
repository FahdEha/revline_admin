import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/admin_calcs.dart';
import '../data/models/model1.dart';
import '../data/models/shell_info_model.dart';
import 'provider1.dart';

/// Kenar çubuğu / üst bar özeti (merkez adı, sahip, plan, kalan gün).
///
/// Oturum açan kullanıcı authStateProvider üzerinden İZLENİR: çıkış yapıp başka bir merkezle
/// girildiğinde eski merkezin dinleyicisi kapanır ve yeni merkezin verisi yüklenir
/// (önceden FirebaseAuth.instance.currentUser bir kez okunduğu için eski merkez adı/planı kalıyordu).
final shellInfoProvider = StreamProvider<ShellInfo>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(ShellInfo.empty());

  final ctrl = StreamController<ShellInfo>();
  Map<dynamic, dynamic>? last;
  Timer? dayTimer;

  void emit() {
    if (ctrl.isClosed) return;
    final data = last;
    ctrl.add(data == null ? ShellInfo.empty(merchantId: mid) : shellInfoFromMerchant(mid, data, DateTime.now().millisecondsSinceEpoch));
    // Kalan gün, panel açıkken de doğru kalsın: bir sonraki gün sınırında yeniden hesapla.
    dayTimer?.cancel();
    if (data != null) {
      final now = DateTime.now();
      final nextMidnight = DateTime(now.year, now.month, now.day + 1);
      dayTimer = Timer(nextMidnight.difference(now) + const Duration(seconds: 1), emit);
    }
  }

  // M-13: merkezin tamamı değil, yalnızca özetin kullandığı alanlar dinlenir.
  final sub = merchantFieldsStream(mid, const ['name', 'ownerName', 'logoUrl', 'serviceCode', 'subscription'])
      .listen((v) {
    last = v;
    emit();
  }, onError: (Object e, StackTrace st) {
    if (!ctrl.isClosed) ctrl.addError(e, st);
  });

  ref.onDispose(() {
    dayTimer?.cancel();
    sub.cancel();
    ctrl.close();
  });
  return ctrl.stream;
});

/// merchants/{mid} kaydından ShellInfo üretir. Kalan gün, AppSubscription (Subscription sayfası ve
/// abonelik kilidiyle aynı kural) üzerinden gerçek bitiş tarihinden hesaplanır; 30 gün varsayılmaz.
ShellInfo shellInfoFromMerchant(String mid, Map<dynamic, dynamic> data, int nowMs) {
  final name = data['name']?.toString().trim() ?? '';
  final ownerName = data['ownerName']?.toString().trim() ?? '';
  final logo = data['logoUrl']?.toString() ?? '';
  final code = data['serviceCode']?.toString() ?? '------';

  final subRaw = data['subscription'];
  final sub = AppSubscription.fromMap(subRaw is Map ? subRaw : null);
  final rem = subscriptionRemaining(sub, nowMs);

  final planStr = sub.plan.trim().toLowerCase();
  final isTrial = sub.isTrial;
  final planName = isTrial || planStr.isEmpty ? 'Trial' : planStr[0].toUpperCase() + planStr.substring(1);

  // Deneme ilerlemesi (0..1): başlangıç biliniyorsa gerçek süreye göre, yoksa ürün deneme süresine göre.
  var progress = 0.0;
  if (isTrial && rem.hasEndDate) {
    final start = sub.periodStart > 0 && sub.periodStart < sub.trialEnd ? sub.periodStart : sub.trialEnd - 3 * kDayMs;
    final span = sub.trialEnd - start;
    progress = span > 0 ? ((nowMs - start) / span).clamp(0.0, 1.0) : 1.0;
  } else if (rem.isExpired) {
    progress = 1.0;
  }

  return ShellInfo(
    merchantId: mid,
    merchantName: name,
    ownerName: ownerName,
    merchantLogo: logo,
    centerCode: code,
    planName: planName,
    daysLeft: rem.days,
    isTrial: isTrial,
    isExpired: rem.isExpired,
    isSubActive: sub.active && !rem.isExpired,
    trialProgress: progress,
    subState: rem.state,
    hasEndDate: rem.hasEndDate,
  );
}
