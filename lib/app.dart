import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_http_request.dart';

import 'core/i18n/i18n.dart';
import 'core/router/app_router.dart';
import 'core/scroll.dart';
import 'core/theme/app_theme.dart';
import 'firebase_options.dart';
// Eğer firebase_options.dart dosyan yoksa, Firebase konsolundan web app ekleyip bu dosyayı indirmelisin.
// import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await I18n.init();

  // KRİTİK: Firebase'i başlatmazsak kırmızı ekran alırız.
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform, // Web için bu satırı aç
  );

  // await initializeDateFormatting('en_US', '');

  runApp(const RevlineApp());
}

class RevlineApp extends StatelessWidget {
  const RevlineApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      child: _App(),
    );
  }
}

class _App extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final locale = ref.watch(localeProvider);

    return MaterialApp.router(
      title: 'Revline · Driven by Precision',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(),
      routerConfig: router,
      locale: locale,
      supportedLocales: I18n.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      scrollBehavior: const PremiumScrollBehavior(),
      builder: (context, child) {
        // Custom Cursor KALDIRILDI. Normal imleç kullanılacak.
        return Stack(
          children: [
            if (child != null) Positioned.fill(child: child),
          ],
        );
      },
    );
  }
}