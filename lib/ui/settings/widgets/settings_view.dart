import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/build_info.dart';
import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../playback/fvp_player.dart';
import '../../shell/controllers/tabs_controller.dart';
import 'account_section.dart';
import '../controllers/librewolf_update_controller.dart';
import '../controllers/managed_browser_controller.dart';
import '../controllers/yt_dlp_update_controller.dart';
import 'tool_update_listener.dart';
import 'playback_preferences_section.dart';
import 'settings_layout.dart';

/// The settings tab.
///
/// Holds the preferences that exist so far, and below them the state the app
/// depends on but cannot infer for you — whether yt-dlp was found, and which
/// decoders this platform will be asked for — because when playback misbehaves
/// those are the two things worth checking first.
///
/// Preferences here are persisted; the account's refresh token lives in the
/// OS keychain, never in preferences.
class SettingsView extends ConsumerWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ytDlp = ref.watch(ytDlpServiceProvider);
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      children: [
        Text('Settings', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 20),
        const AccountSection(),
        const PlaybackPreferencesSection(),
        SettingsSection(
          title: 'Stream resolver',
          children: [
            SettingsRow(
              label: 'yt-dlp',
              value: ytDlp.isAvailable ? 'Found' : 'Not found',
              tone: ytDlp.isAvailable ? null : theme.colorScheme.error,
            ),
            if (ytDlp.executable case final path?)
              SettingsRow(label: 'Path', value: path, monospace: true),
            ToolUpdateRow(
              name: 'yt-dlp',
              provider: ytDlpUpdateProvider,
              onCheck: ref.read(ytDlpUpdateProvider.notifier).check,
              onInstall: ref.read(ytDlpUpdateProvider.notifier).install,
            ),
          ],
        ),
        if (ref.watch(managedBrowserProvider).installed &&
            ref.read(managedBrowserServiceProvider).isManagedInstalled)
          SettingsSection(
            title: 'Browser (LibreWolf)',
            children: [
              ToolUpdateRow(
                name: 'LibreWolf',
                source: 'librewolf.dev',
                provider: libreWolfUpdateProvider,
                onCheck: ref.read(libreWolfUpdateProvider.notifier).check,
                onInstall: ref.read(libreWolfUpdateProvider.notifier).install,
              ),
            ],
          ),
        SettingsSection(
          title: 'Playback',
          children: [
            SettingsRow(
              label: 'Decoder priority',
              value: FvpPlayer.videoDecoders(
                hardware: ref.watch(
                  preferencesProvider.select((p) => p.hardwareDecoding),
                ),
              ).join('  →  '),
              monospace: true,
            ),
            const SettingsRow(
              label: 'Note',
              value:
                  'The decoder actually opened is shown under each video. '
                  'FFmpeg there means software decoding.',
            ),
          ],
        ),
        SettingsSection(
          title: 'Diagnostics',
          children: [
            OutlinedButton.icon(
              onPressed: ref.read(tabsProvider.notifier).openAppLogs,
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Open app logs'),
            ),
          ],
        ),
        SettingsSection(
          title: 'About',
          children: [
            SettingsRow(label: 'Version', value: BuildInfo.versionLabel),
            if (BuildInfo.builtAtLabel case final built?)
              SettingsRow(label: 'Built', value: built),
            const SettingsRow(label: 'Player', value: 'fvp / libmdk'),
            SettingsRow(label: 'Platform', value: Platform.operatingSystem),
            SettingsRow(
              label: 'OS version',
              value: Platform.operatingSystemVersion,
            ),
          ],
        ),
      ],
    );
  }
}
