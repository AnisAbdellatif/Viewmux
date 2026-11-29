/// The one file that touches kicksdk (and so its native library), kept apart
/// so the hub and its tests never load it.
library;

import 'package:kicksdk/io.dart' as kicksdk;

import 'chat_hub.dart';

/// The real connector: kicksdk's `connectChat` over dart:io, which sets the
/// `Origin: https://kick.com` Kick insists on and reconnects by itself.
ChatLink connectKicksdk(
  FeedKey key, {
  required void Function(Map<String, dynamic> event) onEvent,
  required void Function(bool connected, List<String> subscribed) onState,
  required void Function(String description, {required bool terminal}) onDrop,
  required void Function(Object error) onError,
}) {
  final feeds = kicksdk.Realtime.chatChannels(key.chatroomId, key.channelId);
  final chat = kicksdk.connectChat(
    chatroomId: key.chatroomId,
    channelId: key.channelId,
    channels: feeds,
    onEvent: onEvent,
    onState: onState,
    onDropInfo: (d) => onDrop(d.toString(), terminal: d.terminal),
    onError: (e, _) => onError(e),
  );
  return (chatFeed: feeds.first, close: chat.close);
}
