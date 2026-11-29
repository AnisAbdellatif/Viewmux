import 'dart:convert';

import 'package:test/test.dart';
import 'package:viewmux_relay/feed_frames.dart';

void main() {
  const chatFeed = 'chatrooms.668.v2';
  late List<String> sent;
  late FeedFrames frames;
  setUp(() {
    sent = [];
    frames = FeedFrames(chatFeed: chatFeed, onFrame: sent.add);
  });

  test('subscribed follows the chat feed alone, and only its changes', () {
    frames
      ..state(true, const [])
      ..state(true, const ['chatrooms.668'])
      ..state(true, const ['chatrooms.668', chatFeed])
      ..state(true, const [chatFeed, 'channel_4'])
      ..state(false, const [])
      ..state(false, const [])
      ..state(true, const [chatFeed]);
    expect(sent.map((f) => jsonDecode(f)['event']), [
      'relay:subscribed',
      'relay:unsubscribed',
      'relay:subscribed',
    ]);
    expect(frames.isSubscribed, isTrue);
  });

  test('a feed listed while disconnected is not a subscription', () {
    frames.state(false, const [chatFeed]);
    expect(sent, isEmpty);
  });

  test('events pass data through untouched; nameless ones are dropped', () {
    const data = '{"content":"hi"}';
    frames
      ..event({'channel': chatFeed, 'name': 'Msg', 'data': data, 'event': {}})
      ..event({'channel': chatFeed, 'data': data});
    expect(sent.map(jsonDecode), [
      {'event': 'Msg', 'channel': chatFeed, 'data': data},
    ]);
  });

  test('nothing is emitted after close', () {
    frames
      ..close()
      ..state(true, const [chatFeed]);
    expect(sent, isEmpty);
  });

  test('classifyClientFrame', () {
    expect(classifyClientFrame('{"event":"relay:ping"}'), ClientFrame.ping);
    expect(classifyClientFrame('{"event":"x"}'), ClientFrame.ignored);
    for (final g in ['nope', '[1]', '"relay:ping"', '{"event":1}']) {
      expect(classifyClientFrame(g), ClientFrame.garbage, reason: g);
    }
  });
}
