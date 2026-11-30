import 'package:shared_preferences/shared_preferences.dart';
import 'package:viewmux/config/preferences.dart';

/// `SharedPreferencesWithCache` in memory, for tests.
///
/// The real one needs a platform implementation `flutter test` does not
/// register, and the package's own in-memory stand-in lives in a package this
/// project does not depend on. This keeps the behaviour that matters: like
/// the real cache it refuses any key outside [PreferenceKeys.all], so a key
/// left out of the allow-list fails here exactly as it would in the app.
final class FakePreferencesStore implements SharedPreferencesWithCache {
  FakePreferencesStore([Map<String, Object>? values]) : values = {...?values};

  /// What would be on disk. Tests read it to check a key is really gone.
  final Map<String, Object> values;

  void _check(String key) {
    if (!PreferenceKeys.all.contains(key)) {
      throw ArgumentError('$key is not included in the PreferencesFilter');
    }
  }

  T? _get<T>(String key) {
    _check(key);
    return values[key] as T?;
  }

  Future<void> _set(String key, Object value) async {
    _check(key);
    values[key] = value;
  }

  @override
  bool containsKey(String key) {
    _check(key);
    return values.containsKey(key);
  }

  @override
  Set<String> get keys => values.keys.toSet();

  @override
  Object? get(String key) => _get<Object>(key);

  @override
  bool? getBool(String key) => _get<bool>(key);

  @override
  int? getInt(String key) => _get<int>(key);

  @override
  double? getDouble(String key) => _get<double>(key);

  @override
  String? getString(String key) => _get<String>(key);

  @override
  List<String>? getStringList(String key) => _get<List<String>>(key);

  @override
  Future<void> setBool(String key, bool value) => _set(key, value);

  @override
  Future<void> setInt(String key, int value) => _set(key, value);

  @override
  Future<void> setDouble(String key, double value) => _set(key, value);

  @override
  Future<void> setString(String key, String value) => _set(key, value);

  @override
  Future<void> setStringList(String key, List<String> value) =>
      _set(key, List.of(value));

  @override
  Future<void> remove(String key) async {
    _check(key);
    values.remove(key);
  }

  @override
  Future<void> clear() async => values.clear();

  @override
  Future<void> reloadCache() async {}
}
