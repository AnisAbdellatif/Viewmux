/// Kick channels the viewer follows, and what Kick last said about each.
///
/// Follows are local: a list in preferences, never an account. Kick's public
/// API has no follows scope, and the endpoint its own site uses wants the
/// full session cookie, so there is nothing a viewer could safely sign in to.
library;

import 'dart:convert';

import 'media_ref.dart';

typedef _Json = Map<String, Object?>;

/// One followed channel, as stored.
///
/// The name and picture are the last ones Kick reported, kept so the list
/// can be drawn before the network answers — and drawn at all when it does
/// not. Nothing here is secret, which is what lets it sit in preferences.
final class KickFollow {
  KickFollow({required String slug, this.name, this.avatarUrl})
    : slug = slug.toLowerCase();

  /// Lower-cased, the way Kick's API and `KickLink` spell it, so the same
  /// channel reached by two spellings is one follow rather than two.
  final String slug;

  final String? name;
  final String? avatarUrl;

  /// What to call it: Kick's display name when one is known, the slug when
  /// not.
  String get label => switch (name) {
    final known? when known.trim().isNotEmpty => known,
    _ => slug,
  };

  MediaRef get ref => MediaRef.kick(slug);

  /// Null for anything that is not a follow — a hand-edited or truncated
  /// preferences file costs that one entry, not the whole list.
  static KickFollow? fromJson(Object? json) {
    if (json is! _Json) return null;
    final slug = json['slug'];
    if (slug is! String || slug.trim().isEmpty) return null;
    return KickFollow(
      slug: slug.trim(),
      name: json['name'] is String ? json['name']! as String : null,
      avatarUrl: json['avatar'] is String ? json['avatar']! as String : null,
    );
  }

  Map<String, Object?> toJson() => {
    'slug': slug,
    'name': ?name,
    'avatar': ?avatarUrl,
  };

  /// The stored list, in the order it was written. Garbage reads as empty,
  /// and a slug that appears twice keeps its first place.
  static List<KickFollow> decodeList(String? stored) {
    if (stored == null || stored.isEmpty) return const [];
    final Object? json;
    try {
      json = jsonDecode(stored);
    } on FormatException {
      return const [];
    }
    if (json is! List) return const [];
    final seen = <String>{};
    return List.unmodifiable([
      for (final item in json)
        if (fromJson(item) case final follow? when seen.add(follow.slug))
          follow,
    ]);
  }

  static String encodeList(List<KickFollow> follows) =>
      jsonEncode([for (final follow in follows) follow.toJson()]);

  KickFollow withDetails({String? name, String? avatarUrl}) => KickFollow(
    slug: slug,
    name: name ?? this.name,
    avatarUrl: avatarUrl ?? this.avatarUrl,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickFollow &&
          slug == other.slug &&
          name == other.name &&
          avatarUrl == other.avatarUrl;

  @override
  int get hashCode => Object.hash(slug, name, avatarUrl);

  @override
  String toString() => 'KickFollow($slug)';
}

/// What `/api/v2/channels/<slug>` says about a channel right now.
final class KickChannelStatus {
  const KickChannelStatus({
    required this.slug,
    this.name,
    this.avatarUrl,
    this.live,
  });

  /// Parsed from the channel endpoint's answer. Only `livestream` decides
  /// liveness: it is null while the channel is offline. Every field inside it
  /// is optional here, because a missing viewer count should cost that line
  /// of the card, not the channel's place in the list.
  factory KickChannelStatus.fromChannelJson(
    String slug,
    Map<String, Object?> json,
  ) {
    final user = json['user'];
    final livestream = json['livestream'];
    return KickChannelStatus(
      slug: slug.toLowerCase(),
      name: user is _Json ? _stringOrNull(user['username']) : null,
      avatarUrl: user is _Json ? _stringOrNull(user['profile_pic']) : null,
      live: livestream is _Json && livestream['is_live'] != false
          ? KickLiveSession.fromJson(livestream)
          : null,
    );
  }

