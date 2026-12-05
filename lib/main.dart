import 'dart:ui' show PlatformDispatcher;

import 'package:fvp/mdk.dart' as mdk;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config/preferences.dart';
import 'config/providers.dart';
import 'data/repositories/channel_points_repository.dart';
import 'data/repositories/playback_log.dart';
import 'data/services/kick_rewards_client.dart';
import 'data/services/legacy_data_migration.dart';
import 'data/services/managed_browser_service.dart';
import 'data/services/window_service.dart';
import 'dev/control_host.dart';
import 'domain/models/playback_event.dart';
import 'domain/models/preferences.dart';
import 'ui/chat/controllers/channel_points_controller.dart';
import 'ui/kick/kick_data.dart';
import 'ui/kick/kick_tracker_controller.dart';
import 'ui/kick/rewards/kick_rewards_data.dart';
import 'ui/kick/rewards/kick_rewards_widgets.dart';
import 'ui/settings/widgets/tool_update_listener.dart';
import 'ui/shell/widgets/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // A hot restart cannot dispose the libmdk players the old isolate left
  // running, and their log callback stays bound to that dead isolate: fvp
  // prints "postCObject error" for every line they log until a new handler
  // replaces it, which FvpPlayer only does when the first player is built.
  // Binding a placeholder now stops the spam; FvpPlayer's real one replaces it.
  mdk.setLogHandler((_, _) {});

  // Flutter's default holds up to 100 MB of decoded images, sized for apps
  // that show photos. Everything here is a 360 px search thumbnail (about
  // 290 KB decoded) or a small avatar, so the default only fills up by
  // keeping every result page from a long evening of searching. 32 MB is
  // still about four pages of 25; anything older is fetched again on return.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 << 20;

  // Two things have to exist before the first frame, so both are built here and
  // injected as overrides rather than created lazily by their providers:
  // the window service must exist, and the preference cache has to
  // be warm so settings can be read synchronously.
  // Before the preference cache is created, since on Windows it moves the
  // file that cache is about to read.
  final managedBrowser = ManagedBrowserService();
  LegacyDataMigration.run(
    managedBrowserHome: managedBrowser.home,
    browserSentinel: Preferences.managedBrowser,
  );
  var browserProfileSetupFailed = false;
  try {
    await managedBrowser.protectExistingProfile();
  } on BrowserSetupException catch (error) {
    browserProfileSetupFailed = true;
    debugPrint('Warning: $error');
  }

  final windowService = WindowService();
  await windowService.initialize();

  final preferences = await SharedPreferencesWithCache.create(
    cacheOptions: const SharedPreferencesWithCacheOptions(
      allowList: PreferenceKeys.all,
    ),
  );

  final log = PlaybackLog(preferences)..record(null, PlaybackEvent.appStarted);
  if (browserProfileSetupFailed) {
    log.record(null, PlaybackEvent.browserProfileSetupFailed);
  }
  // Preserve Flutter's usual error reporting without persisting raw errors.
  final flutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    flutterError?.call(details);
    log.record(null, PlaybackEvent.flutterError);
  };
  final dispatcher = PlatformDispatcher.instance;
  final uncaughtError = dispatcher.onError;
  dispatcher.onError = (error, stack) {
    log.record(null, PlaybackEvent.uncaughtError);
    return uncaughtError?.call(error, stack) ?? false;
  };

  runApp(
    ProviderScope(
      overrides: [
        windowServiceProvider.overrideWithValue(windowService),
        sharedPreferencesProvider.overrideWithValue(preferences),
        playbackLogProvider.overrideWithValue(log),
        kickChannelSourceProvider.overrideWith(
          (ref) => ref.watch(kickApiProvider),
        ),
        kickTrackerTransportProvider.overrideWith(
          (ref) => ref.watch(kickTrackerClientProvider),
        ),
        kickTrackerEnabledProvider.overrideWith(
          (ref) =>
              ref.watch(preferencesProvider.select((p) => p.kickTrackerStats)),
        ),
        // Points need the website session: none signed in, no source.
        channelPointsSourceProvider.overrideWith((ref) {
          final token = ref.watch(
            kickAuthProvider.select((a) => a.value?.sessionToken),
          );
          return token == null
              ? null
              : ChannelPointsRepository(ref.watch(kickApiProvider), token);
        }),
        // Only while a session token is signed in; null stops the auto-claimer.
        kickRewardsSourceProvider.overrideWith((ref) {
          final token = ref.watch(
            kickAuthProvider.select((a) => a.value?.sessionToken),
          );
          return token == null ? null : KickRewardsClient(token);
        }),
      ],
      child: const ControlHost(child: ViewmuxApp()),
    ),
  );
}

/// Lets [ToolUpdateListener], which sits above the navigator, open a dialog.
final _navigatorKey = GlobalKey<NavigatorState>();

class ViewmuxApp extends StatelessWidget {
  const ViewmuxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Viewmux',
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFFCC2B36),
        brightness: Brightness.dark,
      ),
      builder: (context, child) => KickRewardsListener(
        child: ToolUpdateListener(navigatorKey: _navigatorKey, child: child!),
      ),
      home: const AppShell(),
    );
  }
}
