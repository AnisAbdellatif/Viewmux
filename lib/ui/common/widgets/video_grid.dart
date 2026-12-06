import 'dart:math' show max;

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

/// Height of everything below a card's thumbnail: the gap, the avatar row
/// (a two-line title, the channel and the meta line beside the avatar) and the
/// reaction pill.
///
/// Each line is measured from the style that actually renders it — the theme's
/// own `height` multiplier, not an assumed one, since Material varies it per
/// role (`labelSmall` is 16/11, `bodySmall` 16/12). Guessing a single factor
/// is what made these cards overflow by two pixels.
///
/// Put through the viewer's text scale so a larger system font grows the card
/// rather than clipping the last line, and given a little slack because the
/// real thing lands on fractional pixels. The pill's row is always reserved,
/// drawn or not, so the card does not jump when the counts arrive.
double _captionHeight(BuildContext context) {
  final theme = Theme.of(context).textTheme;
  final scaler = MediaQuery.textScalerOf(context);

  double lineHeight(TextStyle? style, {double? factor, int lines = 1}) {
    final size = scaler.scale(style?.fontSize ?? 14);
    return size * (factor ?? style?.height ?? 1.4) * lines;
  }

  final text =
      // The title overrides the theme with height: 1.25, so measure it that way.
      lineHeight(theme.bodyMedium, factor: 1.25, lines: 2) +
      2 +
      lineHeight(theme.bodySmall) + // channel
      lineHeight(theme.labelSmall); // views · age
  return 12 + // gap under the thumbnail
      max(_avatarSize, text) +
      8 +
      _pillHeight +
      4; // rounding slack
}

const _avatarSize = 36.0;
const _avatarGap = 12.0;
const _pillHeight = 26.0;

TextStyle? _titleStyle(ThemeData theme) => theme.textTheme.bodyMedium?.copyWith(
  fontWeight: FontWeight.w600,
  height: 1.25,
);

double _titleHeight(BuildContext context) {
  final style = _titleStyle(Theme.of(context));
  return MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14) *
      1.25 *
      2;
}

class VideoCard extends ConsumerStatefulWidget {
  const VideoCard({required this.listed, required this.onTap, super.key});

  /// As the list gave it; the card fills in the rest itself once built.
  final FeedVideo listed;
  final VoidCallback onTap;

  @override
  ConsumerState<VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends ConsumerState<VideoCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final listed = widget.listed;
    // Only built cards ask, so a long list costs what is on screen. A live
    // stream has no date or settled counts to fetch. The vote service answers
    // in ~100 ms, yt-dlp's page extraction a second later; the slower one is
    // applied first so the faster, exact-enough counts win where both exist.
    final video = listed.isLive
        ? listed
        : _merged(
            listed,
            ref.watch(videoDetailsProvider(listed.id)).value,
            ref.watch(videoVotesProvider(listed.id)).value,
          );
    final meta = [
      if (video.viewCountLabel.isNotEmpty) video.viewCountLabel,
      if (video.publishedLabel.isNotEmpty) video.publishedLabel,
    ].join(' · ');

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOut,
                // YouTube's own hover: the corners square off a little.
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_hovered ? 6 : 14),
                  boxShadow: [
                    if (_hovered)
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: scheme.surfaceContainerHighest,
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
                      const Positioned(right: 8, bottom: 8, child: _LiveChip())
                    else if (video.durationLabel.isNotEmpty)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: _ThumbnailChip(
                          color: Colors.black.withValues(alpha: 0.82),
                          child: Text(
                            video.durationLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ChannelAvatar(name: video.channelTitle, seed: video.channelId),
                const SizedBox(width: _avatarGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Two lines are always reserved, so the channel and
                      // the meta line sit at the same height on every card in
                      // a row whether its title wraps or not.
                      SizedBox(
                        height: _titleHeight(context),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Text(
                            video.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _titleStyle(theme),
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        video.channelTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        video.isLive ? video.publishedLabel : meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Lined up with the text, not the avatar, so the pill reads as
            // part of the caption.
            Padding(
              padding: const EdgeInsets.only(left: _avatarSize + _avatarGap),
              child: SizedBox(
                height: _pillHeight,
                child: _ReactionPill(
                  likes: video.likeCount,
                  dislikes: video.dislikeCount,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static FeedVideo _merged(
    FeedVideo listed,
    VideoDetails? page,
    VideoDetails? votes,
  ) {
    var video = listed;
    if (page != null) video = video.withDetails(page);
    if (votes != null) video = video.withDetails(votes);
    return video;
  }
}

/// Likes and dislikes as one rounded pill. Nothing until a count is known, and
/// then only the halves that are.
class _ReactionPill extends StatelessWidget {
  const _ReactionPill({required this.likes, required this.dislikes});

  final int? likes;
  final int? dislikes;

  @override
  Widget build(BuildContext context) {
    if (likes == null && dislikes == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    Widget half(IconData icon, int count) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 5),
        Text(compactCount(count), style: style),
      ],
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.6,
          ),
          borderRadius: BorderRadius.circular(_pillHeight / 2),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (likes case final count?) half(Icons.thumb_up_outlined, count),
              if (likes != null && dislikes != null)
                Container(
                  width: 1,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: theme.colorScheme.outlineVariant,
                ),
              if (dislikes case final count?)
                half(Icons.thumb_down_outlined, count),
            ],
          ),
        ),
      ),
    );
  }
}

/// A round initial in a colour taken from the channel. yt-dlp has no channel
/// picture in a list (see `ChannelRepository`), and fetching one per card
/// would cost a process each.
class _ChannelAvatar extends StatelessWidget {
  const _ChannelAvatar({required this.name, required this.seed});

  final String name;
  final String seed;

  @override
  Widget build(BuildContext context) {
    final hue = (seed.isEmpty ? name : seed).hashCode.abs() % 360;
    final color = HSLColor.fromAHSL(1, hue.toDouble(), 0.45, 0.42).toColor();
    final initial = name.trim().isEmpty
        ? '?'
        : String.fromCharCode(name.trim().runes.first).toUpperCase();
    return SizedBox.square(
      dimension: _avatarSize,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Center(
          child: Text(
            initial,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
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
