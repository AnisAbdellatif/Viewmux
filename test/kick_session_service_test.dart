import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
import 'package:viewmux/data/services/kick_session_service.dart';
import 'package:viewmux/data/services/managed_browser_service.dart';
import 'package:viewmux/data/services/secure_storage_service.dart';
import 'package:viewmux/domain/models/kick_follow.dart';

class FakeHttpClient extends Fake implements HttpClient {
  FakeHttpClient(this.responseStatus, this.responseBody);

  final int responseStatus;
  String responseBody;
  String? capturedCookie;
  String? capturedAccept;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    return FakeHttpClientRequest(this);
  }
}

class FakeHttpClientRequest extends Fake implements HttpClientRequest {
  FakeHttpClientRequest(this.client);

  final FakeHttpClient client;
  @override
  final HttpHeaders headers = FakeHttpHeaders();

  @override
  Future<HttpClientResponse> close() async {
    client.capturedCookie = headers.value('authorization');
    client.capturedAccept = headers.value('Accept');
    return FakeHttpClientResponse(client.responseStatus, client.responseBody);
  }
}

class FakeHttpHeaders extends Fake implements HttpHeaders {
  final Map<String, String> _headers = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _headers[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => _headers[name.toLowerCase()];
}

class FakeHttpClientResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  FakeHttpClientResponse(this.statusCode, this.body)
    : super(Stream<List<int>>.value(utf8.encode(body)));

  @override
  final int statusCode;
  final String body;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('KickSessionService secure storage operations', () {
    test('saveSession, getStoredSession, clearSession', () async {
      final secureStorage = SecureStorageService();
      final service = KickSessionService(
        managedBrowser: ManagedBrowserService(),
        secureStorage: secureStorage,
      );

      expect(await service.getStoredSession(), isNull);

      await service.saveSession('test_session_token_12345');
      expect(await service.getStoredSession(), 'test_session_token_12345');

      await service.clearSession();
      expect(await service.getStoredSession(), isNull);
    });
  });

  group('KickSessionService extractSessionToken', () {
    late Directory tempProfileDir;

    setUp(() async {
      tempProfileDir = await Directory.systemTemp.createTemp(
        'kick_test_profile_',
      );
    });

    tearDown(() async {
      if (tempProfileDir.existsSync()) {
        await tempProfileDir.delete(recursive: true);
      }
    });

    test(
      'throws KickAuthException when profile directory has no cookies.sqlite',
      () async {
        final service = KickSessionService(
          managedBrowser: ManagedBrowserService(
            profileDirectory: tempProfileDir,
          ),
          secureStorage: SecureStorageService(),
        );

        expect(
          () => service.extractSessionToken(),
          throwsA(
            isA<KickAuthException>().having(
              (e) => e.message,
              'message',
              contains('No browser profile found'),
            ),
          ),
        );
      },
    );

    test('extracts session_token from cookies.sqlite via sqlite3 or binary regex fallback', () async {
      final cookieFile = File('${tempProfileDir.path}/cookies.sqlite');
      const expectedToken = 'test_token_abcdef1234567890_kick';

      // Create a valid SQLite db with moz_cookies schema if sqlite3 CLI exists,
      // or write simulated binary data matching regex.
      var sqliteCreated = false;
      try {
        final createResult = await Process.run('sqlite3', [
          cookieFile.path,
          'CREATE TABLE moz_cookies (host TEXT, name TEXT, value TEXT, lastAccessed INTEGER);'
              "INSERT INTO moz_cookies VALUES ('.kick.com', 'session_token', '$expectedToken', 1700000000);",
        ]);
        sqliteCreated = createResult.exitCode == 0;
      } catch (_) {}

      if (!sqliteCreated) {
        // Fallback: write binary containing the regex pattern
        await cookieFile.writeAsBytes(
          utf8.encode(
            'mock_sqlite_binary_prefix_session_token\x00\x00$expectedToken',
          ),
        );
      }

      final service = KickSessionService(
        managedBrowser: ManagedBrowserService(profileDirectory: tempProfileDir),
        secureStorage: SecureStorageService(),
      );

      final token = await service.extractSessionToken();
      expect(token, expectedToken);
    });

    test('extracts session_token from raw bytes with regex fallback', () async {
      final cookieFile = File('${tempProfileDir.path}/cookies.sqlite');
      const expectedToken = 'fallback_token_regex_998877665544';
      await cookieFile.writeAsBytes(
        utf8.encode(
          'garbage_binary_data_session_token\x00\x01\x1f$expectedToken\x00more_garbage',
        ),
      );

      final service = KickSessionService(
        managedBrowser: ManagedBrowserService(profileDirectory: tempProfileDir),
        secureStorage: SecureStorageService(),
      );

      final token = await service.extractSessionToken();
      expect(token, expectedToken);
    });

    test('throws KickAuthException when cookies file exists but contains no session_token', () async {
      final cookieFile = File('${tempProfileDir.path}/cookies.sqlite');
      await cookieFile.writeAsBytes(
        utf8.encode('empty_or_unrelated_cookie_jar'),
      );

      final service = KickSessionService(
        managedBrowser: ManagedBrowserService(profileDirectory: tempProfileDir),
        secureStorage: SecureStorageService(),
      );

      expect(
        () => service.extractSessionToken(),
        throwsA(
          isA<KickAuthException>().having(
            (e) => e.message,
            'message',
            contains('No Kick session_token found in browser cookies'),
          ),
        ),
      );
    });
  });

