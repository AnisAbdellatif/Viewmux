import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/yt_dlp_service.dart';

/// Channel avatars, which nothing else in the pipeline provides.
///
/// yt-dlp reports a video's channel name and id but not its picture — the
/// thumbnails it returns are the video's — so this asks for the channel page.
///
/// Everything here is decoration: a failure returns null and the caller draws
/// an initial instead, so a pasted link is never held up by an avatar lookup.
final class ChannelRepository {
  ChannelRepository({
    required YtDlpService ytDlp,
    SharedPreferencesWithCache? store,
  }) : _ytDlp = ytDlp,
       _store = store {
    _cache.addAll(_decode(store?.getString(key)));
  }

  /// One preference: a JSON map of channel id to picture URL.
  static const key = 'youtube.channelAvatars';

  /// Oldest go first. A few hundred covers what a viewer's feeds ever show.
  static const capacity = 500;

  final YtDlpService _ytDlp;
  final SharedPreferencesWithCache? _store;

  /// Answers are kept for the session, and found pictures across launches: a
  /// picture does not change while someone is watching, rarely changes at all,
  /// and each lookup is a yt-dlp run. A stale URL just draws the initial.
  final _cache = <String, String?>{};

  Future<String?> avatarUrl(String channelId) async {
    if (channelId.isEmpty) return null;
    if (_cache.containsKey(channelId)) return _cache[channelId];
    try {
      // Cached even when null: the channel genuinely has no picture.
      final url = _cache[channelId] = await _ytDlp.channelAvatar(channelId);
      if (url != null) _save();
      return url;
    } on Object {
      // Not cached: offline or a missing yt-dlp pass, and a later try may work.
      return null;
    }
  }

  void _save() {
    final found = {
      for (final MapEntry(:key, :value) in _cache.entries) key: ?value,
    };
    while (found.length > capacity) {
      found.remove(found.keys.first);
    }
    unawaited(_store?.setString(key, jsonEncode(found)));
  }

  static Map<String, String?> _decode(String? stored) {
    if (stored == null) return const {};
    try {
      final json = jsonDecode(stored);
      if (json is! Map<String, Object?>) return const {};
      return {
        for (final MapEntry(:key, :value) in json.entries)
          if (value is String && value.startsWith('https://')) key: value,
      };
    } on FormatException {
      return const {};
    }
  }
}
