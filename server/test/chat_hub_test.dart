import 'package:test/test.dart';
import 'package:viewmux_relay/chat_hub.dart';

const key = (chatroomId: 668, channelId: 4);
const chatFeed = 'chatrooms.668.v2';

final class FakeKick {
  var opened = 0;
  var closed = 0;
  late void Function(Map<String, dynamic>) onEvent;
  late void Function(bool, List<String>) onState;

  ChatLink connect(
    FeedKey k, {
    required void Function(Map<String, dynamic> event) onEvent,
    required void Function(bool connected, List<String> subscribed) onState,
    required void Function(String, {required bool terminal}) onDrop,
    required void Function(Object error) onError,
  }) {
    opened++;
    this.onEvent = onEvent;
    this.onState = onState;
    return (chatFeed: chatFeed, close: () => closed++);
  }
}

void main() {
  late FakeKick kick;
  late ChatHub hub;
  setUp(() {
    kick = FakeKick();
    hub = ChatHub(
      connect: kick.connect,
      grace: const Duration(milliseconds: 40),
    );
  });

  test('clients share one connection and all get events', () {
    final a = <String>[], b = <String>[];
    hub.join(key, a.add);
    hub.join(key, b.add);
    expect(kick.opened, 1);
    expect(a, ['{"event":"relay:connected"}']);
    kick.onEvent({'channel': chatFeed, 'name': 'M', 'data': 'd'});
    expect(a.length, 2);
    expect(b.last, a.last);
  });

  test('a late joiner is told the subscription it missed', () {
    final a = <String>[], b = <String>[];
    hub.join(key, a.add);
    kick.onState(true, const [chatFeed]);
    hub.join(key, b.add);
    expect(b, ['{"event":"relay:connected"}', '{"event":"relay:subscribed"}']);
    kick.onState(false, const []);
    expect(a.last, '{"event":"relay:unsubscribed"}');
    expect(b.last, '{"event":"relay:unsubscribed"}');
  });

  test('ping is answered to the pinger only', () {
    final a = <String>[], b = <String>[];
    final ca = hub.join(key, a.add);
    hub.join(key, b.add);
    expect(ca.receive('{"event":"relay:ping"}'), isTrue);
    expect(a.last, '{"event":"relay:pong"}');
    expect(b, hasLength(1));
  });

  test('garbage gets a client dropped after a few frames', () {
    final c = hub.join(key, (_) {});
    expect(c.receive('x'), isTrue);
    expect(c.receive('x'), isTrue);
    expect(c.receive('x'), isFalse);
  });

  test(
    'closes after the grace period, not before; rejoin cancels it',
    () async {
      final c = hub.join(key, (_) {});
      c.leave();
      c.leave(); // idempotent
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(kick.closed, 0);
      hub.join(key, (_) {});
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(kick.closed, 0);
      expect(hub.openFeeds, 1);
    },
  );

  test(
    'reopens on demand after closing, and goes silent once closed',
    () async {
      final a = <String>[];
      hub.join(key, a.add).leave();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(kick.closed, 1);
      expect(hub.openFeeds, 0);
      final n = a.length;
      kick.onEvent({'channel': chatFeed, 'name': 'M', 'data': 'd'});
      expect(a.length, n);
      hub.join(key, (_) {});
      expect(kick.opened, 2);
    },
  );

  test('different chats do not share', () {
    hub.join(key, (_) {});
    hub.join((chatroomId: 1, channelId: null), (_) {});
    expect(kick.opened, 2);
  });
}
