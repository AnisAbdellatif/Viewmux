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
