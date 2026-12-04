import 'package:material_ui/material_ui.dart';

import '../../domain/models/kick_video.dart';
import 'kick_theme.dart';

/// A past broadcast as a card: placeholder with duration, title, date, view count and category.
class KickVideoCard extends StatelessWidget {
  const KickVideoCard({
    required this.video,
    required this.onOpen,
    this.thumbnailUrl,
    this.current = false,
    super.key,
  });

  final KickVideo video;
  final VoidCallback onOpen;
  final bool current;

  /// Null while loading or when Kick has none: the placeholder is drawn.
  final String? thumbnailUrl;

  @override
  Widget build(BuildContext context) {
    final details = [
      if (video.startedLabel.isNotEmpty) video.startedLabel,
      if (video.views case final views?) '${compactCount(views)} views',
    ].join(' · ');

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
                  child: Container(
                    decoration: BoxDecoration(
                      color: kickSurface,
                      borderRadius: BorderRadius.circular(8),
                      border: current
                          ? Border.all(color: kickGreen, width: 2)
                          : null,
                    ),
                    child: switch (thumbnailUrl) {
                      final url? => Image.network(
                        url,
                        fit: BoxFit.cover,
                        cacheWidth: 640,
                        errorBuilder: (_, _, _) => _Fallback(
                          name: video.channelName ?? video.channel ?? '',
                        ),
                      ),
                      _ => _Fallback(
                        name: video.channelName ?? video.channel ?? '',
                      ),
                    },
                  ),
                ),
                if (current)
                  const Positioned(
                    left: 8,
                    top: 8,
                    child: _Badge(
                      'NOW PLAYING',
                      background: kickGreen,
                      foreground: Colors.black,
                    ),
                  ),
                if (video.access != KickVideoAccess.public)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: _Badge(
                      video.access == KickVideoAccess.private
                          ? 'PRIVATE'
                          : 'SUB ONLY',
                      background: Colors.black87,
                      foreground: kickGreen,
                    ),
                  ),
                if (video.durationLabel.isNotEmpty)
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: _Badge(
                      video.durationLabel,
                      background: Colors.black87,
                      foreground: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            video.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          if (details.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                details,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kickMuted, fontSize: 12),
              ),
            ),
          if (video.category case final category? when category.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                category,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: kickMuted, fontSize: 11),
              ),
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
        if (name.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            name,
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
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
