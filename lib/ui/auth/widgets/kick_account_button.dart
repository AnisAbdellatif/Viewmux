import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../data/services/external_url.dart';
import '../../../domain/models/media_ref.dart';
import '../../kick/kick_account_menu.dart';
import '../../kick/rewards/kick_rewards_data.dart';
import '../../kick/rewards/kick_rewards_widgets.dart';
import '../../player/controllers/video_loader.dart';
import '../../shell/controllers/tabs_controller.dart';
import '../controllers/kick_gamification_providers.dart';
import 'kick_session_warning_dialog.dart';

/// Where "Drops & rewards" leads: the Daily Rewards panel while a session can
/// claim (a rewards source exists), else kick.com's drops page.
void openKickDrops(BuildContext context, WidgetRef ref) =>
    ref.read(kickRewardsSourceProvider) == null
    ? unawaited(openExternalUrl(kickDropsUrl))
    : unawaited(showKickRewardsDialog(context));

/// The header's Kick account control: "Log in" when signed out, and when
/// signed in a popover showing profile, level progress, streaks, and navigation.
class KickAccountButton extends ConsumerWidget {
  const KickAccountButton({required this.tabId, super.key});

  final int tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(kickAuthProvider).value;
    if (account == null) {
      return TextButton(
        onPressed: () => showKickSessionWarningDialog(context),
        child: const Text('Log in'),
      );
    }
    // The button's context and ref, not the menu's: the menu closes before onDrops runs.
    void drops() => openKickDrops(context, ref);
    return KickAccountPopover(
      anchorBuilder: (context, toggle) => Tooltip(
        message: 'Account',
        child: InkWell(
          onTap: toggle,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundImage: account.avatarUrl != null
                      ? NetworkImage(account.avatarUrl!)
                      : null,
                  child: account.avatarUrl == null
                      ? const Icon(Icons.person, size: 14)
                      : null,
                ),
                const SizedBox(width: 8),
                const Text('Connected'),
              ],
            ),
          ),
        ),
      ),
      menuBuilder: (_, close) => Consumer(
        builder: (_, ref, _) => KickAccountMenu(
          username: account.username ?? 'Kick User',
          avatarUrl: account.avatarUrl,
          level: ref.watch(kickLevelProvider),
          streak: ref.watch(kickStreakProvider),
          onDismiss: close,
          onViewChannel: switch (account.channelSlug) {
            final slug? =>
              () => ref
                  .read(videoLoaderProvider(tabId).notifier)
                  .load(MediaRef.kick(slug)),
            null => null,
          },
          onOpenLink: (link) => unawaited(openExternalUrl(link.url)),
          onDrops: drops,
          onSettings: ref.read(tabsProvider.notifier).openSettings,
          onSignOut: () =>
              unawaited(ref.read(kickAuthProvider.notifier).signOut()),
        ),
      ),
    );
  }
}