  group('KickSessionService fetchFollowedChannels', () {
    test('fetches and parses followed channels from JSON wrapper', () async {
      final responseJson = jsonEncode({
        'channels': [
          {
            'channel_slug': 'streamer_one',
            'user_username': 'StreamerOne',
            'profile_picture': 'https://example.com/avatar1.jpg',
          },
          {
            'channel_slug': 'streamer_two',
            'user_username': 'StreamerTwo',
            'profile_picture': 'https://example.com/avatar2.jpg',
          },
        ],
      });

      final fakeClient = FakeHttpClient(200, responseJson);
      final service = KickSessionService(
        managedBrowser: ManagedBrowserService(),
        secureStorage: SecureStorageService(),
        client: fakeClient,
      );

      final follows = await service.fetchFollowedChannels('token_abc123');
      expect(follows.length, 2);
      expect(follows[0].slug, 'streamer_one');
      expect(follows[0].name, 'StreamerOne');
      expect(follows[0].avatarUrl, 'https://example.com/avatar1.jpg');

      expect(follows[1].slug, 'streamer_two');
      expect(follows[1].name, 'StreamerTwo');
      expect(follows[1].avatarUrl, 'https://example.com/avatar2.jpg');

      expect(fakeClient.capturedCookie, 'Bearer token_abc123');
    });

    test('throws KickAuthException on 401 or 403 status', () async {
      final fakeClient = FakeHttpClient(401, 'Unauthorized');
      final service = KickSessionService(
        managedBrowser: ManagedBrowserService(),
        secureStorage: SecureStorageService(),
        client: fakeClient,
      );

      expect(
        () => service.fetchFollowedChannels('expired_token'),
        throwsA(
          isA<KickAuthException>().having(
            (e) => e.message,
            'message',
            contains('invalid or expired'),
          ),
        ),
      );
    });

    test('throws KickAuthException on non-200 status', () async {
      final fakeClient = FakeHttpClient(500, 'Server error');
      final service = KickSessionService(
        managedBrowser: ManagedBrowserService(),
        secureStorage: SecureStorageService(),
        client: fakeClient,
      );

      expect(
        () => service.fetchFollowedChannels('token_500'),
        throwsA(
          isA<KickAuthException>().having(
            (e) => e.message,
            'message',
            contains('Kick failed while fetching followed channels'),
          ),
        ),
      );
    });
  });

