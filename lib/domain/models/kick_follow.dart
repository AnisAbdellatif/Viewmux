import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

import 'media_ref.dart';

/// A followed Kick channel, stored in user preferences.
final class KickFollow {
  KickFollow({required String slug, this.name, this.avatarUrl})
    : slug = slug.toLowerCase();

  final String slug;
  final String? name;
  final String? avatarUrl;

  String get label => (name != null && name!.trim().isNotEmpty) ? name! : slug;

  MediaRef get ref => MediaRef.kick(slug);

  Map<String, Object?> toJson() => {
    'slug': slug,
    if (name != null) 'name': name,
    if (avatarUrl != null) 'avatarUrl': avatarUrl,
  };

  static KickFollow? fromJson(Object? json) {
    if (json is! Map) return null;
    final rawSlug = json['slug'] as String?;
    if (rawSlug == null || rawSlug.trim().isEmpty) return null;
    return KickFollow(
      slug: rawSlug.trim(),
      name: json['name'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
    );
  }

  static List<KickFollow> decodeList(String? stored) {
    if (stored == null || stored.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(stored);
      if (decoded is! List) return const [];
      return decoded
          .map(fromJson)
          .whereType<KickFollow>()
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static String encodeList(List<KickFollow> follows) =>
      jsonEncode([for (final f in follows) f.toJson()]);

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
  String toString() => 'KickFollow($slug, name: $name)';
}

/// The current status of a Kick channel, including active livestream info if live.
final class KickChannelStatus {
  const KickChannelStatus({
    required this.slug,
    this.name,
    this.avatarUrl,
    this.live,
    this.verified = false,
  });

  final String slug;
  final String? name;
  final String? avatarUrl;
  final KickLiveSession? live;
  final bool verified;

  bool get isLive => live != null;

  MediaRef get ref => MediaRef.kick(slug);

  /// From kicksdk's parsed channel (`Website.parseChannel`).
  factory KickChannelStatus.fromChannel(
    String slug,
    Map<String, Object?> c, {
    String? thumbnailUrl,
  }) {
    final live = c['live'] == true;
    return KickChannelStatus(
      slug: slug.toLowerCase(),
      name: c['username'] as String?,
      avatarUrl: c['profile_pic'] as String?,
      verified: c['verified'] == true,
      live: live
          ? KickLiveSession.fromChannel(c, thumbnailUrl: thumbnailUrl)
          : null,
    );
  }

  /// From kicksdk's recommendation cards (`fetchRecommended`): live channels
  /// Kick suggests, with only what the card carries.
  static KickChannelStatus? fromRecommended(Map<String, Object?> c) {
    final slug = c['slug'];
    if (slug is! String || slug.isEmpty) return null;
    return KickChannelStatus(
      slug: slug.toLowerCase(),
      name: c['username'] as String?,
      avatarUrl: c['profile_picture'] as String?,
      live: c['live'] == true
          ? KickLiveSession(
              title: c['title'] as String?,
              viewerCount: c['viewers'] as int?,
              category: c['category'] as String?,
              thumbnailUrl: c['thumbnail'] as String?,
            )
          : null,
    );
  }

  /// From kicksdk's channel search answer (`Website.parseSearch`).
  factory KickChannelStatus.fromSearch(Map<String, Object?> c) =>
      KickChannelStatus(
        slug: (c['slug'] as String).toLowerCase(),
        name: c['username'] as String?,
        avatarUrl: c['profile_pic'] as String?,
        verified: c['verified'] == true,
        live: c['live'] == true ? const KickLiveSession() : null,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickChannelStatus &&
          slug == other.slug &&
          name == other.name &&
          avatarUrl == other.avatarUrl &&
          verified == other.verified &&
          live == other.live;

  @override
  int get hashCode => Object.hash(slug, name, avatarUrl, live, verified);

  @override
  String toString() =>
      'KickChannelStatus($slug, live: $isLive, title: ${live?.title})';
}

/// Kick writes UTC without a zone ("2026-11-29 10:30:00") in most answers and
/// zoned in a few; both read as the same instant.
DateTime? parseKickTime(String? s) {
  if (s == null) return null;
  final zoned = RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(s);
  return DateTime.tryParse(zoned ? s : '${s.replaceFirst(' ', 'T')}Z');
}

/// Information about an active Kick livestream session.
final class KickLiveSession {
  const KickLiveSession({
    this.title,
    this.viewerCount,
    this.thumbnailUrl,
    this.category,
    this.startedAt,
    this.language,
    this.tags = const [],
  });

  final String? title;
  final int? viewerCount;
  final String? thumbnailUrl;
  final String? category;
  final DateTime? startedAt;

  /// The stream's spoken language by name, and its category's tags.
  final String? language;
  final List<String> tags;

  factory KickLiveSession.fromChannel(
    Map<String, Object?> c, {
    String? thumbnailUrl,
  }) {
    return KickLiveSession(
      title: c['session_title'] as String?,
      viewerCount: (c['viewer_count'] as num?)?.toInt(),
      thumbnailUrl: thumbnailUrl ?? c['thumbnail_url'] as String?,
      category: c['category'] as String?,
      language: c['language'] as String?,
      tags: [...?(c['category_tags'] as List?)?.whereType<String>()],
      startedAt: parseKickTime(c['started_at'] as String?),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickLiveSession &&
          title == other.title &&
          viewerCount == other.viewerCount &&
          thumbnailUrl == other.thumbnailUrl &&
          category == other.category &&
          startedAt == other.startedAt &&
          language == other.language &&
          listEquals(tags, other.tags);

  @override
  int get hashCode => Object.hash(
    title,
    viewerCount,
    thumbnailUrl,
    category,
    startedAt,
    language,
    Object.hashAll(tags),
  );

  @override
  String toString() =>
      'KickLiveSession(title: $title, viewers: $viewerCount, category: $category)';
}
