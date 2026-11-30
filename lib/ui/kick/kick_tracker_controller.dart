/// The KickTracker stats section's state, shared by both builds. Each entry
/// point overrides [kickTrackerTransportProvider] with its client and
/// [kickTrackerEnabledProvider] with its own "Show KickTracker stats" setting.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/kick_tracker_repository.dart';
import '../../domain/models/kick_tracker.dart';

final kickTrackerTransportProvider = Provider<KickTrackerTransport>(
  (ref) => throw UnimplementedError('Override kickTrackerTransportProvider.'),
);

/// The viewer's "Show KickTracker stats" setting. Off: the section is not
/// built, so nothing is fetched.
final kickTrackerEnabledProvider = Provider<bool>(
  (ref) => throw UnimplementedError('Override kickTrackerEnabledProvider.'),
);

/// Holds the session cache, so it lives as long as the app.
final kickTrackerRepositoryProvider = Provider<KickTrackerRepository>(
  (ref) => KickTrackerRepository(ref.watch(kickTrackerTransportProvider)),
);

/// One channel's stats. Null until [KickTrackerStatsController.load]: four
/// requests for a section most viewers never open, so nothing is fetched
/// until someone does (as comments load). autoDispose is safe because the
/// repository, not this, holds the cache.
final kickTrackerStatsProvider = AsyncNotifierProvider.autoDispose
    .family<KickTrackerStatsController, KickTrackerStats?, String>(
      KickTrackerStatsController.new,
    );

final class KickTrackerStatsController
    extends AsyncNotifier<KickTrackerStats?> {
  KickTrackerStatsController(this.slug);

  final String slug;

  @override
  FutureOr<KickTrackerStats?> build() => null;

  bool get canRetry => switch (state.error) {
    KickTrackerException(:final failure) => failure.transient,
    _ => state.hasError,
  };

  /// Does nothing while loading or once loaded; after a failure it asks again.
  Future<void> load() async {
    if (state.isLoading || state.value != null) return;
    state = const AsyncValue.loading();
    final next = await AsyncValue.guard(
      () => ref.read(kickTrackerRepositoryProvider).stats(slug),
    );
    // The section may have gone (another channel, the setting turned off).
    if (ref.mounted) state = next;
  }
}

/// The live chart's readings for one channel, refreshed every
/// [KickTrackerLive.refresh] while the channel is live. Watched only by the
/// expanded section, so autoDispose is what stops the timer: collapsing the
/// section, leaving the channel or switching tabs drops the last watcher.
/// No automatic retry: a failure waits for the retry button.
final kickTrackerLiveProvider = AsyncNotifierProvider.autoDispose
    .family<KickTrackerLiveController, KickTrackerLive, String>(
      KickTrackerLiveController.new,
      retry: (_, _) => null,
    );

final class KickTrackerLiveController extends AsyncNotifier<KickTrackerLive> {
  KickTrackerLiveController(this.slug);

  final String slug;
  Timer? _timer;
  bool _busy = false;

  @override
  Future<KickTrackerLive> build() async {
    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
    });
    final live = await ref.read(kickTrackerRepositoryProvider).live(slug);
    if (live.live && ref.mounted) {
      _timer = Timer.periodic(KickTrackerLive.refresh, (_) => _refresh());
    }
    return live;
  }

  bool get canRetry => switch (state.error) {
    KickTrackerException(:final failure) => failure.transient,
    _ => state.hasError,
  };

  /// After a failed first answer: ask again.
  void retry() => ref.invalidateSelf();

  Future<void> _refresh() async {
    if (_busy) return;
    _busy = true;
    try {
      final next = await AsyncValue.guard(
        () => ref.read(kickTrackerRepositoryProvider).live(slug),
      );
      if (!ref.mounted) return;
      if (next case AsyncData(:final value)) {
        state = next;
        if (!value.live) {
          // The stream ended; nothing more to read until the section is opened again.
          _timer?.cancel();
          _timer = null;
        }
      }
      // On error: keep the current state; one busy or unreachable minute is not
      // worth blanking a chart that is on screen; the next tick asks again.
    } finally {
      _busy = false;
    }
  }
}
