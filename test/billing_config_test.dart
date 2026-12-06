import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/core/i18n/ar_dictionary.dart';
import 'package:revline_admin/data/models/model1.dart';

void main() {
  test('platform/billing: payments API url and real bank configuration are read additively', () {
    final empty = AppBillingConfig.fromMap(const {});
    expect(empty.paymentsApiUrl, '');
    expect(empty.bankConfigured, isFalse);
    expect(empty.configured, isFalse);

    final cfg = AppBillingConfig.fromMap(const {
      'instapayAddress': 'revline@instapay',
      'bankAccount': 'EG12 3456',
      'paymentsApiUrl': ' https://revline-payments.example.workers.dev ',
    });
    expect(cfg.configured, isTrue);
    expect(cfg.bankConfigured, isTrue);
    expect(cfg.paymentsApiUrl, 'https://revline-payments.example.workers.dev');
  });

  test('Arabic dictionary includes checkout strings and templates', () {
    expect(kArExact['Payment confirmed'], isNotNull);
    expect(kArExact['This coupon has expired.'], isNotNull);
    expect(kArPatterns['Pay {0}'], isNotNull);
    expect(kArPatterns['Coupon applied · you save {0}'], isNotNull);
  });
}
