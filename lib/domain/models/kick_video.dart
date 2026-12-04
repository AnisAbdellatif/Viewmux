import 'kick_follow.dart' show parseKickTime;
import 'media_ref.dart';

/// Who may watch a recording. Kick's `status` is `public`, `sub_only`
/// (`subscriber_only` on the legacy API) or `private`; legacy `is_private`
/// is true for both restricted kinds, so `status` decides and the flag is
/// only the fallback.
enum KickVideoAccess {
  public,
  subscribersOnly,
  private;

  static KickVideoAccess parse(Object? status, Object? isPrivate) =>
      switch (status) {
        'sub_only' || 'subscriber_only' => subscribersOnly,
        'private' => private,
        _ when isPrivate == true => private,
        _ => public,
      };
}

/// One past broadcast of a Kick channel (a VOD).
final class KickVideo {
  const KickVideo({
    required this.uuid,
    required this.title,
    this.channel,
    this.channelName,
    this.avatarUrl,
    this.source,
    this.startedAt,
    this.duration,
    this.views,
    this.category,
    this.thumbnailUrl,
    this.access = KickVideoAccess.public,
  });

  final String uuid;
  final String title;

  /// The channel's slug, when known.
  final String? channel;
  final String? channelName;
  final String? avatarUrl;

  /// The recording's HLS master playlist. Unsigned: no token to expire.
  final Uri? source;
  final DateTime? startedAt;
  final Duration? duration;
  final int? views;
  final String? category;

  /// This video's own preview image URL from `web.kick.com`'s video payload.
  final String? thumbnailUrl;

  final KickVideoAccess access;

  MediaRef get ref => MediaRef.kickVideo(uuid, channel: channel);

  /// Reads kicksdk's `ChannelVideo` map. [channel] fills in the slug a list
  /// item does not carry. Null without a uuid.
  static KickVideo? fromJson(Map<String, Object?> j, {String? channel}) {
    final uuid = j['uuid'];
    if (uuid is! String || uuid.isEmpty) return null;
    return KickVideo(
      uuid: uuid,
      title: _parseTitle(j['title']),
      channel:
          (j['channel_slug'] as String?)?.toLowerCase() ??
          channel?.toLowerCase(),
      channelName: j['channel_name'] as String?,
      avatarUrl: j['profile_picture'] as String?,
      source: _parseUri(j['source']),
      startedAt: parseKickTime(j['started_at'] as String?),
      duration: switch (j['duration_ms']) {
        final num ms when ms > 0 => Duration(milliseconds: ms.toInt()),
        _ => null,
      },
      views: (j['views'] as num?)?.toInt(),
      category: j['category'] as String?,
      thumbnailUrl: _nonEmpty(j['thumbnail_url']),
      access: KickVideoAccess.parse(j['status'], j['is_private']),
    );
  }

  static String _parseTitle(Object? raw) {
    final title = (raw as String?)?.trim();
    return title == null || title.isEmpty ? 'Untitled broadcast' : title;
  }

  static Uri? _parseUri(Object? raw) => switch (raw) {
    final String s when s.isNotEmpty => Uri.tryParse(s),
    _ => null,
  };

  static String? _nonEmpty(Object? raw) =>
      raw is String && raw.isNotEmpty ? raw : null;

  /// `4:07`, or `1:02:33` past an hour; empty without a duration.
  String get durationLabel {
    final value = duration;
    if (value == null) return '';
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${minutes.toString().padLeft(2, '0')}:$seconds'
        : '$minutes:$seconds';
  }

  /// `3d ago`; empty without a start time. Same steps as FeedVideo.publishedLabel (minus its live case).
  String get startedLabel {
    final at = startedAt;
    if (at == null) return '';
    final age = DateTime.now().difference(at);
    return switch (age) {
      final a when a.inDays >= 365 => '${a.inDays ~/ 365}y ago',
      final a when a.inDays >= 30 => '${a.inDays ~/ 30}mo ago',
      final a when a.inDays >= 1 => '${a.inDays}d ago',
      final a when a.inHours >= 1 => '${a.inHours}h ago',
      final a when a.inMinutes >= 1 => '${a.inMinutes}m ago',
      _ => 'just now',
    };
  }
}
