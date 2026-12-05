import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/models/feed_video.dart';
import '../../home/controllers/youtube_home.dart';

/// A responsive grid of video cards, shared by the feed and search results so
/// the two cannot drift apart.
class VideoGrid extends StatelessWidget {
  const VideoGrid({required this.videos, required this.onOpenVideo, super.key});

  final List<FeedVideo> videos;
  final ValueChanged<FeedVideo> onOpenVideo;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const horizontalPadding = 20.0;
        const crossSpacing = 16.0;
        final available = constraints.maxWidth - horizontalPadding * 2;

        // Cards stay near a readable width instead of stretching, so a wide
        // window gets more columns rather than bigger thumbnails.
        final columns = (available / 320).floor().clamp(1, 6);
        final cardWidth = (available - crossSpacing * (columns - 1)) / columns;

        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(
            horizontalPadding,
            4,
            horizontalPadding,
            20,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 20,
            crossAxisSpacing: crossSpacing,
            // An absolute height, not a ratio: the thumbnail scales with the
            // column width but the caption under it does not, so any fixed
            // aspect ratio is only correct at one window size and leaves dead
            // space at every other.
            mainAxisExtent: cardWidth * 9 / 16 + _captionHeight(context),
          ),
          itemCount: videos.length,
          itemBuilder: (context, index) => VideoCard(
            listed: videos[index],
            onTap: () => onOpenVideo(videos[index]),
          ),
        );
      },
    );
  }
}

/// Height of everything below a card's thumbnail: the gap, a two-line title,
/// the channel and the meta line.
///
/// Each line is measured from the style that actually renders it — the theme's
/// own `height` multiplier, not an assumed one, since Material varies it per
/// role (`labelSmall` is 16/11, `bodySmall` 16/12). Guessing a single factor
/// is what made these cards overflow by two pixels.
///
/// Put through the viewer's text scale so a larger system font grows the card
/// rather than clipping the last line, and given a little slack because the
/// real thing lands on fractional pixels.
double _captionHeight(BuildContext context) {
  final theme = Theme.of(context).textTheme;
  final scaler = MediaQuery.textScalerOf(context);

  double lineHeight(TextStyle? style, {double? factor, int lines = 1}) {
    final size = scaler.scale(style?.fontSize ?? 14);
    return size * (factor ?? style?.height ?? 1.4) * lines;
  }

  return 8 + // gap under the thumbnail
      // The title overrides the theme with height: 1.25, so measure it that way.
      lineHeight(theme.bodyMedium, factor: 1.25, lines: 2) +
      2 +
      lineHeight(theme.bodySmall) + // channel
      lineHeight(theme.labelSmall) + // views · age
      4; // rounding slack
}

class VideoCard extends ConsumerWidget {
  const VideoCard({required this.listed, required this.onTap, super.key});

  /// As the list gave it; the card fills in the rest itself once built.
  final FeedVideo listed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // Only built cards ask, so a long list costs what is on screen. A live
    // stream has no date or settled counts to fetch.
    final video = listed.isLive
        ? listed
        : switch (ref.watch(videoDetailsProvider(listed.id))) {
            AsyncData(value: final details?) => listed.withDetails(details),
            _ => listed,
          };
    // Either half can be missing — yt-dlp's search gives no upload date, and
    // a live stream has no view count worth showing — so the separator is
    // only earned when both are there.
    final meta = [
      if (video.viewCountLabel.isNotEmpty) video.viewCountLabel,
      if (video.publishedLabel.isNotEmpty) video.publishedLabel,
      if (video.likeCountLabel.isNotEmpty) video.likeCountLabel,
      if (video.dislikeCountLabel.isNotEmpty) video.dislikeCountLabel,
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: switch (video.thumbnailUrl) {
                      final url? => Image.network(
                        url,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.broken_image_outlined),
                      ),
                      _ => const Icon(Icons.movie_outlined),
                    },
                  ),
                  // A broadcast has no duration to show, so the same corner
                  // carries the reason why.
                  if (video.isLive)
                    const Positioned(right: 6, bottom: 6, child: _LiveChip())
                  else if (video.durationLabel.isNotEmpty)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: _ThumbnailChip(
                        color: Colors.black87,
                        child: Text(
                          video.durationLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            video.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            video.channelTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// The rounded label in a thumbnail's corner.
class _ThumbnailChip extends StatelessWidget {
  const _ThumbnailChip({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      child: child,
    ),
  );
}

/// Where the running time would be on anything that has one.
class _LiveChip extends StatelessWidget {
  const _LiveChip();

  @override
  Widget build(BuildContext context) => _ThumbnailChip(
    color: const Color(0xFFCC0000),
    child: Text(
      'LIVE',
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
      ),
    ),
  );
}

/// The empty / error / signed-out state shared by both list screens.
class ListMessage extends StatelessWidget {
  const ListMessage({
    required this.icon,
    required this.title,
    required this.detail,
    this.onRetry,
    super.key,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (onRetry case final retry?) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: retry,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
