/// The native Kick chat's data, in the shapes BetterChat's core sends it.
///
/// Each type here mirrors one object in BetterChat's `docs/core-protocol.md`
/// and is parsed from the core's JSON at the boundary, so nothing above it
/// handles raw maps. The protocol is authoritative: where a field's meaning
/// is not obvious from its name, the document says what it is. Fields the
/// protocol adds later are ignored, as it asks of a host.
library;

/// The core protocol version these types, the reducer and the chat views are
/// written against. A core that reports another is refused rather than drawn,
/// because the protocol only changes version when a host built against the
/// old one would draw the new one wrongly.
const chatProtocolVersion = 1;

typedef _Json = Map<String, Object?>;

List<T> _list<T>(Object? json, T? Function(Object?) parse) => [
  if (json is List)
    for (final item in json) ?parse(item),
];

String _string(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;

String? _stringOrNull(Object? value) => value is String ? value : null;

int? _intOrNull(Object? value) => value is num ? value.toInt() : null;

// --- Message content -------------------------------------------------------

/// A piece of a message's content. Untrusted text, never markup.
sealed class ChatPart {
  const ChatPart();

  /// Null for a part type this build does not know.
  static ChatPart? fromJson(Object? json) {
    if (json is! _Json) return null;
    return switch (json['t']) {
      'text' => ChatTextPart(_string(json['text'])),
      'emote' when json['url'] is String => ChatEmotePart(
        id: _string(json['id']),
        name: _string(json['name']),
        url: json['url']! as String,
        count: _intOrNull(json['count']) ?? 1,
      ),
      'mention' when json['name'] is String => ChatMentionPart(
        name: json['name']! as String,
        key: _string(json['key'], (json['name']! as String).toLowerCase()),
        verified: json['verified'] == true,
      ),
      _ => null,
    };
  }
}

final class ChatTextPart extends ChatPart {
  const ChatTextPart(this.text);

  final String text;
}

/// An emote image. [count] above one is a run of the same emote collapsed
/// into one, drawn once with `×count` beside it.
final class ChatEmotePart extends ChatPart {
  const ChatEmotePart({
    required this.id,
    required this.name,
    required this.url,
    this.count = 1,
  });

  final String id;
  final String name;
  final String url;
  final int count;
}

/// An `@name`. Styled as a mention only once verified — here, or later by a
/// `verify` op for its [key].
final class ChatMentionPart extends ChatPart {
  const ChatMentionPart({
    required this.name,
    required this.key,
    this.verified = false,
  });

  final String name;
  final String key;
  final bool verified;
}

/// A piece of a line's or a card's text.
sealed class ChatSeg {
  const ChatSeg();

  static ChatSeg? fromJson(Object? json) {
    if (json is! _Json) return null;
    return switch (json['t']) {
      'text' => ChatTextSeg(_string(json['text'])),
      'user' => ChatUserSeg(_string(json['name'])),
      'count' when json['n'] is num => ChatCountSeg(
        n: json['n']! as num,
        unit: _string(json['unit']),
        units: _string(json['units']),
      ),
      _ => null,
    };
  }
}

final class ChatTextSeg extends ChatSeg {
  const ChatTextSeg(this.text);

  final String text;
}

/// A username Kick named: drawn as a name, and a way to its user card.
final class ChatUserSeg extends ChatSeg {
  const ChatUserSeg(this.name);

  final String name;
}

/// A number and what it counts. Grouping the digits is the host's job — the
/// core has no `Intl`.
final class ChatCountSeg extends ChatSeg {
  const ChatCountSeg({
    required this.n,
    required this.unit,
    required this.units,
  });

  final num n;
  final String unit;
  final String units;
}

/// A badge before a username. Exactly one of [image] and [svg] is set.
final class ChatBadge {
  const ChatBadge({
    required this.key,
    required this.kind,
    this.title = '',
    this.image,
    this.svg,
    this.hidden = false,
  });

  static ChatBadge? fromJson(Object? json) {
    if (json is! _Json) return null;
    final image = _stringOrNull(json['image']);
    final svg = _stringOrNull(json['svg']);
    if (image == null && svg == null) return null;
    return ChatBadge(
      key: _intOrNull(json['key']) ?? 0,
      kind: _string(json['kind'], 'other'),
      title: _string(json['title']),
      image: image,
      svg: svg,
      hidden: json['hidden'] == true,
    );
  }

  /// Its place in Kick's own order; what an update's badges match on.
  final int key;
  final String kind;
  final String title;
  final String? image;

  /// A standalone SVG document BetterChat drew.
  final String? svg;

  /// The viewer has hidden this kind: kept, not shown.
  final bool hidden;
}

/// The message a reply answers.
final class ChatReply {
  const ChatReply({
    this.msgId,
    this.username,
    this.text = '',
    this.parts = const [],
  });

  static ChatReply? fromJson(Object? json) => json is _Json
      ? ChatReply(
          msgId: _stringOrNull(json['msgId']),
          username: _stringOrNull(json['username']),
          text: _string(json['text']),
          parts: _list(json['parts'], ChatPart.fromJson),
        )
      : null;

  final String? msgId;
  final String? username;
  final String text;
  final List<ChatPart> parts;
}

// --- Rows ------------------------------------------------------------------

/// One entry in the chat list. Its [id] is the core's, stable for the row's
/// life and unique within the session.
sealed class ChatRow {
  const ChatRow(this.id);

  final String id;

  /// Null for a row kind this build does not know.
  static ChatRow? fromJson(Object? json) {
    if (json is! _Json || json['id'] is! String) return null;
    return switch (json['kind']) {
      'message' => ChatMessage.fromJson(json),
      'line' => ChatLine.fromJson(json),
      'card' => ChatCard.fromJson(json),
      _ => null,
    };
  }
}

final class ChatMessage extends ChatRow {
  const ChatMessage({
    required String id,
    required this.msgId,
    required this.username,
    required this.color,
    this.text = '',
    this.createdAt,
    this.badges = const [],
    this.parts = const [],
    this.reply,
    this.mentionsMe = false,
    this.repeats = 1,
    this.deleted,
  }) : super(id);

  factory ChatMessage.fromJson(Map<String, Object?> json) => ChatMessage(
    id: json['id']! as String,
    msgId: _string(json['msgId']),
    username: _string(json['username']),
    color: _string(json['color'], '#53fc18'),
    text: _string(json['text']),
    createdAt: _stringOrNull(json['createdAt']),
    badges: _list(json['badges'], ChatBadge.fromJson),
    parts: _list(json['parts'], ChatPart.fromJson),
    reply: ChatReply.fromJson(json['reply']),
    mentionsMe: json['mentionsMe'] == true,
    repeats: _intOrNull(json['repeats']) ?? 1,
    deleted: _stringOrNull(json['deleted']),
  );

  /// Kick's message id.
  final String msgId;
  final String username;

  /// A CSS hex colour, `#rgb` to `#rrggbbaa`.
  final String color;

  /// The raw content, emote placeholders included.
  final String text;

  /// ISO 8601 from Kick; formatting it is the host's job.
  final String? createdAt;
  final List<ChatBadge> badges;
  final List<ChatPart> parts;
  final ChatReply? reply;

  /// It `@mention`s the viewer: the whole row is highlighted.
  final bool mentionsMe;

  /// How many copies this row stands for.
  final int repeats;

  /// Why the message is greyed out — `deleted`, `banned`, `timed out` or
  /// `chat cleared` — or null while it stands.
  final String? deleted;

  /// This row with an `update` op's [patch] applied: only the keys present
  /// change, and keys this build does not know are ignored.
  ChatMessage patched(Map<String, Object?> patch) => ChatMessage(
    id: id,
    msgId: msgId,
    username: username,
    color: patch['color'] is String ? patch['color']! as String : color,
    text: text,
    createdAt: createdAt,
    badges: patch.containsKey('badges')
        ? _list(patch['badges'], ChatBadge.fromJson)
        : badges,
    parts: parts,
    reply: reply,
    mentionsMe: patch['mentionsMe'] is bool
        ? patch['mentionsMe']! as bool
        : mentionsMe,
    repeats: _intOrNull(patch['repeats']) ?? repeats,
    deleted: _stringOrNull(patch['deleted']) ?? deleted,
  );
}

enum ChatLineStyle {
  /// The chat talking: joining, connected, errors.
  system,

  /// A moderation record: a ban, a timeout, an unban, a clear.
  mod,
}

final class ChatLine extends ChatRow {
  const ChatLine({
    required String id,
    required this.style,
    this.error = false,
    this.icon,
    this.segs = const [],
  }) : super(id);

  factory ChatLine.fromJson(Map<String, Object?> json) => ChatLine(
    id: json['id']! as String,
    style: json['style'] == 'mod' ? ChatLineStyle.mod : ChatLineStyle.system,
    error: json['error'] == true,
    icon: _stringOrNull(json['icon']),
    segs: _list(json['segs'], ChatSeg.fromJson),
  );

  final ChatLineStyle style;

  /// A system line reporting a failure.
  final bool error;

  /// An emoji before a moderation line.
  final String? icon;
  final List<ChatSeg> segs;
}

/// A sub, gifted subs, Kicks, a channel-point reward or a host.
final class ChatCard extends ChatRow {
  const ChatCard({
    required String id,
    required this.card,
    required this.icon,
    this.head = const [],
    this.detail = const [],
  }) : super(id);

  factory ChatCard.fromJson(Map<String, Object?> json) => ChatCard(
    id: json['id']! as String,
    card: _string(json['card']),
    icon: _string(json['icon']),
    head: _list(json['head'], ChatSeg.fromJson),
    detail: _list(json['detail'], ChatSeg.fromJson),
  );

  /// `sub`, `gift`, `kicks`, `reward` or `host`.
  final String card;
  final String icon;

  /// Who did what.
  final List<ChatSeg> head;

  /// The number that matters; may be empty.
  final List<ChatSeg> detail;
}

// --- Everything else the core reports -------------------------------------

final class ChatPin {
  const ChatPin({
    required this.color,
    this.msgId,
    this.username,
    this.text = '',
    this.parts = const [],
    this.by,
    this.expiresAt,
  });

  static ChatPin? fromJson(Object? json) => json is _Json
      ? ChatPin(
          msgId: _stringOrNull(json['msgId']),
          username: _stringOrNull(json['username']),
          color: _string(json['color'], '#53fc18'),
          text: _string(json['text']),
          parts: _list(json['parts'], ChatPart.fromJson),
          by: _stringOrNull(json['by']),
          expiresAt: _stringOrNull(json['expiresAt']),
        )
      : null;

  final String? msgId;
  final String? username;
  final String color;
  final String text;
  final List<ChatPart> parts;

  /// The moderator who pinned it.
  final String? by;
  final String? expiresAt;
}

enum ChatConnection {
  connecting,
  reconnecting,
  subscribing,
  offline,
  ok,

  /// The channel could not be joined, and an error line says why.
  failed,
}

final class ChatStatus {
  const ChatStatus({
    required this.state,
    this.text = '',
    this.level = '',
    this.live,
  });

  static ChatStatus? fromJson(Object? json) => json is _Json
      ? ChatStatus(
          state:
              ChatConnection.values.asNameMap()[json['state']] ??
              ChatConnection.ok,
          text: _string(json['text']),
          level: _string(json['level']),
          live: json['live'] is bool ? json['live']! as bool : null,
        )
      : null;

  final ChatConnection state;

  /// What to tell the viewer; empty when nothing needs saying.
  final String text;

  /// `''`, `warn` or `offline`: how to style [text].
  final String level;

  /// Null until known.
  final bool? live;
}

/// The channel as Kick resolved it.
final class ChatChannel {
  const ChatChannel({required this.slug, this.live = false});

  static ChatChannel? fromJson(Object? json) => json is _Json
      ? ChatChannel(slug: _string(json['slug']), live: json['live'] == true)
      : null;

  final String slug;
  final bool live;
}

/// A message the session has seen from one user, for their card.
final class ChatHistoryEntry {
  const ChatHistoryEntry({
    this.text = '',
    this.createdAt,
    this.parts = const [],
  });

  static ChatHistoryEntry? fromJson(Object? json) => json is _Json
      ? ChatHistoryEntry(
          text: _string(json['text']),
          createdAt: _stringOrNull(json['createdAt']),
          parts: _list(json['parts'], ChatPart.fromJson),
        )
      : null;

  final String text;
  final String? createdAt;
  final List<ChatPart> parts;
}

/// Kick's data for a user card.
final class KickUserCard {
  const KickUserCard({
    this.username,
    this.slug,
    this.profilePic,
    this.bio,
    this.followers,
    this.verified = false,
    this.createdAt,
    this.followingSince,
    this.subscribedFor,
    this.isModerator = false,
    this.isStaff = false,
    this.isChannelOwner = false,
    this.banned = false,
    this.badges = const [],
  });

  static KickUserCard? fromJson(Object? json) => json is _Json
      ? KickUserCard(
          username: _stringOrNull(json['username']),
          slug: _stringOrNull(json['slug']),
          profilePic: _stringOrNull(json['profilePic']),
          bio: _stringOrNull(json['bio']),
          followers: _intOrNull(json['followers']),
          verified: json['verified'] == true,
          createdAt: _stringOrNull(json['createdAt']),
          followingSince: _stringOrNull(json['followingSince']),
          subscribedFor: _intOrNull(json['subscribedFor']),
          isModerator: json['isModerator'] == true,
          isStaff: json['isStaff'] == true,
          isChannelOwner: json['isChannelOwner'] == true,
          banned: json['banned'] == true,
          badges: _list(json['badges'], ChatBadge.fromJson),
        )
      : null;

  final String? username;
  final String? slug;
  final String? profilePic;
  final String? bio;
  final int? followers;
  final bool verified;
  final String? createdAt;

  /// Null when not following.
  final String? followingSince;

  /// Months subscribed; 0 or null when not subscribed.
  final int? subscribedFor;
  final bool isModerator;
  final bool isStaff;
  final bool isChannelOwner;
  final bool banned;

  /// Every badge, none hidden: a card shows everything.
  final List<ChatBadge> badges;
}

enum UserCardError {
  /// Kick answered 404: no such user in this chat.
  notFound,

  /// Anything else.
  unavailable,
}

/// The settings the host draws by. BetterChat's settings object carries
/// these alongside the ones the core reads for itself (`docs/core-protocol.md`,
/// "Settings"); this is the host's half, after `sanitize`.
final class ChatViewSettings {
  const ChatViewSettings({
    this.timestamps = false,
    this.timestampSeconds = false,
    this.userCards = true,
    this.showPinned = true,
    this.collapsePinned = false,
    this.scrollback = true,
    this.fontSize = 12,
    this.fontFamilies = const [],
    this.background = '#000000',
    this.messageGap = 2,
  });

  /// [json] is a sanitized settings object, [fontStack] what
  /// `BetterChatSettings.fontFamilyCss` made of it — a CSS font stack, turned
  /// into the families to try in order.
  factory ChatViewSettings.fromJson(
    Map<String, Object?> json, {
    String fontStack = '',
  }) => ChatViewSettings(
    timestamps: json['timestamps'] == true,
    timestampSeconds: json['timestampFormat'] == 'hms',
    userCards: json['userCards'] != false,
    showPinned: json['showPinned'] != false,
    collapsePinned: json['collapsePinned'] == true,
    scrollback: json['scrollback'] != false,
    fontSize: (json['fontSize'] as num?)?.toDouble() ?? 12,
    fontFamilies: [
      for (final family in fontStack.split(','))
        if (family.trim().replaceAll('"', '') case final name
            when name.isNotEmpty)
          name,
    ],
    background: _string(json['bgColor'], '#000000'),
    messageGap: (json['messageGap'] as num?)?.toDouble() ?? 2,
  );

  final bool timestamps;
  final bool timestampSeconds;

  /// Usernames open a user card.
  final bool userCards;
  final bool showPinned;

  /// A new pin starts collapsed.
  final bool collapsePinned;

  /// Off, the list is pinned to the newest message and never held.
  final bool scrollback;
  final double fontSize;
  final List<String> fontFamilies;

  /// A CSS hex colour.
  final String background;

  /// Space between rows, in logical pixels.
  final double messageGap;
}

/// Plain text representation of message parts for the moderation log.
String chatPlainText(List<ChatPart> parts) => parts
    .map(
      (part) => switch (part) {
        ChatTextPart(:final text) => text,
        ChatEmotePart(:final name, :final count) =>
          count > 1 ? '$name ×$count' : name,
        ChatMentionPart(:final name) => '@$name',
      },
    )
    .join();

/// What a moderation log entry records.
enum ModAction {
  banned,
  timedOut,
  unbanned,
  timeoutLifted,
  chatCleared,
  deleted,
}

/// One moderation action this session saw, kept apart from the rows because
/// rows are trimmed and the log should outlive them.
final class ModLogEntry {
  const ModLogEntry({
    required this.at,
    required this.action,
    this.target,
    this.moderator,
    this.duration,
    this.text,
  });

  /// When this host saw it; Kick's events carry no time of their own here.
  final DateTime at;
  final ModAction action;
  final String? target;

  /// Only when Kick named one.
  final String? moderator;

  /// A timeout's length as the core wrote it ("10 minutes").
  final String? duration;

  /// A deleted message's text, emotes as their names.
  final String? text;

  /// The entry a `mod` line stands for, or null for an icon this build does
  /// not know.
  static ModLogEntry? fromLine(ChatLine line, DateTime at) {
    if (line.style != ChatLineStyle.mod) return null;
    final users = line.segs
        .whereType<ChatUserSeg>()
        .map((s) => s.name)
        .toList();
    final target = users.firstOrNull;
    final moderator = users.length > 1 ? users[1] : null;
    final texts = line.segs.whereType<ChatTextSeg>().map((s) => s.text).join();
    return switch (line.icon) {
      '🔨' => ModLogEntry(
        at: at,
        action: ModAction.banned,
        target: target,
        moderator: moderator,
      ),
      '⏳' => () {
        final targetIndex = line.segs.indexWhere((s) => s is ChatUserSeg);
        final textAfterTarget =
            (targetIndex != -1
                ? line.segs
                      .skip(targetIndex + 1)
                      .whereType<ChatTextSeg>()
                      .firstOrNull
                      ?.text
                : line.segs.whereType<ChatTextSeg>().firstOrNull?.text) ??
            '';
        var d = textAfterTarget;
        if (d.startsWith(' was timed out for ')) {
          d = d.substring(' was timed out for '.length);
        }
        d = d.trim();
        if (d.endsWith(' by')) {
          d = d.substring(0, d.length - 3).trim();
        }
        return ModLogEntry(
          at: at,
          action: ModAction.timedOut,
          target: target,
          moderator: moderator,
          duration: d.isEmpty ? null : d,
        );
      }(),
      '🔓' => ModLogEntry(
        at: at,
        action: texts.contains('timeout was lifted')
            ? ModAction.timeoutLifted
            : ModAction.unbanned,
        target: target,
        moderator: moderator,
      ),
      '🧹' => ModLogEntry(at: at, action: ModAction.chatCleared),
      _ => null,
    };
  }
}
