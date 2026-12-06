// Hesap değişiminde şube seçimi ve veri kökü sıfırlanır mı?
//   flutter test test/account_switch_test.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/providers/provider1.dart';

void main() {
  test('branch selection and data root reset when the signed-in merchant changes', () {
    final uid = StateProvider<String>((ref) => 'merchantA');
    final c = ProviderContainer(overrides: [
      currentMerchantIdProvider.overrideWith((ref) => ref.watch(uid)),
    ]);
    addTearDown(c.dispose);

    // Hesap A, şube b1 seçili
    c.listen(dataRootProvider, (prev, next) {});
    c.read(activeBranchIdProvider.notifier).state = 'b1';
    expect(c.read(dataRootProvider), 'merchants/merchantA/branchData/b1');

    // Aynı uid tekrar yayınlanırsa (token yenileme) seçim korunur
    c.read(uid.notifier).state = 'merchantA';
    expect(c.read(activeBranchIdProvider), 'b1');

    // Çıkış: uid boş → şube seçimi temizlenir, hiçbir merkezin kökü açık kalmaz
    c.read(uid.notifier).state = '';
    expect(c.read(activeBranchIdProvider), isNull);
    expect(c.read(dataRootProvider), 'merchants');

    // Hesap B ile giriş: yalnızca B'nin ana kökü; A'nın şubesi taşınmaz
    c.read(uid.notifier).state = 'merchantB';
    expect(c.read(activeBranchIdProvider), isNull);
    expect(c.read(dataRootProvider), 'merchants/merchantB');
  });

  test('switching directly from one account to another also resets the branch', () {
    final uid = StateProvider<String>((ref) => 'merchantA');
    final c = ProviderContainer(overrides: [
      currentMerchantIdProvider.overrideWith((ref) => ref.watch(uid)),
    ]);
    addTearDown(c.dispose);
    c.listen(dataRootProvider, (prev, next) {});
    c.read(activeBranchIdProvider.notifier).state = 'b9';
    c.read(uid.notifier).state = 'merchantB';
    expect(c.read(activeBranchIdProvider), isNull);
    expect(c.read(dataRootProvider), 'merchants/merchantB');
  });
}
