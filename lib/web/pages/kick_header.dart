import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/media_link.dart';
import '../../ui/kick/kick_find_channel.dart';
import '../../ui/kick/kick_logo.dart';
import '../../ui/kick/kick_theme.dart';
import '../account/account_widgets.dart';
import '../kick_tracker_setting.dart';
import 'web_sidebar.dart';

/// Wordmark (to the home page) and the one input the site has: a channel name.
class KickHeader extends ConsumerWidget {
  const KickHeader({super.key});

  void _open(BuildContext context, String input) {
    final slug = KickLink.channelOrNameOf(input);
    if (slug != null) {
      Navigator.pushNamed(context, '/$slug');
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
                child: KickFindChannelField(
                  onSubmit: (input) => _open(context, input),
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
