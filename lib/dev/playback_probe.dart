import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/preferences.dart';
import '../config/providers.dart';
import '../domain/media_link.dart';
import '../domain/models/cache_limit.dart';
import '../domain/models/preferences.dart';
import '../domain/models/resolved_video.dart';
import '../playback/fvp_player.dart';
import '../ui/player/controllers/playback_controller.dart';
import '../ui/shell/controllers/tabs_controller.dart';
import 'stream_probe.dart';

const _url = String.fromEnvironment('PROBE_URL');
const _mode = String.fromEnvironment('PROBE_MODE', defaultValue: 'player');
const _seeks = String.fromEnvironment('PROBE_SEEKS');
const _steps = String.fromEnvironment('PROBE_STEPS');
const _prefs = String.fromEnvironment('PROBE_PREFS');
const _steady = int.fromEnvironment('PROBE_STEADY', defaultValue: 10);
const _timeout = Duration(seconds: 30);

/// Drives one playback session and prints a JSON line per measurement.
///
/// `PROBE_URL` is the link. `PROBE_STEPS` is a comma-separated script run after
/// the steady period: `seek:<s>` (recordings), `rewind:<s>` and `live` (Kick
/// broadcasts), `wait:<s>`, `pause`, `play`, `quality:<height>`.
/// `PROBE_SEEKS=18,8` is shorthand for the same seeks, run first.
/// `PROBE_PREFS` overrides preferences for this run only, in memory: nothing is
/// written to the saved ones (`rewind=true,mbps=0,height=1080,startBuffer=2000,
/// cacheSeconds=0,cacheMb=0,lowLatency=false,hw=true`; 0 means unlimited for
/// `mbps`, `cacheSeconds`, `cacheMb` and no limit for `height`).
/// `PROBE_STEADY` is the seconds of plain playback before the steps (10).
Future<void> main() async {
  ProviderContainer? container;
  var status = 0;
  try {
    final media = MediaLink.parse(_url);
    if (kReleaseMode ||
        media == null ||
        !{'stream', 'player'}.contains(_mode)) {
      throw StateError(
        'Set PROBE_URL to a playable link and PROBE_MODE to stream or player (debug/profile only).',
      );
    }
    final script = [
      for (final s in _seeks.isEmpty ? <String>[] : _seeks.split(','))
        'seek:$s',
      ..._steps.isEmpty ? <String>[] : _steps.split(','),
    ].map(_Step.parse).toList();
    if (_mode == 'stream' && script.any((s) => s.name != 'seek')) {
      throw StateError('PROBE_MODE=stream only runs seek steps.');
    }
    final overrides = _prefOverrides(_prefs);
    WidgetsFlutterBinding.ensureInitialized();
    final store = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: PreferenceKeys.all,
      ),
    );
    final ref = container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(store),
        preferencesProvider.overrideWith(() => _ProbePreferences(overrides)),
      ],
    );
    final prefs = ref.read(preferencesProvider);
    final video = await ref
        .read(videoRepositoryProvider)
        .resolve(media)
        .timeout(_timeout);
    final track = video.trackWithin(prefs.maxHeight);
    final audio = video.audioFor(track, language: prefs.audioLanguage);
    for (final step in script) {
      final recording = const {'seek'}.contains(step.name);
      if (recording && video.isLive) {
        throw StateError('Seek offsets require a recording.');
      }
      if (const {'rewind', 'live'}.contains(step.name) && !video.isLive) {
        throw StateError('${step.name} needs a live broadcast.');
      }
      if (step.name == 'rewind' && !video.canRewind) {
        throw StateError(
          'Rewind is off or unsupported here: add PROBE_PREFS=rewind=true (Kick live only).',
        );
      }
    }
    _report({
      'mode': _mode,
      'site': media.site.name,
      'live': video.isLive,
      'track': track.formatId,
      'prefs': {
        'rewind': prefs.kickRewind,
        'mbps': prefs.maxMbps,
        'height': prefs.maxHeight,
        'startBufferMs': prefs.startBuffer.inMilliseconds,
        'cacheSeconds': prefs.cacheLimit.window?.inSeconds,
        'cacheMb': prefs.cacheLimit.megabytes,
      },
    });
    if (_mode == 'stream') {
      await probeStream(track.url, [
        0,
        for (final step in script) step.seconds,
      ], audio: audio?.url);
    } else {
      final tab = ref.read(tabsProvider).activeId;
      final player = ref.read(fvpPlayerProvider(tab));
      final playback = ref.read(playbackProvider(tab).notifier);
      runApp(
        Center(
          child: ListenableBuilder(
            listenable: player,
            builder: (_, _) => ValueListenableBuilder(
              valueListenable: player.textureId,
              builder: (_, id, _) => id == null || id < 0
                  ? const SizedBox.shrink()
                  : AspectRatio(
                      aspectRatio: player.aspectRatio,
                      child: Texture(textureId: id),
                    ),
            ),
          ),
        ),
      );
      final startup = Stopwatch()..start();
      await playback
          .open(video, track: track, audio: audio)
          .timeout(
            _timeout,
            onTimeout: () => throw StateError('Timed out opening the player.'),
          );
      await _observe(player, 'startup', startup);
      await Future<void>.delayed(const Duration(seconds: _steady));
      _snapshot(player, 'steady');
      for (final step in script) {
        await _run(step, video, player, playback);
      }
    }
    _report({'done': true});
  } on Object catch (error) {
    _report({
      'error': error is StateError
          ? error.message
          : error.runtimeType.toString(),
    });
    status = 1;
  } finally {
    container?.dispose();
  }
  await stdout.flush();
  exit(status);
}

