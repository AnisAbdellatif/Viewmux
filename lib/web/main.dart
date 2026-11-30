import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import '../ui/kick/kick_data.dart';
import '../ui/kick/kick_tracker_controller.dart';
import 'app.dart';
import 'data/web_kick_tracker_api.dart';
import 'kick_tracker_setting.dart';
import 'providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // /<channel> must be the real URL, not /#/<channel>.
  usePathUrlStrategy();
  // Same cap as the desktop entry: thumbnails and emotes would otherwise pile up.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 << 20;
  runApp(
    ProviderScope(
      overrides: [
        kickChannelSourceProvider.overrideWith(
          (ref) => ref.watch(webKickApiProvider),
        ),
        kickTrackerTransportProvider.overrideWithValue(WebKickTrackerApi()),
        kickTrackerEnabledProvider.overrideWith(
          (ref) => ref.watch(webKickTrackerEnabledProvider),
        ),
      ],
      child: const WebApp(),
    ),
  );
}
