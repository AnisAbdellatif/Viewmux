import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kicksdk/io.dart' as sdk;

import '../../domain/models/channel_reward.dart';
import '../../domain/models/kick_channel_about.dart';
import '../../domain/models/kick_emote.dart';
import '../../domain/models/kick_follow.dart';
import '../../domain/models/kick_video.dart';
import '../../domain/models/media_ref.dart';
import '../../domain/models/media_track.dart';
import '../../domain/models/resolved_video.dart';
import '../../ui/kick/kick_data.dart';

/// Raised when a Kick channel cannot be played. The message is for the
/// viewer: "offline" is an answer, not a malfunction.
final class KickException implements Exception {
  const KickException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The channel exists and is not live. Not a failure: it has a page to show.
final class KickChannelOffline extends KickException {
  const KickChannelOffline(this.slug, String name) : super('$name is offline.');
  final String slug;
}

/// Resolves a Kick channel to its live stream through Kick's (unofficial) web
/// API — no yt-dlp involved.
///
/// Kick serves live video from AWS IVS as a plain HLS master playlist whose
/// variants each carry their own audio, so a resolved channel is a list of
/// muxed tracks and nothing to attach.
final class KickApiClient implements KickChannelSource {
  KickApiClient({HttpClient? client}) : _client = client ?? HttpClient() {
    // kicksdk's requests carry no User-Agent of their own.
    _client.userAgent = _userAgent;
  }

  final HttpClient _client;

  /// An honest app User-Agent, deliberately not a browser's. Kick sits behind
  /// Cloudflare, which compares the claimed browser against the TLS
  /// fingerprint: a non-browser client claiming to be Chrome gets a 403, one
  /// that says what it is gets through.
  static const _userAgent = 'Viewmux/1.0';

  static const _timeout = Duration(seconds: 15);

  @override
  Future<KickChannelStatus> channelStatus(String slug) async {
    final channel = await _channel(slug.toLowerCase());
    return KickChannelStatus.fromChannel(
      slug,
      channel,
      thumbnailUrl: switch (channel['id']) {
        // The address the channel answer carries is refused to a plain
        // client; kicksdk knows the one kick.com's own cards use.
        final int id => sdk.Website.thumbnailUrl(id, height: 360),
        _ => null,
      },
    );
  }

  @override
  Future<List<KickChannelStatus>> searchChannels(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 3) return const [];
    final req = sdk.Website.searchRequest(trimmed);
    return _guard(() async {
      final request = await _client
          .openUrl(req.method, req.url)
          .timeout(_timeout);
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      for (final (name, value) in req.headers) {
        request.headers.set(name, value);
      }
      final response = await request.close().timeout(_timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      return [
        for (final c in sdk.Website.parseSearch(response.statusCode, body))
          if (c['is_banned'] != true && c['slug'] is String)
            KickChannelStatus.fromSearch(c),
      ];
    }, notFound: 'No Kick channels found.');
  }

  Future<ResolvedVideo> resolve(String slug) async {
    final channel = await _channel(slug);
    final name = channel['username'] as String? ?? slug;
    final playbackUrl = channel['playback_url'] as String?;
    if (channel['live'] != true || playbackUrl == null) {
      throw KickChannelOffline(slug, name);
    }

    // The player is handed one variant's own playlist, never the master:
    // FFmpeg's HLS demuxer downloads the segments of every variant in a
    // master playlist it is given.
    final variants = sdk.Website.parseHlsMaster(
      playbackUrl,
      await _getText(Uri.parse(playbackUrl)),
    );
    if (variants.isEmpty) {
      throw const KickException('Kick returned no playable stream variants.');
    }

    return ResolvedVideo(
      id: slug,
      site: MediaSite.kick,
      kind: MediaKind.channel,
      title: switch (channel['session_title']) {
        final String title when title.trim().isNotEmpty => title.trim(),
        _ => '$name on Kick',
      },
      uploader: name,
      bio: channel['bio'] as String?,
      avatarUrl: channel['profile_pic'] as String?,
      isLive: true,
      videoTracks: _tracks(variants),
      resolvedAt: DateTime.now(),
    );
  }

  static List<VideoTrack> _tracks(List<Map<String, dynamic>> variants) => [
    for (final v in variants)
      VideoTrack(
        formatId: v['id'] as String,
        url: Uri.parse(v['url'] as String),
        codec: v['codec'] as String? ?? 'unknown',
        height: v['height'] as int?,
        fps: v['fps'] as int?,
        bitrateKbps: switch (v['bandwidth']) {
          final int b => b / 1000,
          _ => null,
        },
        // Every variant is muxed: audio rides along in the same segments.
        hasAudio: true,
        isAdaptive: true,
      ),
  ];

