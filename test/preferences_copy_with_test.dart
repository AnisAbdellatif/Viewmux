import 'package:viewmux/domain/models/preferences.dart';
import 'package:flutter_test/flutter_test.dart';

/// `Preferences.copyWith` has to tell "not passed" from "set to null", which
/// a plain nullable parameter cannot express — five of these fields use null
/// as a real value. It does that with a sentinel, and a sentinel is exactly
/// the kind of machinery that breaks quietly when a field is added, so the
/// distinction is pinned down here.
void main() {
  const full = Preferences(
    maxHeight: 1080,
    defaultVolume: 0.5,
    audioLanguage: 'de',
    cookieSource: Preferences.managedBrowser,
    cookieFile: '/tmp/cookies.txt',
    cacheWindow: Duration(minutes: 2),
    startBuffer: Duration(seconds: 3),
    kickLowLatency: false,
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
    expect(full.copyWith(cookieFile: '/other').cookieFile, '/other');
    expect(
      full.copyWith(cacheWindow: const Duration(minutes: 5)).cacheWindow,
      const Duration(minutes: 5),
    );
    expect(
      full.copyWith(startBuffer: Duration.zero).startBuffer,
      Duration.zero,
    );
    expect(full.copyWith(kickLowLatency: true).kickLowLatency, isTrue);
  });

  test('null is a value, not an omission', () {
    // Each of these means something: no cap, original audio, anonymous, no
    // cookies file, unlimited cache. Passing null must clear the field
    // rather than leave it alone.
    expect(full.copyWith(maxHeight: null).maxHeight, isNull);
    expect(full.copyWith(audioLanguage: null).audioLanguage, isNull);
    expect(full.copyWith(cookieSource: null).cookieSource, isNull);
    expect(full.copyWith(cookieFile: null).cookieFile, isNull);
    expect(full.copyWith(cacheWindow: null).cacheWindow, isNull);
  });

  test('clearing one nullable leaves the rest alone', () {
    final cleared = full.copyWith(maxHeight: null);
    expect(cleared.maxHeight, isNull);
    expect(cleared.audioLanguage, 'de');
    expect(cleared.cookieSource, Preferences.managedBrowser);
    expect(cleared.cookieFile, '/tmp/cookies.txt');
    expect(cleared.cacheWindow, const Duration(minutes: 2));
    expect(cleared.defaultVolume, 0.5);
    expect(cleared.startBuffer, const Duration(seconds: 3));
    expect(cleared.kickLowLatency, isFalse);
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
      full.copyWith(cacheWindow: null),
      full.copyWith(startBuffer: Duration.zero),
      full.copyWith(kickLowLatency: true),
    ];
    for (final variant in variants) {
      expect(variant, isNot(full));
      expect(variant.hashCode, isNot(full.hashCode));
    }
    expect(full.copyWith(), full);
    expect(full.copyWith().hashCode, full.hashCode);
  });
}
