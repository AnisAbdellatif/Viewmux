import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/config/watch_history.dart';

Future<ProviderContainer> _container([
  Map<String, Object> initial = const {},
]) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData(initial);
  final store = await SharedPreferencesWithCache.create(
    cacheOptions: SharedPreferencesWithCacheOptions(
      allowList: PreferenceKeys.all,
    ),
  );
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(store)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  const minute = Duration(minutes: 1);

  test('skips an open, then keeps progress that moved far enough', () async {
    final c = await _container();
    final history = c.read(watchHistoryProvider.notifier);
    history.record('a', const Duration(seconds: 2), minute * 10);
    expect(c.read(watchHistoryProvider), isEmpty);
    history.record('a', const Duration(seconds: 30), minute * 10);
    history.record('a', const Duration(seconds: 32), minute * 10);
    expect(
      c.read(watchHistoryProvider)['a']!.position,
      const Duration(seconds: 30),
    );
    history.record('a', const Duration(seconds: 32), minute * 10, force: true);
    expect(
      c.read(watchHistoryProvider)['a']!.position,
      const Duration(seconds: 32),
    );
  });

  test('watched at 95%, and survives a restart', () async {
    final c = await _container();
    c
        .read(watchHistoryProvider.notifier)
        .record('a', const Duration(seconds: 570), minute * 10);
    final stored = c
        .read(sharedPreferencesProvider)
        .getString(PreferenceKeys.watchProgress)!;
    final back = WatchHistoryController.decode(stored)['a']!;
    expect(back.watched, isTrue);
    expect(back.duration, minute * 10);
  });

  test('a damaged value costs only the bad entries', () {
    expect(WatchHistoryController.decode('not json'), isEmpty);
    final decoded = WatchHistoryController.decode(
      '{"a":[1000,60000,1],"b":"x"}',
    );
    expect(decoded.keys, ['a']);
  });

  test('the oldest entries go first at the cap', () async {
    final c = await _container();
    final history = c.read(watchHistoryProvider.notifier);
    for (var i = 0; i <= WatchHistoryController.capacity; i++) {
      history.record('v$i', const Duration(seconds: 30), minute * 10);
    }
    final all = c.read(watchHistoryProvider);
    expect(all.length, WatchHistoryController.capacity);
    expect(all.containsKey('v0'), isFalse);
  });
}
