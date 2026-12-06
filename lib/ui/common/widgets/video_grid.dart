import 'dart:math' show max;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/watch_history.dart';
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

/// Height of everything below a card's thumbnail: the gap, then the avatar row
/// (a two-line title, the channel and the meta line beside the avatar).
///
/// Each line is a fixed size from the design (title 16/22, the others 14/20),
/// put through the viewer's text scale so a larger system font grows the card
/// rather than clipping the last line. The meta line's row is always reserved,
/// drawn or not, so the card does not jump when the counts arrive.
double _captionHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  final text =
      _titleHeight(context) +
      2 +
      scaler.scale(_captionLine) +
      scaler.scale(_captionLine);
  return 12 + max(_avatarSize, text) + 4; // rounding slack
}

const _avatarSize = 36.0;
const _avatarGap = 12.0;
const _captionLine = 20.0; // channel and meta lines, line box
const _thumbRadius = 12.0;
const _thumbRadiusHovered = 4.0;

TextStyle? _titleStyle(ThemeData theme) => theme.textTheme.bodyMedium?.copyWith(
  fontSize: 16,
  fontWeight: FontWeight.w600,
  height: 22 / 16,
);

TextStyle? _captionStyle(ThemeData theme) =>
    theme.textTheme.bodySmall?.copyWith(
      fontSize: 14,
      height: _captionLine / 14,
      color: theme.colorScheme.onSurfaceVariant,
    );

// Two title lines are always reserved, so the channel and the meta line sit at
// the same height on every card in a row whether its title wraps or not.
double _titleHeight(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(22) * 2;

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
    // Two sources: what YouTube's history says (progress made on youtube.com
    // and elsewhere) and what Viewmux itself played, which YouTube never hears
    // about. The further one wins. Each is selected down to this card's entry,
    // so another video's progress does not rebuild it.
    final local = ref.watch(
      watchHistoryProvider.select((history) => history[listed.id]?.fraction),
    );
    final account = ref.watch(
      youtubeProgressProvider.select((answer) => answer.value?[listed.id]),
    );
    final progress = switch ((local, account)) {
      (null, null) => null,
      (final a?, final b?) => max(a, b),
      (final a?, _) => a,
      (_, final b?) => b,
    };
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
                curve: Curves.ease,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    _hovered ? _thumbRadiusHovered : _thumbRadius,
                  ),
                  boxShadow: [
                    if (_hovered)
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 18,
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
                          errorBuilder: (_, _, _) => const _ThumbIcon(
                            Icons.broken_image_outlined,
                            label: 'Thumbnail failed to load',
                          ),
                        ),
                        _ => const _ThumbIcon(Icons.image_outlined),
                      },
                    ),
                    // Watched videos are dimmed, so a feed reads at a glance.
                    if (!video.isLive &&
                        (progress != null && progress >= watchedFraction))
                      ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
                    // Votes ride on the thumbnail, bottom-left. Nothing until a
                    // count is known; a broadcast never has them.
                    if (!video.isLive &&
                        (video.likeCount != null || video.dislikeCount != null))
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: _ReactionPill(
                          likes: video.likeCount,
                          dislikes: video.dislikeCount,
                        ),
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
                          child: Text(video.durationLabel, style: _chipStyle),
                        ),
                      ),
                    if (!video.isLive && progress != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 3,
                        child: _ProgressBar(fraction: progress),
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
                        style: _captionStyle(theme),
                      ),
                      Text(
                        video.isLive ? video.publishedLabel : meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _captionStyle(theme),
                      ),
                    ],
                  ),
                ),
              ],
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

/// The 12 px semi-bold label type the thumbnail's chips share.
const _chipStyle = TextStyle(
  color: Colors.white,
  fontSize: 12,
  height: 16 / 12,
  fontWeight: FontWeight.w600,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// Centred stand-in for a thumbnail that is missing or failed.
class _ThumbIcon extends StatelessWidget {
  const _ThumbIcon(this.icon, {this.label});

  final IconData icon;
  final String? label;

  @override
  Widget build(BuildContext context) => Center(
    child: Icon(
      icon,
      size: 40,
      semanticLabel: label,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// Likes and dislikes as one dark, blurred capsule over the thumbnail's
/// bottom-left corner. Only the halves whose count is known are drawn.
class _ReactionPill extends StatelessWidget {
  const _ReactionPill({required this.likes, required this.dislikes});

  final int? likes;
  final int? dislikes;

  @override
  Widget build(BuildContext context) {
    Widget half(IconData icon, int count, {required bool first}) => Padding(
      padding: EdgeInsets.only(left: first ? 10 : 9, right: first ? 9 : 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 5),
          Text(compactCount(count), style: _chipStyle),
        ],
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
          ),
          child: SizedBox(
            height: 24,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (likes case final count?)
                  half(Icons.thumb_up, count, first: true),
                if (likes != null && dislikes != null)
                  ColoredBox(
                    color: Colors.white.withValues(alpha: 0.35),
                    child: const SizedBox(width: 1, height: 12),
                  ),
                // The dislike count is an estimate (YouTube stopped publishing
                // it); the tooltip says so.
                if (dislikes case final count?)
                  Tooltip(
                    message: 'Estimated',
                    child: half(Icons.thumb_down, count, first: likes == null),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin bar along the thumbnail's bottom edge: red for how far in, grey and
/// full once watched.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.fraction});

  final double fraction;

  bool get _watched => fraction >= watchedFraction;

  @override
  Widget build(BuildContext context) => Semantics(
    label: _watched ? 'Watched' : '${(fraction * 100).round()}% watched',
    child: ColoredBox(
      color: Colors.white.withValues(alpha: 0.3),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: _watched ? 1 : fraction,
        child: ColoredBox(
          color: _watched
              ? Colors.white.withValues(alpha: 0.6)
              : const Color(0xFFC4001A),
        ),
      ),
    ),
  );
}

/// The channel's picture once it arrives, until then (or without one) a round
/// initial in a colour taken from the channel. yt-dlp has no channel picture in
/// a list (see `ChannelRepository`), so each is one run per distinct channel,
/// queued by [cardAvatarProvider].
class _ChannelAvatar extends ConsumerWidget {
  const _ChannelAvatar({required this.name, required this.seed});

  final String name;
  final String seed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hue = (seed.isEmpty ? name : seed).hashCode.abs() % 360;
    final color = HSLColor.fromAHSL(1, hue.toDouble(), 0.45, 0.36).toColor();
    final initial = name.trim().isEmpty
        ? '?'
        : String.fromCharCode(name.trim().runes.first).toUpperCase();
    final url = seed.isEmpty ? null : ref.watch(cardAvatarProvider(seed)).value;
    // Decoded at the size it is drawn, as chat images are.
    final decodeWidth = (_avatarSize * MediaQuery.devicePixelRatioOf(context))
        .ceil();
    return CircleAvatar(
      radius: _avatarSize / 2,
      backgroundColor: color,
      foregroundImage: switch (url) {
        final source? => ResizeImage(NetworkImage(source), width: decodeWidth),
        _ => null,
      },
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w600,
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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: child,
    ),
  );
}

/// Where the running time would be on anything that has one.
class _LiveChip extends StatelessWidget {
  const _LiveChip();

  @override
  Widget build(BuildContext context) => _ThumbnailChip(
    color: const Color(0xFFC4001A),
    child: Text('LIVE', style: _chipStyle.copyWith(letterSpacing: 0.72)),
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
