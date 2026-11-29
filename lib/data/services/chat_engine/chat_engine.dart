import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:typed_data';

import 'package:fjs/fjs.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'chat_host_policy.dart';
import 'host_prelude.dart';
import 'kick_feed.dart';

export 'chat_host_policy.dart';
export 'kick_feed.dart';

/// A line of output from chat script code: its `console`, uncaught errors in
/// its callbacks, and requests the host refused.
typedef ChatEngineLog = ({String level, String message});

/// A chat engine call failed — in script code, or because the engine is gone.
final class ChatEngineException implements Exception {
  const ChatEngineException(this.message);

  final String message;

  @override
  String toString() => 'ChatEngineException: $message';
}

/// Runs BetterChat's chat logic headless, in a QuickJS runtime of its own.
///
/// One engine per chat session: a fresh runtime, the bundled scripts loaded
/// into it, and a host bridge that gives them `fetch`, `WebSocket`,
/// `setTimeout`/`clearTimeout` and `now()` backed by dart:io. Every network
/// request is checked against [ChatHostPolicy], carries the same honest
/// User-Agent as `KickApiClient`, and dies with the engine. What the core
/// wants drawn arrives on [ops].
///
/// The one socket that is not a socket is Kick's chat feed: a `WebSocket` to
/// [kickFeedUrl] is served by kicksdk through a [KickFeedConnector], speaking
/// BetterChat's relay frames (see `kick_feed.dart`).
///
/// The core is BetterChat's core.js: a global (`BetterChatCore`) whose
/// `createChatSession({slug, settings, config, overlay, host, onOps})` makes
/// the one session this runtime holds. [start] creates and starts it; the
/// `host`, `onOps` and `onError` options are the engine's own. The protocol
/// itself — what the options and ops mean — is BetterChat's
/// `docs/core-protocol.md`.
///
/// fjs's own timers and fetch are deliberately not enabled; see AGENTS.md
/// ("Kick chat engine") for why every capability comes from Dart.
final class ChatEngine {
  ChatEngine._(this._engine, this._policy, this._timeout, this._connectFeed) {
    _http
      ..userAgent = _userAgent
      ..connectionTimeout = _timeout
      ..idleTimeout = const Duration(seconds: 15)
      // Every connection the client opens comes through here — redirects and
      // WebSocket handshakes included — so this is where the allow-list is
      // actually enforced. The checks at the call sites only produce a clearer
      // message sooner.
      ..connectionFactory = (uri, proxyHost, proxyPort) {
        try {
          _policy.checkHttp(uri);
        } on ChatHostDenied catch (e) {
          return Future.error(e);
        }
        return uri.scheme == 'https'
            ? SecureSocket.startConnect(uri.host, uri.port)
            : Socket.startConnect(uri.host, uri.port);
      };
  }

  /// The scripts the app loads, in order. Vendored from BetterChat by
  /// `tool/sync_betterchat.sh`.
  static const betterChatScripts = [
    'assets/betterchat/config.js',
    'assets/betterchat/settings.js',
    'assets/betterchat/kick.js',
    'assets/betterchat/core.js',
  ];

  /// Same reasoning as `KickApiClient`'s: Kick's Cloudflare 403s a non-browser
  /// client that claims to be a browser, and lets an honest one through.
  static const _userAgent = 'Viewmux/1.0';

  static const _maxResponseBytes = 8 << 20;

  /// Headers script code may not set: the User-Agent is the host's to choose,
  /// and the rest are the HTTP client's.
  static const _reservedHeaders = {
    'user-agent',
    'host',
    'cookie',
    'connection',
    'content-length',
    'transfer-encoding',
  };

  static Future<void>? _library;

  final JsEngine _engine;
  final ChatHostPolicy _policy;
  final Duration _timeout;
  final KickFeedConnector _connectFeed;
  final _http = HttpClient();

  final _ops = StreamController<List<Object?>>();
  final _logs = StreamController<ChatEngineLog>.broadcast();

  final _timers = <int, Timer>{};
  final _fetches = <int, _PendingFetch>{};
  final _sockets = <int, _Socket>{};
  final _calls = <int, Completer<Object?>>{};
  var _nextCall = 1;

  final _inbox = <List<Object?>>[];
  var _deliveryQueued = false;
  Future<void> _tail = Future.value();
  var _disposed = false;

  /// Op batches from the core's `host.onOps`, JSON-decoded, in order.
  ///
  /// Single-subscription on purpose: batches emitted before anyone listens
  /// are buffered rather than lost, so a listener attached right after
  /// [create] sees the first frame.
  Stream<List<Object?>> get ops => _ops.stream;

