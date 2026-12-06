// Saf hesaplama testleri (VM üzerinde çalışır: dart:html içermeyen dosyaları içe aktarır).
//   flutter test test/admin_calcs_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/data/models/admin_calcs.dart';
import 'package:revline_admin/data/models/model1.dart';
import 'package:revline_admin/providers/shell_info_provider.dart' show shellInfoFromMerchant;

const _chars = '-0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz';

/// Firebase push() anahtarı üretir (ilk 8 karakter zaman damgası).
String _pushId(int ms) {
  final out = List.filled(8, '-');
  var t = ms;
  for (var i = 7; i >= 0; i--) {
    out[i] = _chars[t % 64];
    t ~/= 64;
  }
  return '${out.join()}abcdefghijkl';
}

AppAppointment _appt(String id, {int createdAt = 0, String status = 'pending', String source = ''}) =>
    AppAppointment.fromMap(id, {
      'customerName': 'C',
      'start': DateTime(2026, 12, 10, 10).millisecondsSinceEpoch,
      'status': status,
      if (createdAt != 0) 'createdAt': createdAt,
      if (source.isNotEmpty) 'source': source,
    });

const _day = 86400000;

void main() {
  final now = DateTime(2026, 12, 3, 12).millisecondsSinceEpoch;

  group('push id time', () {
    test('decodes a push key timestamp', () {
      expect(pushIdTimeMs(_pushId(now)), now);
    });
    test('rejects non push keys', () {
      expect(pushIdTimeMs('abc'), 0);
      expect(pushIdTimeMs('booking_1'), 0);
      expect(pushIdTimeMs('!!!!!!!!!!!!!!!!!!!!'), 0);
    });
  });

  group('1) appointment badge', () {
    test('no watermark yet: only pending incoming appointments count', () {
      final list = [
        _appt('a', createdAt: now - 5000),
        _appt('b', createdAt: now - 4000, status: 'confirmed'),
        _appt('c', createdAt: now - 3000, source: 'admin'), // admin kendi oluşturdu
      ];
      expect(countUnseenAppointments(list, null), 1);
    });

    test('counts appointments that arrived after the watermark, any status', () {
      final list = [
        _appt('old', createdAt: now - 10000),
        _appt('new1', createdAt: now - 100, status: 'confirmed'),
        _appt('new2', createdAt: now),
        _appt('adm', createdAt: now, source: 'admin'),
      ];
      expect(countUnseenAppointments(list, now - 5000), 2);
    });

    test('marking seen clears the badge, a later arrival increments it again', () {
      final list = [_appt('a', createdAt: now - 3000), _appt('b', createdAt: now - 2000)];
      expect(countUnseenAppointments(list, null), 2);
      final seen = latestAppointmentArrivalMs(list);
      expect(countUnseenAppointments(list, seen), 0);
      // Aynı veri tekrar gelirse (yeniden bağlanma) çift sayım yok
      expect(countUnseenAppointments([...list], seen), 0);
      final more = [...list, _appt('c', createdAt: now + 1000)];
      expect(countUnseenAppointments(more, seen), 1);
      expect(countUnseenAppointments([...more, _appt('d', createdAt: now + 2000)], seen), 2);
    });

    test('createdAt in seconds and missing createdAt (push key) are handled', () {
      final secs = _appt('s', createdAt: (now + 5000) ~/ 1000);
      final keyed = _appt(_pushId(now + 9000));
      expect(appointmentArrivalMs(secs), ((now + 5000) ~/ 1000) * 1000);
      expect(appointmentArrivalMs(keyed), now + 9000);
      expect(countUnseenAppointments([secs, keyed], now), 2);
    });
  });

  group('2) revenue goal', () {
    test('invalid / missing / zero goals are rejected', () {
      for (final v in [null, 0, -5, 'abc', '', double.nan, double.infinity, <String, int>{}]) {
        expect(sanitizeRevenueGoal(v), isNull, reason: '$v');
      }
    });
    test('valid goals are parsed and capped', () {
      expect(sanitizeRevenueGoal(800000), 800000);
      expect(sanitizeRevenueGoal('1,500,000'), 1500000);
      expect(sanitizeRevenueGoal(1250.4), 1250);
      expect(sanitizeRevenueGoal(5e12), kRevenueGoalMax);
    });
    test('progress uses actual revenue / saved goal', () {
      expect(revenueGoalRatio(200000, 800000), closeTo(0.25, 1e-9));
      expect(revenueGoalRatio(900000, 800000), 1.0);
      expect(revenueGoalRatio(1000, null), 0);
      expect(revenueGoalRatio(1000, 0), 0);
      expect(revenueGoalRatio(0, 1000), 0);
    });
    test('slider range always contains the goal and this month', () {
      for (final g in [null, 1000.0, 800000.0, 7e6, 9e8]) {
        for (final r in [0.0, 50000.0, 3e6]) {
          final max = revenueGoalSliderMax(g, r);
          expect(max, greaterThanOrEqualTo(g ?? 0));
          expect(max, greaterThanOrEqualTo(r));
          expect(revenueGoalStep(max), greaterThan(0));
        }
      }
    });
  });

  group('6) subscription remaining days', () {
    AppSubscription sub(Map<String, Object?> m) => AppSubscription.fromMap(m);
    // L-15: AppSubscription.state gerçek saati (DateTime.now) kullanır; abonelik koduna
    // dokunmamak için bu grup sabit tarih yerine gerçek "şimdi"ye göre fikstür kurar
    // (sabit 2026-12-03 fikstürü o tarihten sonra testleri kırıyordu).
    final now = DateTime.now().millisecondsSinceEpoch;

    test('trial: days left rounded up from the real trial end', () {
      final r = subscriptionRemaining(sub({'plan': 'trial', 'trialEndsAt': now + 2 * _day + 3600000}), now);
      expect(r.state, 'trial');
      expect(r.days, 3);
      expect(r.hasEndDate, isTrue);
    });
    test('trial ended', () {
      final r = subscriptionRemaining(sub({'plan': 'trial', 'trialEndsAt': now - 1}), now);
      expect(r.state, 'trial_expired');
      expect(r.isExpired, isTrue);
      expect(r.days, 0);
    });
    test('paid plans use renewsAt — not a fixed 30 days', () {
      final yearly = subscriptionRemaining(sub({'plan': 'premium', 'active': true, 'period': 'yearly', 'renewsAt': now + 200 * _day}), now);
      expect(yearly.state, 'active');
      expect(yearly.days, 200);
      final soon = subscriptionRemaining(sub({'plan': 'standard', 'active': true, 'renewsAt': now + 5 * _day}), now);
      expect(soon.days, 5);
    });
    test('pending verification, cancelling, expired, inactive', () {
      expect(subscriptionRemaining(sub({'plan': 'standard', 'renewsAt': now + _day, 'provisional': true}), now).state, 'verifying');
      expect(subscriptionRemaining(sub({'plan': 'standard', 'renewsAt': now + _day, 'cancelAt': now + _day}), now).state, 'cancelling');
      final exp = subscriptionRemaining(sub({'plan': 'standard', 'renewsAt': now - _day}), now);
      expect(exp.state, 'expired');
      expect(exp.days, 0);
      expect(subscriptionRemaining(sub({'plan': 'standard', 'active': false, 'renewsAt': now + _day}), now).isExpired, isTrue);
    });
    test('missing dates report no end date instead of inventing days', () {
      final r = subscriptionRemaining(sub({'plan': 'enterprise', 'active': true}), now);
      expect(r.hasEndDate, isFalse);
      expect(r.days, 0);
      expect(subscriptionRemaining(sub({}), now).hasEndDate, isFalse);
    });
    test('second-based timestamps are normalised', () {
      final r = subscriptionRemaining(sub({'plan': 'standard', 'renewsAt': (now + 10 * _day) ~/ 1000}), now);
      expect(r.days, 10);
    });

    test('sidebar shell info: real days, real names, no placeholders', () {
      final info = shellInfoFromMerchant('m1', {
        'name': 'QA Garage',
        'ownerName': 'QA Tester',
        'subscription': {'plan': 'premium', 'active': true, 'renewsAt': now + 45 * _day},
      }, now);
      expect(info.daysLeft, 45);
      expect(info.planName, 'Premium');
      expect(info.isTrial, isFalse);
      expect(info.isExpired, isFalse);
      expect(info.merchantName, 'QA Garage');
      final bare = shellInfoFromMerchant('m2', {}, now);
      expect(bare.merchantName, '');
      expect(bare.ownerName, '');
      expect(bare.isTrial, isTrue);
      expect(bare.hasEndDate, isFalse);
    });
  });

  group('7) loyalty points', () {
    int target({bool isVoid = false, double paid = 0, double total = 1000, bool enabled = true, double rate = 10, int awarded = 0}) =>
        loyaltyInvoiceTarget(isVoid: isVoid, amountPaid: paid, total: total, enabled: enabled, earnRate: rate, awarded: awarded);

    test('points follow the paid amount and the configured rate', () {
      expect(target(paid: 1000), 100);
      expect(target(paid: 1000, rate: 25), 40);
      expect(target(paid: 999), 99); // aşağı yuvarlama
      expect(target(paid: 99.99999999, total: 100), 10); // kayan nokta artığı puan kaybettirmez
    });
    test('partial payments earn progressively, capped at the invoice total', () {
      expect(target(paid: 250), 25);
      expect(target(paid: 1500), 100);
    });
    test('void reverses everything; disabled programme keeps what was awarded', () {
      expect(target(isVoid: true, paid: 1000, awarded: 100), 0);
      expect(target(enabled: false, paid: 1000, awarded: 30), 30);
      expect(target(enabled: false, paid: 1000, awarded: 0), 0);
    });
    test('reversal never takes the balance below zero', () {
      expect(loyaltyEffectiveDelta(-100, 40), -40);
      expect(loyaltyEffectiveDelta(-10, 40), -10);
      expect(loyaltyEffectiveDelta(25, 0), 25);
    });

    test('state transitions are idempotent (replayed events never double-award)', () {
      // Faturadaki "awarded" + müşteri bakiyesinin, syncInvoicePoints ile aynı kuralla simülasyonu
      var awarded = 0;
      var balance = 0;
      var paid = 0.0;
      var isVoid = false;
      void sync() {
        final t = target(isVoid: isVoid, paid: paid, awarded: awarded);
        if (t == awarded) return;
        final eff = loyaltyEffectiveDelta(t - awarded, balance);
        balance += eff;
        awarded = t;
      }

      paid = 400;
      sync();
      sync(); // aynı ödeme olayı tekrar işlendi
      expect(balance, 40);
      paid = 1000;
      sync();
      expect(balance, 100);
      paid = 600; // 400'lük ödeme silindi
      sync();
      expect(balance, 60);
      paid = 1000;
      sync();
      isVoid = true;
      sync();
      sync(); // ikinci iptal denemesi
      expect(balance, 0);
      expect(awarded, 0);
    });
  });

  group('4) push statistics', () {
    AppCampaign camp(String id, Map<String, Object?> m) => AppCampaign.fromMap(id, m);

    test('sent / delivered / open rate come from real records', () {
      final a = camp('c1', {
        'title': 'Oil change',
        'channel': 'push',
        'inbox': true,
        'recipients': 4,
        'sent': 2,
        'results': {'u1': 'ok', 'u2': 'ok', 'u3': 'no_token', 'u4': 'failed'},
      });
      final b = camp('c2', {
        'title': 'Push only',
        'channel': 'push',
        'inbox': false,
        'recipients': 3,
        'sent': 2,
        'results': {'u1': 'ok', 'u5': 'ok', 'u6': 'invalid'},
      });
      final wa = camp('c3', {'title': 'WA', 'channel': 'whatsapp', 'sent': 9, 'recipients': 9});
      final stats = computePushStats([a, b, wa], {
        'c1': {'u1', 'u3'},
      });
      expect(stats.sent, 4); // WhatsApp sayılmaz
      expect(stats.delivered, 4 + 2); // c1: 4 gelen kutusu kopyası, c2: 2 FCM kabulü
      expect(stats.trackable, 4); // yalnızca gelen kutusu kopyaları açılma takibine uygun
      expect(stats.opened, 2);
      expect(stats.openRate, closeTo(0.5, 1e-9));
    });

    test('open rate is unavailable (null) without trackable deliveries', () {
      final s = computePushStats([
        camp('c', {'title': 't', 'channel': 'push', 'sent': 3, 'results': {'a': 'ok', 'b': 'ok', 'c': 'ok'}}),
      ], const {});
      expect(s.sent, 3);
      expect(s.delivered, 3);
      expect(s.openRate, isNull);
      expect(computePushStats(const [], const {}).openRate, isNull);
    });

    test('legacy records without results and app-reported counters', () {
      final r = campaignReach(camp('x', {'title': 't', 'channel': 'push', 'inbox': true, 'recipients': 5, 'delivered': 7, 'opened': 3}));
      expect(r.delivered, 7);
      expect(r.opened, 3);
      expect(r.trackable, 7);
    });

    test('inbox read flags', () {
      expect(inboxEntryRead({'read': true}), isTrue);
      expect(inboxEntryRead({'readAt': 1700000000000}), isTrue);
      expect(inboxEntryRead({'read': false}), isFalse);
      expect(inboxEntryRead('x'), isFalse);
    });
  });
}