  @override
  Future<List<KickVideo>> channelVideos(String slug) async {
    final lower = slug.toLowerCase();
    final meta = await _channelMetaFor(lower);
    final list = await _guard(
      () => sdk.fetchChannelVideos(lower, channelId: meta.id, http: _client),
      notFound: 'There is no Kick channel by that name.',
    );
    return [
      for (final v in list)
        ?KickVideo.fromJson(Map<String, Object?>.from(v), channel: lower),
    ];
  }

  /// A past broadcast, as the player opens it: the recording's own variants,
  /// muxed like a live stream's, but a video — seekable, with an end.
  Future<ResolvedVideo> resolveVideo(String uuid, {String? channel}) async {
    final slug = channel?.trim().toLowerCase();
    if (slug == null || slug.isEmpty) {
      throw const KickException(
        'Kick video links must include the channel name.',
      );
    }
    final meta = await _channelMetaFor(slug);
    final raw = await _guard(
      () => sdk.fetchVideo(meta.id, uuid, http: _client),
      notFound: 'That Kick video does not exist or was removed.',
    );
    final video = KickVideo.fromJson(
      Map<String, Object?>.from(raw),
      channel: slug,
    );
    final source = video?.source;
    if (video == null || source == null) {
      throw const KickException('That Kick video cannot be played.');
    }
    final variants = sdk.Website.parseHlsMaster(
      source.toString(),
      await _getText(source),
    );
    if (variants.isEmpty) {
      throw const KickException(
        'Kick returned no playable variants for that video.',
      );
    }
    return ResolvedVideo(
      id: video.uuid,
      site: MediaSite.kick,
      kind: MediaKind.video,
      title: video.title,
      uploader: video.channelName ?? meta.name ?? video.channel ?? slug,
      channelId: video.channel ?? slug,
      avatarUrl: video.avatarUrl ?? meta.avatarUrl,
      bio: meta.bio,
      duration: video.duration,
      videoTracks: _tracks(variants),
      resolvedAt: DateTime.now(),
    );
  }

  /// The live channels kick.com's sidebar recommends: personal with a session,
  /// the featured list without one. A session Kick refuses falls back to the
  /// featured list rather than an empty sidebar.
  Future<List<KickChannelStatus>> recommended({String? sessionToken}) async {
    Future<List<Map<String, Object?>>> fetch(String? session) async => [
      for (final c in await sdk.fetchRecommended(
        session: session == null ? null : _decoded(session),
        http: _client,
      ))
        Map<String, Object?>.from(c),
    ];
    try {
      List<Map<String, Object?>> cards;
      try {
        cards = await fetch(sessionToken);
      } on sdk.KickException catch (e) {
        if (sessionToken == null || (e.status != 401 && e.status != 403)) {
          rethrow;
        }
        cards = await fetch(null);
      }
      return [for (final c in cards) ?KickChannelStatus.fromRecommended(c)];
    } on sdk.KickException catch (e) {
      throw _failure(e);
    } on SocketException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on TimeoutException {
      throw const KickException('Kick did not answer in time.');
    }
  }

  /// The channel page's About section: bio, followers, socials and cards.
  /// The cards are their own request and optional: failing to read them costs
  /// the cards, not the rest.
  @override
  Future<KickChannelAbout> channelAbout(String slug) async {
    final lower = slug.toLowerCase();
    final links = sdk
        .fetchChannelLinks(lower, http: _client)
        .then((l) => [for (final c in l) Map<String, Object?>.from(c)])
        .catchError((Object _) => <Map<String, Object?>>[]);
    return KickChannelAbout.fromJson(await _channel(lower), await links);
  }

  /// Emote sets usable in [slug]'s chat: the channel's own, Kick's global set
  /// and its emoji. Unauthenticated, like the rest of the reads here.
  Future<List<KickEmoteSet>> emoteSets(String slug) async {
    try {
      final sets = await sdk.fetchEmotes(slug.toLowerCase(), http: _client);
      return [for (final set in sets) ?KickEmoteSet.tryParse(set)];
    } on sdk.KickException catch (e) {
      throw _failure(e);
    }
  }

  final _chatroomIds = <String, int>{};

  /// Posts [content] to [slug]'s chat as the account behind [sessionToken].
  ///
  /// Cookie-based and unofficial: this is the call kick.com's own chat box
  /// makes, so it can change without notice. It is the only place that knows
  /// how a message is sent — swap it for Kick's OAuth chat API
  /// (`POST /public/v1/chat`) here and nothing above it changes. The message
  /// is not echoed back: it arrives through the chat feed like anyone's.
  Future<void> sendChatMessage(
    String slug,
    String content, {
    required String sessionToken,
  }) async {
    final lower = slug.toLowerCase();
    final room = _chatroomIds[lower] ??= await _chatroomId(lower);
    try {
      await sdk.sendChatMessage(
        _decoded(sessionToken),
        room,
        content,
        http: _client,
      );
    } on sdk.KickException catch (e) {
      throw switch (e.status) {
        401 || 419 => const KickException(
          'Kick did not accept your session. Sign in again in Settings.',
        ),
        429 => const KickException('Slow down — Kick is rate limiting you.'),
        _ => _failure(e),
      };
    } on SocketException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on HttpException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on TimeoutException {
      throw const KickException('Kick did not answer in time.');
    }
  }

