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
