import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/domain/models/kick_follow.dart';

import 'support/fake_preferences_store.dart';

/// Follows are stored as one JSON string under `kick.follows`. These pin down
/// that they survive a restart in order, that an empty list removes the key
/// rather than writing `[]`, and that a damaged value costs as little as it
/// can.
void main() {
  ProviderContainer containerOn(FakePreferencesStore store) {
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the key is in the allow-list', () {
    expect(PreferenceKeys.all, contains(PreferenceKeys.kickFollows));
  });

  test('follows round-trip through the store, in order', () {
    final store = FakePreferencesStore();
    containerOn(store).read(preferencesProvider.notifier).setKickFollows([
      KickFollow(slug: 'xqc', name: 'xQc', avatarUrl: 'https://a/x.webp'),
      KickFollow(slug: 'Adin', name: 'Adin'),
      KickFollow(slug: 'nobody'),
    ]);

    // A fresh container is a restart: it reads only what the store holds.
    final restarted = containerOn(store).read(preferencesProvider);
    expect(restarted.kickFollows.map((f) => f.slug), ['xqc', 'adin', 'nobody']);
    expect(restarted.kickFollows.first.name, 'xQc');
    expect(restarted.kickFollows.first.avatarUrl, 'https://a/x.webp');
    expect(restarted.kickFollows.last.name, isNull);
    expect(restarted.kickFollows.last.label, 'nobody');
  });

  test('clearing the list removes the key', () {
    final store = FakePreferencesStore();
    final container = containerOn(store);
    final controller = container.read(preferencesProvider.notifier);
    controller.setKickFollows([KickFollow(slug: 'xqc')]);
    expect(store.values, contains(PreferenceKeys.kickFollows));

    controller.setKickFollows(const []);
    expect(store.values, isNot(contains(PreferenceKeys.kickFollows)));
    expect(container.read(preferencesProvider).kickFollows, isEmpty);
    expect(containerOn(store).read(preferencesProvider).kickFollows, isEmpty);
  });

  test('nothing secret, nothing extra: slug, name, picture', () {
    final store = FakePreferencesStore();
    containerOn(store).read(preferencesProvider.notifier).setKickFollows([
      KickFollow(slug: 'xqc', name: 'xQc', avatarUrl: 'https://a/x.webp'),
      KickFollow(slug: 'adin'),
    ]);
    expect(
      store.values[PreferenceKeys.kickFollows],
      '[{"slug":"xqc","name":"xQc","avatar":"https://a/x.webp"},'
      '{"slug":"adin"}]',
    );
  });

  group('a damaged value', () {
    test('that is not JSON reads as no follows', () {
      final store = FakePreferencesStore({PreferenceKeys.kickFollows: '[{'});
      expect(containerOn(store).read(preferencesProvider).kickFollows, isEmpty);
    });

    test('costs only the entries that are not follows', () {
      final store = FakePreferencesStore({
        PreferenceKeys.kickFollows:
            '[{"slug":"xqc"}, 42, {"name":"no slug"}, {"slug":"  "},'
            ' {"slug":"XQC","name":"dupe"}, {"slug":"adin","name":7}]',
      });
      final follows = containerOn(store).read(preferencesProvider).kickFollows;
      expect(follows.map((f) => f.slug), ['xqc', 'adin']);
      expect(
        follows.first.name,
        isNull,
        reason: 'the first xqc keeps its place',
      );
      expect(follows.last.name, isNull, reason: 'a non-string name is dropped');
    });
  });
}
