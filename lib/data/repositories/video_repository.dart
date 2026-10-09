import '../../domain/models/media_ref.dart';
import '../../domain/models/resolved_video.dart';
import '../services/kick_api_client.dart';
import '../services/yt_dlp_service.dart';

/// Source of truth for resolved videos, whichever site they come from.
///
/// YouTube videos are cached within a session so re-opening the same link is
/// instant, but only while the signed URLs are still good — googlevideo links
/// expire after a few hours and a stale one fails deep inside the player,
/// where the error is much harder to explain.
///
/// Kick channels are never cached. The master playlist's token lasts ten
/// minutes, and a channel can go offline at any moment; asking again costs
/// two small requests.
final class VideoRepository {
  VideoRepository({required YtDlpService ytDlp, required KickApiClient kick})
    : _ytDlp = ytDlp,
      _kick = kick;

  /// Comfortably inside googlevideo's expiry window.
  static const _cacheLifetime = Duration(hours: 2);

  /// A resolved video is not small — a dubbed one carries two dozen audio
  /// tracks and as many video ones, each with a signed URL of a kilobyte or
  /// two, so it runs to roughly 100 KB. Browsing all evening would otherwise
  /// accumulate every one of them.
  static const _maxEntries = 32;

  final YtDlpService _ytDlp;
  final KickApiClient _kick;
  final _cache = <MediaRef, ResolvedVideo>{};

  Future<ResolvedVideo> resolve(MediaRef media) async {
    if (media.site == MediaSite.kick) return _kick.resolve(media.id);

    final cached = _cache[media];
    if (cached != null && !_isStale(cached)) return cached;

    final resolved = await _ytDlp.resolve(media.pageUrl);
    _cache[media] = resolved;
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
