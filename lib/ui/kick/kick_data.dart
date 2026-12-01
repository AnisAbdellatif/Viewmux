/// What the shared Kick widgets read, behind one seam. The desktop reads it
/// through kicksdk and the browser through `fetch`; each entry point overrides
/// [kickChannelSourceProvider] with its own client.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_channel_about.dart';
import '../../domain/models/kick_follow.dart';
import '../../domain/models/kick_video.dart';

abstract interface class KickChannelSource {
  Future<KickChannelStatus> channelStatus(String slug);
  Future<KickChannelAbout> channelAbout(String slug);
  Future<List<KickVideo>> channelVideos(String slug);

  /// A past broadcast's own preview image, or null when Kick gives none. Only
  /// the single-video answer has it (a 300-second signed URL); the list's is
  /// the channel's live preview on every item.
  Future<String?> videoThumbnail(String uuid);
}

final kickChannelSourceProvider = Provider<KickChannelSource>(
  (ref) => throw UnimplementedError('Override kickChannelSourceProvider.'),
);

/// Viewer count, category and title, polled while something watches it.
/// autoDispose stops the loop when the channel view goes away; a failed poll
/// keeps the last value rather than blanking the count.
final kickLiveStatusProvider = StreamProvider.autoDispose
    .family<KickChannelStatus, String>((ref, slug) async* {
      final source = ref.watch(kickChannelSourceProvider);
      while (true) {
        try {
          yield await source.channelStatus(slug);
        } catch (_) {}
        await Future<void>.delayed(const Duration(seconds: 20));
      }
    });

/// A channel's About section, fetched once per visit to the channel.
final kickChannelAboutProvider = FutureProvider.autoDispose
    .family<KickChannelAbout, String>(
      (ref, slug) => ref.watch(kickChannelSourceProvider).channelAbout(slug),
    );

/// A channel's past broadcasts, fetched once per visit to a Kick page.
final kickChannelVideosProvider = FutureProvider.autoDispose
    .family<List<KickVideo>, String>(
      (ref, slug) => ref.watch(kickChannelSourceProvider).channelVideos(slug),
    );

/// Fetched once per video for the session and never refetched: the signed URL
/// expires, but the decoded image stays in Flutter's cache. Failure is null.
final kickVideoThumbnailProvider = FutureProvider.family<String?, String>((
  ref,
  uuid,
) async {
  try {
    return await ref.watch(kickChannelSourceProvider).videoThumbnail(uuid);
  } catch (_) {
    return null;
  }
});
