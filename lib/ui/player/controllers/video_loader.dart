import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../domain/models/resolved_video.dart';
import 'playback_controller.dart';

/// Resolves a pasted link and hands the result to the player.
///
/// This replaces the architecture guide's `Command` type: `AsyncValue` already
/// carries the running/data/error states a command was there to expose, so
/// keeping both would be two spellings of one idea.
final class VideoLoader extends AsyncNotifier<ResolvedVideo?> {
  /// Riverpod hands a family notifier its argument through the constructor.
  VideoLoader(this.tabId);

  final int tabId;

  @override
  FutureOr<ResolvedVideo?> build() => null;

  Future<void> load(String input) async {
    if (state.isLoading) return;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final video = await ref.read(videoRepositoryProvider).resolve(input);
      final preferences = ref.read(preferencesProvider);
      final track = video.trackWithin(preferences.maxHeight);
      await ref
          .read(playbackProvider(tabId).notifier)
          .open(
            video,
            track: track,
            audio: video.audioFor(track, language: preferences.audioLanguage),
          );
      return video;
    });
  }
}

final videoLoaderProvider =
    AsyncNotifierProvider.family<VideoLoader, ResolvedVideo?, int>(
      VideoLoader.new,
    );

/// Whether a yt-dlp binary was found at all. Missing is a setup problem the
/// viewer can fix, so the UI says so instead of failing on every paste.
final canResolveProvider = Provider<bool>(
  (ref) => ref.watch(ytDlpServiceProvider).isAvailable,
);
