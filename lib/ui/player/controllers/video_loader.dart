import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../config/watch_history.dart';
import '../../home/controllers/youtube_home.dart' show youtubeProgressProvider;
import '../../../data/services/kick_api_client.dart' show KickChannelOffline;
import '../../../domain/models/media_ref.dart';
import '../../../domain/models/playback_event.dart';
import '../../../domain/models/resolved_video.dart';
import '../../../domain/models/tab_route.dart';
import '../../shell/controllers/navigation_controller.dart';
import 'playback_controller.dart';

/// Resolves a video or channel and hands the result to the player.
///
/// This replaces the architecture guide's `Command` type: `AsyncValue` already
/// carries the running/data/error states a command was there to expose, so
/// keeping both would be two spellings of one idea.
final class VideoLoader extends AsyncNotifier<ResolvedVideo?> {
  /// Riverpod hands a family notifier its argument through the constructor.
  VideoLoader(this.tabId);

  final int tabId;

  /// Set once the tab is closed.
  ///
  /// `ref.mounted` cannot tell: `TabsController.release` invalidates the
  /// providers of a tab nothing watches any more, which runs their disposers
  /// but leaves the ref looking mounted, so reads through it still work —
  /// and rebuild whatever they touch.
  bool _released = false;

  /// Bumped by every [load]. Only the newest request may touch the player or
  /// publish a result: a click on another video mid-resolve used to be
  /// dropped, and a hung resolve locked the tab out of loading anything.
  int _request = 0;

  @override
  FutureOr<ResolvedVideo?> build() {
    // Riverpod keeps the notifier across a rebuild, so this is reset rather
    // than set once.
    _released = false;
    _reconnecting = false;
    ref.onDispose(() => _released = true);
    // Weak so untouched tabs do not initialize playbackProvider /
    // fvpPlayerProvider just by watching VideoLoader, while still triggering
    // reconnect once a stream has been opened and drops.
    ref.listen(
      playbackProvider(tabId).select((state) => state.connectionLost),
      (_, lost) {
        if (lost) unawaited(_reconnect());
      },
      weak: true,
    );
    return null;
  }

  bool _reconnecting = false;
  DateTime? _lastReconnect;
  int _reconnectStreak = 0;

  /// Resolves the playing stream again and reopens it where it was.
  ///
  /// Always a fresh resolve: googlevideo URLs are signed for the IP that
  /// asked, and a Kick playlist token lasts ten minutes, so the old links may
  /// be dead even once the network is back. A failed resolve — no network
  /// yet, or a Kick channel offline — is retried with backoff until it
  /// works, the viewer loads something else, or the tab closes.
  Future<void> _reconnect() async {
    if (_reconnecting || _released || state.isLoading) return;
    final playback = ref.read(playbackProvider(tabId));
    final previous = playback.video;
    if (previous == null) return;
    _reconnecting = true;
    // A stream that drops again soon after reconnecting backs off further, so
    // one that opens and immediately fails does not spin.
    final last = _lastReconnect;
    _reconnectStreak =
        last != null && DateTime.now().difference(last) < _streakWindow
        ? _reconnectStreak + 1
        : 0;
    final request = _request;
    // Navigating away from the video ends the attempt too: a channel coming
    // back online should not start playing in a tab now showing something else.
    bool superseded() =>
        _released ||
        request != _request ||
        switch (ref.read(navigationProvider(tabId)).current) {
          WatchRoute(:final media) => media != previous.ref,
          _ => true,
        };
    final controller = ref.read(playbackProvider(tabId).notifier);
    final log = ref.read(playbackLogProvider);
    // Clears the "reconnecting" screen when the viewer has moved on, so coming
    // back shows the stream as it was; pressing play there stalls into a new
    // reconnect. Not after release: that player is already disposed.
    bool stop() {
      if (!superseded()) return false;
      if (!_released) controller.abandonReconnect();
      return true;
    }

    try {
      for (var attempt = _reconnectStreak; ; attempt++) {
        if (attempt > 0) {
          await Future<void>.delayed(_backoff(attempt));
          if (stop()) return;
        }
        final elapsed = Stopwatch()..start();
        log.record(
          tabId,
          PlaybackEvent.reconnectAttempt,
          site: previous.site,
          attempt: attempt + 1,
        );
        final ResolvedVideo video;
        try {
          video = await ref
              .read(videoRepositoryProvider)
              .resolve(previous.ref, fresh: true);
        } on Object catch (error) {
          if (stop()) return;
          log.record(
            tabId,
            PlaybackEvent.reconnectResolveFailed,
            site: previous.site,
            attempt: attempt + 1,
            elapsedMs: elapsed.elapsedMilliseconds,
          );
          controller.setReconnectReason('$error');
          continue;
        }
        if (stop()) return;
        log.record(
          tabId,
          PlaybackEvent.reconnectResolved,
          site: video.site,
          attempt: attempt + 1,
          elapsedMs: elapsed.elapsedMilliseconds,
        );
        // A broadcast ending is not a request to open its recording.
        if (previous.isLive && !video.isLive) {
          log.record(tabId, PlaybackEvent.broadcastEnded, site: video.site);
          controller.abandonReconnect();
          return;
        }
        final now = ref.read(playbackProvider(tabId));
        final track =
            video.videoTracks
                .where((t) => t.formatId == now.track?.formatId)
                .firstOrNull ??
            video.trackWithin(ref.read(preferencesProvider).maxHeight);
        final audio =
            video.audioTracks
                .where((a) => a.formatId == now.audio?.formatId)
                .firstOrNull ??
            video.audioFor(
              track,
              language:
                  now.audio?.language ??
                  ref.read(preferencesProvider).audioLanguage,
            );
        _lastReconnect = DateTime.now();
        state = AsyncValue.data(video);
        // Not awaited: open() waits on a first frame that may never come if
        // the network drops again, and a reconnect still in progress would
        // swallow the next loss. open() guards against being superseded.
        unawaited(
          controller.open(
            video,
            track: track,
            audio: audio,
            // A broadcast is prepared at its edge regardless.
            resumeAt: now.position,
          ),
        );
        return;
      }
    } finally {
      _reconnecting = false;
    }
  }

