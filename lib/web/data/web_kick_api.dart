import 'dart:async';
import 'dart:js_interop';

import 'package:kicksdk/kicksdk.dart' as sdk;
import 'package:web/web.dart' as web;

import '../../domain/models/channel_reward.dart';
import '../../domain/models/kick_channel_about.dart';
import '../../domain/models/kick_emote.dart';
import '../../domain/models/kick_follow.dart';
import '../../domain/models/kick_video.dart';
import '../../ui/kick/kick_data.dart';
import '../config.dart';

/// Raised for anything the viewer should be told in words ("offline", "no such
/// channel"). Browser twin of the desktop `KickException`.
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

/// Kick's unofficial web API, driven by `kicksdk` (WASM) over browser `fetch`
/// (kick.com sends permissive CORS for these GETs). Read-only; nothing here
/// needs a session.
final class WebKickApi implements KickChannelSource {
  static const _timeout = Duration(seconds: 15);

  @override
  Future<KickChannelStatus> channelStatus(String slug) async {
    final c = await _channel(slug.toLowerCase());
    return KickChannelStatus.fromChannel(
      slug,
      c,
      // The address the channel answer carries is refused to a plain client;
      // kicksdk knows the one kick.com's own cards use.
      thumbnailUrl: switch (c['id']) {
        final int id => sdk.Website.thumbnailUrl(id, height: 360),
        _ => null,
      },
    );
  }

  @override
  Future<List<KickChannelStatus>> searchChannels(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 3) return const [];
    final list = await _send(
      sdk.Website.searchRequest(trimmed),
      sdk.Website.parseSearch,
      notFound: 'No Kick channels found.',
    );
    return [
      for (final c in list)
        if (c['is_banned'] != true && c['slug'] is String)
          KickChannelStatus.fromSearch(c),
    ];
  }

  /// Throws [WebKickOffline] when the channel is offline, [WebKickException]
  /// when unknown.
  Future<WebKickStream> resolve(String slug) async {
    final c = await _channel(slug.toLowerCase());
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
    final meta = await _channelMetaFor(lower);
    final list = await _send(
      sdk.Website.channelVideosRequest(meta.id),
      sdk.Website.parseChannelVideos,
      notFound: 'There is no Kick channel by that name.',
    );
    return [for (final v in list) ?KickVideo.fromJson(v, channel: lower)];
  }

  /// Throws [WebKickException] when the video is unknown or unplayable.
  Future<WebKickStream> resolveVideo(String channel, String uuid) async {
    final lower = channel.toLowerCase();
    final meta = await _channelMetaFor(lower);
    final raw = await _send(
      sdk.Website.videoRequest(meta.id, uuid),
      sdk.Website.parseVideo,
      notFound: 'That Kick video does not exist or was removed.',
    );
    final video = KickVideo.fromJson(raw, channel: lower);
    final source = video?.source;
    if (video == null || source == null) {
      throw const WebKickException('That Kick video cannot be played.');
    }
    return WebKickStream(
      slug: video.channel ?? lower,
      name: video.channelName ?? meta.name ?? lower,
      title: video.title,
      playbackUrl: source,
      bio: meta.bio,
      avatarUrl: video.avatarUrl ?? meta.avatarUrl,
      isVod: true,
    );
  }

  /// kick.com's featured live channels (`web.kick.com/api/v1/livestreams/featured`).
  Future<List<KickChannelStatus>> featured({String language = 'en'}) async {
    final cards = await _send(
      sdk.Website.featuredRequest(language: language),
      sdk.Website.parseFeatured,
    );
    return [for (final c in cards) ?KickChannelStatus.fromRecommended(c)];
  }

  @override
  Future<KickChannelAbout> channelAbout(String slug) async {
    final lower = slug.toLowerCase();
    // The cards are optional: failing to read them costs the cards only.
    final links = _send(
      sdk.Website.channelLinksRequest(lower),
      sdk.Website.parseChannelLinks,
    ).catchError((Object _) => <sdk.Json>[]);
    return KickChannelAbout.fromJson(await _channel(lower), await links);
  }

  Future<List<KickEmoteSet>> emoteSets(String slug) async {
    final sets = await _send(
      sdk.Website.emotesRequest(slug.toLowerCase()),
      sdk.Website.parseEmotes,
    );
    return [for (final set in sets) ?KickEmoteSet.tryParse(set)];
  }

  /// [slug]'s channel-points rewards, enabled or not.
  Future<List<ChannelReward>> rewards(String slug) async {
    final list = await _send(
      sdk.Website.rewardsRequest(slug.toLowerCase()),
      sdk.Website.parseRewards,
    );
    return [for (final r in list) ?ChannelReward.fromJson(r)];
  }

  final _channelMeta =
      <String, ({int id, String? name, String? avatarUrl, String? bio})>{};

  Future<({int id, String? name, String? avatarUrl, String? bio})>
  _channelMetaFor(String slug) async {
    final lower = slug.toLowerCase();
    if (_channelMeta[lower] case final cached?) return cached;
    await _channel(lower);
    if (_channelMeta[lower] case final cached?) return cached;
    throw const WebKickException('There is no Kick channel by that name.');
  }

  Future<sdk.Json> _channel(String slug) async {
    final lower = slug.toLowerCase();
    final channel = await _send(
      sdk.Website.channelRequest(lower),
      sdk.Website.parseChannel,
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

  Future<T> _send<T>(
    sdk.KickRequest req,
    T Function(int status, String body) parse, {
    String? notFound,
  }) async {
    try {
      final headers = {for (final (k, v) in req.headers) k: v};
      final init = web.RequestInit(method: req.method, credentials: 'omit');
      if (headers.isNotEmpty) {
        init.headers = headers.jsify()! as web.HeadersInit;
      }
      if (req.body case final body?) {
        init.body = body.toJS;
      }
      final response = await web.window
          .fetch(req.url.toString().toJS, init)
          .toDart
          .timeout(_timeout);
      final body = (await response.text().toDart.timeout(_timeout)).toDart;
      return parse(response.status, body);
    } on sdk.KickException catch (e) {
      throw switch (e.status) {
        404 when notFound != null => WebKickException(notFound, status: 404),
        403 => const WebKickException(
          'Kick refused the request (HTTP 403). Try again in a moment.',
          status: 403,
        ),
        _ => WebKickException(
          e.message
                  .replaceFirst(RegExp(r'^Kick answered \d+:?\s*'), '')
                  .trim()
                  .isEmpty
              ? 'Kick returned HTTP ${e.status}.'
              : e.message.replaceFirst(RegExp(r'^Kick answered \d+:?\s*'), ''),
          status: e.status,
        ),
      };
    } on TimeoutException {
      throw const WebKickException('Kick did not answer in time.');
    } on WebKickException {
      rethrow;
    } catch (_) {
      // fetch rejects with a TypeError on network failure or blocked CORS.
      throw const WebKickException('Could not reach Kick.');
    }
  }
}
