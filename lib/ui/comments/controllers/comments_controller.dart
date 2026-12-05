import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../data/repositories/comments_repository.dart';
import '../../../domain/models/video_comment.dart';

/// Comments for one video, keyed by its id.
///
/// Accumulates pages rather than replacing them, so "Show more" appends. Not
/// per-tab: the same video has the same comments wherever it is open — and
/// once fetched they stay fetched, so returning to a video does not ask again.
final class CommentsController extends AsyncNotifier<CommentPage?> {
  /// Riverpod hands a family notifier its argument through the constructor.
  CommentsController(this.videoId);

  final String videoId;

  bool _loadingMore = false;

  /// True while a further page is in flight — distinct from the initial load,
  /// which the whole section shows a spinner for.
  bool get loadingMore => _loadingMore;

  /// Whether the failure on screen is worth another attempt. A video with
  /// comments turned off fails identically every time, so it gets a plain
  /// statement rather than a button that cannot help.
  bool get canRetry =>
      state.hasError && state.error is! CommentsUnavailableException;

  /// Null until [load] is called.
  ///
  /// Comments are a request and a screenful of page that most viewers never
  /// scroll to, so nothing is fetched until someone asks for them.
  @override
  FutureOr<CommentPage?> build() => null;

  /// Fetches the first page. Does nothing once they are on screen; after a
  /// failure it will try again, which is what the retry button is for.
  Future<void> load() async {
    if (state.isLoading || state.value != null) return;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => ref.read(commentsRepositoryProvider).load(videoId),
    );
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (_loadingMore || current == null || !current.hasMore) return;
    _loadingMore = true;
    ref.notifyListeners();

    try {
      final next = await ref
          .read(commentsRepositoryProvider)
          .load(videoId, pageToken: current.nextPageToken);
      state = AsyncValue.data(
        CommentPage(
          // Top-ranked order can shift between runs, so drop repeats.
          comments: [
            ...current.comments,
            ...next.comments.where(
              (c) => !current.comments.any((seen) => seen.id == c.id),
            ),
          ],
          nextPageToken: next.nextPageToken,
        ),
      );
    } on Object {
      // Keep the comments already on screen; the button stays available.
    } finally {
      _loadingMore = false;
      if (ref.mounted) ref.notifyListeners();
    }
  }
}

final commentsProvider =
    AsyncNotifierProvider.family<CommentsController, CommentPage?, String>(
      CommentsController.new,
    );
