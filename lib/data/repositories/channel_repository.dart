import '../services/youtube_api_client.dart';
import 'auth_repository.dart';

/// Channel avatars, which nothing else in the pipeline provides.
///
/// yt-dlp reports the channel's name and id but not its picture — the
/// thumbnails it returns are the video's. `channels.list` is the only source,
/// at one quota unit a call.
///
/// Everything here is decoration: a failure returns null and the caller draws
/// an initial instead. That matters because playback works signed out, and a
/// pasted link should never be held up by an avatar lookup that cannot even
/// be attempted.
final class ChannelRepository {
  ChannelRepository({
    required AuthRepository auth,
    required YoutubeApiClient api,
  }) : _auth = auth,
       _api = api;

  final AuthRepository _auth;
  final YoutubeApiClient _api;

  /// Answers are kept for the session — a channel's picture does not change
  /// while someone is watching, and browsing one channel's videos would
  /// otherwise spend a unit per video.
  final _cache = <String, String?>{};

  Future<String?> avatarUrl(String channelId) async {
    if (channelId.isEmpty) return null;
    if (_cache.containsKey(channelId)) return _cache[channelId];

    try {
      final json = await _api.get(
        'channels',
        session: await _auth.authorize(),
        parameters: {'part': 'snippet', 'id': channelId},
      );
      final items = (json['items'] as List<Object?>? ?? const [])
          .cast<Map<String, Object?>>();
      final snippet = items.firstOrNull?['snippet'] as Map<String, Object?>?;
      final thumbnails = snippet?['thumbnails'] as Map<String, Object?>?;
      // `default` is 88px, which is already larger than this is drawn at.
      final picked =
          (thumbnails?['default'] ?? thumbnails?['medium'])
              as Map<String, Object?>?;
      // Cached even when null: the channel genuinely has no picture, and
      // asking again every time the video opens would not change that.
      return _cache[channelId] = picked?['url'] as String?;
    } on Object {
      // Deliberately not cached. Signed out, out of quota or offline are all
      // states that pass, and a later attempt should be allowed to succeed.
      return null;
    }
  }
}
