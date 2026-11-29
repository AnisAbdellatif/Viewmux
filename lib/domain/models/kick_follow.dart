import 'dart:convert';

import 'media_ref.dart';

/// A followed Kick channel, stored in user preferences.
final class KickFollow {
  KickFollow({
    required String slug,
    this.name,
    this.avatarUrl,
  }) : slug = slug.toLowerCase();

  final String slug;
  final String? name;
  final String? avatarUrl;

  String get label =>
      (name != null && name!.trim().isNotEmpty) ? name! : slug;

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
  });

  final String slug;
  final String? name;
  final String? avatarUrl;
  final KickLiveSession? live;

  bool get isLive => live != null;

  MediaRef get ref => MediaRef.kick(slug);

  factory KickChannelStatus.fromChannelJson(
    String slug,
    Map<String, Object?> json,
  ) {
    final user = json['user'] is Map ? (json['user'] as Map) : null;
    final livestream = json['livestream'] is Map
        ? (json['livestream'] as Map).cast<String, Object?>()
        : null;
    final isLive = livestream != null && livestream['is_live'] != false;

    return KickChannelStatus(
      slug: slug.toLowerCase(),
      name: user?['username'] as String?,
      avatarUrl: user?['profile_pic'] as String?,
      live: isLive ? KickLiveSession.fromJson(livestream) : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickChannelStatus &&
          slug == other.slug &&
          name == other.name &&
          avatarUrl == other.avatarUrl &&
          live == other.live;

  @override
  int get hashCode => Object.hash(slug, name, avatarUrl, live);

  @override
  String toString() =>
      'KickChannelStatus($slug, live: $isLive, title: ${live?.title})';
}

/// Information about an active Kick livestream session.
final class KickLiveSession {
  const KickLiveSession({
    this.title,
    this.viewerCount,
    this.thumbnailUrl,
    this.category,
    this.startedAt,
  });

  final String? title;
  final int? viewerCount;
  final String? thumbnailUrl;
  final String? category;
  final DateTime? startedAt;

  factory KickLiveSession.fromJson(Map<String, Object?> json) {
    final thumbnail = json['thumbnail'] is Map ? json['thumbnail'] as Map : null;
    final categories = json['categories'];
    String? category;
    if (categories is List && categories.isNotEmpty) {
      final first = categories.first;
      if (first is Map) {
        category = first['name'] as String?;
      }
    }
    final startTimeStr = json['start_time'] as String?;

    return KickLiveSession(
      title: json['session_title'] as String?,
      viewerCount: (json['viewer_count'] as num?)?.toInt(),
      thumbnailUrl: thumbnail?['url'] as String?,
      category: category,
      startedAt: startTimeStr != null ? DateTime.tryParse(startTimeStr) : null,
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
          startedAt == other.startedAt;

  @override
  int get hashCode => Object.hash(
    title,
    viewerCount,
    thumbnailUrl,
    category,
    startedAt,
  );

  @override
  String toString() =>
      'KickLiveSession(title: $title, viewers: $viewerCount, category: $category)';
}
