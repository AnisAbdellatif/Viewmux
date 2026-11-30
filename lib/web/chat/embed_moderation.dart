import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_chat.dart';
import '../../ui/chat/controllers/kick_chat_state.dart';

/// What BetterChat's embedded page posts to us (its docs/embed-protocol.md).
sealed class EmbedMessage {
  const EmbedMessage();
}

final class EmbedReady extends EmbedMessage {
  const EmbedReady();
}

final class EmbedModeration extends EmbedMessage {
  const EmbedModeration(this.entry);

  final ModLogEntry entry;
}

const embedProtocolVersion = 1;

/// [data] is the message's data after `dartify()`. Returns null for anything
/// that is not a well-formed v1 message; never throws.
EmbedMessage? parseEmbedMessage(Object? data, DateTime at) {
  if (data is! Map) return null;
  if (data['source'] != 'betterchat') return null;
  final v = data['v'];
  if (v is! num || v != embedProtocolVersion) return null;

  final type = data['type'];
  if (type == 'ready') return const EmbedReady();
  if (type != 'moderation') return null;

  final entryRaw = data['entry'];
  if (entryRaw is! Map) return null;

  final actionRaw = entryRaw['action'];
  if (actionRaw is! String) return null;
  final action = ModAction.values.asNameMap()[actionRaw];
  if (action == null) return null;

  String? str(String key, int max) {
    if (!entryRaw.containsKey(key)) return null;
    final val = entryRaw[key];
    if (val == null) return null;
    if (val is! String) throw const _Invalid();
    final trimmed = val.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > max) throw const _Invalid();
    return trimmed;
  }

  try {
    final target = str('target', 64);
    final moderator = str('moderator', 64);
    final duration = str('duration', 64);

    String? text;
    if (entryRaw.containsKey('text')) {
      final textVal = entryRaw['text'];
      if (textVal != null) {
        if (textVal is! String) return null;
        final trimmed = textVal.trim();
        if (trimmed.isEmpty) {
          text = null;
        } else if (textVal.length > 500) {
          text = '${textVal.substring(0, 500)}…';
        } else {
          text = textVal;
        }
      }
    }

    if (action != ModAction.chatCleared && target == null) {
      return null;
    }

    final (
      entryTarget,
      entryModerator,
      entryDuration,
      entryText,
    ) = switch (action) {
      ModAction.chatCleared => (null, null, null, null),
      ModAction.deleted => (target, null, null, text),
      ModAction.timedOut => (target, moderator, duration, null),
      ModAction.banned ||
      ModAction.unbanned ||
      ModAction.timeoutLifted => (target, moderator, null, null),
    };

    return EmbedModeration(
      ModLogEntry(
        at: at,
        action: action,
        target: entryTarget,
        moderator: entryModerator,
        duration: entryDuration,
        text: entryText,
      ),
    );
  } on _Invalid {
    return null;
  }
}

final class _Invalid implements Exception {
  const _Invalid();
}

/// One framed chat's log, since that frame loaded. [ready] is whether the
/// page has said it speaks the protocol; an older deployment never does.
@immutable
final class WebModLog {
  const WebModLog({this.ready = false, this.entries = const []});

  final bool ready;
  final List<ModLogEntry> entries;
}

/// Keyed by the frame's view type (server + channel), so a new frame starts a
/// new log. autoDispose: it lives exactly as long as the panel showing the frame.
final webModLogProvider = NotifierProvider.autoDispose
    .family<WebModLogController, WebModLog, String>(WebModLogController.new);

final class WebModLogController extends Notifier<WebModLog> {
  WebModLogController(this.frame);

  final String frame;

  @override
  WebModLog build() => const WebModLog();

  void receive(EmbedMessage message) {
    switch (message) {
      case EmbedReady():
        state = WebModLog(ready: true, entries: state.entries);
      case EmbedModeration(:final entry):
        state = WebModLog(
          ready: true,
          entries: [
            entry,
            ...state.entries,
          ].take(KickChatState.modLogLimit).toList(),
        );
    }
  }
}
