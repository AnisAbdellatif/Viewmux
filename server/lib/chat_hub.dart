/// One kicksdk connection per chat, shared by every browser watching it.
///
/// Kick's guest-token limits are per server IP, so a connection per browser
/// would not scale; the hub reference-counts instead.
library;

import 'dart:async';

import 'feed_frames.dart';

/// Which chat a feed is for. [channelId] only costs the channel's own events
/// (live/offline) when absent.
typedef FeedKey = ({int chatroomId, int? channelId});

/// kicksdk's side of one feed: the name of the chat feed among the ones it
/// joined, and how to let go of it.
typedef ChatLink = ({String chatFeed, void Function() close});

/// Opens Kick's feed. Injectable so tests never touch the network. No callback
/// may fire before this returns or after the link's `close`.
typedef ConnectChat = ChatLink Function(
  FeedKey key, {
  required void Function(Map<String, dynamic> event) onEvent,
  required void Function(bool connected, List<String> subscribed) onState,
  required void Function(String description, {required bool terminal}) onDrop,
  required void Function(Object error) onError,
});

/// A browser's seat on a shared feed.
final class HubClient {
  HubClient._(this._hub, this._entry, this._send);

  final ChatHub _hub;
  final _Entry _entry;
  final void Function(String frame) _send;
  var _left = false;
  var _garbage = 0;

  /// Garbage frames tolerated before the client is dropped.
  static const maxGarbage = 3;

  /// Handles a text frame from the browser. False means drop this client.
  bool receive(String text) {
    switch (classifyClientFrame(text)) {
      case ClientFrame.ping:
        _send(FeedFrames.pongFrame);
      case ClientFrame.ignored:
        break;
      case ClientFrame.garbage:
        if (++_garbage >= maxGarbage) return false;
    }
    return true;
  }

  void leave() {
    if (_left) return;
    _left = true;
    _hub._leave(_entry, this);
  }
}

final class ChatHub {
  ChatHub({
    required this.connect,
    this.grace = const Duration(seconds: 30),
    this.log,
  });

  final ConnectChat connect;

  /// How long a feed outlives its last client, so a page reload does not
  /// churn Kick's guest tokens.
  final Duration grace;

  final void Function(String line)? log;

  final _entries = <FeedKey, _Entry>{};

  int get openFeeds => _entries.length;

  /// Seats a client on the feed for [key], opening it if needed. The client is
  /// told `relay:connected` and, if Kick already confirmed the chat feed,
  /// `relay:subscribed`. [send] must not throw.
  HubClient join(FeedKey key, void Function(String frame) send) {
    final entry = _entries[key] ?? _open(key);
    entry.graceTimer?.cancel();
    entry.graceTimer = null;
    final client = HubClient._(this, entry, send);
    entry.clients.add(client);
    send(FeedFrames.connectedFrame);
    if (entry.frames.isSubscribed) send(FeedFrames.subscribedFrame);
    return client;
  }

  /// Closes every feed now, for shutdown.
  void closeAll() {
    for (final e in _entries.values.toList()) {
      _close(e);
    }
  }

  _Entry _open(FeedKey key) {
    final entry = _Entry(key);
    entry.frames = FeedFrames(
      onFrame: (frame) {
        for (final c in entry.clients.toList()) {
          c._send(frame);
        }
      },
    );
    // Entry registered before connecting so a connector that fails fast on a
    // callback still finds it.
    _entries[key] = entry;
    // The chat feed's name comes from the connector; it never calls back
    // before returning, so setting it afterwards is in time.
    entry.link = connect(
      key,
      onEvent: entry.frames.event,
      onState: entry.frames.state,
      onDrop: (d, {required terminal}) =>
          log?.call('kick drop ${_k(key)}${terminal ? ' (terminal)' : ''}: $d'),
      onError: (e) => log?.call('kick error ${_k(key)}: $e'),
    );
    entry.frames.chatFeed = entry.link.chatFeed;
    log?.call('feed open ${_k(key)}');
    return entry;
  }

  void _leave(_Entry entry, HubClient client) {
    entry.clients.remove(client);
    if (entry.clients.isNotEmpty || entry.closed) return;
    entry.graceTimer = Timer(grace, () => _close(entry));
  }

  void _close(_Entry entry) {
    if (entry.closed) return;
    entry.closed = true;
    entry.graceTimer?.cancel();
    entry.frames.close();
    entry.link.close();
    _entries.remove(entry.key);
    log?.call('feed close ${_k(entry.key)}');
  }

  static String _k(FeedKey k) => '${k.chatroomId}/${k.channelId ?? '-'}';
}

final class _Entry {
  _Entry(this.key);
  final FeedKey key;
  final clients = <HubClient>{};
  late final FeedFrames frames;
  late final ChatLink link;
  Timer? graceTimer;
  var closed = false;
}
