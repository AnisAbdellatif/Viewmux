import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/kick/kick_find_channel.dart';
import '../../ui/kick/kick_logo.dart';
import '../../ui/kick/kick_theme.dart';
import '../account/account_widgets.dart';
import '../kick_tracker_setting.dart';
import 'web_sidebar.dart';

/// Wordmark (to the home page) and the one input the site has: a channel name.
class KickHeader extends ConsumerWidget {
  const KickHeader({super.key});

  Future<void> _find(BuildContext context) async {
    final slug = await showKickFindChannelDialog(context);
    if (context.mounted && slug != null) {
      await Navigator.pushNamed(context, '/$slug');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final expanded = navExpandedFor(ref, width);
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: kickLine)),
      ),
      child: Row(
        children: [
          // Only where the rail exists (>= 1024 px), as on desktop.
          if (width >= 1024)
            IconButton(
              tooltip: expanded ? 'Collapse navigation' : 'Expand navigation',
              icon: const Icon(Icons.menu),
              onPressed: () =>
                  ref.read(navExpandedProvider.notifier).set(!expanded),
            ),
          InkWell(
            onTap: () =>
                Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false),
            child: KickLogo(compact: width < 768),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.search, size: 18),
                  label: const Text('Find channel'),
                  onPressed: () => _find(context),
                ),
              ),
            ),
          ),
          // The web build's settings: one, so a menu rather than a page.
          PopupMenuButton<void>(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            itemBuilder: (context) => [
              CheckedPopupMenuItem(
                checked: ref.read(webKickTrackerEnabledProvider),
                onTap: () => ref
                    .read(webKickTrackerEnabledProvider.notifier)
                    .set(!ref.read(webKickTrackerEnabledProvider)),
                child: const Text('Show KickTracker stats'),
              ),
            ],
          ),
          const AccountButton(),
        ],
      ),
    );
  }
}
