/// Kick's chat feed for the chat engine, from kicksdk, dressed as the
/// BetterChat relay the core expects.
///
/// Kick's realtime server (Centrifugo since 2026-10-13) refuses a WebSocket
/// whose Origin is not `https://kick.com`, so the core cannot simply be handed
/// a socket to it. BetterChat's `FeedRelay` (kick.js) speaks a small relay
/// protocol instead — one JSON text frame per message:
///
///     {"event":"relay:connected"}       the feed has this socket
///     {"event":"relay:subscribed"}      Kick confirmed the chat feed
///     {"event":"relay:unsubscribed"}    Kick dropped, and is being remade
///     {"event":"relay:ping"} / {"event":"relay:pong"}
///     {"event":<name>,"channel":<feed>,"data":<as Kick sent it>}
///
/// Viewmux sets the core's `realtimeUrl` to [kickFeedUrl]. When the core opens
/// a socket there, `ChatEngine` opens no socket at all: it calls a
/// [KickFeedConnector] — kicksdk's `connectChat`, which holds the real
/// connection with the right Origin and reconnects by itself — and
/// [KickFeedFrames] turns what kicksdk reports into the frames above. This is
/// the same thing BetterChat's server relay (`betterchat/relay.py`) and the
/// KickPlus extension (app.js, `ParentFeedSocket`) do, in process.
library;

import 'dart:convert';

import 'package:kicksdk/io.dart' as kicksdk;

export 'package:kicksdk/io.dart' show ChatDrop;

/// The `realtimeUrl` that means "Kick's feed, through kicksdk". Not a network
/// address: nothing ever resolves or connects to it. FeedRelay appends
/// `?chatroom=<id>&channel=<id>` to it.
const kickFeedUrl = 'kicksdk:feed';

/// Which chat a [kickFeedUrl] socket is for.
typedef KickFeedTarget = ({int chatroomId, int? channelId});

/// Reads the chat out of a socket URL the core opened. Null when [url] is not
/// a [kickFeedUrl] at all; [FormatException] when it is one without a usable
/// chatroom id.
KickFeedTarget? parseKickFeedUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'kicksdk' ||
      uri.hasAuthority ||
      uri.path != 'feed') {
    return null;
  }
  final query = uri.queryParameters;
  final chatroom = int.tryParse(query['chatroom'] ?? '');
  if (chatroom == null || chatroom <= 0) {
    throw FormatException('No chatroom id in the chat feed URL', url);
  }
  // As app.js's ParentFeedSocket reads it: a missing or bad channel id only
  // costs the channel's own events (live/offline, Kicks), not the chat.
  final channel = int.tryParse(query['channel'] ?? '');
  return (
    chatroomId: chatroom,
    channelId: channel != null && channel > 0 ? channel : null,
  );
}

/// kicksdk's side of one feed: the name of the chat feed among the ones it
/// joined (Kick confirming that one is what "subscribed" means), and how to
/// let go of it.
typedef KickFeedConnection = ({String chatFeed, void Function() close});

/// Opens Kick's feed for [target]. The callbacks are kicksdk's `connectChat`
/// ones; none may be called before this returns, and none after the
/// connection's `close`.
///
/// `onDropInfo` gets every connection lost or not made, with the wait before
/// the next attempt: the feed never gives up on its own, so a terminal close
/// (Kick refusing this client) is a wait of minutes, not an end. `onError`
/// gets what the feed carried on through: a callback that threw, a token
/// refresh that failed.
typedef KickFeedConnector = KickFeedConnection Function(
  KickFeedTarget target, {
  required void Function(Map<String, dynamic> event) onEvent,
  required void Function(bool connected, List<String> subscribed) onState,
  required void Function(kicksdk.ChatDrop drop) onDropInfo,
  required void Function(Object error, StackTrace stack) onError,
});

