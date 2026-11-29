import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_chat.dart';
import '../../ui/chat/controllers/kick_chat_reducer.dart';
import '../../ui/chat/controllers/kick_chat_state.dart';
import 'web_chat_session.dart';

/// One channel page's Kick chat: BetterChat's core running in the page, and
/// the [KickChatState] its operations build. Read-only: no sign-in, so no
/// sending. The desktop controller's twin, minus tabs and playback.
class WebKickChatController extends Notifier<KickChatState> {
  /// Riverpod hands a family notifier its argument through the constructor.
  WebKickChatController(this.channel);

  final String channel;

  WebChatSession? _session;
  StreamSubscription<List<Object?>>? _ops;

  /// Bumped by every close, so an open that finishes after its chat was
  /// closed knows to throw its session away.
  var _generation = 0;

  /// Bumped by every card opened or closed, so a slow answer for one card
  /// never lands in another.
  var _cardRequest = 0;

  @override
  KickChatState build() {
    ref.onDispose(() => unawaited(_close()));
    return KickChatState.initial;
  }

  /// Opens [channel]'s chat, unless it is the one already open (or failed
  /// to open — a protocol mismatch is not fixed by asking again).
  Future<void> open(String channel) async {
    if (state.channel == channel) return;
    // _close bumps the generation before its first await, so the state below
    // is this channel's from here on and a second open sees it.
    final closing = _close();
    final generation = _generation;
    state = KickChatState(channel: channel);
    await closing;

    final WebChatSession session;
    try {
      session = await WebChatSession.open();
    } on WebChatProtocolMismatch catch (e) {
      if (generation == _generation) state = state.copyWith(failure: '$e');
      return;
    } on Object catch (e) {
      if (generation == _generation) {
        state = state.copyWith(failure: 'The chat could not start: $e');
      }
      return;
    }
    if (generation != _generation) {
      await session.dispose();
      return;
    }

    _session = session;
    // At once, before anything can emit: the stream buffers until then, but
    // only for its single listener.
    _ops = session.ops.listen((batch) => state = reduceChatOps(state, batch));
    state = state.copyWith(settings: session.viewSettings);
    try {
      await session.start(channel);
    } on Object catch (e) {
      // The core reports joining failures itself, as an error line; this is
      // the engine going away underneath it, which a close explains.
      if (generation == _generation) {
        developer.log('Chat start failed: $e', name: 'viewmux.chat');
      }
    }
  }

  /// The viewer scrolled up to read, or came back down. While held the core
  /// keeps twice the history, and new rows wait out of view.
  void setHeld(bool held) {
    if (held == state.held) return;
    state = holdChat(state, held);
    _call((session) => session.setHeld(held));
  }

  /// Back to the newest message, trimming what was kept while held.
  void jumpToLatest() {
    setHeld(false);
    _call((session) => session.trim());
  }

  void setPinCollapsed(bool collapsed) {
    if (collapsed != state.pinCollapsed) {
      state = state.copyWith(pinCollapsed: collapsed);
    }
  }

  /// Opens [username]'s card: Kick's data (at once if fetched in the last
  /// few minutes), and what this session has seen from them, kept current
  /// while it stays open.
  Future<void> openUserCard(String username) async {
    final session = _session;
    if (session == null || !state.settings.userCards) return;
    final request = ++_cardRequest;
    final card = OpenUserCard(username: username);
    state = state.copyWith(userCard: card);
    bool stale() => request != _cardRequest || !ref.mounted;

    try {
      await session.watchUser(card.key);
      final (cached, history) = await (
        session.cachedUserCard(card.key),
        session.userHistory(card.key),
      ).wait;
      if (stale()) return;
      state = state.copyWith(
        userCard: card.copyWith(
          card: cached,
          loading: cached == null,
          history: history,
          count: history.length,
        ),
      );
      if (cached != null) return;

      final (fetched, error) = await session.userCard(username);
      if (stale()) return;
      state = state.copyWith(
        userCard: state.userCard?.copyWith(
          card: fetched,
          loading: false,
          error: error,
        ),
      );
    } on Object {
      // The engine closed under the card; there is nothing left to show.
      if (stale()) return;
      state = state.copyWith(
        userCard: state.userCard?.copyWith(
          loading: false,
          error: UserCardError.unavailable,
        ),
      );
    }
  }

  void closeUserCard() {
    _cardRequest++;
    if (state.userCard == null) return;
    state = state.copyWith(userCard: null);
    _call((session) => session.watchUser(null));
  }

  /// Fire-and-forget into the session. A call that fails because the engine
  /// closed in the meantime has nothing left to act on.
  void _call(Future<void> Function(WebChatSession session) call) {
    if (_session case final session?) {
      unawaited(call(session).catchError((Object _) {}));
    }
  }

  /// Stops the session and frees its runtime: sockets, timers and the
  /// QuickJS heap. Leaves the state alone — this also runs from `onDispose`,
  /// where there is no state to set.
  Future<void> _close() async {
    _generation++;
    _cardRequest++;
    final ops = _ops;
    final session = _session;
    _ops = null;
    _session = null;
    await ops?.cancel();
    await session?.dispose();
  }
}

final webKickChatProvider =
    NotifierProvider.family<WebKickChatController, KickChatState, String>(
      WebKickChatController.new,
    );
