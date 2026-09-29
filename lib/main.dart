import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config/preferences.dart';
import 'config/providers.dart';
import 'data/services/window_service.dart';
import 'ui/shell/widgets/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Two things have to exist before the first frame, so both are built here and
  // injected as overrides rather than created lazily by their providers:
  // window_manager needs its method channel up, and the preference cache has to
  // be warm so settings can be read synchronously.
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
      child: const BetterYtApp(),
    ),
  );
}

class BetterYtApp extends StatelessWidget {
  const BetterYtApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BetterYT',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFCC2B36),
        brightness: Brightness.dark,
      ),
      home: const AppShell(),
    );
  }
}
