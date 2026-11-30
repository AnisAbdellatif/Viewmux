import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/data/repositories/kick_follows_repository.dart';
import 'package:viewmux/data/services/kick_api_client.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/ui/follows/controllers/add_follow_controller.dart';
import 'package:viewmux/ui/follows/controllers/kick_follows_controller.dart';

import 'support/fake_preferences_store.dart';

void main() {
  late List<String> requested;
  late KickFollowsRepository repository;
  late ProviderContainer container;

  setUp(() {
    requested = [];
    repository = KickFollowsRepository(
      fetch: (slug) async {
        requested.add(slug);
        return switch (slug) {
          'xqc' => const KickChannelStatus(
            slug: 'xqc',
            name: 'xQc',
            avatarUrl: 'https://a/x.webp',
          ),
          'broken' => throw const FormatException('unexpected shape'),
          _ => throw const KickException(
            'There is no Kick channel by that name.',
          ),
        };
      },
    );
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(FakePreferencesStore()),
        kickFollowsRepositoryProvider.overrideWithValue(repository),
      ],
    );
    // autoDispose: something has to be listening, as the field is in the app.
    container.listen(addFollowProvider, (_, _) {});
  });
  tearDown(() => container.dispose());

  AddFollowController adder() => container.read(addFollowProvider.notifier);
  List<KickFollow> follows() => container.read(kickFollowsProvider);
  String? errorText() => container.read(addFollowProvider).error?.toString();

  test('a name Kick knows is followed with its name and picture', () async {
    expect(await adder().submit('@xQc'), isTrue);
    expect(requested, ['xqc']);
    expect(
      follows().single,
      KickFollow(slug: 'xqc', name: 'xQc', avatarUrl: 'https://a/x.webp'),
    );
    expect(container.read(addFollowProvider), const AsyncData<void>(null));
    expect(
      repository.lastKnown('xqc')?.name,
      'xQc',
      reason: 'the answer is cached so the list draws it at once',
    );
  });

  test('a link works too', () async {
    expect(await adder().submit('https://kick.com/xQc'), isTrue);
    expect(follows().single.slug, 'xqc');
  });

  test('something that cannot be a channel never reaches Kick', () async {
    expect(await adder().submit('two words'), isFalse);
    expect(requested, isEmpty);
    expect(follows(), isEmpty);
    expect(errorText(), contains('not a Kick channel'));
  });

  test("Kick's refusal is shown in its own words", () async {
    expect(await adder().submit('nobody_here'), isFalse);
    expect(follows(), isEmpty);
    expect(errorText(), 'There is no Kick channel by that name.');
  });

  test('an unexpected failure is worded, not dumped', () async {
    expect(await adder().submit('broken'), isFalse);
    expect(errorText(), startsWith('Could not reach Kick.'));
  });

  test('a later attempt is not overwritten by an earlier answer', () async {
    final first = adder().submit('nobody_here');
    final second = adder().submit('xqc');
    expect(await first, isFalse);
    expect(await second, isTrue);
    expect(container.read(addFollowProvider), const AsyncData<void>(null));
    expect(follows().single.slug, 'xqc');
  });
}
