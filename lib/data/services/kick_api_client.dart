import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/kick_follow.dart';
import '../../domain/models/media_ref.dart';
import '../../domain/models/media_track.dart';
import '../../domain/models/resolved_video.dart';

/// Raised when a Kick channel cannot be played. The message is for the
/// viewer: "offline" is an answer, not a malfunction.
final class KickException implements Exception {
  const KickException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Resolves a Kick channel to its live stream through Kick's (unofficial) web
/// API — no yt-dlp involved.
///
/// Kick serves live video from AWS IVS as a plain HLS master playlist whose
/// variants each carry their own audio, so a resolved channel is a list of
/// muxed tracks and nothing to attach.
final class KickApiClient {
  KickApiClient({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;

  /// An honest app User-Agent, deliberately not a browser's. Kick sits behind
  /// Cloudflare, which compares the claimed browser against the TLS
  /// fingerprint: a non-browser client claiming to be Chrome gets a 403, one
  /// that says what it is gets through.
  static const _userAgent = 'Viewmux/1.0';

  static const _timeout = Duration(seconds: 15);

  Future<ResolvedVideo> resolve(String slug) async {
    final channel = await _getJson(
      Uri.https('kick.com', '/api/v2/channels/$slug'),
    );

    final livestream = channel['livestream'] as Map<String, Object?>?;
    final playbackUrl = channel['playback_url'] as String?;
    final user = channel['user'] as Map<String, Object?>?;
    final name = user?['username'] as String? ?? slug;
    if (livestream == null || playbackUrl == null) {
      throw KickException('$name is offline.');
    }

    final master = Uri.parse(playbackUrl);
    final tracks = _variants(master, await _getText(master));
    if (tracks.isEmpty) {
      throw const KickException('Kick returned no playable stream variants.');
    }

    return ResolvedVideo(
      id: slug,
      site: MediaSite.kick,
      title: switch (livestream['session_title']) {
        final String title when title.trim().isNotEmpty => title.trim(),
        _ => '$name on Kick',
      },
      uploader: name,
      avatarUrl: user?['profile_pic'] as String?,
      isLive: true,
      videoTracks: tracks,
      resolvedAt: DateTime.now(),
    );
  }

  /// Whether a channel is live and what it is broadcasting, for the follows
  /// list. One request, the same one [resolve] starts with; no playlist is
  /// fetched, since nothing is being played.
  Future<KickChannelStatus> channelStatus(String slug) async =>
      KickChannelStatus.fromChannelJson(
        slug,
        await _getJson(Uri.https('kick.com', '/api/v2/channels/$slug')),
      );

  /// The variants in an HLS master playlist, highest bandwidth first.
  ///
  /// The player is handed one variant's own playlist, never the master:
  /// FFmpeg's HLS demuxer downloads the segments of every variant in a master
  /// playlist it is given, which multiplies the traffic by the number of
  /// rungs on the ladder.
  static List<VideoTrack> _variants(Uri master, String playlist) {
    final tracks = <VideoTrack>[];
    final lines = const LineSplitter().convert(playlist);
    for (var i = 0; i < lines.length - 1; i++) {
      const tag = '#EXT-X-STREAM-INF:';
      if (!lines[i].startsWith(tag)) continue;
      final uri = lines[i + 1].trim();
      if (uri.isEmpty || uri.startsWith('#')) continue;

      final attributes = _attributes(lines[i].substring(tag.length));
      final codecs = attributes['CODECS']?.split(',') ?? const <String>[];
      final bandwidth = int.tryParse(attributes['BANDWIDTH'] ?? '');
      tracks.add(
        VideoTrack(
          // The rendition's group id (`chunked` for the source, `720p60`,
          // `480p30`, ...), which is stable across resolves where the signed
          // playlist URL is not.
          formatId: attributes['VIDEO'] ?? attributes['RESOLUTION'] ?? uri,
          url: master.resolve(uri),
          codec: codecs.firstWhere(
            (c) => !c.startsWith('mp4a'),
            orElse: () => codecs.firstOrNull ?? 'unknown',
          ),
          height: int.tryParse(attributes['RESOLUTION']?.split('x').last ?? ''),
          fps: double.tryParse(attributes['FRAME-RATE'] ?? '')?.round(),
          bitrateKbps: bandwidth == null ? null : bandwidth / 1000,
          // Every variant is muxed: audio rides along in the same segments.
          hasAudio: true,
          isAdaptive: true,
        ),
      );
    }
    tracks.sort((a, b) => (b.bitrateKbps ?? 0).compareTo(a.bitrateKbps ?? 0));
    return tracks;
  }

  static final _attributePattern = RegExp(r'([A-Z0-9-]+)=("[^"]*"|[^,]*)');

  static Map<String, String> _attributes(String list) => {
    for (final m in _attributePattern.allMatches(list))
      m.group(1)!: m.group(2)!.replaceAll('"', ''),
  };

  Future<Map<String, Object?>> _getJson(Uri uri) async {
    final body = await _get(uri, accept: 'application/json', notFound: true);
    return jsonDecode(body) as Map<String, Object?>;
  }

  Future<String> _getText(Uri uri) => _get(uri, accept: '*/*');

  Future<String> _get(
    Uri uri, {
    required String accept,
    bool notFound = false,
  }) async {
    try {
      final request = await _client.getUrl(uri).timeout(_timeout);
      request.headers
        ..set(HttpHeaders.userAgentHeader, _userAgent)
        ..set(HttpHeaders.acceptHeader, accept);
      final response = await request.close().timeout(_timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      return switch (response.statusCode) {
        200 => body,
        404 when notFound => throw const KickException(
          'There is no Kick channel by that name.',
        ),
        403 => throw const KickException(
          'Kick refused the request (HTTP 403). Its Cloudflare protection '
          'sometimes blocks apps; try again in a moment.',
        ),
        final code => throw KickException('Kick returned HTTP $code.'),
      };
    } on SocketException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on HttpException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on TimeoutException {
      throw const KickException('Kick did not answer in time.');
    }
  }
}
