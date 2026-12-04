import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../domain/models/channel_reward.dart';
import '../../domain/models/kick_channel_about.dart';
import '../../domain/models/kick_emote.dart';
import '../../domain/models/kick_follow.dart';
import '../../domain/models/kick_video.dart';
import '../../ui/kick/kick_data.dart';
import '../config.dart';

/// Raised for anything the viewer should be told in words ("offline", "no such
/// channel"). Browser twin of the desktop `KickException`, which cannot be
/// imported here because its file pulls in kicksdk (dart:ffi / dart:io).
final class WebKickException implements Exception {
  const WebKickException(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// The channel exists and is not live: it has a page to show.
final class WebKickOffline extends WebKickException {
  const WebKickOffline(String name) : super('$name is offline.');
}

/// What the player needs for one live channel.
final class WebKickStream {
  const WebKickStream({
    required this.slug,
    required this.name,
    required this.title,
    required this.playbackUrl,
    this.bio,
    this.avatarUrl,
    this.isVod = false,
  });
  final String slug;
  final String name;
  final String title;

  /// The IVS *master* playlist. A live one carries a token and comes through
  /// server/; a VOD's is unsigned and open to any origin, so it is Kick's own
  /// URL.
  final Uri playbackUrl;
  final String? bio;
  final String? avatarUrl;

  /// A past broadcast: seekable, with an end, nothing to catch up to.
  final bool isVod;
}

/// Kick's unofficial web API, called straight from the browser: kick.com sends
/// permissive CORS for these GETs (verified with curl, any Origin is
/// reflected). Read-only; nothing here needs a session.
final class WebKickApi implements KickChannelSource {
  static const _timeout = Duration(seconds: 15);

  @override
  Future<KickChannelStatus> channelStatus(String slug) async {
    final raw = await _channel(slug.toLowerCase());
    final c = _flatten(raw);
    return KickChannelStatus.fromChannel(
      slug,
      c,
      // The address the channel answer carries is refused to a plain client;
      // this is the one kick.com's own cards use.
      thumbnailUrl: switch (c['id']) {
        final int id => _thumbnail(id, 360),
        _ => null,
      },
    );
  }

  @override
  Future<List<KickChannelStatus>> searchChannels(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 3) return const [];
    final json = await _getJson(
      'https://kick.com/api/search?searched_word=${Uri.encodeQueryComponent(trimmed)}',
      notFound: 'No Kick channels found.',
    );
    if (json is! Map || json['channels'] is! List) return const [];
    return [
      for (final item in json['channels'] as List)
        if (item is Map<String, Object?> &&
            item['is_banned'] != true &&
            item['slug'] is String &&
            (item['slug'] as String).isNotEmpty)
          KickChannelStatus(
            slug: (item['slug'] as String).toLowerCase(),
            name: item['user'] is Map
                ? (item['user'] as Map)['username'] as String?
                : null,
            avatarUrl: item['user'] is Map
                ? (item['user'] as Map)['profile_pic'] as String?
                : null,
            verified: item['verified'] == true || item['verified'] is Map,
            live: item['isLive'] == true ? const KickLiveSession() : null,
          ),
    ];
  }

  /// Throws [WebKickOffline] when the channel is offline, [WebKickException]
  /// when unknown.
  Future<WebKickStream> resolve(String slug) async {
    final c = _flatten(await _channel(slug.toLowerCase()));
    final name = c['username'] as String? ?? slug;
    final playbackUrl = c['playback_url'] as String?;
    if (c['live'] != true || playbackUrl == null) {
      throw WebKickOffline(name);
    }
    final title = (c['session_title'] as String?)?.trim();
    return WebKickStream(
      slug: slug,
      name: name,
      title: title == null || title.isEmpty ? '$name on Kick' : title,
      // Kick's master playlist refuses CORS from our origin, so it goes through
      // server/ (variants and segments still come straight from Kick).
      // Resolved against the page: with an empty HLS_BASE (same origin) this is
      // a relative path, which the IVS player would resolve against its own
      // worker directory instead of the site.
      playbackUrl: Uri.parse(web.window.location.href)
          .resolve('$hlsBase/hls/${slug.toLowerCase()}.m3u8'),
      bio: c['bio'] as String?,
      avatarUrl: c['profile_pic'] as String?,
    );
  }

  @override
  Future<List<KickVideo>> channelVideos(String slug) async {
    final lower = slug.toLowerCase();
    final json = await _getJson(
      'https://kick.com/api/v2/channels/${Uri.encodeComponent(lower)}/videos',
      notFound: 'There is no Kick channel by that name.',
    );
    return [
      if (json is List)
        for (final v in json)
          if (v is Map<String, Object?>)
            ?KickVideo.fromJson(_flattenVideo(v), channel: lower),
    ];
  }

  @override
  Future<String?> videoThumbnail(String uuid) async {
    final json = await _getJson(
      'https://kick.com/api/v1/video/${Uri.encodeComponent(uuid)}',
    );
    return json is Map<String, Object?>
        ? KickVideo.fromJson(_flattenVideo(json))?.thumbnailUrl
        : null;
  }

  /// Throws [WebKickException] when the video is unknown or unplayable.
  Future<WebKickStream> resolveVideo(String uuid) async {
    final json = await _getJson(
      'https://kick.com/api/v1/video/${Uri.encodeComponent(uuid)}',
      notFound: 'That Kick video does not exist or was removed.',
    );
    if (json is! Map<String, Object?>) {
      throw const WebKickException('Kick returned something unexpected.');
    }
    final video = KickVideo.fromJson(_flattenVideo(json));
    final source = video?.source;
    if (video == null || source == null || video.channel == null) {
      throw const WebKickException('That Kick video cannot be played.');
    }
    final ls = json['livestream'];
    final user =
        ls is Map &&
            ls['channel'] is Map &&
            (ls['channel'] as Map)['user'] is Map
        ? (ls['channel'] as Map)['user'] as Map
        : const {};
    return WebKickStream(
      slug: video.channel!,
      name: video.channelName ?? video.channel!,
      title: video.title,
      playbackUrl: source,
      bio: user['bio'] as String?,
      avatarUrl: video.avatarUrl,
      isVod: true,
    );
  }

  /// A past broadcast in kicksdk's `ChannelVideo` shape, from either answer:
  /// a list item carries the stream at the top level and the video under
  /// `video`; the single answer the other way round.
  static Map<String, Object?> _flattenVideo(Map<String, Object?> v) {
    final nested = v['video'];
    final single = nested is! Map;
    final ls = single
        ? (v['livestream'] is Map ? v['livestream'] as Map : const {})
        : v;
    final channel = ls['channel'] is Map ? ls['channel'] as Map : const {};
    final user = channel['user'] is Map ? channel['user'] as Map : const {};
    final cat = _first(ls['categories']);
    return {
      'uuid': single ? v['uuid'] : nested['uuid'],
      'title': ls['session_title'],
      'source': v['source'],
      'started_at': ls['start_time'],
      'duration_ms': ls['duration'],
      'views': v['views'] ?? (single ? null : nested['views']),
      'category': cat is Map ? cat['name'] : null,
      'thumbnail_url': single ? ls['thumbnail'] : null,
      'language': ls['language'],
      'channel_slug': channel['slug'],
      'channel_name': user['username'],
      'profile_picture': user['profilepic'] ?? user['profile_pic'],
    };
  }

  /// kick.com's featured live channels. The same list kicksdk reads
  /// (`web.kick.com/api/v1/livestreams/featured`), with the older
  /// `kick.com/stream/featured-livestreams/<lang>` as a fallback.
  Future<List<KickChannelStatus>> featured({String language = 'en'}) async {
    final lang = Uri.encodeQueryComponent(language);
    Object? json;
    try {
      json = await _getJson(
        'https://web.kick.com/api/v1/livestreams/featured?language=$lang',
      );
    } on WebKickException {
      json = await _getJson(
        'https://kick.com/stream/featured-livestreams/$lang',
      );
    }
    final data = json is Map ? json['data'] : null;
    final list = switch (data) {
      final List l => l,
      {'livestreams': final List l} => l,
      _ => const [],
    };
    return [
      for (final s in list)
        if (s is Map<String, Object?>) ?_featuredCard(s),
    ];
  }

  @override
  Future<KickChannelAbout> channelAbout(String slug) async {
    final lower = slug.toLowerCase();
    // The cards are optional: failing to read them costs the cards only.
    final links = _getJson('https://kick.com/api/v2/channels/$lower/links')
        .then(
          (j) => <Map<String, Object?>>[
            for (final l in j as List)
              if (l is Map<String, Object?>)
                {
                  'title': _nonEmpty(l['title']),
                  'description': _nonEmpty(l['description']),
                  'link': _nonEmpty(l['link']),
                  'image_url': switch (l['image']) {
                    {'url': final Object? u} => _nonEmpty(u),
                    _ => null,
                  },
                },
          ],
        )
        .catchError((Object _) => <Map<String, Object?>>[]);
    return KickChannelAbout.fromJson(
      _flatten(await _channel(lower)),
      await links,
    );
  }

  Future<List<KickEmoteSet>> emoteSets(String slug) async {
    final json = await _getJson(
      'https://kick.com/emotes/${Uri.encodeComponent(slug.toLowerCase())}',
    );
    return [
      if (json is List)
        for (final set in json) ?KickEmoteSet.tryParse(set),
    ];
  }

  /// [slug]'s channel-points rewards, enabled or not. kick.com answers CORS
  /// for this GET as for the channel (checked 2026-11-30).
  Future<List<ChannelReward>> rewards(String slug) async {
    final lower = slug.toLowerCase();
    final json = await _getJson(
      'https://kick.com/api/v2/channels/${Uri.encodeComponent(lower)}/rewards',
    );
    final data = json is Map ? json['data'] : null;
    if (data is! List) return const [];
    return [
      for (final r in data)
        if (r is Map) ?ChannelReward.fromJson(r.cast<String, Object?>()),
    ];
  }

  Future<Map<String, Object?>> _channel(String slug) async {
    final json = await _getJson(
      'https://kick.com/api/v2/channels/${Uri.encodeComponent(slug)}',
      notFound: 'There is no Kick channel by that name.',
    );
    if (json is! Map<String, Object?>) {
      throw const WebKickException('Kick returned something unexpected.');
    }
    return json;
  }

  /// Kick's raw channel JSON in the flat shape the shared models read (what
  /// kicksdk's `parseChannel` hands the desktop build).
  static Map<String, Object?> _flatten(Map<String, Object?> v) {
    final user = v['user'] is Map ? v['user'] as Map : const {};
    final ls = v['livestream'];
    final live = ls is Map ? ls : null;
    final cat =
        live?['categories'] is List && (live!['categories'] as List).isNotEmpty
        ? (live['categories'] as List).first
        : null;
    final pb = v['playback_url'];
    return {
      'id': v['id'],
      'followers_count': v['followers_count'],
      'live': live != null,
      'viewer_count': live?['viewer_count'],
      'session_title': live?['session_title'],
      'username': user['username'],
      'profile_pic': user['profile_pic'],
      'bio': user['bio'],
      'playback_url': pb is String && pb.isNotEmpty ? pb : null,
      'verified': v['verified'] == true || v['verified'] is Map,
      'thumbnail_url': live?['thumbnail'] is Map
          ? (live!['thumbnail'] as Map)['url']
          : null,
      'category': cat is Map ? cat['name'] : null,
      'category_tags': cat is Map && cat['tags'] is List ? cat['tags'] : null,
      'started_at': live?['start_time'],
      'language': live?['language'],
      for (final n in const [
        'instagram',
        'twitter',
        'youtube',
        'discord',
        'tiktok',
        'facebook',
      ])
        // Kick sends an unset link as "" (older recordings: {}): both mean none.
        n: user[n] is String ? user[n] : null,
    };
  }

  static KickChannelStatus? _featuredCard(Map<String, Object?> s) {
    final c = s['channel'];
    if (c is! Map || c['slug'] is! String) return null;
    // Kick sends a count even for a stream whose owner hides it.
    final hidden = s['show_view_count'] == false;
    return KickChannelStatus.fromRecommended({
      'slug': c['slug'],
      'username': c['username'],
      'profile_picture': c['profile_pic'],
      'live': true,
      'viewers': hidden ? null : (s['viewer_count'] as num?)?.toInt(),
      'title': s['title'] ?? s['session_title'],
      'category': switch (s['category'] ?? _first(s['categories'])) {
        {'name': final String n} => n,
        _ => null,
      },
      'thumbnail': switch (s['thumbnail']) {
        {'src': final String u} => u,
        {'url': final String u} => u,
        final String u => u,
        _ => null,
      },
    });
  }

  static Object? _first(Object? l) =>
      l is List && l.isNotEmpty ? l.first : null;

  static String? _nonEmpty(Object? v) => v is String && v.isNotEmpty ? v : null;

  static String _thumbnail(int id, int height) =>
      'https://web.kick.com/api/v1/channels/$id/thumbnail.jpeg?height=$height';

  /// GET [url] with the browser's own `fetch`: no credentials, no custom
  /// headers (a browser forbids the User-Agent, and Kick wants none).
  Future<Object?> _getJson(String url, {String? notFound}) async {
    try {
      final init = web.RequestInit(
        method: 'GET',
        credentials: 'omit',
        headers: {'Accept': 'application/json'}.jsify()! as web.HeadersInit,
      );
      final response = await web.window
          .fetch(url.toJS, init)
          .toDart
          .timeout(_timeout);
      final body = (await response.text().toDart.timeout(_timeout)).toDart;
      return switch (response.status) {
        200 => jsonDecode(body),
        404 when notFound != null => throw WebKickException(notFound),
        403 => throw const WebKickException(
          'Kick refused the request (HTTP 403). Try again in a moment.',
        ),
        final code => throw WebKickException('Kick returned HTTP $code.'),
      };
    } on TimeoutException {
      throw const WebKickException('Kick did not answer in time.');
    } on WebKickException {
      rethrow;
    } on FormatException {
      throw const WebKickException('Kick returned something unexpected.');
    } catch (_) {
      // fetch rejects with a TypeError on network failure or blocked CORS.
      throw const WebKickException('Could not reach Kick.');
    }
  }
}
