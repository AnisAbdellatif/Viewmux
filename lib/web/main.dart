import 'package:kicksdk/kicksdk.dart' as sdk;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:web/web.dart' as web;

import '../ui/chat/controllers/channel_points_controller.dart';
import '../ui/kick/kick_data.dart';
import '../ui/kick/kick_tracker_controller.dart';
import '../ui/kick/rewards/kick_rewards_data.dart';
import 'account/account_providers.dart';
import 'app.dart';
import 'config.dart';
import 'data/web_account_api.dart';
import 'data/web_kick_tracker_api.dart';
import 'kick_tracker_setting.dart';
import 'providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // /<channel> must be the real URL, not /#/<channel>.
  usePathUrlStrategy();
  // Same cap as the desktop entry: thumbnails and emotes would otherwise pile up.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 << 20;
  await sdk.init(
    Uri.parse(web.document.baseURI)
        .resolve('$kicksdkBase/kicksdk.js')
        .toString(),
  );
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
        // Points need the website session, which only a pasted session token
        // gives (OAuth cannot read them): anyone else gets no source.
        channelPointsSourceProvider.overrideWith((ref) {
          final can = ref.watch(
            accountProvider.select((a) => a.value?.canFollowed ?? false),
          );
          return can
              ? WebChannelPoints(
                  ref.watch(webKickApiProvider),
                  ref.watch(webAccountApiProvider),
                )
              : null;
        }),
        // Only a session-token sign-in can claim (Kick's OAuth API has no rewards); null stops the auto-claimer.
        kickRewardsSourceProvider.overrideWith((ref) {
          // The status object, not a bool: each sign-in builds a new one, so a
          // fresh token restarts a claimer an expired one stopped.
          final status = ref.watch(
            accountProvider.select(
              (s) => (s.value?.canFollowed ?? false) ? s.value : null,
            ),
          );
          return status == null
              ? null
              : WebKickRewards(ref.watch(webAccountApiProvider));
        }),
      ],
      child: const WebApp(),
    ),
  );
}
