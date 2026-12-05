import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/feed_video.dart';

/// Dislike counts from Return YouTube Dislike, a third-party service.
///
/// YouTube stopped publishing dislikes in 2021, so this is an estimate that
/// service extrapolates from its own users' votes. Only a video id leaves the
/// machine. Free, no key; rate-limited per address, so a refusal is just null.
final class ReturnYoutubeDislike {
  ReturnYoutubeDislike({HttpClient? client})
    : _client = (client ?? HttpClient())
        ..connectionTimeout = const Duration(seconds: 5);

  final HttpClient _client;

  /// Likes, dislikes and views in one ~100 ms call, long before yt-dlp's page
  /// extraction finishes; no date. Null on any failure: offline, rate limited,
  /// or a video it has no record of.
  Future<VideoDetails?> votes(String videoId) async {
    try {
      final request = await _client.getUrl(
        Uri.https('returnyoutubedislikeapi.com', '/votes', {
          'videoId': videoId,
        }),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) {
        await response.drain<void>();
        return null;
      }
      final body = await response.transform(utf8.decoder).join();
      final json = jsonDecode(body);
      if (json is! Map<String, Object?>) return null;
      final likes = json['likes'];
      final dislikes = json['dislikes'];
      if (likes is! num || dislikes is! num) return null;
      return (
        publishedAt: null,
        viewCount: (json['viewCount'] as num?)?.toInt(),
        likeCount: likes.toInt(),
        dislikeCount: dislikes.toInt(),
      );
    } on Object {
      return null;
    }
  }
}
