import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

  /// Null on any failure: offline, rate limited, or a video it has no record of.
  Future<int?> dislikes(String videoId) async {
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
      return switch (jsonDecode(body)) {
        {'dislikes': final num count} => count.toInt(),
        _ => null,
      };
    } on Object {
      return null;
    }
  }
}
