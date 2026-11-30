/// The sites Viewmux can play from.
///
/// Each one resolves differently — YouTube through yt-dlp, Kick through its
/// own channel API — so the site travels with every reference rather than
/// being guessed again from an id that two sites could share.
enum MediaSite {
  youtube('YouTube'),
  kick('Kick');

  const MediaSite(this.label);

  final String label;
}

/// What a reference names. A YouTube id is always a video; a Kick reference
/// is either a channel (its live broadcast) or one past broadcast (a VOD).
enum MediaKind { channel, video }

/// Something playable, named the way its site names it: a YouTube video id,
/// a Kick channel slug, or a Kick video's uuid.
final class MediaRef {
  const MediaRef(this.site, this.id, this.kind, {this.channel});

  const MediaRef.youtube(this.id)
      : site = MediaSite.youtube,
        kind = MediaKind.video,
        channel = null;

  const MediaRef.kick(this.id)
      : site = MediaSite.kick,
        kind = MediaKind.channel,
        channel = null;

  const MediaRef.kickVideo(this.id, {this.channel})
      : site = MediaSite.kick,
        kind = MediaKind.video;

  final MediaSite site;
  final String id;
  final MediaKind kind;

  /// The channel a Kick video belongs to, only so [pageUrl] can name kick.com's
  /// own page for it. Not part of equality: the uuid alone identifies the video.
  final String? channel;

  /// The page this refers to, for the URL field — the way a browser's address
  /// bar shows the current page.
  String get pageUrl => switch ((site, kind)) {
    (MediaSite.youtube, _) => 'https://www.youtube.com/watch?v=$id',
    (MediaSite.kick, MediaKind.channel) => 'https://kick.com/$id',
    (MediaSite.kick, MediaKind.video) => switch (channel) {
      final c? => 'https://kick.com/$c/videos/$id',
      // shortcut: kick.com's page for a video needs its channel; this form is unverified.
      null => 'https://kick.com/video/$id',
    },
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaRef &&
          site == other.site &&
          kind == other.kind &&
          id == other.id;

  @override
  int get hashCode => Object.hash(site, kind, id);

  @override
  String toString() => '${site.name}:${kind.name}:$id';
}