  final String slug;
  final String? name;
  final String? avatarUrl;

  /// The broadcast in progress, or null while the channel is offline.
  final KickLiveSession? live;

  bool get isLive => live != null;
}

/// A broadcast in progress, as the channel endpoint's `livestream` reports it.
final class KickLiveSession {
  const KickLiveSession({
    this.title,
    this.viewerCount,
    this.thumbnailUrl,
    this.category,
    this.startedAt,
  });

  /// Field names checked against a recorded `/api/v2/channels/<slug>` answer:
  /// `session_title`, `viewer_count`, `thumbnail.url`, `categories[].name`
  /// and `start_time`.
  factory KickLiveSession.fromJson(Map<String, Object?> json) =>
      KickLiveSession(
        title: switch (json['session_title']) {
          final String title when title.trim().isNotEmpty => title.trim(),
          _ => null,
        },
        viewerCount: switch (json['viewer_count']) {
          final num count => count.toInt(),
          _ => null,
        },
        thumbnailUrl: switch (json['thumbnail']) {
          {'url': final String url} when url.isNotEmpty => url,
          _ => null,
        },
        category: switch (json['categories']) {
          [{'name': final String name}, ...] when name.isNotEmpty => name,
          _ => null,
        },
        startedAt: _kickTime(json['start_time']),
      );

  final String? title;
  final int? viewerCount;

  /// A frame of the stream, refreshed by Kick under the same URL.
  final String? thumbnailUrl;
  final String? category;
  final DateTime? startedAt;

  /// `1.2K viewers`, or empty when Kick did not say.
  String get viewersLabel => switch (viewerCount) {
    null => '',
    1 => '1 viewer',
    final count when count >= 1000000 =>
      '${(count / 1000000).toStringAsFixed(count >= 10000000 ? 0 : 1)}M viewers',
    final count when count >= 1000 =>
      '${(count / 1000).toStringAsFixed(count >= 10000 ? 0 : 1)}K viewers',
    final count => '$count viewers',
  };

  /// `2h 14m` since the broadcast started, measured against [now].
  String uptimeLabel(DateTime now) {
    final started = startedAt;
    if (started == null) return '';
    final up = now.difference(started);
    if (up.isNegative) return '';
    final hours = up.inHours;
    final minutes = up.inMinutes.remainder(60);
    return hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m';
  }
}

/// A follow and what is known of it now.
///
/// [status] is null until Kick has answered for it, and null again when the
/// latest check failed — [error] says which. A failed check does not keep
/// the previous answer: a channel last seen live an hour ago, behind a dead
/// connection, is not known to be live, so it is drawn with its stored name
/// and no claim either way.
final class FollowedChannel {
  const FollowedChannel({required this.follow, this.status, this.error});

  final KickFollow follow;
  final KickChannelStatus? status;

  /// Why the latest check failed, for the viewer.
  final String? error;

  String get slug => follow.slug;
  String get name => status?.name ?? follow.label;
  String? get avatarUrl => status?.avatarUrl ?? follow.avatarUrl;
  KickLiveSession? get live => status?.live;
  bool get isLive => live != null;

  /// Neither an answer nor a failure yet: the first check is still running.
  bool get isChecking => status == null && error == null;

  MediaRef get ref => follow.ref;
}

String? _stringOrNull(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

/// Kick writes `start_time` as `2026-09-23 22:02:09`, without a zone. It is
/// UTC (inferred: recorded answers put it a plausible few hours before the
/// UTC time they were fetched at), so it is parsed as such rather than as
/// local time, which would skew uptime by the viewer's offset.
DateTime? _kickTime(Object? value) {
  if (value is! String || value.isEmpty) return null;
  final zoned = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(value);
  return DateTime.tryParse(zoned ? value : '${value.replaceFirst(' ', 'T')}Z');
}
