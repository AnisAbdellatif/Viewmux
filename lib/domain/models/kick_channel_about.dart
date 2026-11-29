/// A card on a channel's About page (Donate, Rules...): an optional picture,
/// some text and an optional link.
final class KickChannelCard {
  const KickChannelCard({
    this.title,
    this.description,
    this.link,
    this.imageUrl,
  });

  final String? title;
  final String? description;
  final Uri? link;
  final Uri? imageUrl;

  /// From kicksdk's `fetchChannelLinks` entry. Only http(s) addresses are
  /// kept: a card is the streamer's text, and nothing it names should be able
  /// to launch anything but a web page.
  factory KickChannelCard.fromJson(Map<String, Object?> j) => KickChannelCard(
    title: j['title'] as String?,
    description: j['description'] as String?,
    link: webUri(j['link'] as String?),
    imageUrl: webUri(j['image_url'] as String?),
  );
}

/// One of a channel's social profiles, already resolved to its address.
final class KickSocial {
  const KickSocial(this.network, this.handle, this.url);

  final KickSocialNetwork network;
  final String handle;
  final Uri url;
}

enum KickSocialNetwork {
  instagram,
  youtube,
  discord,
  tiktok,
  twitter,
  facebook,
}

/// What kick.com shows under a stream: bio, follower total, socials, cards.
final class KickChannelAbout {
  const KickChannelAbout({
    this.bio,
    this.followers,
    this.socials = const [],
    this.cards = const [],
  });

  final String? bio;
  final int? followers;
  final List<KickSocial> socials;
  final List<KickChannelCard> cards;

  /// From kicksdk's parsed channel and its links.
  factory KickChannelAbout.fromJson(
    Map<String, Object?> channel,
    List<Map<String, Object?>> links,
  ) {
    String? field(String key) => switch (channel[key]) {
      final String s when s.trim().isNotEmpty => s.trim(),
      _ => null,
    };
    return KickChannelAbout(
      bio: field('bio'),
      followers: channel['followers_count'] as int?,
      socials: [
        for (final network in KickSocialNetwork.values)
          if (field(network.name) case final handle?) ?_social(network, handle),
      ],
      cards: [for (final l in links) KickChannelCard.fromJson(l)],
    );
  }

  static KickSocial? _social(KickSocialNetwork network, String handle) {
    // A handle is the streamer's text too: it is percent-encoded into a fixed
    // path, never parsed as a URL, so it cannot name another host.
    final h = Uri.encodeComponent(handle.replaceFirst(RegExp('^@'), ''));
    final url = Uri.parse(switch (network) {
      KickSocialNetwork.instagram => 'https://instagram.com/$h',
      KickSocialNetwork.youtube => 'https://youtube.com/@$h',
      KickSocialNetwork.discord => 'https://discord.gg/$h',
      KickSocialNetwork.tiktok => 'https://tiktok.com/@$h',
      KickSocialNetwork.twitter => 'https://x.com/$h',
      KickSocialNetwork.facebook => 'https://facebook.com/$h',
    });
    return KickSocial(network, handle, url);
  }
}

/// [value] as a web address, or null for anything else.
Uri? webUri(String? value) {
  final uri = value == null ? null : Uri.tryParse(value.trim());
  return uri != null &&
          uri.hasAuthority &&
          (uri.scheme == 'https' || uri.scheme == 'http')
      ? uri
      : null;
}
