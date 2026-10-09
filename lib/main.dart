import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config/preferences.dart';
import 'config/providers.dart';
import 'data/services/legacy_data_migration.dart';
import 'data/services/managed_browser_service.dart';
import 'data/services/window_service.dart';
import 'domain/models/preferences.dart';
import 'ui/shell/widgets/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Two things have to exist before the first frame, so both are built here and
  // injected as overrides rather than created lazily by their providers:
  // window_manager needs its method channel up, and the preference cache has to
  // be warm so settings can be read synchronously.
  // Before the preference cache is created, since on Windows it moves the
  // file that cache is about to read.
  LegacyDataMigration.run(
    managedBrowserHome: ManagedBrowserService().home,
    browserSentinel: Preferences.managedBrowser,
  );

  final windowService = WindowService();
  await windowService.initialize();

  final preferences = await SharedPreferencesWithCache.create(
    cacheOptions: const SharedPreferencesWithCacheOptions(
      allowList: PreferenceKeys.all,
    ),
  );

  runApp(
    ProviderScope(
      overrides: [
        windowServiceProvider.overrideWithValue(windowService),
        sharedPreferencesProvider.overrideWithValue(preferences),
      ],
      child: const ViewmuxApp(),
    ),
  );
}

class ViewmuxApp extends StatelessWidget {
  const ViewmuxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Viewmux',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFCC2B36),
        brightness: Brightness.dark,
      ),
      home: const AppShell(),
    );
  }
}
