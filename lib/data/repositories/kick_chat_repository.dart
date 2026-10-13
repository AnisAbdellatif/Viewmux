import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../../domain/models/kick_chat.dart';
import '../services/chat_engine/chat_engine.dart';

/// Raised when the bundled BetterChat core speaks a protocol version this
/// build was not written against. Drawing it anyway would misrender rather
/// than fail, so the chat refuses and says why.
final class ChatProtocolMismatch implements Exception {
  const ChatProtocolMismatch(this.message);

  final String message;

  @override
  String toString() => message;
}

/// BetterChat's chat core, vendored under `assets/betterchat/` by
/// `tool/sync_betterchat.sh`, and the sessions it runs.
///
/// Each [open] is a fresh [ChatEngine] — a QuickJS runtime of its own — with
/// the scripts loaded, the protocol version checked, `defaults.json` handed
/// to settings.js, and the viewer's settings sanitized against it.
final class KickChatRepository {
  KickChatRepository({
    AssetBundle? assets,
    ChatHostPolicy policy = const ChatHostPolicy(),
    Map<String, Object?> userSettings = const {},
    Map<String, Object?> configOverrides = const {},
    KickFeedConnector connectFeed = connectKicksdkFeed,
  }) : _assets = assets,
       _policy = policy,
       _userSettings = userSettings,
       _configOverrides = configOverrides,
       _connectFeed = connectFeed;

  static const _defaultsAsset = 'assets/betterchat/defaults.json';
  static const _versionAsset = 'assets/betterchat/VERSION';

  final AssetBundle? _assets;
  final ChatHostPolicy _policy;

  /// The viewer's own BetterChat settings, before sanitizing. Empty for now,
  /// so every chat runs on BetterChat's defaults; this is where per-user chat
  /// settings plug in.
  final Map<String, Object?> _userSettings;

  /// Laid over config.js's values and the chat feed. Tests point Kick's API
  /// at a loopback server with it; the app passes nothing.
  final Map<String, Object?> _configOverrides;

  /// Kick's chat feed: kicksdk in the app, a fake in tests.
  final KickFeedConnector _connectFeed;

  Future<_Bundle>? _bundle;

  /// Starts a runtime with the core loaded and ready for
  /// [BetterChatSession.start]. Throws [ChatProtocolMismatch] when the core
  /// is not one this build can draw, and [ChatEngineException] when the
  /// scripts will not load.
  Future<BetterChatSession> open() async {
    final bundle = await (_bundle ??= _load().catchError((Object e) {
      // A failed read is not cached: the next chat opened tries again.
      _bundle = null;
      throw e;
    }));
    final engine = await ChatEngine.create(
      scripts: bundle.scripts,
      policy: _policy,
      connectFeed: _connectFeed,
    );
    try {
      final protocol = await engine.globalValue(
        'BetterChatCore.CORE_PROTOCOL_VERSION',
      );
      if (protocol != chatProtocolVersion) {
        throw ChatProtocolMismatch(
          'The bundled BetterChat core speaks chat protocol $protocol; this '
          'build of Viewmux draws protocol $chatProtocolVersion. '
          'Vendored from BetterChat ${bundle.commit}. Re-run '
          'tool/sync_betterchat.sh against a matching BetterChat, or update '
          'the native chat to the new protocol.',
        );
      }
      await engine.callGlobal('BetterChatSettings', 'useDefaults', [
        bundle.defaults,
      ]);
      final settings = await engine.callGlobal(
        'BetterChatSettings',
        'sanitize',
        [_userSettings],
      ) as Map<String, Object?>;
      final fontStack = await engine.callGlobal(
        'BetterChatSettings',
        'fontFamilyCss',
        [settings],
      );
      final config = await engine.globalValue('BETTERCHAT_CONFIG');
      return BetterChatSession._(
        engine,
        settings: settings,
        viewSettings: ChatViewSettings.fromJson(
          settings,
          fontStack: fontStack is String ? fontStack : '',
        ),
        config: {
          if (config is Map<String, Object?>) ...config,
          // config.js leaves the feed null for the web page to fill in with
          // its own relay. Here it is kicksdk, in process (kick_feed.dart).
          'realtimeUrl': kickFeedUrl,
          ..._configOverrides,
        },
      );
    } catch (_) {
      await engine.dispose();
      rethrow;
    }
  }