Future<void> _observe(
  FvpPlayer player,
  String step,
  Stopwatch timer, {
  Duration? target,
  bool Function()? ready,
  int? returnedMs,
}) async {
  // Wait past the seek's optimistic position update; require consecutive
  // samples of forward movement near the requested location.
  var previous = player.position;
  var advances = 0;
  // Where playback really started: the position before the first advance.
  // The reported positionMs is later, once playback is near the target.
  int? landedMs;
  while (timer.elapsed < _timeout &&
      player.phase != PlaybackPhase.failed &&
      !player.connectionLost) {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final now = player.position;
    final delta = now - previous;
    if (landedMs == null &&
        delta > Duration.zero &&
        delta < const Duration(seconds: 1) &&
        player.phase == PlaybackPhase.playing) {
      landedMs = (now - delta).inMilliseconds;
    }
    if (delta > Duration.zero &&
        delta < const Duration(seconds: 1) &&
        player.phase == PlaybackPhase.playing &&
        (ready == null || ready()) &&
        (target == null ||
            (now - target).abs() <= const Duration(seconds: 5))) {
      if (++advances == 2) {
        _snapshot(
          player,
          step,
          target: target,
          elapsed: timer.elapsed,
          extra: {'returnedMs': ?returnedMs, 'landedMs': ?landedMs},
        );
        return;
      }
    } else {
      advances = 0;
    }
    previous = now;
  }
  _snapshot(
    player,
    step,
    target: target,
    elapsed: timer.elapsed,
    extra: {'returnedMs': ?returnedMs, 'landedMs': ?landedMs},
  );
  throw StateError(
    '$step: playback did not advance${target == null ? '' : ' near ${target.inSeconds} s'}.',
  );
}