/// The app's [KickFeedConnector]: kicksdk's `connectChat` over dart:io.
///
/// kicksdk fetches the server address and a guest token, opens the socket
/// with `Origin: https://kick.com`, runs the Centrifugo session and reconnects
/// with backoff — none of it through the chat engine's `HttpClient`, so none
/// of it through `ChatHostPolicy`. What reaches the core is only what kicksdk
/// parsed out of Kick's feed for the one chatroom the core named.
///
/// It reconnects until closed, whatever Kick says: 1 s doubling to 30 s for
/// an ordinary drop, and 5, 10, 20, then 30 minutes as a new guest client
/// after terminal closes in a row (docs/KICK.md §6.1 in kicksdk). kicksdk's
/// own defaults are taken for the request timeout (10 s) and the backoff.
KickFeedConnection connectKicksdkFeed(
  KickFeedTarget target, {
  required void Function(Map<String, dynamic> event) onEvent,
  required void Function(bool connected, List<String> subscribed) onState,
  required void Function(kicksdk.ChatDrop drop) onDropInfo,
  required void Function(Object error, StackTrace stack) onError,
}) {
  // kicksdk knows which feeds Kick's own page joins for a chat; the chat
  // feed (`chatrooms.<id>.v2`) comes first.
  final feeds = kicksdk.Realtime.chatChannels(
    target.chatroomId,
    target.channelId,
  );
  final chat = kicksdk.connectChat(
    chatroomId: target.chatroomId,
    channelId: target.channelId,
    channels: feeds,
    onEvent: onEvent,
    onState: onState,
    onDropInfo: onDropInfo,
    // Without it kicksdk prints these to stderr, which nobody reads.
    onError: onError,
  );
  return (chatFeed: feeds.first, close: chat.close);
}

/// Turns kicksdk's callbacks into BetterChat relay frames, and answers the
/// core's keepalive. Pure: no I/O, so it can be fed fake events in a test.
///
/// Frames go to [onFrame] as JSON text, in order, and stop for good at
/// [close]. kicksdk calls nothing back after its own `close` (from 0.2.0), so
/// this only makes sure of it here: once the core has been told its socket
/// closed, no frame may follow on it.
final class KickFeedFrames {
  KickFeedFrames({required this.chatFeed, required this.onFrame});

  /// The feed whose subscription is the chat's: `relay:subscribed` follows it.
  final String chatFeed;

  final void Function(String frame) onFrame;

  var _subscribed = false;
  var _closed = false;

  bool get isClosed => _closed;

  /// The socket is open: what the relay says first.
  void open() => _emit(const {'event': 'relay:connected'});

  /// kicksdk's `onState`. Only a change in the chat feed's subscription is a
  /// frame, as the relay sends it: subscribed when Kick confirms it,
  /// unsubscribed when it is lost (the connection dropped and kicksdk is
  /// remaking it).
  void state(bool connected, List<String> subscribed) {
    final now = connected && subscribed.contains(chatFeed);
    if (now == _subscribed) return;
    _subscribed = now;
    _emit({'event': now ? 'relay:subscribed' : 'relay:unsubscribed'});
  }

  /// kicksdk's `onEvent`: `{channel, name, data, event}`. The core parses
  /// Kick's own `data` itself (a JSON string, usually), so kicksdk's typed
  /// `event` is not passed on.
  void event(Map<String, dynamic> event) {
    if (event['name'] case final String name) {
      _emit({
        'event': name,
        'channel': event['channel'],
        'data': event['data'],
      });
    }
  }

  /// A frame the core sent. The only one it sends is `relay:ping`, after a
  /// minute without traffic; kicksdk keeps Kick's connection alive itself,
  /// so the answer is immediate.
  void receive(String text) {
    final Object? frame;
    try {
      frame = jsonDecode(text);
    } on FormatException {
      return;
    }
    if (frame case {'event': 'relay:ping'}) {
      _emit(const {'event': 'relay:pong'});
    }
  }

  void close() => _closed = true;

  void _emit(Map<String, Object?> frame) {
    if (!_closed) onFrame(jsonEncode(frame));
  }
}