  /// Script console output and errors. Also written to `dart:developer`'s
  /// log, so nothing is lost when no one listens.
  Stream<ChatEngineLog> get logs => _logs.stream;

  bool get isDisposed => _disposed;

  /// Loads the native QuickJS library, once per process. The app takes the
  /// default, which finds `libfjs.so`/`fjs.dll` beside the executable; tests
  /// pass a [loader] that opens the library from the build output instead.
  static Future<void> ensureLibrary([Future<void> Function()? loader]) =>
      _library ??= (loader ?? LibFjs.init)();

  /// Reads [betterChatScripts] from the asset bundle.
  static Future<List<String>> loadBundledScripts([AssetBundle? bundle]) {
    final source = bundle ?? rootBundle;
    return Future.wait([
      for (final path in betterChatScripts) source.loadString(path),
    ]);
  }

  /// Starts a runtime and evaluates [scripts] in it, in order, as classic
  /// (non-module) scripts sharing one global scope.
  ///
  /// [memoryLimitBytes] caps the QuickJS heap; past it, script code gets an
  /// out-of-memory exception rather than the process growing without bound.
  /// [connectFeed] serves sockets to [kickFeedUrl]; tests pass a fake.
  static Future<ChatEngine> create({
    required List<String> scripts,
    String coreGlobal = 'BetterChatCore',
    ChatHostPolicy policy = const ChatHostPolicy(),
    Duration requestTimeout = const Duration(seconds: 15),
    int memoryLimitBytes = 64 << 20,
    KickFeedConnector connectFeed = connectKicksdkFeed,
  }) async {
    await ensureLibrary();
    final engine = await JsEngine.create(
      // Nothing from fjs's builtins that can touch the network, the file
      // system or a process. `url` only adds the URL/URLSearchParams globals.
      builtins: const JsBuiltinOptions(url: true),
      runtimeOptions: JsEngineRuntimeOptions(
        memoryLimit: BigInt.from(memoryLimitBytes),
        info: 'viewmux-chat',
      ),
    );
    final chat = ChatEngine._(engine, policy, requestTimeout, connectFeed);
    try {
      await engine.init(bridge: chat._onBridge);
      await chat._evaluate(
        hostPrelude.replaceFirst('__CORE_GLOBAL__', jsonEncode(coreGlobal)),
      );
      for (final (i, script) in scripts.indexed) {
        try {
          await chat._evaluate(script);
        } on JsError catch (e) {
          throw ChatEngineException(
            'Chat script ${i + 1} of ${scripts.length} failed to load: $e',
          );
        }
      }
    } catch (_) {
      await chat.dispose();
      rethrow;
    }
    return chat;
  }

  /// Creates the chat session and starts it: `createChatSession(options)`
  /// with the engine's `host`, `onOps` and `onError` added, then `start()`.
  /// [options] is passed through as JSON. Starting again stops the previous
  /// session first.
  Future<void> start(Map<String, Object?> options) =>
      _invoke('@start', 'start', [options]);

  Future<void> stop() => _invoke('@session', 'stop', const []);

  Future<void> updateSettings(Map<String, Object?> settings) =>
      _invoke('@session', 'updateSettings', [settings]);

  /// Whatever the session's `userCard` resolves to, JSON-decoded.
  Future<Object?> userCard(String username) =>
      _invoke('@session', 'userCard', [username]);

  /// Any other session method (`parts`, `userHistory`, `note`, ...). Arguments
  /// and result cross as JSON; a returned promise is awaited.
  Future<Object?> callSession(String method, [List<Object?> args = const []]) =>
      _invoke('@session', method, args);

  /// A method on a script global outside the session — settings.js's
  /// `BetterChatSettings.useDefaults` and `sanitize`, for instance.
  Future<Object?> callGlobal(
    String global,
    String method, [
    List<Object?> args = const [],
  ]) => _invoke(global, method, args);

  /// The JSON value at a dotted [path] from the global scope —
  /// `BetterChatCore.CORE_PROTOCOL_VERSION`, say — or null where the path
  /// runs out.
  Future<Object?> globalValue(String path) => _invoke('@get', path, const []);

  /// Runs [code] in the engine's global scope. For tests and diagnostics; the
  /// app talks to the core only through the methods above.
  @visibleForTesting
  Future<void> evaluate(String code) => _evaluate(code);

