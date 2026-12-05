import '../services/yt_dlp_service.dart';

/// Channel avatars, which nothing else in the pipeline provides.
///
/// yt-dlp reports a video's channel name and id but not its picture — the
/// thumbnails it returns are the video's — so this asks for the channel page.
///
/// Everything here is decoration: a failure returns null and the caller draws
/// an initial instead, so a pasted link is never held up by an avatar lookup.
final class ChannelRepository {
  ChannelRepository({required YtDlpService ytDlp}) : _ytDlp = ytDlp;

  final YtDlpService _ytDlp;

  /// Answers are kept for the session: a picture does not change while someone
  /// is watching, and each lookup is a yt-dlp run.
  final _cache = <String, String?>{};

  Future<String?> avatarUrl(String channelId) async {
    if (channelId.isEmpty) return null;
    if (_cache.containsKey(channelId)) return _cache[channelId];
    try {
      // Cached even when null: the channel genuinely has no picture.
      return _cache[channelId] = await _ytDlp.channelAvatar(channelId);
    } on Object {
      // Not cached: offline or a missing yt-dlp pass, and a later try may work.
      return null;
    }
  }
}
