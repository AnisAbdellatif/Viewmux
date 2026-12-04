import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/preferences.dart';
import '../config/providers.dart';
import '../domain/media_link.dart';
import '../playback/fvp_player.dart';
import '../ui/player/controllers/playback_controller.dart';
import '../ui/shell/controllers/tabs_controller.dart';
import 'stream_probe.dart';

const _url = String.fromEnvironment('PROBE_URL');
const _mode = String.fromEnvironment('PROBE_MODE', defaultValue: 'player');
const _seeks = String.fromEnvironment('PROBE_SEEKS');
const _timeout = Duration(seconds: 30);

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
    final offsets = _seeks.isEmpty
        ? <int?>[]
        : _seeks.split(',').map(int.tryParse).toList();
    if (offsets.any((s) => s == null || s < 0)) {
      throw StateError(
        'PROBE_SEEKS must be comma-separated nonnegative whole seconds.',
      );
    }
    final seeks = offsets.cast<int>();
    WidgetsFlutterBinding.ensureInitialized();
    final store = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: PreferenceKeys.all,
      ),
    );
    final ref = container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(store)],
    );
    final prefs = ref.read(preferencesProvider);
    final video = await ref
        .read(videoRepositoryProvider)
        .resolve(media)
        .timeout(_timeout);
    final track = video.trackWithin(prefs.maxHeight);
    final audio = video.audioFor(track, language: prefs.audioLanguage);
    if (video.isLive && seeks.isNotEmpty) {
      throw StateError('Seek offsets require a recording.');
    }
    _report({
      'mode': _mode,
      'site': media.site.name,
      'live': video.isLive,
      'track': track.formatId,
    });
    if (_mode == 'stream') {
      await probeStream(track.url, [0, ...seeks], audio: audio?.url);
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
      await Future<void>.delayed(const Duration(seconds: 10));
      _snapshot(player, 'steady');
      for (final offset in seeks) {
        final target = Duration(seconds: offset);
        if (target >= player.duration - const Duration(seconds: 3)) {
          throw StateError(
            'Seek $offset s must leave more than 3 s before the end.',
          );
        }
        _snapshot(player, 'beforeSeek', target: target);
        final timer = Stopwatch()..start();
        await playback
            .seek(target)
            .timeout(
              _timeout,
              onTimeout: () =>
                  throw StateError('Seek to $offset s did not complete.'),
            );
        await _observe(player, 'afterSeek', timer, target: target);
      }
    }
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
}) async {
  // Wait past the seek's optimistic position update; require consecutive
  // samples of forward movement near the requested location.
  var previous = player.position;
  var advances = 0;
  while (timer.elapsed < _timeout &&
      player.phase != PlaybackPhase.failed &&
      !player.connectionLost) {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final now = player.position;
    final delta = now - previous;
    if (delta > Duration.zero &&
        delta < const Duration(seconds: 1) &&
        player.phase == PlaybackPhase.playing &&
        (target == null ||
            (now - target).abs() <= const Duration(seconds: 5))) {
      if (++advances == 2) {
        _snapshot(player, step, target: target, elapsed: timer.elapsed);
        return;
      }
    } else {
      advances = 0;
    }
    previous = now;
  }
  _snapshot(player, step, target: target, elapsed: timer.elapsed);
  throw StateError(
    '$step: playback did not advance${target == null ? '' : ' near ${target.inSeconds} s'}.',
  );
}

void _snapshot(
  FvpPlayer player,
  String step, {
  Duration? target,
  Duration? elapsed,
}) {
  final stats = player.stats();
  _report({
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
  });
}

void _report(Map<String, Object?> data) => stdout.writeln(jsonEncode(data));
