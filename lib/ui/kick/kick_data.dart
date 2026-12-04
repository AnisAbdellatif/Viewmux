/// What the shared Kick widgets read, behind one seam. The desktop reads it
/// through kicksdk and the browser through `fetch`; each entry point overrides
/// [kickChannelSourceProvider] with its own client.
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_channel_about.dart';
import '../../domain/models/kick_follow.dart';
import '../../domain/models/kick_video.dart';

abstract interface class KickChannelSource {
  Future<KickChannelStatus> channelStatus(String slug);
  Future<KickChannelAbout> channelAbout(String slug);
  Future<List<KickVideo>> channelVideos(String slug);
  Future<List<KickChannelStatus>> searchChannels(String query);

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

/// Caps concurrent requests, like the follows poll's four workers: a hundred
/// offline follows must not open a hundred connections at once.
final class _Gate {
  _Gate(this.max);
  final int max;
  int _running = 0;
  final _waiting = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() task) async {
    if (_running >= max) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future; // the finishing task hands its slot over
    } else {
      _running++;
    }
    try {
      return await task();
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeFirst().complete();
      } else {
        _running--;
      }
    }
  }
}

final _lastLiveGate = _Gate(4);

/// When a channel last streamed: its newest past broadcast. Null when it has
/// none saved or the lookup failed. The sidebar watches it only for offline
/// channels, so a channel that was live drops out and is fetched afresh when it
/// goes offline; the one-minute keep-alive (the follows poll's period) spares
/// the refetch on channel jumps that rebuild the sidebar.
// shortcut: one request per offline followed channel, four at a time through
// [_lastLiveGate]; batch or persist if follows lists get very long.
final kickLastLiveProvider = FutureProvider.autoDispose
    .family<DateTime?, String>((ref, slug) async {
      final link = ref.keepAlive();
      final timer = Timer(const Duration(minutes: 1), link.close);
      ref.onDispose(timer.cancel);
      try {
        final source = ref.watch(kickChannelSourceProvider);
        final videos = await _lastLiveGate.run(
          // A row that left the sidebar while queued costs nothing.
          () async => ref.mounted ? source.channelVideos(slug) : null,
        );
        if (videos == null) return null;
        final times = [for (final v in videos) ?v.startedAt];
        return times.isEmpty
            ? null
            : times.reduce((a, b) => a.isAfter(b) ? a : b);
      } catch (_) {
        return null;
      }
    });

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
