import 'live_wall_clock.dart';
import 'media_ref.dart';
import 'media_track.dart';

/// One of a video's own chapters, as its uploader marked them.
typedef Chapter = ({Duration start, String title});

/// A video or broadcast resolved to stream URLs that a player can open
/// directly.
///
/// Every selectable quality and audio track is resolved up front — one yt-dlp
/// call for YouTube, the channel API and its playlist for Kick — so switching
/// either during playback is a local choice rather than another request.
final class ResolvedVideo {
  const ResolvedVideo({
    required this.id,
    required this.title,
    required this.videoTracks,
    required this.resolvedAt,
    this.audioTracks = const [],
    this.site = MediaSite.youtube,
    this.kind = MediaKind.video,
    this.uploader,
    this.channelId,
    this.avatarUrl,
    this.bio,
    this.duration,
    this.chapters = const [],
    this.publishedAt,
    this.isLive = false,
    this.isLowLatency = false,
    this.wallClock,
    this.canRewind = false,
  });

  /// The site's own name for it: a YouTube video id, a Kick channel slug, or a Kick video's uuid.
  final String id;
  final String title;

  final MediaSite site;

  /// A Kick channel's live broadcast is [MediaKind.channel]; everything else is a video.
  final MediaKind kind;

  /// The channel's display name, as yt-dlp reports it.
  final String? uploader;

  /// The channel's id, which yt-dlp gives but its picture is not — that needs
  /// `channels.list`. See `ChannelRepository`. For Kick, the channel's slug.
  final String? channelId;

  /// The channel's picture, when the site hands it over with the stream.
  /// Kick does; YouTube does not, which is what [channelId] is for.
  final String? avatarUrl;
  final String? bio;

  /// Absent for a live stream, which has no length to report yet.
  final Duration? duration;

  /// When it was uploaded, where the site says; null when it does not.
  final DateTime? publishedAt;

  /// The uploader's chapters, in order; empty when there are none.
  final List<Chapter> chapters;

  /// A broadcast still in progress. It has no end to scrub towards, and
  /// YouTube publishes it only as HLS.
  final bool isLive;

  /// Served through `LowLatencyHlsProxy`, which exposes segments still being
  /// encoded. The player starts at the newest of them rather than three
  /// finished segments back.
  final bool isLowLatency;

  /// Selectable video streams, best first.
  final List<VideoTrack> videoTracks;

  /// Selectable audio streams, the original first and dubs after. Empty when
  /// the only formats available already carry sound.
  final List<AudioTrack> audioTracks;

  /// googlevideo URLs are signed and expire after a few hours; the app
  /// re-resolves rather than replaying a stale link.
  final DateTime resolvedAt;

  MediaRef get ref => MediaRef(
    site,
    id,
    kind,
    channel: site == MediaSite.kick && kind == MediaKind.video
        ? channelId
        : null,
  );

  /// This video with [tracks] in place of its own — the same streams reached
  /// another way, not different streams.
  ResolvedVideo withVideoTracks(
    List<VideoTrack> tracks, {
    required bool isLowLatency,
    LiveWallClock? wallClock,
    List<AudioTrack>? audio,
    bool canRewind = false,
  }) => ResolvedVideo(
    id: id,
    title: title,
    videoTracks: tracks,
    resolvedAt: resolvedAt,
    audioTracks: audio ?? audioTracks,
    site: site,
    kind: kind,
    uploader: uploader,
    channelId: channelId,
    avatarUrl: avatarUrl,
    bio: bio,
    duration: duration,
    chapters: chapters,
    publishedAt: publishedAt,
    isLive: isLive,
    isLowLatency: isLowLatency,
    wallClock: wallClock,
    canRewind: canRewind,
  );

  /// The proxy is keeping the last minute of this broadcast.
  final bool canRewind;

  /// Where the playhead is on the broadcaster's clock; Kick broadcasts only.
  final LiveWallClock? wallClock;

  /// The page this was resolved from, for showing in the URL field the way a
  /// browser's address bar shows the current page.
  String get watchUrl => ref.pageUrl;

  /// Highest resolution available, which is what playback starts on.
  VideoTrack get defaultTrack => videoTracks.first;

  /// True when this video was published with dubs, so the UI knows whether an
  /// audio picker is worth showing at all.
  bool get hasAlternateAudio => audioTracks.length > 1;

  /// The best track no taller than [maxHeight], or the best overall when that
  /// is null. [videoTracks] is sorted best first, so the first match is the
  /// highest that fits; if every stream exceeds the cap the smallest is used,
  /// since refusing to play would be a worse answer than playing it large.
  VideoTrack trackWithin(int? maxHeight) {
    if (maxHeight == null) return defaultTrack;
    return videoTracks.firstWhere(
      (track) => (track.height ?? 0) <= maxHeight,
      orElse: () => videoTracks.last,
    );
  }

  /// The audio to play, honouring a language preference.
  ///
  /// [language] null means "whatever the video was made in" — the important
  /// default, because YouTube's dubs are not obviously dubs until you hear
  /// them. A requested language that this video does not offer falls back to
  /// the original rather than to an arbitrary third language.
  AudioTrack? audioFor(VideoTrack track, {String? language}) {
    if (track.hasAudio || audioTracks.isEmpty) return null;
    if (language != null) {
      for (final audio in audioTracks) {
        if (audio.matchesLanguage(language)) return audio;
      }
    }
    return originalAudio;
  }

  /// The track the video was published with, or the best guess when nothing is
  /// marked — a single unlabelled track is by definition the original.
  AudioTrack? get originalAudio {
    if (audioTracks.isEmpty) return null;
    for (final audio in audioTracks) {
      if (audio.isOriginal) return audio;
    }
    for (final audio in audioTracks) {
      if (audio.language == null) return audio;
    }
    return audioTracks.first;
  }
}
