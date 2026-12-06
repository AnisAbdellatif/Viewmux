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

/// A card's date, and the counts if the vote service had none. Asked for by the
/// cards a viewer scrolls to, not the whole list: each is a yt-dlp run. Not
/// autoDispose, so scrolling back and switching tabs are free; a failure is
/// just a card without them.
final videoDetailsProvider = FutureProvider.family<VideoDetails?, String>((
  ref,
  id,
) async {
  final ytDlp = ref.watch(ytDlpServiceProvider);
  await _slots.acquire();
  try {
    return await ytDlp.videoDetails(id);
  } on Object {
    return null;
  } finally {
    _slots.release();
  }
}, retry: (_, _) => null);

/// Likes, dislikes and views, from Return YouTube Dislike: an order of
/// magnitude faster than [videoDetailsProvider], so the card shows them first.
final videoVotesProvider = FutureProvider.family<VideoDetails?, String>(
  (ref, id) => ref.watch(returnYoutubeDislikeProvider).votes(id),
  retry: (_, _) => null,
);

/// How far into each video the viewer got on youtube.com, from the account's
/// watch history. One request for the session (a few pages), shared by every
/// card, and empty when signed out or on any failure. Not autoDispose, so
/// scrolling and switching tabs are free; it is refetched when the sign-in
/// changes.
final youtubeProgressProvider = FutureProvider<Map<String, double>>((
  ref,
) async {
  if (!ref.watch(youtubeSignedInProvider)) return const {};
  return ref.watch(youtubeProgressServiceProvider).fetch();
}, retry: (_, _) => null);

/// A card's channel picture. The picture itself is [channelAvatarProvider]'s
/// (one yt-dlp run per channel, kept for the session); this only lines the runs
/// up six at a time so a screenful of channels does not start thirty, and so
/// avatars never take the slots the card details need.
final cardAvatarProvider = FutureProvider.family<String?, String>((
  ref,
  channelId,
) async {
  await _avatarSlots.acquire();
  try {
    return await ref.watch(channelAvatarProvider(channelId).future);
  } on Object {
    return null;
  } finally {
    _avatarSlots.release();
  }
}, retry: (_, _) => null);

final _avatarSlots = _Slots(6);

/// Five yt-dlp runs at a time, so a screenful of cards does not start thirty.
final _slots = _Slots(5);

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
