import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/media_ref.dart';
import '../../follows/widgets/kick_follow_button.dart';
import '../controllers/playback_controller.dart';

/// Who made it and what it is, over the top-left of the picture.
///
/// This replaced a line of text under the video that carried the quality and
/// the decoder. Those moved to stats for nerds, where someone looking for
/// them will look — and the space they took went to the video.
class VideoTitleBar extends ConsumerWidget {
  const VideoTitleBar({
    required this.tabId,
    this.channelHeader = false,
    super.key,
  });

  final bool channelHeader;

  final int tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Narrow: this changes when a video does, not five times a second.
    final video = ref.watch(
      playbackProvider(tabId).select((state) => state.video),
    );
    if (video == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final channel = video.uploader;
    final avatar = _Avatar(
      channelId: video.channelId,
      avatarUrl: video.avatarUrl,
      channelName: channel,
      radius: channelHeader ? 24 : 12,
    );
    if (channelHeader) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Row(
          children: [
            DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF53FC18),
              ),
              child: Padding(padding: const EdgeInsets.all(2), child: avatar),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    channel == null || channel.isEmpty ? video.id : channel,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    video.title,
                    style: const TextStyle(
                      color: Color(0xFFA9ADB5),
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final label = channel == null || channel.isEmpty
        ? video.title
        : '$channel  -  ${video.title}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          avatar,
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w500,
                // The picture behind this is whatever the video happens to
                // be showing, so the scrim alone is not always enough.
                shadows: const [
                  Shadow(blurRadius: 4, color: Color(0xB3000000)),
                ],
              ),
            ),
          ),
          // After the title rather than before it, so a long title
          // ellipsises and the button stays put. Kick only: a YouTube
          // subscription belongs to an account, and this app keeps no feed.
          if (video.site == MediaSite.kick) ...[
            const SizedBox(width: 10),
            KickFollowButton(
              slug: video.id,
              name: channel,
              avatarUrl: video.avatarUrl,
            ),
          ],
        ],
      ),
    );
  }
}

/// The channel's picture, or its initial until — or unless — one arrives.
///
/// Kick hands its picture over with the stream. YouTube's needs
/// `channels.list`, which signed-out playback never gets, so on YouTube the
/// fallback is the normal case rather than an error state.
class _Avatar extends ConsumerWidget {
  const _Avatar({
    required this.channelId,
    required this.avatarUrl,
    required this.channelName,
    required this.radius,
  });

  final String? channelId;
  final String? avatarUrl;
  final String? channelName;

  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = switch ((avatarUrl, channelId)) {
      (final known?, _) => known,
      (_, final id?) when id.isNotEmpty =>
        ref.watch(channelAvatarProvider(id)).value,
      _ => null,
    };
    final initial = (channelName ?? '?').trim();
    // Decoded at the size it is drawn. Kick's `profile_pic` is the
    // `-fullsize` upload, and decoding that whole for a 24 px circle cost
    // megabytes of image cache per channel.
    final decodeWidth = (radius * 2 * MediaQuery.devicePixelRatioOf(context))
        .ceil();

    return CircleAvatar(
      radius: radius,
      backgroundColor: Colors.white24,
      foregroundImage: switch (url) {
        final source? => ResizeImage(NetworkImage(source), width: decodeWidth),
        _ => null,
      },
      child: Text(
        initial.isEmpty ? '?' : initial.characters.first.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
