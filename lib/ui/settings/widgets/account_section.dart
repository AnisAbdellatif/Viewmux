import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../data/services/google_oauth_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../auth/widgets/kick_session_token_dialog.dart';
import '../../auth/widgets/kick_session_warning_dialog.dart';
import 'settings_layout.dart';

/// Account connections for YouTube and Kick.
class AccountSection extends ConsumerWidget {
  const AccountSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(authConfiguredProvider);
    final auth = ref.watch(authProvider);
    final kickAuth = ref.watch(kickAuthProvider);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!configured)
          SettingsSection(
            title: 'Google Account',
            children: [
              SettingsRow(
                label: 'Not configured',
                value:
                    'Create a "Desktop app" OAuth client in Google Cloud with the '
                    'YouTube Data API v3 enabled, then save its JSON as '
                    '${GoogleOAuthConfig.fileName} next to the app.',
                tone: theme.colorScheme.error,
              ),
            ],
          )
        else
          SettingsSection(
            title: 'Google Account',
            children: [
              switch (auth) {
                AsyncLoading() => const SettingsRow(
                  label: 'Signing in',
                  value: 'Finish the flow in your browser…',
                ),
                AsyncError(:final error) => SettingsRow(
                  label: 'Sign-in failed',
                  value: '$error',
                  tone: theme.colorScheme.error,
                ),
                AsyncData(value: final profile?) => SettingsRow(
                  label: 'Signed in as',
                  value: profile.title,
                ),
                _ => const SettingsRow(
                  label: 'Signed out',
                  value:
                      'Sign in to use the home feed and search. Pasting a link works '
                      'either way.',
                ),
              },
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: auth.value == null
                    ? FilledButton.icon(
                        onPressed: auth.isLoading
                            ? null
                            : ref.read(authProvider.notifier).signIn,
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('Sign in with Google'),
                      )
                    : OutlinedButton.icon(
                        onPressed: ref.read(authProvider.notifier).signOut,
                        icon: const Icon(Icons.logout, size: 18),
                        label: const Text('Sign out'),
                      ),
              ),
            ],
          ),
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
