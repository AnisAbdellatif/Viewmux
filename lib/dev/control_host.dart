import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/providers.dart';
import '../domain/media_link.dart';
import '../domain/models/resource_usage.dart';
import '../playback/fvp_player.dart';
import '../ui/player/controllers/playback_controller.dart';
import '../ui/player/controllers/video_loader.dart';
import '../ui/shell/controllers/tabs_controller.dart';

/// Port of the local control server; empty (the default) means none is started.
const _port = String.fromEnvironment('VIEWMUX_CONTROL_PORT');

/// Optional fixed bearer value, so a script can be started with it already
/// known. Without one a random value is printed at startup.
const _fixedAuth = String.fromEnvironment('VIEWMUX_CONTROL_AUTH');

/// Starts [ControlServer] around [child] when `--dart-define=VIEWMUX_CONTROL_PORT=<n>` is set, in debug and profile builds only. It is
/// how an automated tester or an LLM drives and measures the app without
/// touching its UI. Never started in a release build.
class ControlHost extends StatefulWidget {
  const ControlHost({required this.child, super.key});

  final Widget child;

  @override
  State<ControlHost> createState() => _ControlHostState();
}

class _ControlHostState extends State<ControlHost> {
  ControlServer? _server;

  @override
  void initState() {
    super.initState();
    final port = int.tryParse(_port);
    if (port == null || kReleaseMode) return;
    _server = ControlServer(ProviderScope.containerOf(context, listen: false))
      ..start(port);
  }

  @override
  void dispose() {
    _server?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A loopback HTTP + JSON API over the app's own providers, the same calls the
/// UI makes. Every request needs `Authorization: Bearer <value>`: loopback
/// alone is not enough, because any web page the user visits can make their
/// browser send requests to 127.0.0.1.
///
///   GET  /state?tab=&lt;id&gt;   tabs, and the tab's playback and stats
///   GET  /resources        CPU, memory, network, GPU of the app's process tree
///   POST /open             {url, tab?}        a link, as typed in the URL field
///   POST /play | /pause    {tab?}
///   POST /seek             {ms, tab?}         absolute position
///   POST /volume           {value, tab?}      0..1
///   POST /rate             {value, tab?}
///   POST /quality          {height, tab?}     the best track at that height
///   POST /tab/new | /tab/select | /tab/close   {id}
///
/// `tab` defaults to the active one. Responses are JSON; errors are
/// `{"error": ...}` with a 4xx status.
final class ControlServer {
  ControlServer(this._container, {String? auth})
    : _auth =
          auth ??
          (_fixedAuth.isNotEmpty
              ? _fixedAuth
              : base64Url.encode(
                  List.generate(18, (_) => Random.secure().nextInt(256)),
                ));

  final ProviderContainer _container;
  final String _auth;
  HttpServer? _http;

  /// The port actually bound, for a server started on 0.
  int? get port => _http?.port;

  ResourceSample? _previous;
  final _clock = Stopwatch()..start();

  Future<void> start(int port) async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _http = http;
    // The one line a script greps for.
    debugPrint('VIEWMUX_CONTROL http://127.0.0.1:${http.port} bearer=$_auth');
    unawaited(http.forEach(_handle));
  }

  Future<void> stop() async => _http?.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    Future<void> reply(int status, Object body) async {
      response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await response.close();
    }

    try {
      if (request.headers.value('authorization') != 'Bearer $_auth') {
        return await reply(401, {'error': 'missing or wrong bearer value'});
      }
      final raw = request.method == 'POST'
          ? await utf8.decoder.bind(request).join()
          : '';
      final body = raw.isEmpty
          ? const <String, Object?>{}
          : jsonDecode(raw) as Map<String, Object?>;
      final path = request.uri.path;
      final tabArg = body['tab'] ?? request.uri.queryParameters['tab'];
      final tab = tabArg == null
          ? _container.read(tabsProvider).activeId
          : int.parse('$tabArg');

      final tabs = _container.read(tabsProvider.notifier);
      final Object? result = switch ((request.method, path)) {
        ('GET', '/state') => _state(tab),
        ('GET', '/resources') => await _resources(),
        ('POST', '/open') => _open(tab, '${body['url']}'),
        ('POST', '/play') => _transport(tab, (p) => p.play()),
        ('POST', '/pause') => _transport(tab, (p) => p.pause()),
        ('POST', '/seek') => await _seek(tab, body['ms']! as int),
        ('POST', '/volume') => _transport(
          tab,
          (p) => p.volume = (body['value']! as num).toDouble(),
        ),
        ('POST', '/rate') => _transport(
          tab,
          (p) => p.playbackRate = (body['value']! as num).toDouble(),
        ),
        ('POST', '/quality') => await _quality(tab, body['height']! as int),
        ('POST', '/tab/new') => _tabs(tabs.open),
        ('POST', '/tab/select') => _tabs(() => tabs.select(body['id']! as int)),
        ('POST', '/tab/close') => _tabs(() => tabs.close(body['id']! as int)),
        _ => null,
      };
      if (result == null) {
        return await reply(404, {'error': 'no such endpoint'});
      }
      await reply(200, result);
    } on Object catch (e) {
      await reply(400, {'error': '$e'});
    }
  }

