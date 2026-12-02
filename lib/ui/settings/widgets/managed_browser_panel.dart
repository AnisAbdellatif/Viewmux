import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/managed_browser_controller.dart';
import 'settings_layout.dart';

/// Setting up the browser Viewmux signs into on your behalf.
class ManagedBrowserPanel extends ConsumerWidget {
  const ManagedBrowserPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final browser = ref.watch(managedBrowserProvider);
    final controller = ref.read(managedBrowserProvider.notifier);
    final theme = Theme.of(context);

    return SettingsField(
      label: '',
      hint: switch (browser) {
        BrowserSetupState(installed: false) =>
          'Downloads LibreWolf, a portable Firefox build (about 160 MB), '
              'into your app data. Nothing is installed system-wide and your '
              'own browsers are left alone.',
        BrowserSetupState(signedIn: false) =>
          'Opens YouTube in a profile that belongs to Viewmux. Sign in '
              'there, then close the window and press Recheck.',
        _ =>
          'Signed in. Viewmux reads cookies from this profile only. Remove '
              'it to sign out.',
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (browser.busy)
            Row(
              children: [
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: browser.progress,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  browser.progress == null
                      ? 'Unpacking…'
                      : 'Downloading ${(browser.progress! * 100).round()}%',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!browser.installed && browser.canInstall)
                  FilledButton.icon(
                    onPressed: controller.install,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('Download browser'),
                  )
                else ...[
                  FilledButton.icon(
                    onPressed: controller.signIn,
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(
                      browser.signedIn
                          ? 'Open YouTube again'
                          : 'Sign in to YouTube',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: controller.refresh,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Recheck'),
                  ),
                  TextButton.icon(
                    onPressed: controller.remove,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Remove'),
                  ),
                ],
              ],
            ),
          if (browser.error case final error?) ...[
            const SizedBox(height: 8),
            SelectableText(
              error,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
