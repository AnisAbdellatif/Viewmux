import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/chat_engine/kick_feed.dart';

/// The bridge between kicksdk's `connectChat` and BetterChat's relay frames,
/// fed by hand: no engine, no native library, no network.
void main() {
  group('parseKickFeedUrl', () {
    test('reads the ids FeedRelay appends to the sentinel', () {
      // FeedRelay's url(): base + '?chatroom=<id>' + '&channel=<id>'.
      expect(parseKickFeedUrl('$kickFeedUrl?chatroom=668&channel=4'), (
        chatroomId: 668,
        channelId: 4,
      ));
      expect(parseKickFeedUrl('$kickFeedUrl?chatroom=668'), (
        chatroomId: 668,
        channelId: null,
      ));
      // As app.js reads it: a bad channel id only loses the channel's events.
      expect(parseKickFeedUrl('$kickFeedUrl?chatroom=668&channel=x'), (
        chatroomId: 668,
        channelId: null,
      ));
    });

    test('a sentinel without a chatroom is malformed', () {
      for (final url in [
        kickFeedUrl,
        '$kickFeedUrl?channel=4',
        '$kickFeedUrl?chatroom=abc',
        '$kickFeedUrl?chatroom=0',
      ]) {
        expect(() => parseKickFeedUrl(url), throwsFormatException, reason: url);
      }
    });

    test('anything else is a real socket, not the feed', () {
      for (final url in [
        'wss://kick.com/feed?chatroom=668',
        'ws://127.0.0.1:8080/realtime?chatroom=668',
        'kicksdk://feed?chatroom=668',
        'kicksdk:feeds?chatroom=668',
        'KICKSDK-feed?chatroom=668',
        '',
      ]) {
        expect(parseKickFeedUrl(url), isNull, reason: url);
      }
    });
  });

  test('kicksdk\'s connectChat is the app\'s connector', () {
    // Compile-time, mostly: the callbacks ChatEngine hands over are the ones
    // connectKicksdkFeed passes to kicksdk. Never called, so nothing connects.
    const KickFeedConnector connector = connectKicksdkFeed;
    expect(connector, isNotNull);
  });

  group('KickFeedFrames', () {
    const chatFeed = 'chatrooms.668.v2';
    late List<String> sent;
    late KickFeedFrames frames;

    setUp(() {
      sent = [];
      frames = KickFeedFrames(chatFeed: chatFeed, onFrame: sent.add);
    });

    List<Object?> decoded() => [for (final f in sent) jsonDecode(f)];

    test('open says relay:connected, in the relay\'s own encoding', () {
      frames.open();
      expect(sent, ['{"event":"relay:connected"}']);
    });

    test('subscribed follows the chat feed alone, and only its changes', () {
      frames
        // Connected, nothing confirmed yet.
        ..state(true, const [])
        // Another feed first: not the chat.
        ..state(true, const ['chatrooms.668'])
        ..state(true, const ['chatrooms.668', chatFeed])
        // More feeds confirmed: no change for the chat.
        ..state(true, const ['chatrooms.668', chatFeed, 'channel_4'])
        // Kick dropped; kicksdk is remaking the connection.
        ..state(false, const [])
        ..state(false, const [])
        ..state(true, const ['chatrooms.668'])
        ..state(true, const [chatFeed]);
      expect(decoded(), [
        {'event': 'relay:subscribed'},
        {'event': 'relay:unsubscribed'},
        {'event': 'relay:subscribed'},
      ]);
    });

    test('a feed listed while disconnected is not a subscription', () {
      frames.state(false, const [chatFeed]);
      expect(sent, isEmpty);
    });

    test('a Kick event goes on as the relay passes it', () {
      const data =
          '{"id":"m-bob","chatroom_id":668,"content":"hi all","type":"message"}';
      frames
        ..event({
          'channel': chatFeed,
          'name': r'App\Events\ChatMessageEvent',
          'data': data,
          'event': {'type': 'chat_message', 'content': 'hi all'},
        })
        // Data Kick sent as an object stays an object.
        ..event({
          'channel': 'channel.4',
          'name': r'App\Events\StreamerIsLive',
          'data': {
            'livestream': {'id': 1},
          },
          'event': {'type': 'unknown'},
        })
        // Nameless: nothing the core could route.
        ..event({'channel': chatFeed, 'data': data});
      expect(decoded(), [
        {
          'event': r'App\Events\ChatMessageEvent',
          'channel': chatFeed,
          // Still Kick's JSON string: FeedRelay parses it, as it does the
          // relay's. kicksdk's typed `event` is not passed on.
          'data': data,
        },
        {
          'event': r'App\Events\StreamerIsLive',
          'channel': 'channel.4',
          'data': {
            'livestream': {'id': 1},
          },
        },
      ]);
    });

    test('the core\'s ping is answered; nothing else it sends is', () {
      frames
        ..receive('{"event":"relay:ping"}')
        ..receive('{"event":"relay:pong"}')
        ..receive('{"event":"pusher:ping","data":{}}')
        ..receive('not json')
        ..receive('[1, 2]')
        ..receive('"relay:ping"');
      expect(sent, ['{"event":"relay:pong"}']);
    });

    test('nothing comes out after close', () {
      frames
        ..open()
        ..close()
        ..open()
        ..state(true, const [chatFeed])
        ..event({'channel': chatFeed, 'name': 'x', 'data': '{}'})
        ..receive('{"event":"relay:ping"}');
      expect(frames.isClosed, isTrue);
      expect(sent, ['{"event":"relay:connected"}']);
    });
  });
}
