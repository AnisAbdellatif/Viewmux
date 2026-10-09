import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/feed_video.dart';

/// Results for one query, keyed by the query itself.
///
/// Deliberately **not** `autoDispose`: a search launches yt-dlp and takes a
/// second or two, so navigating back to results already on hand must not run
/// it again. Keeping them for the session is a few kilobytes a query — the
/// decoded thumbnails are the image cache's to bound, not this.
///
/// Not per-tab either — the same query means the same results wherever it is
/// run, and two tabs searching the same thing should cost one call.
///
/// Riverpod 3 retries a failed provider on its own, up to ten times with
/// backoff — here that would relaunch yt-dlp behind the viewer's back. A
/// failed search waits for the retry button instead.
final searchProvider = FutureProvider.family<List<FeedVideo>, String>(
  (ref, query) => ref.watch(searchRepositoryProvider).search(query),
  retry: (_, _) => null,
);