  /// Tears down everything the session owns: timers, in-flight requests,
  /// sockets, the HTTP client and the QuickJS runtime itself. Idempotent.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;

    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    for (final fetch in _fetches.values) {
      fetch.request?.abort();
    }
    _fetches.clear();
    for (final socket in _sockets.values) {
      socket.dispose();
    }
    _sockets.clear();
    _http.close(force: true);
    for (final call in _calls.values) {
      call.completeError(const ChatEngineException('The chat engine closed.'));
    }
    _calls.clear();
    _inbox.clear();

    _drainBackgroundErrors();
    try {
      await _engine.close();
    } on Object catch (e) {
      _log('error', 'Closing the chat engine: $e');
    }
    // close() stops the runtime; dispose() drops Dart's handle to it now
    // rather than whenever a finalizer gets round to it.
    _engine.dispose();
    // Not awaited: a single-subscription controller's close() completes only
    // once a listener has seen the done event, which may be never.
    unawaited(_ops.close());
    unawaited(_logs.close());
  }

  // --- Dart -> JS ----------------------------------------------------------

  /// Runs [task] after every earlier one. Evaluations never overlap, so
  /// events reach script code in the order Dart saw them.
  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _evaluate(String code) => _serial(() async {
    if (_disposed) throw const ChatEngineException('The chat engine closed.');
    _drainBackgroundErrors();
    await _engine.eval(source: JsCode.code(code));
  });

  /// Queues [event] for script code. Events that arrive while an evaluation
  /// is running travel together in the next one.
  void _deliver(List<Object?> event) {
    if (_disposed) return;
    _inbox.add(event);
    if (_deliveryQueued) return;
    _deliveryQueued = true;
    unawaited(
      _serial(() async {
        _deliveryQueued = false;
        if (_disposed || _inbox.isEmpty) return;
        // A string literal holding JSON, parsed by JSON.parse inside: quicker
        // for QuickJS than parsing the same data as an object literal.
        final batch = jsonEncode(jsonEncode(_inbox));
        _inbox.clear();
        _drainBackgroundErrors();
        try {
          await _engine.eval(
            source: JsCode.code('__viewmux.deliver($batch); undefined'),
          );
        } on Object catch (e) {
          if (!_disposed) _log('error', 'Delivering events: $e');
        }
      }),
    );
  }

  Future<Object?> _invoke(String target, String method, List<Object?> args) {
    if (_disposed) {
      return Future.error(const ChatEngineException('The chat engine closed.'));
    }
    final id = _nextCall++;
    final completer = _calls[id] = Completer<Object?>();
    final call =
        '__viewmux.invoke($id, ${jsonEncode(target)}, ${jsonEncode(method)}, '
        '${jsonEncode(jsonEncode(args))}); undefined';
    unawaited(
      _evaluate(call).then(
        (_) {},
        onError: (Object e) =>
            _calls.remove(id)?.completeError(ChatEngineException('$e')),
      ),
    );
    return completer.future;
  }

  /// fjs keeps uncaught errors from detached jobs (an unhandled rejection,
  /// say) and fails the *next* evaluation with them — which would drop
  /// whatever that evaluation was delivering. Collect them first instead.
  void _drainBackgroundErrors() {
    if (_engine.closed) return;
    for (final error in _engine.drainUnhandledJobErrors()) {
      _log('error', error);
    }
  }

  // --- JS -> Dart ----------------------------------------------------------

  FutureOr<JsResult> _onBridge(JsValue value) {
    if (_disposed) return const JsResult.ok(JsValue.none());
    if (value.value case final String json) {
      // One bad call must not take the rest of its batch down with it.
      for (final message in jsonDecode(json) as List<Object?>) {
        try {
          _handle(message as List<Object?>);
        } on Object catch (e) {
          _log('error', 'Host call failed: $e');
        }
      }
    }
    return const JsResult.ok(JsValue.none());
  }

  void _handle(List<Object?> message) {
    switch (message) {
      case ['ops', final List<Object?> batch]:
        _ops.add(batch);
      case ['log', final String level, final String text]:
        _log(level, text);
      case ['timer', final int id, final int delay]:
        _timers[id] = Timer(Duration(milliseconds: delay), () {
          _timers.remove(id);
          _deliver(['timer', id]);
        });
      case ['untimer', final int id]:
        _timers.remove(id)?.cancel();
      case [
        'fetch',
        final int id,
        final String url,
        final String method,
        final Map<String, Object?> headers,
        final String? body,
      ]:
        unawaited(_fetch(id, url, method, headers, body));
      case ['ws', final int id, final String url]:
        unawaited(_connect(id, url));
      case ['wsSend', final int id, final String data]:
        _sockets[id]?.send(data);
      case ['wsClose', final int id, final int? code, final String? reason]:
        _sockets[id]?.close(code, reason);
      case ['reply', final int id, true, final String json]:
        _calls.remove(id)?.complete(jsonDecode(json));
      case ['reply', final int id, false, final String error]:
        _calls.remove(id)?.completeError(ChatEngineException(error));
      default:
        _log('error', 'Unknown host call: ${message.firstOrNull}');
    }
  }

  void _log(String level, String message) {
    // Chatter (info/debug) stays off the console; warnings and errors print.
    if (level == 'error' || level == 'warn') {
      developer.log(
        message,
        name: 'viewmux.chat',
        level: switch (level) {
          'error' => 1000,
          'warn' => 900,
          'debug' => 500,
          _ => 800,
        },
      );
    }
    if (!_logs.isClosed) _logs.add((level: level, message: message));
  }

  // --- fetch ---------------------------------------------------------------

  Future<void> _fetch(
    int id,
    String url,
    String method,
    Map<String, Object?> headers,
    String? body,
  ) async {
    final pending = _fetches[id] = _PendingFetch();
    try {
      final uri = Uri.parse(url);
      _policy.checkHttp(uri);
      final (status, text) = await _request(
        pending,
        uri,
        method,
        headers,
        body,
      ).timeout(_timeout);
      _deliver(['fetchOk', id, status, text]);
    } on ChatHostDenied catch (e) {
      _log('warn', e.message);
      _deliver(['fetchErr', id, e.message]);
    } on TimeoutException {
      pending.request?.abort();
      _deliver(['fetchErr', id, 'Request timed out: $url']);
    } on Object catch (e) {
      _deliver(['fetchErr', id, 'Network error: $e']);
    } finally {
      _fetches.remove(id);
    }
  }

  Future<(int, String)> _request(
    _PendingFetch pending,
    Uri uri,
    String method,
    Map<String, Object?> headers,
    String? body,
  ) async {
    final request = pending.request = await _http.openUrl(method, uri);
    for (final MapEntry(:key, :value) in headers.entries) {
      if (_reservedHeaders.contains(key.toLowerCase())) continue;
      request.headers.set(key, '$value');
    }
    request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    if (body != null) request.add(utf8.encode(body));
    final response = await request.close();

    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      bytes.add(chunk);
      if (bytes.length > _maxResponseBytes) {
        throw const HttpException('Response too large');
      }
    }
    return (
      response.statusCode,
      utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  }

  // --- WebSocket -----------------------------------------------------------

  Future<void> _connect(int id, String url) async {
    final KickFeedTarget? feed;
    try {
      feed = parseKickFeedUrl(url);
    } on FormatException catch (e) {
      _log('warn', e.message);
      _deliver(['wsError', id, e.message]);
      _deliver(['wsClosed', id, 1006, '']);
      return;
    }
    if (feed != null) {
      _connectFeedSocket(id, feed);
      return;
    }

    final slot = _sockets[id] = _IoSocket();
    try {
      final uri = Uri.parse(url);
      _policy.checkSocket(uri);
      // No User-Agent header here: connect() *adds* headers to the client's
      // default, and the request went out claiming two User-Agents.
      final connecting = WebSocket.connect(url, customClient: _http);
      final socket = await connecting.timeout(
        _timeout,
        onTimeout: () {
          // The handshake may still finish later; close it when it does.
          connecting.then((late) => late.close(), onError: (_) {});
          throw TimeoutException('WebSocket handshake timed out: $url');
        },
      );
      if (_disposed || slot.closed) {
        await socket.close(slot.closeCode, slot.closeReason);
        if (!_disposed) {
          _sockets.remove(id);
          _deliver(['wsClosed', id, socket.closeCode ?? 1005, '']);
        }
        return;
      }
      slot.socket = socket;
      _deliver(['wsOpen', id]);
      slot.subscription = socket.listen(
        (data) {
          if (data is String) {
            _deliver(['wsMessage', id, data]);
          } else {
            _log('warn', 'Dropped a binary WebSocket frame from $url');
          }
        },
        onError: (Object e) => _deliver(['wsError', id, '$e']),
        onDone: () {
          _sockets.remove(id);
          _deliver([
            'wsClosed',
            id,
            socket.closeCode ?? 1006,
            socket.closeReason ?? '',
          ]);
        },
      );
    } on Object catch (e) {
      if (e is ChatHostDenied) _log('warn', e.message);
      // A browser reports a failed connection as an error, then a close.
      _sockets.remove(id);
      _deliver(['wsError', id, '$e']);
      _deliver(['wsClosed', id, 1006, '']);
    }
  }

  /// A socket to [kickFeedUrl]: kicksdk holds Kick's connection (and remakes
  /// it when it drops), and [KickFeedFrames] tells the core about it in relay
  /// frames. The socket itself never closes from this side; Kick dropping is
  /// `relay:unsubscribed`, as it is from BetterChat's relay. Not checked
  /// against [ChatHostPolicy]: script code names only a chatroom, and
  /// kicksdk's connections never touch this engine's `HttpClient`.
  void _connectFeedSocket(int id, KickFeedTarget target) {
    final slot = _FeedSocket(
      onClosed: (code, reason) {
        _sockets.remove(id);
        _deliver(['wsClosed', id, code, reason]);
      },
    );
    _sockets[id] = slot;
    // kicksdk would hand a throw from these to onError as well; catching it
    // here says which callback it was.
    void guarded(String what, void Function() deliver) {
      try {
        deliver();
      } on Object catch (e) {
        _log('error', 'Kick feed $what: $e');
      }
    }

    try {
      final connection = _connectFeed(
        target,
        onEvent: (e) => guarded('event', () => slot.frames?.event(e)),
        onState: (connected, subscribed) =>
            guarded('state', () => slot.frames?.state(connected, subscribed)),
        // kicksdk reconnects by itself, so a drop is only worth a line — a
        // warning when Kick refused this client and the next try is minutes
        // away (as a new guest), since the chat sits silent until then.
        onDropInfo: (drop) =>
            _log(drop.terminal ? 'warn' : 'info', 'Kick feed dropped: $drop'),
        onError: (error, _) => _log('error', 'Kick feed: $error'),
      );
      slot.connection = connection;
      slot.frames = KickFeedFrames(
        chatFeed: connection.chatFeed,
        onFrame: (frame) => _deliver(['wsMessage', id, frame]),
      );
    } on Object catch (e) {
      // No native library, say. Reported like a refused socket, so the core
      // retries with backoff.
      _log('error', 'Kick feed: $e');
      _sockets.remove(id);
      _deliver(['wsError', id, '$e']);
      _deliver(['wsClosed', id, 1006, '']);
      return;
    }
    _deliver(['wsOpen', id]);
    slot.frames!.open();
  }
}

