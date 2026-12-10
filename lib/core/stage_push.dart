// lib/core/stage_push.dart
// Araç aşaması değişince müşteriye otomatik bildirim:
//   1) Uygulama içi bildirim kutusu (customers/{uid}/inbox) — HER ZAMAN yazılır
//   2) Push (güvenilir gateway; platform/push/gatewayUrl) — token + gateway varsa
// Aşamalar: diagnosis → repairing → washing → ready (her geçişte).
// Hata olsa bile asla aşama değişimini bozmaz (tüm hatalar yutulur).

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/admin_calcs.dart' show phoneMatchKey;
import '../data/models/model1.dart';
import '../providers/provider1.dart';
import '../providers/shell_info_provider.dart';
import 'fcm_sender.dart';
import 'stage_push_messages.dart';

export 'stage_push_messages.dart';

class StagePush {
  StagePush._();

  // Aynı iş + aşama için art arda çift tetiklemeyi (çift tık / çift çağrı) engeller.
  static final Map<String, int> _recent = {};
  static const int _dedupeMs = 3000;

  /// ProviderContainer'ı alır. Mutlaka `await` ÖNCESİ çağır:
  /// widget await sırasında dispose olsa bile container yaşar ve bildirim gider.
  static ProviderContainer containerOf(BuildContext context) =>
      ProviderScope.containerOf(context, listen: false);


  /// Aşama değişimi başarılı olduktan sonra çağrılır. Fire-and-forget kullanılabilir.
  static Future<void> notify(ProviderContainer c, AppJobOrder job, String stage) async {
    final tpl = kStagePushMessages[stage];
    if (tpl == null) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final key = '${job.id}:$stage';
    _recent.removeWhere((_, t) => now - t > _dedupeMs);
    if (_recent.containsKey(key)) return;
    _recent[key] = now;

    // Autodispose provider'ların bildirim sürerken kapanmaması için dinleyici tut.
    final subs = <ProviderSubscription<Object?>>[];
    try {
      subs.add(c.listen(pushConfigProvider, (_, __) {}));
      subs.add(c.listen(allCustomersProvider, (_, __) {}));
      subs.add(c.listen(shellInfoProvider, (_, __) {}));
    } catch (_) {}

    try {
      // ── 1) Müşteri kimliği (ownerId; yoksa telefon ile eşleştir) ──
      var uid = job.ownerId.trim();
      if (uid.isEmpty) {
        try {
          final List<AppCustomer>? found =
              c.read(allCustomersProvider).asData?.value ?? await c.read(allCustomersProvider.future);
          final list = found ?? const <AppCustomer>[];
          // Yalnızca TEK ve tam eşleşme: son 10 hane (0 / +20 önekinden bağımsız) aynı olmalı.
          // Eskiden 7 haneli son-ek eşleşmesi + ilk bulunan müşteri kullanılıyordu; bu, aracın
          // bilgisinin (plaka, model, merkez) başka bir müşteriye bildirim olarak gitmesine yol açabiliyordu.
          final jp = phoneMatchKey(job.customerPhone);
          if (jp.isNotEmpty) {
            final matches = <String>{
              for (final x in list)
                if (phoneMatchKey(x.phone) == jp) x.id,
            };
            if (matches.length == 1) uid = matches.first;
          }
        } catch (_) {}
      }
      if (uid.isEmpty) return;

      // ── 2) Mesaj (müşterinin dilinde, L-09) ──
      var language = 'en';
      try {
        final l = (await FirebaseDatabase.instance.ref('customers/$uid/profile/language').get()).value;
        if (l != null) language = l.toString();
      } catch (_) {}
      final ar = language.trim().toLowerCase() == 'ar';
      final ltpl = stagePushTemplate(stage, language) ?? tpl;
      var center = ar ? 'مركز الخدمة' : 'our center';
      try {
        final name = (c.read(shellInfoProvider).asData?.value ?? await c.read(shellInfoProvider.future))?.merchantName;
        if (name != null && name.isNotEmpty) center = name;
      } catch (_) {}
      final vehicle = job.vehicleLabel.isNotEmpty
          ? job.vehicleLabel
          : (job.plate.isNotEmpty ? job.plate : (ar ? 'سيارتك' : 'Your vehicle'));
      String fill(String t) => t.replaceAll('{vehicle}', vehicle).replaceAll('{center}', center);
      final title = fill(ltpl.title);
      final body = fill(ltpl.body);

      final actions = c.read(notificationActionsProvider);
      // Her geçiş benzersiz kayıt: aynı aşamaya tekrar girilse de müşteri yeni bildirim görür.
      final campaignId = 'job_${job.id}_${stage}_$now';

      // ── 3) Uygulama içi bildirim (push altyapısından bağımsız, HER ZAMAN) ──
      try {
        await actions.writeInbox(
          campaignId,
          center,
          {
            uid: {'title': title, 'body': body},
          },
          channel: 'push',
        );
      } catch (_) {}

      // ── 4) Push ──
      try {
        final AppPushConfig? cfg =
            c.read(pushConfigProvider).asData?.value ?? await c.read(pushConfigProvider.future);
        if (cfg == null) return;
        PushTransport? transport;
        // C-02: yalnızca güvenilir gateway (tarayıcıda servis hesabı anahtarı kullanılmaz).
        if (cfg.hasGateway) transport = GatewayTransport(cfg.gatewayUrl);
        if (transport == null) return;

        // Token'lar: şube seçiliyken müşteri listesi şube altından geldiği için
        // güncel token'ı doğrudan customers/{uid} üzerinden oku.
        // Tüm cihazlar (çoklu cihaz), tekrarsız; push kapalıysa boş (customerPushTokens).
        final tokens = <String>{};
        var recordRead = false;
        try {
          final snap = await FirebaseDatabase.instance.ref('customers/$uid').get();
          final v = snap.value;
          if (v is Map) {
            recordRead = true;
            tokens.addAll(customerPushTokens(v));
          }
        } catch (_) {}
        if (tokens.isEmpty && !recordRead) {
          try {
            final list = c.read(allCustomersProvider).asData?.value ?? const <AppCustomer>[];
            for (final x in list) {
              if (x.id == uid) tokens.addAll(x.fcmTokens);
            }
          } catch (_) {}
        }
        if (tokens.isEmpty) return;

        final msgs = [
          for (final t in tokens)
            PushMessage(
              uid: uid,
              token: t,
              title: title,
              body: body,
              data: {
                'type': 'job_stage',
                'jobId': job.id,
                'vehicleId': job.vehicleId,
                // Müşteri uygulaması bildirime dokunulunca işi yalnızca KENDİ iş listesinde arar.
                'customerId': uid,
                'branchId': c.read(activeBranchIdProvider) ?? '',
                'stage': stage,
                'campaignId': campaignId,
                'merchantId': actions.mid,
                'click_action': 'FLUTTER_NOTIFICATION_CLICK',
              },
            ),
        ];

        final res = await transport.sendAll(msgs);
        for (var i = 0; i < res.length && i < msgs.length; i++) {
          if (res[i].invalid) {
            try {
              await actions.removeToken(msgs[i].uid, msgs[i].token);
            } catch (_) {}
          }
        }
      } catch (_) {}
    } catch (_) {
      // Bildirim hatası asla iş akışını bozmamalı.
    } finally {
      for (final s in subs) {
        try {
          s.close();
        } catch (_) {}
      }
    }
  }
}