  static const _streakWindow = Duration(minutes: 1);

  static Duration _backoff(int attempt) =>
      Duration(seconds: attempt >= 5 ? 30 : 1 << attempt);

  /// Abandons a resolve in flight, keeping whatever is already loaded.
  void cancel() {
    if (!state.isLoading) return;
    _request++;
    state = AsyncValue.data(state.value);
  }

  /// Where a YouTube recording was left: Viewmux's own record first (exact),
  /// else the account's red bar as a fraction of the length, if it has already
  /// loaded (never waited for: opening must not depend on it). Finished videos
  /// start over.
  Duration _resumePoint(ResolvedVideo video) {
    if (video.isLive ||
        video.site != MediaSite.youtube ||
        video.kind != MediaKind.video) {
      return Duration.zero;
    }
    final local = ref.read(watchHistoryProvider)[video.id];
    if (local != null) return local.watched ? Duration.zero : local.position;
    final fraction = ref.read(youtubeProgressProvider).value?[video.id];
    final length = video.duration;
    if (fraction == null || length == null || fraction >= watchedFraction) {
      return Duration.zero;
    }
    return length * fraction;
  }

  Future<void> load(MediaRef media, {bool fresh = false}) async {
    final previous = state.value;
    final request = ++_request;
    state = const AsyncValue.loading();
    final log = ref.read(playbackLogProvider);
    final elapsed = Stopwatch()..start();
    log.record(tabId, PlaybackEvent.resolveStarted, site: media.site);
    var resolved = false;
    final result = await AsyncValue.guard(() async {
      final video = await ref
          .read(videoRepositoryProvider)
          .resolve(media, fresh: fresh);
      // Resolving takes a second or two, long enough to close the tab.
      // Reading its player now would rebuild the providers release() has
      // just freed: a fresh libmdk player, playing to a tab that no longer
      // exists, that nothing would ever dispose.
      if (_released || request != _request) return video;
      resolved = true;
      log.record(
        tabId,
        PlaybackEvent.resolved,
        site: media.site,
        live: video.isLive,
        elapsedMs: elapsed.elapsedMilliseconds,
      );
      final preferences = ref.read(preferencesProvider);
      final track = video.trackWithin(preferences.maxHeight);
      await ref
          .read(playbackProvider(tabId).notifier)
          .open(
            video,
            track: track,
            audio: video.audioFor(track, language: preferences.audioLanguage),
            resumeAt: _resumePoint(video),
          );
      return video;
    });
    if (_released || request != _request) return;
    if (result.hasError) {
      final event = resolved
          ? PlaybackEvent.openFailed
          : result.error is KickChannelOffline
          ? PlaybackEvent.channelOffline
          : PlaybackEvent.resolveFailed;
      log.record(
        tabId,
        event,
        site: media.site,
        elapsedMs: elapsed.elapsedMilliseconds,
      );
    }
    // An offline channel has its own page, with any previous video underneath.
    if (result case AsyncError(error: KickChannelOffline(:final slug))) {
      state = AsyncValue.data(previous);
      ref.read(navigationProvider(tabId).notifier).go(KickChannelRoute(slug));
      return;
    }
    state = result;
    // Navigating here rather than from a listener in the tab's view: the
    // view exists only while the tab is on screen, so a video resolved in a
    // background tab used to play with the tab still showing Home.
    if (result case AsyncData(value: final video)) {
      ref
          .read(navigationProvider(tabId).notifier)
          .go(WatchRoute(media: video.ref, title: video.title));
    }
  }
}

final videoLoaderProvider =
    AsyncNotifierProvider.family<VideoLoader, ResolvedVideo?, int>(
      VideoLoader.new,
    );

/// Whether a yt-dlp binary was found at all. Missing is a setup problem the
/// viewer can fix, so the UI says so instead of failing on every paste.
///
/// YouTube only: Kick resolves through its own API and plays without it.
final canResolveProvider = Provider<bool>(
  (ref) => ref.watch(ytDlpServiceProvider).isAvailable,
);
