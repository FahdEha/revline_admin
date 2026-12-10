import 'package:flutter/widgets.dart';

import 'core/entry_point.dart';
import 'console_main.dart' deferred as console;
import 'features/marketing/marketing_main.dart' deferred as marketing;

/// One web build, two experiences:
///   /          the public website   (lib/features/marketing)
///   /console   REVLINE Admin        (lib/console_main.dart)
///
/// Each side loads on demand, so website visitors never download or start
/// Admin or Firebase, and Admin never downloads the website.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (opensConsole(Uri.base)) {
    await console.loadLibrary();
    await console.startConsole();
  } else {
    await marketing.loadLibrary();
    marketing.startMarketing();
  }
}
