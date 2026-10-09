import 'package:flutter/foundation.dart';

/// Raised when chat script code asks the host for a URL it may not reach.
final class ChatHostDenied implements Exception {
  const ChatHostDenied(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Which hosts the chat engine's `fetch` and `WebSocket` may reach.
///
/// The engine runs third-party-shaped script code with a real network stack
/// behind it, so the allow-list is the whole defence against it becoming a
/// general proxy: Kick's API on `kick.com` and its subdomains, and Pusher's
/// regional socket hosts (`ws-us2.pusher.com`), over TLS only. Checked on
/// every hop of a redirect, not just the first URL.
@immutable
final class ChatHostPolicy {
  const ChatHostPolicy() : _allowLoopback = false;

  /// Also admits plain `http`/`ws` to 127.0.0.1, ::1 and localhost, so tests
  /// can point the engine at a local server. Never use this in the app.
  @visibleForTesting
  const ChatHostPolicy.allowingLoopback() : _allowLoopback = true;

  final bool _allowLoopback;

  static final _pusherHost = RegExp(r'^ws-[a-z0-9-]+\.pusher\.com$');

  /// Throws [ChatHostDenied] unless [uri] may be fetched.
  void checkHttp(Uri uri) => _check(uri, secure: 'https', plain: 'http');

  /// Throws [ChatHostDenied] unless a socket may be opened to [uri].
  void checkSocket(Uri uri) => _check(uri, secure: 'wss', plain: 'ws');

  void _check(Uri uri, {required String secure, required String plain}) {
    final host = uri.host.toLowerCase();
    if (_allowLoopback && _isLoopback(host) && uri.scheme == plain) return;
    if (uri.scheme != secure) {
      throw ChatHostDenied('Chat may not use ${uri.scheme}: URLs ($uri).');
    }
    if (uri.userInfo.isNotEmpty) {
      throw ChatHostDenied('Chat may not send credentials in a URL ($host).');
    }
    final allowed =
        host == 'kick.com' ||
        host.endsWith('.kick.com') ||
        _pusherHost.hasMatch(host);
    if (!allowed) throw ChatHostDenied('Chat may not reach $host.');
  }

  static bool _isLoopback(String host) =>
      host == '127.0.0.1' ||
      host == 'localhost' ||
      host == '::1' ||
      host == '[::1]';
}
