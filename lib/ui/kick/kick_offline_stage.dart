import 'package:material_ui/material_ui.dart';

import 'kick_theme.dart';

/// What stands in for the player on an offline channel. [live] flips when the
/// channel's status poll sees it start, so the page offers the broadcast
/// instead of going stale.
class KickOfflineStage extends StatelessWidget {
  const KickOfflineStage({
    required this.name,
    required this.live,
    required this.onWatchLive,
    super.key,
  });

  final String name;
  final bool live;
  final VoidCallback onWatchLive;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.tv_off_outlined, size: 48, color: kickMuted),
          const SizedBox(height: 12),
          Text(
            live ? '$name is live' : '$name is offline',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          if (live) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: kickGreen,
                foregroundColor: Colors.black,
              ),
              onPressed: onWatchLive,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Watch live'),
            ),
          ],
        ],
      ),
    ),
  );
}
