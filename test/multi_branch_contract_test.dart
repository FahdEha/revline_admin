// Phase 2 contract checks (Admin side): branch booking visibility, admin slot reservation,
// multi-device push tokens and the shared loyalty tier rule. Pure logic only: no Firebase calls.
import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/data/models/admin_calcs.dart';
import 'package:revline_admin/data/models/model1.dart';

const _h = 3600 * 1000;

void main() {
  group('Branch booking visibility', () {
    test('customer-app booking for branch b2 (main root, branchId) shows in the b2 view only', () {
      expect(mainRootBookingInBranchView('b2', 'b2'), isTrue);
      expect(mainRootBookingInBranchView('b3', 'b2'), isFalse);
      expect(mainRootBookingInBranchView('', 'b2'), isFalse);
      expect(mainRootBookingInBranchView('b2', ''), isFalse);
    });

    test('appointment keeps its branch id and source root', () {
      final a = AppAppointment.fromMap(
        'bk1',
        {'customerId': 'u1', 'start': 1700000000000, 'status': 'pending', 'branchId': 'b2', 'branch': 'Branch 2'},
        rootPath: 'merchants/m1',
      );
      expect(a.branchId, 'b2');
      expect(a.rootPath, 'merchants/m1');
      expect(a.branch, 'Branch 2');
    });

    test('main-branch parsing unchanged (no root given)', () {
      final a = AppAppointment.fromMap('bk1', {'customerId': 'u1', 'start': 1700000000000, 'status': 'confirmed'});
      expect(a.rootPath, '');
      expect(a.branchId, '');
      expect(a.status, 'confirmed');
    });
  });

  group('Center branch id (slot ownership of main-root bookings)', () {
    test('isCenter wins, then isDefault, then the oldest', () {
      expect(
        centerBranchIdFrom({
          'a': {'createdAt': 1},
          'b': {'isDefault': true, 'createdAt': 2},
          'c': {'isCenter': true, 'createdAt': 3},
        }),
        'c',
      );
      expect(
        centerBranchIdFrom({
          'a': {'createdAt': 5},
          'b': {'isDefault': true, 'createdAt': 9},
        }),
        'b',
      );
      expect(
        centerBranchIdFrom({
          'x': {'createdAt': 9},
          'y': {'createdAt': 2},
        }),
        'y',
      );
      expect(centerBranchIdFrom(null), '');
    });
  });

  group('Admin slot reservation (same capacity rule as the customer app)', () {
    final t0 = DateTime(2026, 12, 10, 10).millisecondsSinceEpoch;
    final busy = {
      'app1': {'start': t0, 'end': t0 + _h, 'branch': 'b1'},
      'app2': {'start': t0, 'end': t0 + _h, 'branch': 'b1'},
      'other': {'start': t0, 'end': t0 + _h, 'branch': 'b2'},
      'legacy': {'start': t0 + 3 * _h, 'end': t0 + 4 * _h, 'branch': ''},
    };

    test('overlapping entries of the same branch are counted', () {
      expect(slotUsage(busy, t0, t0 + _h, 'b1'), 2);
      expect(slotUsage(busy, t0 + 30 * 60000, t0 + 90 * 60000, 'b1'), 2);
    });

    test('another branch does not consume this branch capacity', () {
      expect(slotUsage(busy, t0, t0 + _h, 'b2'), 1);
    });

    test('back-to-back slots do not overlap', () {
      expect(slotUsage(busy, t0 + _h, t0 + 2 * _h, 'b1'), 0);
    });

    test('entries without a branch block every branch (customer-app rule)', () {
      expect(slotUsage(busy, t0 + 3 * _h, t0 + 4 * _h, 'b1'), 1);
      expect(slotUsage(busy, t0 + 3 * _h, t0 + 4 * _h, 'b2'), 1);
    });

    test('reschedule excludes its own entry (old slot is released, not double-counted)', () {
      expect(slotUsage(busy, t0, t0 + _h, 'b1', excludeId: 'app1'), 1);
    });

    test('full slot is detected against maxPerSlot', () {
      const maxPerSlot = 2;
      expect(slotUsage(busy, t0, t0 + _h, 'b1') >= maxPerSlot, isTrue);
      expect(slotUsage(busy, t0, t0 + _h, 'b2') >= maxPerSlot, isFalse);
    });

    test('missing end defaults to one hour; empty / malformed data is tolerated', () {
      expect(slotUsage({'x': {'start': t0}}, t0 + 30 * 60000, t0 + 40 * 60000, 'b1'), 1);
      expect(slotUsage(null, t0, t0 + _h, 'b1'), 0);
      expect(slotUsage({'x': 'bad', 'y': {'start': 0}}, t0, t0 + _h, 'b1'), 0);
    });
  });

  group('Multiple device tokens', () {
    test('all token shapes are collected once each', () {
      final t = customerPushTokens({
        'fcmToken': 'tokenAAAAAAAAAAAAAAAAAAAA1',
        'profile': {'fcmToken': 'tokenAAAAAAAAAAAAAAAAAAAA1'},
        'fcmTokens': {
          'tokenAAAAAAAAAAAAAAAAAAAA1': {'token': 'tokenAAAAAAAAAAAAAAAAAAAA1', 'platform': 'android'},
          'tokenBBBBBBBBBBBBBBBBBBBB2': {'platform': 'iOS', 'updatedAt': 1}, // legacy: key is the token
          'k3': 'tokenCCCCCCCCCCCCCCCCCCCC3',
          'tokenDDDDDDDDDDDDDDDDDDDD4': true,
        },
      });
      expect(t, {
        'tokenAAAAAAAAAAAAAAAAAAAA1',
        'tokenBBBBBBBBBBBBBBBBBBBB2',
        'tokenCCCCCCCCCCCCCCCCCCCC3',
        'tokenDDDDDDDDDDDDDDDDDDDD4',
      });
    });

    test('list form and short garbage', () {
      expect(customerPushTokens({'fcmTokens': ['tokenEEEEEEEEEEEEEEEEEEEE5', 'x']}), {'tokenEEEEEEEEEEEEEEEEEEEE5'});
    });

    test('push turned off by the customer -> no tokens', () {
      expect(
        customerPushTokens({
          'fcmToken': 'tokenAAAAAAAAAAAAAAAAAAAA1',
          'settings': {
            'notifications': {'push': false},
          },
        }),
        isEmpty,
      );
    });

    test('AppCustomer exposes the deduplicated set', () {
      final c = AppCustomer.fromMap('u1', {
        'profile': {'name': 'A'},
        'fcmToken': 'tokenAAAAAAAAAAAAAAAAAAAA1',
        'fcmTokens': {
          'tokenAAAAAAAAAAAAAAAAAAAA1': {'token': 'tokenAAAAAAAAAAAAAAAAAAAA1'},
          'tokenBBBBBBBBBBBBBBBBBBBB2': {'token': 'tokenBBBBBBBBBBBBBBBBBBBB2'},
        },
      });
      expect(c.fcmTokens.length, 2);
      expect(c.canPush, isTrue);
    });
  });

  group('Loyalty tier consistency (same rule as the customer app)', () {
    const cfg = AppLoyaltyConfig(); // 5000 / 20000 / 50000

    test('automatic upgrade from spend', () {
      expect(cfg.effectiveTier(stored: 'Bronze', manual: false, spend: 25000), 'Gold');
      expect(cfg.effectiveTier(stored: null, manual: false, spend: 6000), 'Silver');
    });

    test('a tier the admin raised is kept', () {
      expect(cfg.effectiveTier(stored: 'Platinum', manual: false, spend: 100), 'Platinum');
    });

    test('a tier pinned by staff is shown exactly (also a downgrade)', () {
      expect(cfg.effectiveTier(stored: 'Silver', manual: true, spend: 60000), 'Silver');
    });

    test('member and customer models apply the rule when the config is known', () {
      final rec = {
        'profile': {'name': 'A'},
        'merchants': {
          'm1': {'tier': 'Bronze', 'totalSpend': 21000, 'loyaltyPoints': 5},
        },
      };
      expect(AppLoyaltyMember.fromMap('u1', rec, mid: 'm1', loyalty: cfg).tier, 'Gold');
      expect(AppCustomer.fromMap('u1', rec, currentMid: 'm1', loyalty: cfg).tier, 'Gold');
      // Without a config the stored value is shown (previous behaviour).
      expect(AppLoyaltyMember.fromMap('u1', rec, mid: 'm1').tier, 'Bronze');

      final pinned = {
        'merchants': {
          'm1': {'tier': 'Silver', 'tierManual': true, 'totalSpend': 60000},
        },
      };
      expect(AppLoyaltyMember.fromMap('u1', pinned, mid: 'm1', loyalty: cfg).tier, 'Silver');
    });
  });
}
