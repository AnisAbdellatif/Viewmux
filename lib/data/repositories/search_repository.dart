import '../../domain/models/feed_video.dart';
import '../services/yt_dlp_service.dart';

/// YouTube search, through yt-dlp rather than the Data API.
///
/// `search.list` cost 100 quota units a query against a daily 10,000 — about
/// a hundred searches for everything an account does — and needed the viewer
/// signed in. yt-dlp reads the results page for nothing and needs no account,
/// so search now works signed out and the quota only matters to comments.
///
/// Still only ever on submit, never on a keystroke: it launches a process and
/// takes a second or two. Results are cached per query for the session so
/// going back through history does not run it again.
final class SearchRepository {
  SearchRepository({required YtDlpService ytDlp}) : _ytDlp = ytDlp;

  static const _maxResults = 25;

  final YtDlpService _ytDlp;
  final _cache = <String, List<FeedVideo>>{};

  /// Drops a cached query so the next [search] runs again (refresh).
  void forget(String query) => _cache.remove(query.trim());

  Future<List<FeedVideo>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    if (_cache[trimmed] case final cached?) return cached;
    return _cache[trimmed] = await _ytDlp.searchVideos(
      trimmed,
      limit: _maxResults,
    );
  }
}
