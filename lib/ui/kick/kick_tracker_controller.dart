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
