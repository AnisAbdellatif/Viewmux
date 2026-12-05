import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/feed_video.dart';
import '../../../domain/models/subscribed_channel.dart';

final homeVideosProvider = FutureProvider.autoDispose
    .family<List<FeedVideo>, String?>(
      (ref, channel) =>
          ref.watch(ytDlpServiceProvider).homeVideos(channelId: channel),
      retry: (_, _) => null,
    );

/// Not autoDispose: 476 subscriptions cost a yt-dlp run, and the list should
/// survive switching tabs. Rebuilds on its own when the cookie source changes.
final subscriptionsProvider = FutureProvider<List<SubscribedChannel>>(
  (ref) => ref.watch(ytDlpServiceProvider).subscribedChannels(),
  retry: (_, _) => null,
);

/// A card's date, likes and dislikes. Asked for by the cards a viewer scrolls
/// to, not the whole list: each is a yt-dlp run. Not autoDispose, so scrolling
/// back and switching tabs are free; a failure is just a card without them.
/// The dislike estimate is a separate service and its failure costs only it.
final videoDetailsProvider = FutureProvider.family<VideoDetails?, String>((
  ref,
  id,
) async {
  final ytDlp = ref.watch(ytDlpServiceProvider);
  final dislikes = ref.watch(returnYoutubeDislikeProvider).dislikes(id);
  VideoDetails? details;
  await _slots.acquire();
  try {
    details = await ytDlp.videoDetails(id);
  } on Object {
    // fall through to whatever the estimate gives
  } finally {
    _slots.release();
  }
  final estimate = await dislikes;
  if (details == null && estimate == null) return null;
  return (
    publishedAt: details?.publishedAt,
    viewCount: details?.viewCount,
    likeCount: details?.likeCount,
    dislikeCount: estimate,
  );
}, retry: (_, _) => null);

/// Three yt-dlp runs at a time, so a screenful of cards does not start thirty.
final _slots = _Slots(3);

final class _Slots {
  _Slots(this._free);
  int _free;
  final _waiting = <Completer<void>>[];

  Future<void> acquire() {
    if (_free > 0) {
      _free--;
      return Future.value();
    }
    final waiter = Completer<void>();
    _waiting.add(waiter);
    return waiter.future;
  }

  void release() {
    if (_waiting.isEmpty) {
      _free++;
    } else {
      _waiting.removeAt(0).complete();
    }
  }
}
