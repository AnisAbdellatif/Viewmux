import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/repositories/playback_log.dart';
import '../domain/models/cache_limit.dart';
import '../domain/models/kick_follow.dart';
import '../domain/models/preferences.dart';

/// Keys written to disk. Named as a set so the cache can be told exactly what
/// to hold — `SharedPreferencesWithCache` refuses reads outside its filter,
/// which turns a typo into an error instead of a silent null.
abstract final class PreferenceKeys {
  static const maxHeight = 'playback.maxHeight';
  static const defaultVolume = 'playback.defaultVolume';
  static const audioLanguage = 'playback.audioLanguage';
  static const cookieSource = 'playback.cookieSource';
  static const cookieFile = 'playback.cookieFile';
  static const cacheSeconds = 'playback.cacheSeconds';
  static const cacheMegabytes = 'playback.cacheMegabytes';
  static const startBufferMs = 'playback.startBufferMs';
  static const kickLatencyTargetMs = 'playback.kickLatencyTargetMs';
  static const kickLowLatency = 'playback.kickLowLatency';
  static const kickRewind = 'playback.kickRewind';
  static const hardwareDecoding = 'playback.hardwareDecoding';
  // The stored name is from when only Kick had a cap; kept so a saved cap
  // survives the rename.
  static const maxMbps = 'playback.kickMaxMbps';
  static const kickFollows = 'kick.follows';
  static const kickTrackerStats = 'kick.trackerStats';
  // Not a setting: remembers that the first-run yt-dlp download was refused.
  static const ytDlpDeclined = 'tools.ytDlpDeclined';

  static const all = {
    maxHeight,
    defaultVolume,
    audioLanguage,
    cookieSource,
    cookieFile,
    cacheSeconds,
    cacheMegabytes,
    startBufferMs,
    kickLatencyTargetMs,
    kickLowLatency,
    kickRewind,
    hardwareDecoding,
    maxMbps,
    kickFollows,
    kickTrackerStats,
    ytDlpDeclined,
    PlaybackLog.key,
  };
}

/// Loaded in `main` before `runApp` and injected as an override, so reads here
/// are synchronous and [PreferencesController.build] does not have to be async.
final sharedPreferencesProvider = Provider<SharedPreferencesWithCache>(
  (ref) => throw UnimplementedError(
    'sharedPreferencesProvider must be overridden in ProviderScope',
  ),
);

