import 'package:material_ui/material_ui.dart';

import '../../domain/models/kick_follow.dart';
import 'kick_theme.dart';

/// A live channel as a card: thumbnail with LIVE and viewer badges, then
/// avatar, title, name and category. Needs [KickChannelStatus.live].
class KickLiveCard extends StatelessWidget {
  const KickLiveCard({required this.status, required this.onOpen, super.key});

  final KickChannelStatus status;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final live = status.live;
    final name = status.name ?? status.slug;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final title = live?.title?.trim();
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ColoredBox(
                    color: kickSurface,
                    child: switch (live?.thumbnailUrl) {
                      final url? when url.isNotEmpty => Image.network(
                        url,
                        fit: BoxFit.cover,
                        cacheWidth: (360 * dpr).ceil(),
                        errorBuilder: (_, _, _) => _Fallback(name: name),
                      ),
                      _ => _Fallback(name: name),
                    },
                  ),
                ),
                const Positioned(
                  left: 8,
                  top: 8,
                  child: _Badge(
                    'LIVE',
                    background: kickGreen,
                    foreground: Colors.black,
                  ),
                ),
                if (live?.viewerCount case final viewers?)
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: _Badge(
                      '${compactCount(viewers)} viewers',
                      background: Colors.black87,
                      foreground: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: kickSurface,
                foregroundImage: status.avatarUrl == null
                    ? null
                    : ResizeImage(
                        NetworkImage(status.avatarUrl!),
                        width: (36 * dpr).ceil(),
                      ),
                child: Text(
                  name.characters.first.toUpperCase(),
                  style: const TextStyle(
                    color: kickGreen,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title == null || title.isEmpty ? name : title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kickMuted, fontSize: 12),
                    ),
                    if (live?.category case final category?
                        when category.isNotEmpty)
                      Text(
                        category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kickMuted, fontSize: 11),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'KICK',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: 24,
            letterSpacing: -1,
            color: kickGreen,
          ),
        ),
        const SizedBox(height: 4),
        Text(name, style: const TextStyle(color: Colors.white54, fontSize: 12)),
      ],
    ),
  );
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.background, required this.foreground});
  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        text,
        style: TextStyle(
          color: foreground,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}
