// Hata düzeltme regresyon testleri (VM üzerinde, Firebase gerektirmez).
//   flutter test test/bugfix_regression_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/core/code_registry.dart';
import 'package:revline_admin/core/stage_push_messages.dart' show stagePushTemplate;
import 'package:revline_admin/data/models/admin_calcs.dart';
import 'package:revline_admin/data/models/model1.dart';

const _day = 86400000;

AppInvoice _inv(String id, Map<String, Object?> m) => AppInvoice.fromMap(id, <String, Object?>{
      'number': 'INV-$id',
      'issuedAt': DateTime(2026, 11, 1).millisecondsSinceEpoch,
      'lines': [
        {'title': 'Service', 'qty': 1, 'unitPrice': 1000},
      ],
      ...m,
    });

void main() {
  group('Onboarding: code registry (center codes)', () {
    test('center entry belongs to its merchant only', () {
      expect(CodeRegistry.isCenterEntryOf({'mid': 'm1', 'center': true}, 'm1'), isTrue);
      expect(CodeRegistry.isCenterEntryOf({'mid': 'm1', 'center': true}, 'm2'), isFalse);
      // A branch entry is never treated as a center entry.
      expect(CodeRegistry.isCenterEntryOf({'mid': 'm1', 'bid': 'b1'}, 'm1'), isFalse);
      expect(CodeRegistry.isCenterEntryOf(null, 'm1'), isFalse);
    });
    test('placeholder and invalid keys are rejected', () {
      expect(CodeRegistry.isPlaceholder('------'), isTrue);
      expect(CodeRegistry.isPlaceholder(''), isTrue);
      expect(CodeRegistry.isPlaceholder('SMOUH-7K2P'), isFalse);
      expect(CodeRegistry.validKey('SMOUH-7K2P'), isTrue);
      expect(CodeRegistry.validKey('A/B'), isFalse);
      expect(CodeRegistry.validKey('A.B'), isFalse);
    });
  });

  group('Onboarding: center branch shows the current center code', () {
    test('withCenter replaces a stale stored code with serviceCode', () {
      final branch = AppBranch.fromMap('b1', {'name': 'Main', 'code': 'OLD-1111', 'isCenter': true});
      final center = AppCenterSettings.fromMap('m1', {'name': 'Center', 'serviceCode': 'NEW-2222'});
      expect(branch.withCenter(center).code, 'NEW-2222');
    });
    test('placeholder serviceCode keeps the stored code', () {
      final branch = AppBranch.fromMap('b1', {'name': 'Main', 'code': 'OLD-1111', 'isCenter': true});
      final center = AppCenterSettings.fromMap('m1', {'name': 'Center', 'serviceCode': '------'});
      expect(branch.withCenter(center).code, 'OLD-1111');
    });
  });

  group('C-01: member index', () {
    test('index ids ignore false/null', () {
      expect(memberIndexIds({'a': true, 'b': false, 'c': null, 'd': {'x': 1}}), {'a', 'd'});
      expect(memberIndexIds(null), isEmpty);
    });
    test('migration picks only customers linked to this merchant', () {
      final root = {
        'u1': {'connectedMerchants': {'m1': true}},
        'u2': {'connectedMerchants': {'m2': true}},
        'u3': {'merchants': {'m1': {'loyaltyPoints': 5}}},
        'u4': {'branchMemberships': {'m1': {'b1': true}}},
        'u5': {'connectedMerchants': {'m1': false}}, // disconnected: still a candidate (filtered later)
      };
      expect(memberIndexFromCustomers(root, 'm1').keys.toSet(), {'u1', 'u3', 'u4', 'u5'});
    });
  });

  group('L-01: job price from the stored record', () {
    test('labor + Σ qty × unitPrice', () {
      expect(
          jobPriceFromMap({
            'laborCost': 200,
            'parts': {
              'p1': {'qty': 2, 'unitPrice': 50},
              'p2': {'qty': 1, 'unitPrice': 30.5},
            },
          }),
          330.5);
      expect(jobPriceFromMap({}), 0);
    });
  });

  group('M-06/M-07: invoice spend tracking', () {
    test('spend target is capped at total, zero when void', () {
      expect(invoiceSpendTarget(isVoid: false, amountPaid: 1200, total: 1000), 1000);
      expect(invoiceSpendTarget(isVoid: true, amountPaid: 1000, total: 1000), 0);
      expect(invoiceSpendTarget(isVoid: false, amountPaid: 0, total: 1000), 0);
    });
    test('credited amount: stored > new invoice 0 > legacy baseline', () {
      expect(invoiceSpendCredited(stored: 300, spendTracked: true, legacyBaseline: 900), 300);
      expect(invoiceSpendCredited(stored: -1, spendTracked: true, legacyBaseline: 900), 0);
      expect(invoiceSpendCredited(stored: -1, spendTracked: false, legacyBaseline: 900), 900);
    });
  });

  group('M-01: collections dated by payment date', () {
    test('partial payments count on their own dates; void and draft never count', () {
      final p1 = DateTime(2026, 11, 3).millisecondsSinceEpoch;
      final p2 = DateTime(2026, 12, 2).millisecondsSinceEpoch;
      final inv = _inv('1', {
        'status': 'partial',
        'payments': {
          'a': {'amount': 400, 'at': p1},
          'b': {'amount': 100, 'at': p2},
        },
      });
      final ev = invoiceCollections(inv);
      expect(ev.length, 2);
      expect(collectedBetween(ev, DateTime(2026, 12, 1).millisecondsSinceEpoch, DateTime(2027, 1, 1).millisecondsSinceEpoch), 100);
      expect(invoiceOutstanding(inv), 500);
      expect(invoiceCollections(_inv('2', {'status': 'void', 'payments': {'a': {'amount': 400, 'at': p1}}})), isEmpty);
      expect(invoiceCollections(_inv('3', {'status': 'draft'})), isEmpty);
      expect(invoiceOutstanding(_inv('4', {'status': 'void'})), 0);
    });
    test('legacy paid invoice without payments counts the total at paidAt', () {
      final paidAt = DateTime(2026, 12, 4).millisecondsSinceEpoch;
      final ev = invoiceCollections(_inv('5', {'status': 'paid', 'paidAt': paidAt}));
      expect(ev.single.amount, 1000);
      expect(ev.single.atMs, paidAt);
    });
  });

  group('L-07: per-slot capacity (same rule as the customer app)', () {
    final t0 = DateTime(2026, 12, 10, 10).millisecondsSinceEpoch;
    const h = 3600000;
    test('back-to-back bookings in different slots do not block a 2-hour booking', () {
      final busy = {
        'a': {'start': t0, 'end': t0 + h},
        'b': {'start': t0 + h, 'end': t0 + 2 * h},
      };
      // Old rule (whole range): 2 overlaps → "full" with maxPerSlot 2.
      expect(slotUsage(busy, t0, t0 + 2 * h, ''), 2);
      // New rule: each slot holds one booking.
      expect(peakSlotUsage(busy, t0, t0 + 2 * h, '', slotMs: h), 1);
    });
    test('a full slot inside the range is detected', () {
      final busy = {
        'a': {'start': t0 + h, 'end': t0 + 2 * h},
        'b': {'start': t0 + h, 'end': t0 + 2 * h},
      };
      expect(peakSlotUsage(busy, t0, t0 + 2 * h, '', slotMs: h), 2);
    });
  });

  group('L-08: tier recalculation compares the stored tier', () {
    const cfg = AppLoyaltyConfig(silverAt: 100, goldAt: 1000, platinumAt: 5000);
    test('stored Bronze with Gold spend needs recalculation (effective tier hid it before)', () {
      final m = AppLoyaltyMember.fromMap('u1', {'tier': 'Bronze', 'totalSpend': 2000}, mid: 'm1', loyalty: cfg);
      expect(m.tier, 'Gold'); // effective
      expect(m.storedTier, 'Bronze');
      expect(tierNeedsRecalc(m, cfg), isTrue);
    });
    test('stored tier matching spend is in sync', () {
      final m = AppLoyaltyMember.fromMap('u1', {'tier': 'Silver', 'totalSpend': 500}, mid: 'm1', loyalty: cfg);
      expect(tierNeedsRecalc(m, cfg), isFalse);
    });
  });

  group('L-09: stage push language', () {
    test('Arabic template for ar, English otherwise', () {
      expect(stagePushTemplate('ready', 'ar')!.title, 'سيارتك جاهزة للاستلام');
      expect(stagePushTemplate('ready', 'en')!.title, 'Your vehicle is ready for pickup');
      expect(stagePushTemplate('ready', '')!.title, 'Your vehicle is ready for pickup');
      expect(stagePushTemplate('unknown', 'ar'), isNull);
    });
  });

  group('F-04: deleted customer account flag', () {
    test('profile.accountDeleted is parsed', () {
      final c = AppCustomer.fromMap('u1', {
        'profile': {'name': 'X', 'accountDeleted': true},
      }, currentMid: 'm1');
      expect(c.accountDeleted, isTrue);
      expect(AppCustomer.fromMap('u2', {'profile': {'name': 'Y'}}, currentMid: 'm1').accountDeleted, isFalse);
    });
  });

  test('time constant sanity', () => expect(_day, kDayMs));
}