  group('KickAuthController', () {
    late Directory tempProfileDir;
    final local = KickFollow(
      slug: 'local_streamer',
      name: 'Local Name',
      avatarUrl: 'https://example.com/local.jpg',
    );

    setUp(() async {
      tempProfileDir = await Directory.systemTemp.createTemp('kick_auth_ctrl_');
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      await SharedPreferencesAsync().setString(
        PreferenceKeys.kickFollows,
        KickFollow.encodeList([local]),
      );
    });

    tearDown(() async {
      if (tempProfileDir.existsSync()) {
        await tempProfileDir.delete(recursive: true);
      }
    });

    test('build() restores valid stored token and fetches follows', () async {
      final prefs = await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(
          allowList: PreferenceKeys.all,
        ),
      );
      final secureStorage = SecureStorageService();
      await secureStorage.write(
        KickSessionService.sessionKey,
        'stored_token_123',
      );

      final fakeClient = FakeHttpClient(
        200,
        jsonEncode({
          'channels': [
            {'channel_slug': 'restored_streamer'},
          ],
        }),
      );

      final service = KickSessionService(
        managedBrowser: ManagedBrowserService(profileDirectory: tempProfileDir),
        secureStorage: secureStorage,
        client: fakeClient,
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          kickSessionServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final account = await container.read(kickAuthProvider.future);
      expect(account, isNotNull);
      expect(account!.sessionToken, 'stored_token_123');

      expect(container.read(preferencesProvider).kickFollows, [
        local,
        KickFollow(slug: 'restored_streamer'),
      ]);
    });

    test(
      'build() returns null and clears stored session if token is expired',
      () async {
        final prefs = await SharedPreferencesWithCache.create(
          cacheOptions: const SharedPreferencesWithCacheOptions(
            allowList: PreferenceKeys.all,
          ),
        );
        final secureStorage = SecureStorageService();
        await secureStorage.write(
          KickSessionService.sessionKey,
          'expired_token',
        );

        final fakeClient = FakeHttpClient(401, 'Unauthorized');
        final service = KickSessionService(
          managedBrowser: ManagedBrowserService(
            profileDirectory: tempProfileDir,
          ),
          secureStorage: secureStorage,
          client: fakeClient,
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            kickSessionServiceProvider.overrideWithValue(service),
          ],
        );
        addTearDown(container.dispose);

        final account = await container.read(kickAuthProvider.future);
        expect(account, isNull);
        expect(await secureStorage.read(KickSessionService.sessionKey), isNull);
      },
    );

    test(
      'connectWithToken validates, saves session, and updates preferences',
      () async {
        final prefs = await SharedPreferencesWithCache.create(
          cacheOptions: const SharedPreferencesWithCacheOptions(
            allowList: PreferenceKeys.all,
          ),
        );
        final secureStorage = SecureStorageService();
        final fakeClient = FakeHttpClient(
          200,
          jsonEncode({
            'channels': [
              {
                'channel_slug': 'token_streamer',
                'user_username': 'TokenStreamer',
              },
            ],
          }),
        );

        final service = KickSessionService(
          managedBrowser: ManagedBrowserService(
            profileDirectory: tempProfileDir,
          ),
          secureStorage: secureStorage,
          client: fakeClient,
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            kickSessionServiceProvider.overrideWithValue(service),
          ],
        );
        addTearDown(container.dispose);

        // Initially no account
        expect(await container.read(kickAuthProvider.future), isNull);

        final account = await container
            .read(kickAuthProvider.notifier)
            .connectWithToken('new_token_456');

        expect(account.sessionToken, 'new_token_456');
        expect(
          await secureStorage.read(KickSessionService.sessionKey),
          'new_token_456',
        );

        final currentAccount = container.read(kickAuthProvider).value;
        expect(currentAccount?.sessionToken, 'new_token_456');

        expect(container.read(preferencesProvider).kickFollows, [
          local,
          KickFollow(slug: 'token_streamer', name: 'TokenStreamer'),
        ]);
      },
    );

