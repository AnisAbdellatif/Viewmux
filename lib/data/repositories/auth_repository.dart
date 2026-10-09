import '../../domain/models/auth_session.dart';
import '../services/google_oauth_service.dart';
import '../services/secure_storage_service.dart';
import '../services/youtube_api_client.dart';

/// Source of truth for who is signed in.
///
/// Only the refresh token is kept between runs, and it goes to the OS keychain
/// through [SecureStorageService] — never to preferences, which are plain text
/// on disk. The access token is short-lived and re-minted on demand.
final class AuthRepository {
  AuthRepository({
    required GoogleOAuthService oauth,
    required SecureStorageService storage,
    required YoutubeApiClient api,
  }) : _oauth = oauth,
       _storage = storage,
       _api = api;

  static const _refreshTokenKey = 'google.refreshToken';

  final GoogleOAuthService _oauth;
  final SecureStorageService _storage;
  final YoutubeApiClient _api;

  AuthSession? _session;

  /// Bumped whenever the signed-in identity changes. A refresh started under
  /// one generation must not write its result into another, or a sign-out
  /// that lands mid-refresh would be quietly undone.
  int _generation = 0;

  bool get isConfigured => _oauth.isConfigured;

  /// Restores a previous sign-in, or returns null if there was none.
  ///
  /// A stored token that Google no longer accepts is discarded rather than
  /// retried forever — the usual cause is the seven-day expiry that applies
  /// while an OAuth consent screen is still in Testing.
  Future<AccountProfile?> restore() async {
    final refreshToken = await _storage.read(_refreshTokenKey);
    if (refreshToken == null || refreshToken.isEmpty) return null;
    final generation = _generation;
    try {
      final session = await _oauth.refresh(refreshToken);
      if (generation != _generation) return null;
      _session = session;
      return await profile();
    } on AuthException {
      await signOut();
      return null;
    }
  }

  Future<AccountProfile> signIn() async {
    final session = await _oauth.signIn();
    _generation++;
    _session = session;
    if (session.refreshToken.isNotEmpty) {
      await _storage.write(_refreshTokenKey, session.refreshToken);
    }
    return profile();
  }

  Future<void> signOut() async {
    _generation++;
    _session = null;
    await _storage.delete(_refreshTokenKey);
  }

  /// A valid access token, refreshed first if the current one has aged out.
  /// Callers making API requests should go through this rather than holding a
  /// token of their own.
  Future<AuthSession> authorize() async {
    final session = _session;
    if (session == null) {
      throw const AuthException('Not signed in.');
    }
    if (!session.isExpired) return session;
    final generation = _generation;
    final refreshed = await _oauth.refresh(session.refreshToken);
    if (generation != _generation) {
      throw const AuthException('Not signed in.');
    }
    return _session = refreshed;
  }

  /// The signed-in account's own channel. Doubles as the proof that the token
  /// works and the API is reachable — one unit of quota.
  Future<AccountProfile> profile() async {
    final json = await _api.get(
      'channels',
      session: await authorize(),
      parameters: const {'part': 'snippet', 'mine': 'true'},
    );
    final items = json['items'];
    if (items is! List || items.isEmpty) {
      throw const YoutubeApiException(
        'That Google account has no YouTube channel, so there are no '
        'subscriptions to read.',
      );
    }
    final channel = items.first as Map<String, Object?>;
    final snippet = channel['snippet'] as Map<String, Object?>? ?? const {};
    final thumbnails = snippet['thumbnails'] as Map<String, Object?>?;
    final defaultThumb = thumbnails?['default'] as Map<String, Object?>?;

    return AccountProfile(
      channelId: channel['id'] as String? ?? '',
      title: snippet['title'] as String? ?? 'Your channel',
      thumbnailUrl: defaultThumb?['url'] as String?,
    );
  }
}