  Future<_Bundle> _load() async {
    final assets = _assets ?? rootBundle;
    final (scripts, defaults, version) = await (
      ChatEngine.loadBundledScripts(assets),
      assets.loadString(_defaultsAsset),
      assets.loadString(_versionAsset),
    ).wait;
    final fields = {
      for (final line in const LineSplitter().convert(version))
        if (line.split('=') case [final key, final value]) key: value,
    };
    final commit = fields['commit'] ?? 'unknown';
    final short = commit.length > 12 ? commit.substring(0, 12) : commit;
    return _Bundle(
      scripts: scripts,
      defaults: jsonDecode(defaults),
      commit: fields['modified'] == 'true'
          ? '$short (with uncommitted changes)'
          : short,
    );
  }
}

final class _Bundle {
  const _Bundle({
    required this.scripts,
    required this.defaults,
    required this.commit,
  });

  final List<String> scripts;
  final Object? defaults;

  /// Where they came from, for an error message.
  final String commit;
}

/// One chat session in its own runtime: BetterChat's `createChatSession`,
/// with its methods typed. Ops arrive on [ops]; listen at once.
final class BetterChatSession {
  BetterChatSession._(
    this._engine, {
    required this.settings,
    required this.viewSettings,
    required this.config,
  });

  final ChatEngine _engine;

  /// The sanitized settings object the session runs on.
  final Map<String, Object?> settings;

  /// The host's half of [settings], for drawing.
  final ChatViewSettings viewSettings;

  /// config.js's values: Kick's API base, and the chat feed — [kickFeedUrl].
  final Map<String, Object?> config;

  /// Op batches, in order. Single-subscription, and buffered until listened
  /// to, so nothing emitted before the first listen is lost.
  Stream<List<Object?>> get ops => _engine.ops;

  /// Joins [channel]: resolves it, backfills recent history and the pin,
  /// opens the feed.
  Future<void> start(String channel) =>
      _engine.start({'slug': channel, 'settings': settings, 'config': config});

  Future<void> setHeld(bool held) => _engine.callSession('setHeld', [held]);

  Future<void> trim() => _engine.callSession('trim');

  /// Kick's data for [username]'s card. Never throws for Kick's sake; a dead
  /// engine still does.
  Future<(KickUserCard?, UserCardError?)> userCard(String username) async {
    final result = await _engine.userCard(username);
    if (result is! Map<String, Object?>) {
      return (null, UserCardError.unavailable);
    }
    final card = KickUserCard.fromJson(result['card']);
    return (
      card,
      card != null
          ? null
          : result['error'] == 'not_found'
          ? UserCardError.notFound
          : UserCardError.unavailable,
    );
  }

  /// The card fetched for [username] in the last few minutes, if any.
  Future<KickUserCard?> cachedUserCard(String username) async =>
      KickUserCard.fromJson(
        await _engine.callSession('cachedUserCard', [username]),
      );

  /// What the session has seen from [username], newest first.
  Future<List<ChatHistoryEntry>> userHistory(String username) async => [
    if (await _engine.callSession('userHistory', [username])
        case final List<Object?> entries)
      for (final entry in entries) ?ChatHistoryEntry.fromJson(entry),
  ];

  /// Sends each new message from [username] as a `history` op too, for a card
  /// left open. Null stops.
  Future<void> watchUser(String? username) =>
      _engine.callSession('watchUser', [username]);

  Future<void> dispose() => _engine.dispose();
}