  /// [slug]'s channel-points rewards, enabled or not. Unauthenticated.
  Future<List<ChannelReward>> rewards(String slug) async {
    final lower = slug.toLowerCase();
    try {
      final list = await sdk.fetchRewards(lower, http: _client);
      return [for (final r in list) ?ChannelReward.fromJson(r)];
    } on sdk.KickException catch (e) {
      throw _failure(e);
    } on SocketException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on HttpException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on TimeoutException {
      throw const KickException('Kick did not answer in time.');
    }
  }

  /// The balance of the account behind [sessionToken] on [slug].
  Future<int> pointsBalance(String slug, {required String sessionToken}) async {
    final lower = slug.toLowerCase();
    try {
      return await sdk.fetchPoints(
        _decoded(sessionToken),
        lower,
        http: _client,
      );
    } on sdk.KickException catch (e) {
      throw _acting(e);
    } on SocketException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on HttpException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on TimeoutException {
      throw const KickException('Kick did not answer in time.');
    }
  }

  /// Spends points on [rewardId] as the account behind [sessionToken].
  Future<void> redeemReward(
    String slug,
    String rewardId, {
    required String sessionToken,
    required String transactionId,
    String? message,
  }) async {
    final lower = slug.toLowerCase();
    try {
      await sdk.redeemReward(
        _decoded(sessionToken),
        lower,
        rewardId,
        transactionId,
        message: message,
        http: _client,
      );
    } on sdk.KickException catch (e) {
      throw _acting(e);
    } on SocketException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on HttpException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on TimeoutException {
      throw const KickException('Kick did not answer in time.');
    }
  }

  Future<int> _chatroomId(String slug) async {
    final channel = await _channel(slug);
    if (channel['chatroom_id'] case final int id) return id;
    throw const KickException('That channel has no chat room.');
  }

  final _channelMeta =
      <String, ({int id, String? name, String? avatarUrl, String? bio})>{};

  Future<({int id, String? name, String? avatarUrl, String? bio})>
  _channelMetaFor(String slug) async {
    final lower = slug.toLowerCase();
    if (_channelMeta[lower] case final cached?) return cached;
    await _channel(lower);
    if (_channelMeta[lower] case final cached?) return cached;
    throw const KickException('There is no Kick channel by that name.');
  }

  Future<Map<String, Object?>> _channel(String slug) async {
    final lower = slug.toLowerCase();
    final channel = await _guard(
      () => sdk.fetchChannel(lower, http: _client),
      notFound: 'There is no Kick channel by that name.',
    );
    if (channel['id'] case final int id) {
      _channelMeta[lower] = (
        id: id,
        name: channel['username'] as String?,
        avatarUrl: channel['profile_pic'] as String?,
        bio: channel['bio'] as String?,
      );
    }
    return channel;
  }

  /// kicksdk errors in the viewer's words, as [_channel] translates them.
  Future<T> _guard<T>(
    Future<T> Function() call, {
    required String notFound,
  }) async {
    try {
      return await call();
    } on sdk.KickException catch (e) {
      throw e.status == 404 ? KickException(notFound) : _failure(e);
    } on SocketException catch (e) {
      throw KickException('Could not reach Kick: ${e.message}');
    } on TimeoutException {
      throw const KickException('Kick did not answer in time.');
    }
  }

  /// kicksdk's message already leads with Kick's own reason (slow mode,
  /// followers-only, banned...) when the body had one.
  static KickException _failure(sdk.KickException e) => KickException(
    e.message
            .replaceFirst(RegExp(r'^Kick answered \d+:?\s*'), '')
            .trim()
            .isEmpty
        ? 'Kick returned HTTP ${e.status}.'
        : e.message.replaceFirst(RegExp(r'^Kick answered \d+:?\s*'), ''),
  );

  static KickException _acting(sdk.KickException e) => switch (e.status) {
    401 || 419 => const KickException(
      'Kick did not accept your session. Sign in again in Settings.',
    ),
    400 => switch (e.message
        .replaceFirst(RegExp(r'^Kick answered \d+:?\s*'), '')
        .trim()) {
      '' => const KickException(
        'Kick would not redeem that: not enough points, or the reward is unavailable.',
      ),
      _ => _failure(e),
    },
    429 => const KickException('Slow down — Kick is rate limiting you.'),
    _ => _failure(e),
  };

  /// The cookie is URL-encoded as the browser stores it; the Authorization
  /// header wants it plain.
  static String _decoded(String token) {
    try {
      return Uri.decodeComponent(token);
    } on ArgumentError {
      return token;
    }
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
