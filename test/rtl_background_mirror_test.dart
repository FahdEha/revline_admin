import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/core/i18n/i18n.dart';

/// Regression: page background images must mirror horizontally in RTL
/// (Arabic) and keep their original orientation in LTR (English).
void main() {
  Matrix4? flipMatrix(WidgetTester tester) {
    final t = tester.widget<Transform>(
      find.descendant(of: find.byType(RtlMirror), matching: find.byType(Transform)),
    );
    return t.transform;
  }

  Widget host(TextDirection dir) => Directionality(
        textDirection: dir,
        child: const RtlMirror(child: SizedBox(width: 100, height: 50, key: Key('bg'))),
      );

  testWidgets('LTR keeps the original orientation', (tester) async {
    await tester.pumpWidget(host(TextDirection.ltr));
    expect(flipMatrix(tester)!.storage[0], 1.0);
  });

  testWidgets('RTL mirrors horizontally only', (tester) async {
    await tester.pumpWidget(host(TextDirection.rtl));
    final m = flipMatrix(tester)!;
    expect(m.storage[0], -1.0); // x scale flipped
    expect(m.storage[5], 1.0); // y untouched
  });

  testWidgets('reacts immediately to a language switch', (tester) async {
    await tester.pumpWidget(host(TextDirection.ltr));
    expect(flipMatrix(tester)!.storage[0], 1.0);
    await tester.pumpWidget(host(TextDirection.rtl));
    expect(flipMatrix(tester)!.storage[0], -1.0);
    await tester.pumpWidget(host(TextDirection.ltr));
    expect(flipMatrix(tester)!.storage[0], 1.0);
    // Same child element survives the switch (no image reload / layout jump).
    expect(find.byKey(const Key('bg')), findsOneWidget);
  });

  test('every page background image is wrapped in RtlMirror', () {
    const assets = ['admin_bg_revline.png', 'admin_bg.png', 'auth_bg.png'];
    final bgRef = RegExp(
      r"(Image\.asset|_SafeAssetImage)\(\s*(assetPath: AuthTheme\.bgAsset|_kBgAsset|'assets/images/admin_bg\.png'|_bgAssetPath|_bgAsset|_kAdminBgAsset|RvC\.bgAsset),",
    );
    final offenders = <String>[];
    var wrapped = 0;
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      if (!assets.any(src.contains)) continue;
      for (final m in bgRef.allMatches(src)) {
        final lineStart = src.lastIndexOf('\n', m.start) + 1;
        if (src.substring(lineStart, m.start).trim().startsWith('//')) continue;
        final before = src.substring(m.start - 17 < 0 ? 0 : m.start - 17, m.start);
        if (before == 'RtlMirror(child: ') {
          wrapped++;
        } else {
          offenders.add(f.path);
        }
      }
    }
    expect(offenders, isEmpty, reason: 'Unmirrored page backgrounds');
    expect(wrapped, greaterThanOrEqualTo(18));
  });
}
