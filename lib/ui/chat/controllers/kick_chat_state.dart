import 'package:flutter/foundation.dart';

import '../../../domain/models/kick_chat.dart';

/// Marks a `copyWith` argument as "leave this one alone", for the fields
/// where null is a real value.
const Object _keep = Object();

/// The user card the viewer has open, and what is known of it so far.
@immutable
final class OpenUserCard {
  const OpenUserCard({
    required this.username,
    this.card,
    this.loading = true,
    this.error,
    this.history = const [],
    this.count = 0,
  });

  /// As the viewer clicked it.
  final String username;

  /// Kick's data, or null while loading or when Kick could not be asked.
  final KickUserCard? card;
  final bool loading;
  final UserCardError? error;

  /// What the session has seen from them, newest first, at most
  /// [historyLimit]. Grows while the card is open: the core sends each new
  /// message from a watched user as a `history` op.
  final List<ChatHistoryEntry> history;

  /// How many messages the session holds for them.
  final int count;

  /// The most lines a card shows, and the most the core keeps per user.
  static const historyLimit = 25;

  /// The lowercased name the core keys users by.
  String get key => username.toLowerCase();

  OpenUserCard copyWith({
    Object? card = _keep,
    bool? loading,
    Object? error = _keep,
    List<ChatHistoryEntry>? history,
    int? count,
  }) => OpenUserCard(
    username: username,
    card: identical(card, _keep) ? this.card : card as KickUserCard?,
    loading: loading ?? this.loading,
    error: identical(error, _keep) ? this.error : error as UserCardError?,
    history: history ?? this.history,
    count: count ?? this.count,
  );
}

/// Everything one tab's Kick chat shows, built from the core's operations by
/// `reduceChatOps`.
///
/// [rows] mirrors the list the core believes the host is drawing, oldest
/// first, so the core's trims, removals and updates always find their rows.
/// While the viewer has scrolled up ([held]) the newest [heldBack] rows are
/// kept out of view — the list stands still under the reader instead of
/// growing beneath them — and come in when they return to the bottom.
@immutable
final class KickChatState {
  const KickChatState({
    this.channel,
    this.failure,
    this.settings = const ChatViewSettings(),
    this.rows = const [],
    this.held = false,
    this.heldBack = 0,
    this.unseen = 0,
    this.verified = const {},
    this.pin,
    this.pinCollapsed = false,
    this.status,
    this.channelInfo,
    this.userCard,
    this.modLog = const [],
  });

  /// The most moderation actions kept for one chat session.
  static const modLogLimit = 200;

  /// Nothing open: the tab's video is not a Kick channel, or its chat
  /// column has never been opened.
  static const initial = KickChatState();

  /// The slug the chat was opened for.
  final String? channel;

  /// Why the chat could not run at all — the bundled core speaks a protocol
  /// this build does not, say. Joining failures are not this: the core
  /// reports those itself, as an error line.
  final String? failure;

  final ChatViewSettings settings;
  final List<ChatRow> rows;

  /// The viewer has scrolled up to read; the core keeps twice the history
  /// meanwhile.
  final bool held;

  /// How many of the newest [rows] arrived while [held] and are not drawn
  /// yet.
  final int heldBack;

  /// How many of those are messages, for the "N new messages" pill.
  final int unseen;

  /// Mention keys a `verify` op confirmed after their parts were sent. A
  /// mention is drawn as one if its part says so or its key is here, which
  /// is what lets one op reach every row, the pin and an open card at once.
  final Set<String> verified;

  final ChatPin? pin;

  /// The viewer folded the pin away. Every new pin starts in the state the
  /// `collapsePinned` setting asks for.
  final bool pinCollapsed;
  final ChatStatus? status;
  final ChatChannel? channelInfo;
  final OpenUserCard? userCard;

  /// Moderation actions since this chat was opened, newest first, at most
  /// [modLogLimit]. Session-only: Kick sends no history of them.
  final List<ModLogEntry> modLog;

  /// How many of [rows], from the oldest, are drawn.
  int get visibleCount => rows.length - heldBack;

  bool isVerified(ChatMentionPart part) =>
      part.verified || verified.contains(part.key);

  KickChatState copyWith({
    Object? channel = _keep,
    Object? failure = _keep,
    ChatViewSettings? settings,
    List<ChatRow>? rows,
    bool? held,
    int? heldBack,
    int? unseen,
    Set<String>? verified,
    Object? pin = _keep,
    bool? pinCollapsed,
    Object? status = _keep,
    Object? channelInfo = _keep,
    Object? userCard = _keep,
    List<ModLogEntry>? modLog,
  }) => KickChatState(
    channel: identical(channel, _keep) ? this.channel : channel as String?,
    failure: identical(failure, _keep) ? this.failure : failure as String?,
    settings: settings ?? this.settings,
    rows: rows ?? this.rows,
    held: held ?? this.held,
    heldBack: heldBack ?? this.heldBack,
    unseen: unseen ?? this.unseen,
    verified: verified ?? this.verified,
    pin: identical(pin, _keep) ? this.pin : pin as ChatPin?,
    pinCollapsed: pinCollapsed ?? this.pinCollapsed,
    status: identical(status, _keep) ? this.status : status as ChatStatus?,
    channelInfo: identical(channelInfo, _keep)
        ? this.channelInfo
        : channelInfo as ChatChannel?,
    userCard: identical(userCard, _keep)
        ? this.userCard
        : userCard as OpenUserCard?,
    modLog: modLog ?? this.modLog,
  );
}
