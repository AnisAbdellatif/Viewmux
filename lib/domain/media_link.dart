import 'models/media_ref.dart';
import 'youtube_link.dart';

/// Decides whether what the viewer typed is something to open, and on which
/// site.
///
/// The URL field, the loader and the resolver all go through this, for the
/// same reason [YoutubeLink] exists: two answers that disagreed would mean a
/// pasted link searching for itself.
abstract final class MediaLink {
  /// The playable thing [input] names, or null if it should be searched for.
  ///
  /// A bare eleven-character id still means YouTube. A bare word never means
  /// Kick — a channel slug is indistinguishable from a search term — so Kick
  /// needs the link.
  static MediaRef? parse(String input) {
    return switch ((YoutubeLink.videoIdOf(input), KickLink.channelOf(input))) {
      (final id?, _) => MediaRef.youtube(id),
      (_, final slug?) => MediaRef.kick(slug),
      _ => null,
    };
  }
}

/// Recognising Kick channel links.
abstract final class KickLink {
  static const _hosts = {'kick.com', 'www.kick.com'};

  static final _slug = RegExp(r'^[A-Za-z0-9_-]+$');

  /// First path segments that are Kick's own pages, not channels.
  static const _reserved = {
    'browse',
    'categories',
    'category',
    'clips',
    'following',
    'search',
    'video',
    'videos',
  };

  /// The channel slug in a `kick.com/<channel>` link, lower-cased the way
  /// Kick's API expects it, or null.
  ///
  /// Only the channel page itself: a live channel is the one thing this app
  /// plays from Kick so far. A VOD or clip link (`/<channel>/videos/...`) is
  /// left unrecognised rather than quietly opening the live channel instead.
  static String? channelOf(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null || !uri.hasScheme || !_hosts.contains(uri.host)) {
      return null;
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length != 1) return null;
    final slug = segments.single.toLowerCase();
    if (_reserved.contains(slug) || !_slug.hasMatch(slug)) return null;
    return slug;
  }

  /// A channel from a `kick.com/<channel>` link *or* a bare name, with an
  /// `@` in front or not, lower-cased; null if it can be neither.
  ///
  /// Only for fields that are about Kick already, such as following a
  /// channel. The bar at the top must keep using [channelOf]: there a bare
  /// word is a search, and a slug looks exactly like one.
  static String? channelOrNameOf(String input) {
    final trimmed = input.trim();
    if (channelOf(trimmed) case final slug?) return slug;
    // A link without the scheme, the way people copy it from an address bar.
    if (channelOf('https://$trimmed') case final slug?) return slug;
    final name = (trimmed.startsWith('@') ? trimmed.substring(1) : trimmed)
        .toLowerCase();
    if (name.isEmpty || _reserved.contains(name) || !_slug.hasMatch(name)) {
      return null;
    }
    return name;
  }
}
