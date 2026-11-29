import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:viewmux/config/preferences.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/data/repositories/kick_follows_repository.dart';
import 'package:viewmux/domain/models/kick_account.dart';
import 'package:viewmux/domain/models/kick_follow.dart';
import 'package:viewmux/ui/auth/controllers/kick_auth_controller.dart';
import 'package:viewmux/ui/common/widgets/kick_sidebar.dart';

class _SignedOut extends KickAuthController {
  @override
  Future<KickAccount?> build() async => null;
}

void main() {
  testWidgets('lists offline follows and leaves followed channels out of '
      'the recommendations', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final cache = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(
        allowList: PreferenceKeys.all,
      ),
    );
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(cache),
        kickAuthProvider.overrideWith(_SignedOut.new),
        kickFollowsRepositoryProvider.overrideWithValue(
          KickFollowsRepository(
            fetch: (slug) async => KickChannelStatus(
              slug: slug,
              name: slug == 'liv' ? 'Live Follow' : 'Offline Follow',
              live: slug == 'liv'
                  ? const KickLiveSession(category: 'IRL')
                  : null,
            ),
          ),
        ),
        recommendedChannelsProvider.overrideWith(
          (ref) async => const [
            // Already followed: must not appear a second time.
            KickChannelStatus(
              slug: 'liv',
              name: 'Live Follow',
              live: KickLiveSession(category: 'IRL'),
            ),
            KickChannelStatus(
              slug: 'other',
              name: 'Suggested',
              live: KickLiveSession(category: 'Music'),
            ),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    for (final slug in ['liv', 'off']) {
      await container
          .read(preferencesProvider.notifier)
          .toggleKickFollow(KickFollow(slug: slug));
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: KickSidebar(onSelectChannel: (_) {})),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Follow'), findsOneWidget);
    expect(find.text('Offline Follow'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('RECOMMENDED'), findsOneWidget);
    expect(find.text('Suggested'), findsOneWidget);
  });
}
