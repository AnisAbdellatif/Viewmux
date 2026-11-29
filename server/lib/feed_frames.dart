/// The BetterChat relay protocol, as one feed's state machine.
///
/// Port of the desktop app's `KickFeedFrames` (lib/data/services/chat_engine/
/// kick_feed.dart); copied rather than imported because this package must not
/// depend on Flutter. One JSON text frame per message:
///
///     {"event":"relay:connected"}       the feed has this socket
///     {"event":"relay:subscribed"}      Kick confirmed the chat feed
///     {"event":"relay:unsubscribed"}    Kick dropped, and is being remade
///     {"event":"relay:ping"} / {"event":"relay:pong"}
///     {"event":<name>,"channel":<feed>,"data":<as Kick sent it>}
library;

import 'dart:convert';

/// Turns kicksdk's callbacks into relay frames. Pure: no I/O.
///
/// Frames go to [onFrame] in order and stop for good at [close]; kicksdk calls
/// nothing back after its own close, this only makes sure of it here.
final class FeedFrames {
  FeedFrames({this.chatFeed = '', required this.onFrame});

  /// The feed whose subscription is the chat's: `relay:subscribed` follows it.
  String chatFeed;

  final void Function(String frame) onFrame;

  var _subscribed = false;
  var _closed = false;

  /// Whether Kick currently confirms the chat feed. A client joining a shared
  /// feed needs this to be told the state it missed.
  bool get isSubscribed => _subscribed;

  static const connectedFrame = '{"event":"relay:connected"}';
  static const subscribedFrame = '{"event":"relay:subscribed"}';
  static const unsubscribedFrame = '{"event":"relay:unsubscribed"}';
  static const pongFrame = '{"event":"relay:pong"}';

  /// kicksdk's `onState`. Only a change in the chat feed's subscription is a
  /// frame.
  void state(bool connected, List<String> subscribed) {
    final now = connected && subscribed.contains(chatFeed);
    if (now == _subscribed) return;
    _subscribed = now;
    _emit(now ? subscribedFrame : unsubscribedFrame);
  }

  /// kicksdk's `onEvent`: `{channel, name, data, event}`. The core parses
  /// Kick's own `data` itself, so kicksdk's typed `event` is not passed on.
  void event(Map<String, dynamic> event) {
    if (event['name'] case final String name) {
      _emit(
        jsonEncode({
          'event': name,
          'channel': event['channel'],
          'data': event['data'],
        }),
      );
    }
  }

  void close() => _closed = true;

  void _emit(String frame) {
    if (!_closed) onFrame(frame);
  }
}

/// What a client frame means to the relay.
enum ClientFrame { ping, ignored, garbage }

/// Classifies a text frame from a browser. The only frame it ever sends is
/// `relay:ping`; anything that is not a JSON object with a string `event` is
/// [ClientFrame.garbage], so the caller can drop a client that keeps sending it.
ClientFrame classifyClientFrame(String text) {
  final Object? frame;
  try {
    frame = jsonDecode(text);
  } on FormatException {
    return ClientFrame.garbage;
  }
  return switch (frame) {
    {'event': 'relay:ping'} => ClientFrame.ping,
    {'event': String _} => ClientFrame.ignored,
    _ => ClientFrame.garbage,
  };
}
