import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

/// Which BetterChat deployment the chat column frames. Production only
/// frames for origins in its `FRAME_ANCESTORS`, and the dev deployment is the
/// one that currently lists this app, so the choice is the viewer's.
enum ChatServer {
  dev('Dev', 'https://dev.betterchat.tech'),
  production('Production', 'https://betterchat.tech');

  const ChatServer(this.label, this.origin);
  final String label;
  final String origin;
}

const _storageKey = 'viewmux.chatServer';

/// Persisted in localStorage (synchronous, so the first frame already frames
/// the right server). An unknown or missing value falls back to dev.
final chatServerProvider = NotifierProvider<ChatServerController, ChatServer>(
  ChatServerController.new,
);

final class ChatServerController extends Notifier<ChatServer> {
  @override
  ChatServer build() {
    final stored = web.window.localStorage.getItem(_storageKey);
    return ChatServer.values.firstWhere(
      (s) => s.name == stored,
      orElse: () => ChatServer.dev,
    );
  }

  void select(ChatServer server) {
    web.window.localStorage.setItem(_storageKey, server.name);
    state = server;
  }
}
