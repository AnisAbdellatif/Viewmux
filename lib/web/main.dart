import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import '../ui/kick/kick_data.dart';
import '../ui/kick/rewards/kick_rewards_data.dart';
import 'account/account_providers.dart';
import 'app.dart';
import 'data/web_account_api.dart';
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
        // Only a session-token sign-in can claim (Kick's OAuth API has no rewards); null stops the auto-claimer.
        kickRewardsSourceProvider.overrideWith((ref) {
          final canClaim = ref.watch(
            accountProvider.select((s) => s.value?.canFollowed ?? false),
          );
          return canClaim
              ? WebKickRewards(ref.watch(webAccountApiProvider))
              : null;
        }),
      ],
      child: const WebApp(),
    ),
  );
}
