import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

import '../../domain/models/kick_chat.dart';
import '../config.dart';

/// The bundled BetterChat core speaks a protocol this build does not draw.
final class WebChatProtocolMismatch implements Exception {
  const WebChatProtocolMismatch(this.message);
  final String message;
  @override
  String toString() => message;
}

/// BetterChat's core running in the page itself: the browser is already a JS
/// runtime, so there is no engine to build, only the four scripts to evaluate
/// once and a session per chat. Same typed surface as the desktop
/// `BetterChatSession`, so the controller reads the same.
///
/// The feed socket is the relay server's (`realtimeUrl = relayUrl`): Kick
/// only accepts `Origin: https://kick.com`, which a page cannot claim.
final class WebChatSession {
  WebChatSession._(
    this._settingsJs, {
    required this.settings,
    required this.viewSettings,
    required this.config,
  });

  static const _scripts = [
    'assets/betterchat/config.js',
    'assets/betterchat/settings.js',
    'assets/betterchat/kick.js',
    'assets/betterchat/core.js',
  ];

  static Future<Object?>? _defaults;

  final JSAny _settingsJs;
  final Map<String, Object?> settings;
  final ChatViewSettings viewSettings;
  final Map<String, Object?> config;

  final _ops = StreamController<List<Object?>>();
  JSObject? _session;
  var _disposed = false;

  /// Op batches in order. Single-subscription and buffered until listened to,
  /// like the desktop's, so nothing emitted before the first listen is lost.
  Stream<List<Object?>> get ops => _ops.stream;

  /// Loads the scripts on first use (a failed load is retried by the next
  /// chat), checks the protocol and sanitizes the settings.
  static Future<WebChatSession> open() async {
    final defaults = await (_defaults ??= _load().catchError((Object e) {
      _defaults = null;
      throw e;
    }));
    final core = _global('BetterChatCore');
    final protocol = _plain(core?['CORE_PROTOCOL_VERSION']);
    if (protocol != chatProtocolVersion) {
      throw WebChatProtocolMismatch(
        'The bundled BetterChat core speaks chat protocol $protocol; this '
        'build draws protocol $chatProtocolVersion. Re-run '
        'tool/sync_betterchat.sh against a matching BetterChat, or update '
        'the chat to the new protocol.',
      );
    }
    final bcSettings = _global('BetterChatSettings')!;
    bcSettings.callMethod('useDefaults'.toJS, defaults.jsify());
    final settingsJs =
        bcSettings.callMethod<JSAny>('sanitize'.toJS, <String, Object?>{}.jsify());
    final settings = _plain(settingsJs) as Map<String, Object?>;
    final font = _plain(bcSettings.callMethod('fontFamilyCss'.toJS, settingsJs));
    final base = _plain(_global('BETTERCHAT_CONFIG'));
    return WebChatSession._(
      settingsJs,
      settings: settings,
      viewSettings: ChatViewSettings.fromJson(
        settings,
        fontStack: font is String ? font : '',
      ),
      config: {
        if (base is Map<String, Object?>) ...base,
        // config.js leaves the feed null for the host to fill in.
        'realtimeUrl': relayUrl,
      },
    );
  }

  static Future<Object?> _load() async {
    final sources = await Future.wait([
      for (final path in _scripts) rootBundle.loadString(path),
      rootBundle.loadString('assets/betterchat/defaults.json'),
    ]);
    for (var i = 0; i < _scripts.length; i++) {
      var source = sources[i];
      // In a page settings.js sees a global `fetch` and goes to fetch
      // /defaults.json itself, which is nowhere. Evaluated with `fetch`
      // shadowed it takes the host-hands-the-defaults path, as on desktop.
      if (_scripts[i].endsWith('settings.js')) {
        source = '(function(fetch){\n$source\n}).call(window, undefined);';
      }
      // A classic inline script runs synchronously on insertion; a throw is
      // reported to window.onerror, not here, so success is checked below.
      web.document.head!.append(
        (web.document.createElement('script') as web.HTMLScriptElement)
          ..text = source,
      );
    }
    for (final name in ['BETTERCHAT_CONFIG', 'BetterChatSettings', 'BetterChatCore']) {
      if (_global(name) == null) {
        throw StateError('The chat scripts did not load ($name is missing).');
      }
    }
    return jsonDecode(sources.last);
  }

  static JSObject? _global(String name) =>
      globalContext.getProperty<JSObject?>(name.toJS);

  /// JSON round trip: gives the nested `Map<String, Object?>`/`List` shapes
  /// the models cast to, which `dartify` (`Map<Object?, Object?>`) does not.
  static Object? _plain(JSAny? value) {
    if (value == null || value.isUndefinedOrNull) return null;
    final json = _global('JSON')!.callMethod<JSString?>('stringify'.toJS, value);
    return json == null ? null : jsonDecode(json.toDart);
  }

  /// Joins [channel]: resolves it, backfills history and the pin, opens the
  /// feed.
  Future<void> start(String channel) async {
    if (_disposed) return;
    final host = JSObject()
      ..['fetch'] = globalContext['fetch']
      ..['WebSocket'] = globalContext['WebSocket']
      ..['setTimeout'] = globalContext['setTimeout']
      ..['clearTimeout'] = globalContext['clearTimeout']
      ..['now'] = (() => DateTime.now().millisecondsSinceEpoch).toJS;
    final options = JSObject()
      ..['slug'] = channel.toJS
      ..['settings'] = _settingsJs
      ..['config'] = config.jsify()
      ..['host'] = host
      ..['onOps'] = ((JSAny? ops) {
        if (!_disposed && ops != null) {
          _ops.add((_plain(ops) as List?)?.cast<Object?>() ?? const []);
        }
      }).toJS
      ..['onError'] = ((JSAny? e) {
        developer.log('Chat error: ${e.dartify()}', name: 'viewmux.chat');
      }).toJS;
    _session =
        _global('BetterChatCore')!.callMethod<JSObject>(
          'createChatSession'.toJS,
          options,
        );
    await _call('start');
  }

  Future<Object?> _call(String method, [List<Object?> args = const []]) async {
    final session = _session;
    if (session == null || _disposed) return null;
    var result = session.callMethodVarArgs<JSAny?>(
      method.toJS,
      [for (final a in args) a.jsify()],
    );
    if (result.isA<JSPromise<JSAny?>>()) {
      result = await (result as JSPromise<JSAny?>).toDart;
    }
    return _plain(result);
  }

  Future<void> setHeld(bool held) => _call('setHeld', [held]);

  Future<void> trim() => _call('trim');

  /// Kick's data for [username]'s card. Never throws for Kick's sake.
  Future<(KickUserCard?, UserCardError?)> userCard(String username) async {
    final result = await _call('userCard', [username]);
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

  Future<KickUserCard?> cachedUserCard(String username) async =>
      KickUserCard.fromJson(await _call('cachedUserCard', [username]));

  Future<List<ChatHistoryEntry>> userHistory(String username) async => [
    if (await _call('userHistory', [username]) case final List<Object?> entries)
      for (final entry in entries) ?ChatHistoryEntry.fromJson(entry),
  ];

  Future<void> watchUser(String? username) => _call('watchUser', [username]);

  /// Stops the core (its relay socket and timers) and ends [ops].
  Future<void> dispose() async {
    if (_disposed) return;
    final session = _session;
    _disposed = true;
    _session = null;
    try {
      session?.callMethod<JSAny?>('stop'.toJS);
    } on Object catch (e) {
      developer.log('Chat stop failed: $e', name: 'viewmux.chat');
    }
    // Not awaited: with no listener the done event never fires.
    unawaited(_ops.close());
  }
}
