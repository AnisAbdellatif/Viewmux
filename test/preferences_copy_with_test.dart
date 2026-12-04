import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/domain/models/cache_limit.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/domain/models/preferences.dart';
import 'package:flutter_test/flutter_test.dart';

/// `Preferences.copyWith` has to tell "not passed" from "set to null", which
/// a plain nullable parameter cannot express — five of these fields use null
/// as a real value. It does that with a sentinel, and a sentinel is exactly
/// the kind of machinery that breaks quietly when a field is added, so the
/// distinction is pinned down here.
void main() {
  final full = Preferences(
    maxHeight: 1080,
    defaultVolume: 0.5,
    audioLanguage: 'de',
    cookieSource: Preferences.managedBrowser,
    cookieFile: '/tmp/cookies.txt',
    cacheLimit: const CacheLimit(window: Duration(minutes: 2)),
    startBuffer: const Duration(seconds: 3),
    kickLowLatency: false,
    kickRewind: true,
    hardwareDecoding: false,
    maxMbps: 12,
    kickFollows: [KickFollow(slug: 'initial')],
    kickTrackerStats: false,
  );

  test('an empty copy changes nothing', () {
    expect(full.copyWith(), full);
  });

  test('each field can be replaced without disturbing the others', () {
    expect(full.copyWith(maxHeight: 720).maxHeight, 720);
    expect(full.copyWith(maxHeight: 720).audioLanguage, 'de');

    expect(full.copyWith(defaultVolume: 0.2).defaultVolume, 0.2);
    expect(full.copyWith(audioLanguage: 'fr').audioLanguage, 'fr');
    expect(full.copyWith(cookieSource: 'x').cookieSource, 'x');
    expect(full.copyWith(maxMbps: null).maxMbps, isNull);
    expect(full.copyWith(kickLowLatency: true).maxMbps, 12);
    expect(full.copyWith(cookieFile: '/other').cookieFile, '/other');
    expect(
      full.copyWith(cacheLimit: const CacheLimit(megabytes: 100)).cacheLimit,
      const CacheLimit(megabytes: 100),
    );
    expect(
      full.copyWith(startBuffer: Duration.zero).startBuffer,
      Duration.zero,
    );
    expect(full.copyWith(kickLowLatency: true).kickLowLatency, isTrue);
    expect(full.copyWith(kickRewind: false).kickRewind, isFalse);
    expect(full.copyWith(kickLowLatency: true).kickRewind, isTrue);
    expect(
      full.copyWith(kickFollows: [KickFollow(slug: 'other')]).kickFollows,
      [KickFollow(slug: 'other')],
    );
  });

  test('null is a value, not an omission', () {
    // Each of these means something: no cap, original audio, anonymous, no
    // cookies file. Passing null must clear the field
    // rather than leave it alone.
    expect(full.copyWith(maxHeight: null).maxHeight, isNull);
    expect(full.copyWith(audioLanguage: null).audioLanguage, isNull);
    expect(full.copyWith(cookieSource: null).cookieSource, isNull);
    expect(full.copyWith(cookieFile: null).cookieFile, isNull);
  });

  test('clearing one nullable leaves the rest alone', () {
    final cleared = full.copyWith(maxHeight: null);
    expect(cleared.maxHeight, isNull);
    expect(cleared.audioLanguage, 'de');
    expect(cleared.cookieSource, Preferences.managedBrowser);
    expect(cleared.cookieFile, '/tmp/cookies.txt');
    expect(cleared.cacheLimit, const CacheLimit(window: Duration(minutes: 2)));
    expect(cleared.defaultVolume, 0.5);
    expect(cleared.startBuffer, const Duration(seconds: 3));
    expect(cleared.kickLowLatency, isFalse);
    expect(cleared.hardwareDecoding, isFalse);
  });

  test('equality and hashCode cover every field', () {
    // If a new field is added to the class but not to == , one of these
    // pairs starts comparing equal and this fails.
    final variants = <Preferences>[
      full.copyWith(maxHeight: null),
      full.copyWith(defaultVolume: 0.9),
      full.copyWith(audioLanguage: null),
      full.copyWith(cookieSource: null),
      full.copyWith(cookieFile: null),
      full.copyWith(cacheLimit: const CacheLimit(window: null)),
      full.copyWith(startBuffer: Duration.zero),
      full.copyWith(kickLowLatency: true),
      full.copyWith(kickRewind: false),
      full.copyWith(hardwareDecoding: true),
      full.copyWith(kickFollows: const []),
      full.copyWith(kickTrackerStats: true),
    ];
    for (final variant in variants) {
      expect(variant, isNot(full));
      expect(variant.hashCode, isNot(full.hashCode));
    }
    expect(full.copyWith(), full);
    expect(full.copyWith().hashCode, full.hashCode);
    // Follows compare by value, not by list identity.
    final a = full.copyWith(
      kickFollows: [KickFollow(slug: 'XQC', name: 'xQc')],
    );
    final b = full.copyWith(
      kickFollows: [KickFollow(slug: 'xqc', name: 'xQc')],
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  test('cache choices round-trip and retain legacy time values', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final cache = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: PreferenceKeys.all,
      ),
    );
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(cache)],
    );
    addTearDown(container.dispose);
    expect(container.read(preferencesProvider).cacheLimit, const CacheLimit());
    await cache.setInt(PreferenceKeys.cacheSeconds, 120);
    container.invalidate(preferencesProvider);
    expect(
      container.read(preferencesProvider).cacheLimit,
      const CacheLimit(window: Duration(minutes: 2)),
    );

    final controller = container.read(preferencesProvider.notifier);
    await controller.setCacheSize(100);
    await controller.setCacheTime(const Duration(minutes: 5));
    await cache.reloadCache();
    container.invalidate(preferencesProvider);
    expect(
      container.read(preferencesProvider).cacheLimit,
      const CacheLimit(window: Duration(minutes: 5), megabytes: 100),
    );

    final reloaded = container.read(preferencesProvider.notifier);
    await reloaded.setCacheTime(null);
    expect(
      container.read(preferencesProvider).cacheLimit,
      const CacheLimit(window: null, megabytes: 100),
    );
    await reloaded.setCacheSize(null);
    await cache.reloadCache();
    container.invalidate(preferencesProvider);
    expect(
      container.read(preferencesProvider).cacheLimit,
      const CacheLimit(window: null),
    );
  });

  group('PreferencesController kick follows', () {
    test(
      'toggleKickFollow adds and removes follows, isKickFollowed checks slug',
      () async {
        SharedPreferencesAsyncPlatform.instance =
            InMemorySharedPreferencesAsync.empty();
        final cache = await SharedPreferencesWithCache.create(
          cacheOptions: const SharedPreferencesWithCacheOptions(
            allowList: PreferenceKeys.all,
          ),
        );
        final container = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(cache)],
        );
        addTearDown(container.dispose);

        final controller = container.read(preferencesProvider.notifier);
        expect(controller.isKickFollowed('xqc'), isFalse);
        expect(container.read(preferencesProvider).kickFollows, isEmpty);

        final follow = KickFollow(slug: 'XqC', name: 'xQc');
        await controller.toggleKickFollow(follow);

        expect(controller.isKickFollowed('XQC'), isTrue);
        expect(controller.isKickFollowed('xqc'), isTrue);
        expect(container.read(preferencesProvider).kickFollows.length, 1);
        expect(
          container.read(preferencesProvider).kickFollows.first.slug,
          'xqc',
        );

        // Toggle again to remove
        await controller.toggleKickFollow(KickFollow(slug: 'xqc'));
        expect(controller.isKickFollowed('xqc'), isFalse);
        expect(container.read(preferencesProvider).kickFollows, isEmpty);
      },
    );
  });
}
