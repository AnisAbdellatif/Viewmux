import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/feed_video.dart';

/// Results for one query, keyed by the query itself.
///
/// Deliberately **not** `autoDispose`: a search costs 100 quota units against a
/// daily 10,000, so navigating back to results you already paid for must not
/// buy them again. Keeping them for the session is a few kilobytes; refetching
/// them is one percent of the day's budget.
///
/// Not per-tab either — the same query means the same results wherever it is
/// run, and two tabs searching the same thing should cost one call.
final searchProvider = FutureProvider.family<List<FeedVideo>, String>(
  (ref, query) => ref.watch(searchRepositoryProvider).search(query),
);
