import '../../domain/models/resolved_video.dart';
import '../services/yt_dlp_service.dart';

/// Source of truth for resolved videos.
///
/// Caches within a session so re-opening the same link is instant, but only
/// while the signed URLs are still good — googlevideo links expire after a few
/// hours and a stale one fails deep inside the player, where the error is much
/// harder to explain.
final class VideoRepository {
  VideoRepository({required YtDlpService ytDlp}) : _ytDlp = ytDlp;

  /// Comfortably inside googlevideo's expiry window.
  static const _cacheLifetime = Duration(hours: 2);

  /// A resolved video is not small — a dubbed one carries two dozen audio
  /// tracks and as many video ones, each with a signed URL of a kilobyte or
  /// two, so it runs to roughly 100 KB. Browsing all evening would otherwise
  /// accumulate every one of them.
  static const _maxEntries = 32;

  final YtDlpService _ytDlp;
  final _cache = <String, ResolvedVideo>{};

  Future<ResolvedVideo> resolve(String input) async {
    final key = input.trim();
    final cached = _cache[key];
    if (cached != null && !_isStale(cached)) return cached;

    final resolved = await _ytDlp.resolve(key);
    _cache[key] = resolved;
    _prune();
    return resolved;
  }

  bool _isStale(ResolvedVideo video) =>
      DateTime.now().difference(video.resolvedAt) >= _cacheLifetime;

  /// Drops what has expired, then the oldest of whatever is left over the
  /// cap. Expired entries used to sit here forever: the lookup skipped them
  /// but nothing ever removed them, so they kept their URLs alive for the
  /// rest of the session.
  void _prune() {
    _cache.removeWhere((_, video) => _isStale(video));
    if (_cache.length <= _maxEntries) return;
    final byAge = _cache.entries.toList()
      ..sort((a, b) => a.value.resolvedAt.compareTo(b.value.resolvedAt));
    for (final entry in byAge.take(_cache.length - _maxEntries)) {
      _cache.remove(entry.key);
    }
  }
}