  FvpPlayer _player(int tab) => _container.read(fvpPlayerProvider(tab));

  Map<String, Object?> _transport(int tab, void Function(FvpPlayer) act) {
    act(_player(tab));
    return {'ok': true};
  }

  Map<String, Object?> _tabs(void Function() act) {
    act();
    return {'ok': true, ..._tabList()};
  }

  Map<String, Object?> _tabList() {
    final s = _container.read(tabsProvider);
    return {
      'active': s.activeId,
      'tabs': [
        for (final t in s.tabs) {'id': t.id, 'kind': t.kind.name},
      ],
    };
  }

  Map<String, Object?> _open(int tab, String url) {
    final media = MediaLink.parse(url);
    if (media == null) throw ArgumentError('not a recognised link: $url');
    // Not awaited: resolving takes seconds; poll /state for the outcome.
    unawaited(_container.read(videoLoaderProvider(tab).notifier).load(media));
    return {'ok': true, 'tab': tab, 'media': '${media.site.name}:${media.id}'};
  }

  Future<Map<String, Object?>> _seek(int tab, int ms) async {
    await _player(tab).seek(Duration(milliseconds: ms));
    return {'ok': true};
  }

  Future<Map<String, Object?>> _quality(int tab, int height) async {
    final video = _container.read(playbackProvider(tab)).video;
    final tracks = [
      for (final t in video?.videoTracks ?? const [])
        if (t.height == height) t,
    ];
    if (tracks.isEmpty) throw ArgumentError('no ${height}p track');
    await _container
        .read(playbackProvider(tab).notifier)
        .selectTrack(tracks.first);
    return {'ok': true, 'formatId': tracks.first.formatId};
  }

  Map<String, Object?> _state(int tab) {
    final p = _container.read(playbackProvider(tab));
    final stats = _player(tab).stats();
    return {
      ..._tabList(),
      'tab': tab,
      'playback': {
        'phase': p.phase.name,
        'title': p.video?.title,
        'site': p.video?.site.name,
        'live': p.isLive,
        'positionMs': p.position.inMilliseconds,
        'durationMs': p.duration.inMilliseconds,
        'bufferedMs': p.buffered.inMilliseconds,
        'rate': p.playbackRate,
        'volume': p.volume,
        'decoder': p.decoder,
        'trackHeight': p.track?.height,
        'trackCodec': p.track?.codec,
        'qualities': [for (final t in p.qualities) t.height],
        'error': p.errorMessage,
        'connectionLost': p.connectionLost,
      },
      if (stats != null)
        'stats': {
          'hardwareDecoded': stats.isHardwareDecoded,
          'decoded': stats.decodedLabel,
          'stallCount': stats.stallCount,
          'stallCountRecent': stats.stallCountRecent,
          'stalledTotalMs': stats.stalledTotal.inMilliseconds,
          'liveLagMs': stats.liveLag.inMilliseconds,
          'cachedTotalMs': stats.cachedTotal.inMilliseconds,
          'measuredBitrateKbps': stats.measuredBitrateKbps,
        },
    };
  }

  /// Rates need two samples, so the first call after start reports null
  /// figures; call it twice, a few seconds apart.
  Future<Map<String, Object?>> _resources() async {
    final sample = await _container.read(processSamplerProvider).sample(pid);
    final u = ResourceUsage.between(_previous, sample, appPid: pid);
    _previous = sample;
    return {
      'elapsedMs': _clock.elapsedMilliseconds,
      'cpuPercent': u.cpuPercent,
      'memoryBytes': u.rssBytes,
      'gpuPercent': u.gpuPercent,
      'decodePercent': u.decodePercent,
      'mediaEngineActivityPercent': u.mediaEnginePercent,
      'networkDownBytesPerSecond': u.network?.downBytesPerSecond,
      'networkUpBytesPerSecond': u.network?.upBytesPerSecond,
      'networkSystemWide': u.network?.systemWide,
      'processes': [
        for (final r in u.processes)
          {
            'pid': r.pid,
            'name': r.name,
            'app': r.isApp,
            'memoryBytes': r.rssBytes,
            'cpuPercent': r.cpuPercent,
            'gpuPercent': r.gpuPercent,
            'decodePercent': r.decodePercent,
          },
      ],
    };
  }
}
