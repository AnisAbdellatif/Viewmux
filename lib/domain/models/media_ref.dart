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

/// Something playable, named the way its site names it: a YouTube video id,
/// or a Kick channel slug.
final class MediaRef {
  const MediaRef(this.site, this.id);

  const MediaRef.youtube(this.id) : site = MediaSite.youtube;

  const MediaRef.kick(this.id) : site = MediaSite.kick;

  final MediaSite site;
  final String id;

  /// The page this refers to, for the URL field — the way a browser's address
  /// bar shows the current page.
  String get pageUrl => switch (site) {
    MediaSite.youtube => 'https://www.youtube.com/watch?v=$id',
    MediaSite.kick => 'https://kick.com/$id',
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaRef && site == other.site && id == other.id;

  @override
  int get hashCode => Object.hash(site, id);

  @override
  String toString() => '${site.name}:$id';
}
