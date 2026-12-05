import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../auth/widgets/kick_session_token_dialog.dart';
import '../../auth/widgets/kick_session_warning_dialog.dart';
import 'settings_layout.dart';
import 'youtube_account_card.dart';

/// Account connections for YouTube and Kick.
class AccountSection extends ConsumerWidget {
  const AccountSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kickAuth = ref.watch(kickAuthProvider);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const YoutubeAccountCard(),
        SettingsSection(
          title: 'Kick Account',
          children: [
            switch (kickAuth) {
              AsyncLoading() => const SettingsRow(
                label: 'Status',
                value: 'Connecting Kick account…',
              ),
              AsyncError(:final error) => SettingsRow(
                label: 'Error',
                value: '$error',
                tone: theme.colorScheme.error,
              ),
              AsyncData(value: final account?) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SettingsRow(
                    label: 'Status',
                    value: 'Connected as @${account.username ?? 'Kick User'}',
                  ),
                  const SettingsRow(
                    label: 'Session',
                    value: 'Private session active (OS keychain)',
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            ref.read(kickAuthProvider.notifier).syncFollows(),
                        icon: const Icon(Icons.sync, size: 18),
                        label: const Text('Sync'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () => showKickSessionTokenDialog(
                          context,
                          account.sessionToken,
                        ),
                        icon: const Icon(Icons.key, size: 18),
                        label: const Text('Show token'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () =>
                            ref.read(kickAuthProvider.notifier).signOut(),
                        icon: const Icon(Icons.logout, size: 18),
                        label: const Text('Disconnect'),
                      ),
                    ],
                  ),
                ],
              ),
              _ => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SettingsRow(label: 'Status', value: 'Not connected'),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () => showKickSessionWarningDialog(context),
                    icon: const Icon(Icons.login, size: 18),
                    label: const Text('Connect'),
                  ),
                ],
              ),
            },
          ],
        ),
      ],
    );
  }
}
