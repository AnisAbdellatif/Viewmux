/// One Kick emote, as `kick.com/emotes/<channel>` lists it.
final class KickEmote {
  const KickEmote({
    required this.id,
    required this.name,
    this.subscribersOnly = false,
  });

  final int id;
  final String name;
  final bool subscribersOnly;

  /// Same file the chat draws, so a picked emote is already in the image cache.
  String get url => 'https://files.kick.com/emotes/$id/fullsize';

  /// The text Kick's own chat box sends for this emote; the core parses the
  /// same syntax back out of incoming messages.
  String get token => '[emote:$id:$name]';
}

/// A named group of emotes: the channel's own, Kick's global set, emoji.
final class KickEmoteSet {
  const KickEmoteSet({required this.name, required this.emotes});

  final String name;
  final List<KickEmote> emotes;

  static KickEmoteSet? tryParse(Object? json) {
    if (json is! Map) return null;
    final raw = json['emotes'];
    if (raw is! List) return null;
    final emotes = <KickEmote>[
      for (final e in raw)
        if (e case {'id': final int id, 'name': final String name})
          KickEmote(
            id: id,
            name: name,
            subscribersOnly: e['subscribers_only'] == true,
          ),
    ];
    if (emotes.isEmpty) return null;
    final user = json['user'];
    final name = switch ((json['name'], user)) {
      (final String n, _) when n.isNotEmpty => n,
      (_, {'username': final String u}) => u,
      _ => 'Emotes',
    };
    return KickEmoteSet(name: name, emotes: emotes);
  }
}
