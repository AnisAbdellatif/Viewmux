import 'kick_follow.dart' show parseKickTime;
import 'media_ref.dart';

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

  /// This video's own preview: a signed address that expires after 300
  /// seconds, and only the single-video answer has it (a list's is the
  /// channel's live preview, which kicksdk leaves out). Fetch it at once.
  final String? thumbnailUrl;

  MediaRef get ref => MediaRef.kickVideo(uuid, channel: channel);

  /// Reads kicksdk's `ChannelVideo` map (the browser build hands over the
  /// same shape). [channel] fills in the slug a list item does not carry.
  /// Null without a uuid.
  static KickVideo? fromJson(Map<String, Object?> j, {String? channel}) {
    final uuid = j['uuid'];
    if (uuid is! String || uuid.isEmpty) return null;
    final title = (j['title'] as String?)?.trim();
    return KickVideo(
      uuid: uuid,
      title: title == null || title.isEmpty ? 'Untitled broadcast' : title,
      channel:
          (j['channel_slug'] as String?)?.toLowerCase() ??
          channel?.toLowerCase(),
      channelName: j['channel_name'] as String?,
      avatarUrl: j['profile_picture'] as String?,
      source: switch (j['source']) {
        final String s when s.isNotEmpty => Uri.tryParse(s),
        _ => null,
      },
      startedAt: parseKickTime(j['started_at'] as String?),
      duration: switch (j['duration_ms']) {
        final num ms when ms > 0 => Duration(milliseconds: ms.toInt()),
        _ => null,
      },
      views: (j['views'] as num?)?.toInt(),
      category: j['category'] as String?,
      thumbnailUrl: j['thumbnail_url'] as String?,
    );
  }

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