void _snapshot(
  FvpPlayer player,
  String step, {
  Duration? target,
  Duration? elapsed,
  Map<String, Object?> extra = const {},
}) {
  final stats = player.stats();
  _report({
    ...extra,
    'step': step,
    if (target != null) 'targetMs': target.inMilliseconds,
    if (elapsed != null) 'elapsedMs': elapsed.inMilliseconds,
    'positionMs': player.position.inMilliseconds,
    'phase': player.phase.name,
    'connectionLost': player.connectionLost,
    'bufferAheadMs': player.buffered.inMilliseconds,
    'cacheRangesMs': [
      for (final range in player.bufferedRanges)
        [range.start.inMilliseconds, range.end.inMilliseconds],
    ],
    'stallCount': stats?.stallCount,
    'stalledMs': stats?.stalledTotal.inMilliseconds,
    'decoder': stats?.decoder,
    // Only on the step that follows a seek; [] otherwise.
    if (step == 'afterSeek')
      'trace': [
        for (final m in player.seekTrace)
          [m.label, m.ms, m.positionMs, m.bufferedMs],
      ],
    if (player.isLive) 'liveLagMs': player.liveLag.inMilliseconds,
    if (player.rewound case final back?) 'rewoundMs': back.inMilliseconds,
    if (player.isLive)
      'rewindAvailableMs': player.rewindAvailable.inMilliseconds,
    if (stats?.delivery case final d?)
      'delivery': {
        'segments': d.segments,
        'bytes': d.bytes,
        'cacheHits': d.cacheHits,
        'retries': d.retries,
        'resumes': d.resumes,
        'refreshes': d.refreshes,
        'failures': d.failures,
        'firstByteMs': d.firstByte?.inMilliseconds,
        'bytesPerSecond': d.bytesPerSecond?.round(),
      },
  });
}

void _report(Map<String, Object?> data) => stdout.writeln(
  jsonEncode({'t': DateTime.now().millisecondsSinceEpoch, ...data}),
);

/// One scripted action: `name` or `name:<whole seconds or height>`.
final class _Step {
  const _Step(this.name, this.seconds);

  static const _names = {
    'seek',
    'rewind',
    'live',
    'wait',
    'pause',
    'play',
    'quality',
  };
  static const _bare = {'live', 'pause', 'play'};

  factory _Step.parse(String spec) {
    final parts = spec.trim().split(':');
    final name = parts.first;
    final value = parts.length == 2 ? int.tryParse(parts[1]) : null;
    final bare = _bare.contains(name);
    if (!_names.contains(name) ||
        parts.length > 2 ||
        (bare ? parts.length != 1 : value == null || value < 0)) {
      throw StateError(
        'Bad step "$spec": use seek:<s> rewind:<s> wait:<s> quality:<height> live pause play.',
      );
    }
    return _Step(name, value ?? 0);
  }

  final String name;
  final int seconds;

  Duration get span => Duration(seconds: seconds);
  String get label => name[0].toUpperCase() + name.substring(1);
}

Future<void> _run(
  _Step step,
  ResolvedVideo video,
  FvpPlayer player,
  PlaybackController playback,
) async {
  final timer = Stopwatch();
  switch (step.name) {
    case 'seek':
      final target = step.span;
      if (target >= player.duration - const Duration(seconds: 3)) {
        throw StateError(
          'Seek ${step.seconds} s must leave more than 3 s before the end.',
        );
      }
      _snapshot(player, 'beforeSeek', target: target);
      timer.start();
      await playback
          .seek(target)
          .timeout(
            _timeout,
            onTimeout: () =>
                throw StateError('Seek to ${step.seconds} s did not complete.'),
          );
      // FvpPlayer reports the target optimistically until the ticker reads
      // libmdk again, so this is the position libmdk gives right after.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _observe(
        player,
        'afterSeek',
        timer,
        target: target,
        returnedMs: player.position.inMilliseconds,
      );
    case 'rewind':
      await _fillRewindBuffer(player, step.span);
      _snapshot(player, 'beforeRewind');
      timer.start();
      final moved = await playback
          .rewind(step.span)
          .timeout(
            _timeout,
            onTimeout: () => throw StateError('Rewind did not complete.'),
          );
      if (!moved) throw StateError('Rewind was refused (nothing held?).');
      await _observe(
        player,
        'afterRewind',
        timer,
        ready: () => player.rewound != null,
      );
    case 'live':
      _snapshot(player, 'beforeLive');
      timer.start();
      playback.goLive();
      await _observe(
        player,
        'afterLive',
        timer,
        ready: () => player.rewound == null,
      );
    case 'wait':
      _snapshot(player, 'beforeWait');
      await Future<void>.delayed(step.span);
      _snapshot(player, 'afterWait');
    case 'pause':
      _snapshot(player, 'beforePause');
      if (player.phase == PlaybackPhase.playing) playback.togglePlayPause();
      await _until(player, 'pause', () => player.phase == PlaybackPhase.paused);
      _snapshot(player, 'afterPause');
    case 'play':
      _snapshot(player, 'beforePlay');
      timer.start();
      if (player.phase != PlaybackPhase.playing) playback.togglePlayPause();
      await _observe(player, 'afterPlay', timer);
    case 'quality':
      final track = video.trackWithin(step.seconds);
      _snapshot(player, 'beforeQuality');
      timer.start();
      await playback
          .selectTrack(track)
          .timeout(
            _timeout,
            onTimeout: () => throw StateError('Quality switch did not finish.'),
          );
      await _observe(player, 'afterQuality', timer);
  }
}