final class _PendingFetch {
  HttpClientRequest? request;
}

/// One `host.WebSocket` script code opened.
sealed class _Socket {
  var closed = false;

  /// Script code sent a text frame.
  void send(String data);

  /// Script code closed it.
  void close(int? code, String? reason);

  /// The engine is going away; nothing more is delivered.
  void dispose();
}

/// A real dart:io WebSocket.
final class _IoSocket extends _Socket {
  WebSocket? socket;
  StreamSubscription<Object?>? subscription;
  int? closeCode;
  String? closeReason;

  @override
  void send(String data) {
    if (!closed) socket?.add(data);
  }

  /// Before the handshake finishes this only records the wish; `_connect`
  /// acts on it once there is a socket.
  @override
  void close(int? code, String? reason) {
    if (closed) return;
    closed = true;
    // dart:io accepts only 1000 and 3000-4999 from an application.
    final valid =
        code == 1000 || (code != null && code >= 3000 && code <= 4999);
    closeCode = valid ? code : null;
    closeReason = valid ? reason : null;
    socket?.close(closeCode, closeReason);
  }

  @override
  void dispose() {
    unawaited(subscription?.cancel());
    socket?.close();
    closed = true;
  }
}

/// Kick's chat feed through kicksdk, standing in for a socket to the relay.
final class _FeedSocket extends _Socket {
  _FeedSocket({required this.onClosed});

  /// Reports the close to script code, as a socket's `onclose` would.
  final void Function(int code, String reason) onClosed;

  KickFeedConnection? connection;
  KickFeedFrames? frames;

  @override
  void send(String data) {
    if (!closed) frames?.receive(data);
  }

  /// FeedRelay closes the socket when it stops, and when its keepalive goes
  /// unanswered — and then waits for `onclose` to reconnect, so the close is
  /// reported back just as a socket's would be.
  @override
  void close(int? code, String? reason) {
    if (closed) return;
    _release();
    onClosed(code ?? 1005, reason ?? '');
  }

  @override
  void dispose() {
    if (!closed) _release();
  }

  void _release() {
    closed = true;
    frames?.close();
    connection?.close();
  }
}
