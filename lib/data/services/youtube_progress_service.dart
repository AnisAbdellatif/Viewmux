import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'youtube_session_service.dart';

/// How far into each video the signed-in viewer got, as youtube.com draws it:
/// the red bar on a thumbnail. yt-dlp never reports this (its lists carry no
/// resume position), so this reads the watch history through YouTube's own web
/// API, authenticated the way the website is: the session cookies plus a
/// `SAPISIDHASH` header.
///
/// Everything is decoration. Any failure — signed out, offline, YouTube
/// changing its answer — is an empty map, and the cards fall back to Viewmux's
/// own record of what was played here.
///
/// Unverified against a live account: the endpoint, the client version and the
/// shapes in [parseProgress] come from how the website behaves (and from
/// yt-dlp, which authenticates the same way), not from a recording of an
/// answer. If bars never appear, record a real `FEhistory` answer first.
final class YoutubeProgressService {
  YoutubeProgressService({
    required YoutubeSessionService session,
    HttpClient? client,
  }) : _session = session,
       _client = (client ?? HttpClient())
         ..connectionTimeout = const Duration(seconds: 8);

  final YoutubeSessionService _session;
  final HttpClient _client;

  static const _origin = 'https://www.youtube.com';
  static const _clientVersion = '2.20261130.01.00';

  /// The history is long and a card only needs the recent part: this many
  /// pages (a few dozen videos each) is enough to cover what a feed shows.
  static const maxPages = 3;

  /// Video id to the fraction watched (0..1], for the videos that have a bar.
  Future<Map<String, double>> fetch() async {
    final jar = await _session.read();
    if (jar == null) return const {};
    final auth = WebAuth.fromJar(jar);
    if (auth == null) return const {};
    final progress = <String, double>{};
    try {
      String? continuation;
      for (var page = 0; page < maxPages; page++) {
        final json = await _browse(
          auth,
          continuation == null
              ? {'browseId': 'FEhistory'}
              : {'continuation': continuation},
        );
        parseProgress(json)
            .forEach((id, value) => progress.putIfAbsent(id, () => value));
        continuation = continuationToken(json);
        if (continuation == null) break;
      }
    } on Object {
      // Keep whatever pages did arrive.
    }
    return progress;
  }

  Future<Object?> _browse(WebAuth auth, Map<String, Object?> target) async {
    final request = await _client.postUrl(
      Uri.parse('$_origin/youtubei/v1/browse?prettyPrint=false'),
    );
    request.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.cookieHeader, auth.cookieHeader)
      ..set(HttpHeaders.authorizationHeader, auth.authorization())
      ..set('Origin', _origin)
      ..set('X-Origin', _origin)
      ..set('X-Goog-AuthUser', '0')
      ..set('X-Youtube-Client-Name', '1')
      ..set('X-Youtube-Client-Version', _clientVersion)
      ..set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36',
      );
    request.write(
      jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB',
            'clientVersion': _clientVersion,
            'hl': 'en',
          },
        },
        ...target,
      }),
    );
    final response = await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw HttpException('HTTP ${response.statusCode}');
    }
    return jsonDecode(await response.transform(utf8.decoder).join());
  }

  /// Walks any browse answer for video items that carry a progress bar. Two
  /// shapes exist: the older `videoRenderer` with a resume-playback overlay and
  /// the newer `lockupViewModel` with a progress-bar view model. The first
  /// answer for an id wins.
  static Map<String, double> parseProgress(Object? json) {
    final found = <String, double>{};
    void walk(Object? node) {
      switch (node) {
        case final Map<String, Object?> map:
          final id = switch (map) {
            {'videoId': final String id} => id,
            {
              'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
              'contentId': final String id,
            } =>
              id,
            _ => null,
          };
          if (id != null && id.length == 11) {
            if (_percentIn(map) case final percent? when percent > 0) {
              found.putIfAbsent(id, () => (percent / 100).clamp(0.0, 1.0));
            }
          }
          map.values.forEach(walk);
        case final List<Object?> list:
          list.forEach(walk);
      }
    }

    walk(json);
    return found;
  }

  static double? _percentIn(Object? node) {
    switch (node) {
      case final Map<String, Object?> map:
        if (map['percentDurationWatched'] case final num percent) {
          return percent.toDouble();
        }
        if (map['thumbnailOverlayProgressBarViewModel'] case {
          'startPercent': final num percent,
        }) {
          return percent.toDouble();
        }
        for (final value in map.values) {
          if (_percentIn(value) case final found?) return found;
        }
      case final List<Object?> list:
        for (final value in list) {
          if (_percentIn(value) case final found?) return found;
        }
    }
    return null;
  }

  /// The token that asks for the next page, or null on the last one.
  static String? continuationToken(Object? node) {
    switch (node) {
      case final Map<String, Object?> map:
        if (map['continuationCommand'] case {'token': final String token}) {
          return token;
        }
        for (final value in map.values) {
          if (continuationToken(value) case final found?) return found;
        }
      case final List<Object?> list:
        for (final value in list) {
          if (continuationToken(value) case final found?) return found;
        }
    }
    return null;
  }
}

/// What the website sends to prove a session: the cookies for youtube.com and
/// a hash of the `SAPISID` cookie with the time and origin.
final class WebAuth {
  const WebAuth({required this.cookieHeader, required this.hashes});

  /// Cookie value per hash scheme, in the order yt-dlp sends them.
  final Map<String, String> hashes;
  final String cookieHeader;

  static const _schemes = {
    'SAPISIDHASH': 'SAPISID',
    'SAPISID1PHASH': '__Secure-1PAPISID',
    'SAPISID3PHASH': '__Secure-3PAPISID',
  };

  /// Null when the jar holds no `SAPISID` of any kind: not signed in.
  static WebAuth? fromJar(String netscape, {DateTime? now}) {
    final cookies = <String, String>{};
    final epoch = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    for (final line in netscape.split('\n')) {
      final fields = line.trimRight().split('\t');
      if (fields.length != 7) continue;
      final host = fields[0].replaceFirst('#HttpOnly_', '');
      if (!host.endsWith('youtube.com')) continue;
      final expires = int.tryParse(fields[4]) ?? 0;
      if (expires != 0 && expires < epoch) continue;
      cookies[fields[5]] = fields[6];
    }
    final hashes = {
      for (final MapEntry(:key, :value) in _schemes.entries)
        key: ?cookies[value],
    };
    if (hashes.isEmpty) return null;
    return WebAuth(
      cookieHeader: cookies.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; '),
      hashes: hashes,
    );
  }

  /// `SAPISIDHASH <time>_<sha1("<time> <cookie> <origin>")>`, once per scheme.
  String authorization({int? time}) {
    final seconds = time ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return hashes.entries
        .map((entry) {
          final digest = sha1.convert(
            utf8.encode(
              '$seconds ${entry.value} ${YoutubeProgressService._origin}',
            ),
          );
          return '${entry.key} ${seconds}_$digest';
        })
        .join(' ');
  }
}