    test(
      'connectWithBrowser extracts token, saves session, and sets account',
      () async {
        final prefs = await SharedPreferencesWithCache.create(
          cacheOptions: const SharedPreferencesWithCacheOptions(
            allowList: PreferenceKeys.all,
          ),
        );
        final secureStorage = SecureStorageService();

        final cookieFile = File('${tempProfileDir.path}/cookies.sqlite');
        const browserToken = 'browser_extracted_token_abcdef123';
        await cookieFile.writeAsBytes(
          utf8.encode('cookie_binary_session_token\x00$browserToken'),
        );

        final fakeClient = FakeHttpClient(
          200,
          jsonEncode({
            'channels': [
              {'channel_slug': 'browser_streamer'},
            ],
          }),
        );

        final service = KickSessionService(
          managedBrowser: ManagedBrowserService(
            profileDirectory: tempProfileDir,
          ),
          secureStorage: secureStorage,
          client: fakeClient,
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            kickSessionServiceProvider.overrideWithValue(service),
          ],
        );
        addTearDown(container.dispose);

        expect(await container.read(kickAuthProvider.future), isNull);
        final account = await container
            .read(kickAuthProvider.notifier)
            .connectWithBrowser();

        expect(account.sessionToken, browserToken);
        expect(
          await secureStorage.read(KickSessionService.sessionKey),
          browserToken,
        );
        expect(
          container.read(kickAuthProvider).value?.sessionToken,
          browserToken,
        );
        expect(container.read(preferencesProvider).kickFollows, [
          local,
          KickFollow(slug: 'browser_streamer'),
        ]);
      },
    );

    test(
      'syncFollows appends unseen channels without replacing local data',
      () async {
        final prefs = await SharedPreferencesWithCache.create(
          cacheOptions: const SharedPreferencesWithCacheOptions(
            allowList: PreferenceKeys.all,
          ),
        );
        final secureStorage = SecureStorageService();
        await secureStorage.write(KickSessionService.sessionKey, 'sync_token');

        final fakeClient = FakeHttpClient(
          200,
          jsonEncode({
            'channels': [
              {'channel_slug': 'initial_streamer'},
            ],
          }),
        );

        final service = KickSessionService(
          managedBrowser: ManagedBrowserService(
            profileDirectory: tempProfileDir,
          ),
          secureStorage: secureStorage,
          client: fakeClient,
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            kickSessionServiceProvider.overrideWithValue(service),
          ],
        );
        addTearDown(container.dispose);

        await container.read(kickAuthProvider.future);
        final initial = KickFollow(slug: 'initial_streamer');
        expect(container.read(preferencesProvider).kickFollows, [
          local,
          initial,
        ]);

        final auth = container.read(kickAuthProvider.notifier);
        fakeClient.responseBody = jsonEncode({
          'channels': [
            {'channel_slug': 'LOCAL_STREAMER', 'user_username': 'Remote Name'},
            {'channel_slug': 'S1', 'user_username': 'First'},
            {'channel_slug': 's1', 'user_username': 'Duplicate'},
            {'channel_slug': 's2'},
          ],
        });
        final sync = auth.syncFollows();
        final addedLocally = KickFollow(slug: 'added_while_fetching');
        await container
            .read(preferencesProvider.notifier)
            .toggleKickFollow(addedLocally);
        await sync;

        final merged = container.read(preferencesProvider);
        expect(merged.kickFollows, [
          local,
          initial,
          addedLocally,
          KickFollow(slug: 's1', name: 'First'),
          KickFollow(slug: 's2'),
        ]);
        expect(
          KickFollow.decodeList(prefs.getString(PreferenceKeys.kickFollows)),
          merged.kickFollows,
        );

        await auth.syncFollows();
        expect(container.read(preferencesProvider), same(merged));
        fakeClient.responseBody = jsonEncode({'channels': []});
        await auth.syncFollows();
        expect(container.read(preferencesProvider), same(merged));
      },
    );

    test('signOut clears stored session and sets state to null', () async {
      final prefs = await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(
          allowList: PreferenceKeys.all,
        ),
      );
      final secureStorage = SecureStorageService();
      await secureStorage.write(
        KickSessionService.sessionKey,
        'token_to_sign_out',
      );

      final fakeClient = FakeHttpClient(200, jsonEncode({'channels': []}));
      final service = KickSessionService(
        managedBrowser: ManagedBrowserService(profileDirectory: tempProfileDir),
        secureStorage: secureStorage,
        client: fakeClient,
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          kickSessionServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      expect(await container.read(kickAuthProvider.future), isNotNull);

      await container.read(kickAuthProvider.notifier).signOut();

      expect(container.read(kickAuthProvider).value, isNull);
      expect(await secureStorage.read(KickSessionService.sessionKey), isNull);
    });
  });
}