/// App-wide preferences, persisted.
///
/// Kept beside the composition root rather than under `ui/settings/` because
/// the player and the provider that builds it both read this; having them
/// import a settings *view's* controller would invert the layering.
// base, not final: the playback probe subclasses it to override values for one
// run in memory (lib/dev/playback_probe.dart).
base class PreferencesController extends Notifier<Preferences> {
  @override
  Preferences build() {
    final store = ref.watch(sharedPreferencesProvider);
    return Preferences(
      maxHeight: store.getInt(PreferenceKeys.maxHeight),
      defaultVolume: store.getDouble(PreferenceKeys.defaultVolume) ?? 1,
      audioLanguage: store.getString(PreferenceKeys.audioLanguage),
      cookieSource: store.getString(PreferenceKeys.cookieSource),
      cookieFile: store.getString(PreferenceKeys.cookieFile),
      cacheLimit: CacheLimit(
        window: switch (store.getInt(PreferenceKeys.cacheSeconds)) {
          0 => null,
          final seconds? when seconds > 0 => Duration(seconds: seconds),
          _ => CacheLimit.defaultWindow,
        },
        megabytes: switch (store.getInt(PreferenceKeys.cacheMegabytes)) {
          final mb? when mb > 0 && mb <= 500 => mb,
          _ => null,
        },
      ),
      // Zero is a real choice here, so absent is the only thing that means
      // "not set" — unlike cacheSeconds, where zero means unlimited.
      startBuffer: switch (store.getInt(PreferenceKeys.startBufferMs)) {
        final ms? => Duration(milliseconds: ms),
        _ => Preferences.defaultStartBuffer,
      },
      kickLatencyTarget: switch (store.getInt(
        PreferenceKeys.kickLatencyTargetMs,
      )) {
        final ms? => Duration(milliseconds: ms),
        _ => Preferences.defaultKickLatencyTarget,
      },
      kickLowLatency: store.getBool(PreferenceKeys.kickLowLatency) ?? true,
      kickRewind: store.getBool(PreferenceKeys.kickRewind) ?? false,
      hardwareDecoding: store.getBool(PreferenceKeys.hardwareDecoding) ?? true,
      maxMbps: store.getInt(PreferenceKeys.maxMbps),
      kickFollows: KickFollow.decodeList(
        store.getString(PreferenceKeys.kickFollows),
      ),
      kickTrackerStats: store.getBool(PreferenceKeys.kickTrackerStats) ?? true,
    );
  }

  /// Null means no cap: take the best stream the video offers.
  void setMaxHeight(int? value) {
    state = state.copyWith(maxHeight: value);
    final store = ref.read(sharedPreferencesProvider);
    // Absent, not zero — the key has to go away so "best available" survives a
    // restart rather than reading back as a cap of 0.
    if (value == null) {
      store.remove(PreferenceKeys.maxHeight);
    } else {
      store.setInt(PreferenceKeys.maxHeight, value);
    }
  }

  void setDefaultVolume(double value) {
    final volume = value.clamp(0.0, 1.0);
    state = state.copyWith(defaultVolume: volume);
    ref
        .read(sharedPreferencesProvider)
        .setDouble(PreferenceKeys.defaultVolume, volume);
  }

  /// Null means the language the video was published in.
  void setAudioLanguage(String? value) {
    state = state.copyWith(audioLanguage: value);
    final store = ref.read(sharedPreferencesProvider);
    // Absent, not empty — so "original" survives a restart rather than reading
    // back as a request for a language with no name.
    if (value == null) {
      store.remove(PreferenceKeys.audioLanguage);
    } else {
      store.setString(PreferenceKeys.audioLanguage, value);
    }
  }

  /// Null means resolve streams anonymously.
  void setCookieSource(String? value) {
    state = state.copyWith(cookieSource: value);
    _writeOrRemove(PreferenceKeys.cookieSource, value);
  }

  void setCookieFile(String? value) {
    final path = (value == null || value.trim().isEmpty) ? null : value.trim();
    state = state.copyWith(cookieFile: path);
    _writeOrRemove(PreferenceKeys.cookieFile, path);
  }

  /// Unlike the others this reaches into tabs that are already playing —
  /// `PlaybackController` watches it — because a cache size is a knob you turn
  /// while watching something stutter, not one you set and then reopen a video
  /// to test.
  Future<void> setCacheTime(Duration? window) async {
    state = state.copyWith(
      cacheLimit: CacheLimit(
        window: window,
        megabytes: state.cacheLimit.megabytes,
      ),
    );
    await ref
        .read(sharedPreferencesProvider)
        .setInt(PreferenceKeys.cacheSeconds, window?.inSeconds ?? 0);
  }

  Future<void> setCacheSize(int? megabytes) async {
    final window = state.cacheLimit.window;
    state = state.copyWith(
      cacheLimit: CacheLimit(window: window, megabytes: megabytes),
    );
    final store = ref.read(sharedPreferencesProvider);
    if (megabytes == null) {
      await store.remove(PreferenceKeys.cacheMegabytes);
    } else {
      await store.setInt(PreferenceKeys.cacheMegabytes, megabytes);
    }
  }

  /// Like the cache, this reaches into tabs that are already playing.
  void setStartBuffer(Duration value) {
    state = state.copyWith(startBuffer: value);
    ref
        .read(sharedPreferencesProvider)
        .setInt(PreferenceKeys.startBufferMs, value.inMilliseconds);
  }

  /// Reaches tabs already playing a Kick broadcast, like the start buffer.
  void setKickLatencyTarget(Duration value) {
    state = state.copyWith(kickLatencyTarget: value);
    ref
        .read(sharedPreferencesProvider)
        .setInt(PreferenceKeys.kickLatencyTargetMs, value.inMilliseconds);
  }

  /// Applies to the next Kick channel opened, like the other preferences
  /// that change what a stream *is* rather than how it is buffered.
  void setKickLowLatency(bool value) {
    state = state.copyWith(kickLowLatency: value);
    ref
        .read(sharedPreferencesProvider)
        .setBool(PreferenceKeys.kickLowLatency, value);
  }

  /// Applies to the next Kick channel opened.
  void setKickRewind(bool value) {
    state = state.copyWith(kickRewind: value);
    ref
        .read(sharedPreferencesProvider)
        .setBool(PreferenceKeys.kickRewind, value);
  }

  /// Applies to the next video opened: swapping decoders under a running
  /// stream would mean reopening it.
  void setHardwareDecoding(bool value) {
    state = state.copyWith(hardwareDecoding: value);
    ref
        .read(sharedPreferencesProvider)
        .setBool(PreferenceKeys.hardwareDecoding, value);
  }

  /// Null means no cap. The proxy reads it on every chunk, so a change reaches
  /// a stream that is already routed through it within a moment; a stream that
  /// was opened without a cap is routed only when it is next opened.
  void setMaxMbps(int? value) {
    state = state.copyWith(maxMbps: value);
    final store = ref.read(sharedPreferencesProvider);
    if (value == null) {
      store.remove(PreferenceKeys.maxMbps);
    } else {
      store.setInt(PreferenceKeys.maxMbps, value);
    }
  }

  void setKickTrackerStats(bool value) {
    state = state.copyWith(kickTrackerStats: value);
    final store = ref.read(sharedPreferencesProvider);
    // On is the default, so it is stored as an absent key.
    if (value) {
      store.remove(PreferenceKeys.kickTrackerStats);
    } else {
      store.setBool(PreferenceKeys.kickTrackerStats, false);
    }
  }

  Future<void> mergeKickFollows(Iterable<KickFollow> remote) async {
    final local = state.kickFollows;
    final known = {for (final follow in local) follow.slug};
    final added = [
      for (final follow in remote)
        if (known.add(follow.slug)) follow,
    ];
    if (added.isEmpty) return;

    final merged = List<KickFollow>.unmodifiable([...local, ...added]);
    state = state.copyWith(kickFollows: merged);
    final store = ref.read(sharedPreferencesProvider);
    await store.setString(
      PreferenceKeys.kickFollows,
      KickFollow.encodeList(merged),
    );
  }

  Future<void> toggleKickFollow(KickFollow follow) async {
    final current = state.kickFollows;
    final normalized = follow.slug.toLowerCase();
    final exists = current.any((f) => f.slug == normalized);
    final updated = exists
        ? current.where((f) => f.slug != normalized).toList(growable: false)
        : [...current, follow];
    state = state.copyWith(kickFollows: updated);
    final store = ref.read(sharedPreferencesProvider);
    await store.setString(
      PreferenceKeys.kickFollows,
      KickFollow.encodeList(updated),
    );
  }

  bool isKickFollowed(String slug) =>
      state.kickFollows.any((f) => f.slug == slug.toLowerCase());

  /// Absent, not empty — so "unset" survives a restart rather than reading
  /// back as a deliberate empty value.
  void _writeOrRemove(String key, String? value) {
    final store = ref.read(sharedPreferencesProvider);
    if (value == null) {
      store.remove(key);
    } else {
      store.setString(key, value);
    }
  }
}

final preferencesProvider =
    NotifierProvider<PreferencesController, Preferences>(
      PreferencesController.new,
    );