/// A rewind needs the proxy to have recorded enough; this waits for it and
/// reports how long that took, so a refusal is not mistaken for a slow start.
Future<void> _fillRewindBuffer(FvpPlayer player, Duration need) async {
  final timer = Stopwatch()..start();
  final limit = need + const Duration(seconds: 30);
  while (player.rewindAvailable < need) {
    if (timer.elapsed > limit) {
      throw StateError(
        'Only ${player.rewindAvailable.inSeconds} s of rewind buffer after '
        '${timer.elapsed.inSeconds} s.',
      );
    }
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  _report({
    'step': 'rewindBuffer',
    'waitedMs': timer.elapsedMilliseconds,
    'availableMs': player.rewindAvailable.inMilliseconds,
  });
}

Future<void> _until(FvpPlayer player, String step, bool Function() done) async {
  final timer = Stopwatch()..start();
  while (!done()) {
    if (timer.elapsed > _timeout) throw StateError('$step: did not settle.');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// In-memory preference overrides for one run: the saved ones are the user's.
Preferences Function(Preferences) _prefOverrides(String spec) {
  final values = <String, String>{
    for (final pair in spec.isEmpty ? <String>[] : spec.split(','))
      pair.split('=').first: pair.contains('=') ? pair.split('=').last : '',
  };
  const known = {
    'rewind',
    'mbps',
    'height',
    'startBuffer',
    'cacheSeconds',
    'cacheMb',
    'lowLatency',
    'hw',
  };
  final bad = values.keys.where((k) => !known.contains(k));
  if (bad.isNotEmpty) {
    throw StateError('Unknown PROBE_PREFS key ${bad.first}; use $known.');
  }
  int? whole(String key) => values.containsKey(key)
      ? (int.tryParse(values[key]!) ??
            (throw StateError('PROBE_PREFS $key needs a whole number.')))
      : null;
  bool? flag(String key) => values.containsKey(key)
      ? switch (values[key]) {
          'true' => true,
          'false' => false,
          _ => throw StateError('PROBE_PREFS $key is true or false.'),
        }
      : null;
  return (base) {
    final mbps = whole('mbps');
    final height = whole('height');
    final startBuffer = whole('startBuffer');
    final seconds = whole('cacheSeconds');
    final megabytes = whole('cacheMb');
    var out = base.copyWith(
      kickRewind: flag('rewind'),
      kickLowLatency: flag('lowLatency'),
      hardwareDecoding: flag('hw'),
      startBuffer: startBuffer == null
          ? null
          : Duration(milliseconds: startBuffer),
      cacheLimit: seconds == null && megabytes == null
          ? null
          : CacheLimit(
              window: seconds == null
                  ? base.cacheLimit.window
                  : (seconds == 0 ? null : Duration(seconds: seconds)),
              megabytes: megabytes == null
                  ? base.cacheLimit.megabytes
                  : (megabytes == 0 ? null : megabytes),
            ),
    );
    // copyWith's keep-sentinel is library-private, so null (unlimited) is set
    // only when asked for, in its own call.
    if (mbps != null) out = out.copyWith(maxMbps: mbps == 0 ? null : mbps);
    if (height != null) {
      out = out.copyWith(maxHeight: height == 0 ? null : height);
    }
    return out;
  };
}

base class _ProbePreferences extends PreferencesController {
  _ProbePreferences(this._apply);

  final Preferences Function(Preferences) _apply;

  @override
  Preferences build() => _apply(super.build());
}
