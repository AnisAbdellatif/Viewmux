import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../domain/models/auth_session.dart';

/// Raised when sign-in cannot proceed or the user declines.
///
/// Carries a message meant for the user: "you have not added credentials yet"
/// is something they can act on, a stack trace is not.
final class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The OAuth client this app identifies itself as.
///
/// Read from `--dart-define`s, or from an `oauth_client.json` beside the
/// project or the executable — which is exactly the file Google Cloud hands
/// you when you create a Desktop app credential, so it can be dropped in
/// unedited. It is git-ignored: a client secret for an installed app is not
/// really secret, but it is still not ours to publish.
final class GoogleOAuthConfig {
  const GoogleOAuthConfig({required this.clientId, required this.clientSecret});

  static const _definedId = String.fromEnvironment('GOOGLE_CLIENT_ID');
  static const _definedSecret = String.fromEnvironment('GOOGLE_CLIENT_SECRET');
  static const fileName = 'oauth_client.json';

  final String clientId;
  final String clientSecret;

  static GoogleOAuthConfig? load() {
    if (_definedId.isNotEmpty) {
      return const GoogleOAuthConfig(
        clientId: _definedId,
        clientSecret: _definedSecret,
      );
    }
    for (final candidate in [
      File(fileName),
      File('${File(Platform.resolvedExecutable).parent.path}/$fileName'),
    ]) {
      if (!candidate.existsSync()) continue;
      try {
        final json = jsonDecode(candidate.readAsStringSync());
        // Google's download nests everything under "installed"; accept a flat
        // file too, since hand-written ones usually are.
        final root = json is Map<String, Object?>
            ? (json['installed'] ?? json['web'] ?? json)
            : null;
        if (root is! Map<String, Object?>) continue;
        final id = root['client_id'] as String?;
        final secret = root['client_secret'] as String?;
        if (id == null || id.isEmpty) continue;
        return GoogleOAuthConfig(clientId: id, clientSecret: secret ?? '');
      } on FormatException {
        continue;
      }
    }
    return null;
  }
}

/// Signs in with Google using the loopback flow for installed apps.
///
/// The desktop flow has no way to receive a redirect except by listening on
/// localhost: the browser is sent to Google, and Google sends the browser back
/// to a one-shot HTTP server here with the authorization code.
final class GoogleOAuthService {
  GoogleOAuthService({GoogleOAuthConfig? config})
    : _config = config ?? GoogleOAuthConfig.load();

  static const _authEndpoint = 'https://accounts.google.com/o/oauth2/v2/auth';
  static const _tokenEndpoint = 'https://oauth2.googleapis.com/token';

  /// What the app asks permission for.
  ///
  /// `youtube.readonly` covers the feed, search and the account's own channel.
  /// `youtube.force-ssl` is there only because Google requires it to *read*
  /// comments — `commentThreads.list` rejects a readonly token with
  /// "insufficient authentication scopes". It is an over-grant: force-ssl also
  /// permits posting and deleting, which this app never does. Google offers no
  /// narrower scope that can read comments.
  static const scopes = [
    'https://www.googleapis.com/auth/youtube.readonly',
    'https://www.googleapis.com/auth/youtube.force-ssl',
  ];

  /// How long the browser tab is given before the flow is abandoned.
  static const _timeout = Duration(minutes: 5);

  final GoogleOAuthConfig? _config;

  bool get isConfigured => _config != null;

  Future<AuthSession> signIn() async {
    final config = _config;
    if (config == null) {
      throw const AuthException(
        'No OAuth client configured. Create a "Desktop app" OAuth client in '
        'Google Cloud with the YouTube Data API v3 enabled, then save its JSON '
        'as oauth_client.json next to the app.',
      );
    }

    final verifier = _randomUrlSafe(64);
    final challenge = base64UrlEncode(
      sha256.convert(ascii.encode(verifier)).bytes,
    ).replaceAll('=', '');

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final redirectUri = 'http://127.0.0.1:${server.port}';
      final authUrl = Uri.parse(_authEndpoint).replace(
        queryParameters: {
          'client_id': config.clientId,
          'redirect_uri': redirectUri,
          'response_type': 'code',
          'scope': scopes.join(' '),
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
          // Google only returns a refresh token when it is asked to, and only
          // the first time unless consent is forced.
          'access_type': 'offline',
          'prompt': 'consent',
        },
      );

      await _openInBrowser(authUrl);
      final code = await _awaitCode(server).timeout(
        _timeout,
        onTimeout: () => throw const AuthException(
          'Sign-in timed out. The browser window was never completed.',
        ),
      );
      // Awaited inside the try so the loopback server is not torn down while
      // the exchange is still in flight.
      return await _exchange(config, {
        'code': code,
        'redirect_uri': redirectUri,
        'grant_type': 'authorization_code',
        'code_verifier': verifier,
      });
    } finally {
      await server.close(force: true);
    }
  }

  Future<AuthSession> refresh(String refreshToken) async {
    final config = _config;
    if (config == null) {
      throw const AuthException('No OAuth client configured.');
    }
    final session = await _exchange(config, {
      'refresh_token': refreshToken,
      'grant_type': 'refresh_token',
    });
    // A refresh response omits the refresh token; keep the one we have.
    return session.withTokens(
      accessToken: session.accessToken,
      expiresAt: session.expiresAt,
      refreshToken: refreshToken,
    );
  }

  /// Waits for Google to redirect the browser back here with a code.
  Future<String> _awaitCode(HttpServer server) async {
    await for (final request in server) {
      final params = request.uri.queryParameters;
      final code = params['code'];
      final error = params['error'];

      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.html
        ..write(_closingPage(error == null));
      await request.response.close();

      if (error != null) {
        throw AuthException(
          error == 'access_denied'
              ? 'Sign-in was declined.'
              : 'Google returned an error: $error',
        );
      }
      if (code != null) return code;
      // Browsers also ask for /favicon.ico; ignore anything without a code.
    }
    throw const AuthException('Sign-in ended without returning a code.');
  }

  Future<AuthSession> _exchange(
    GoogleOAuthConfig config,
    Map<String, String> fields,
  ) async {
    final body = {
      'client_id': config.clientId,
      if (config.clientSecret.isNotEmpty) 'client_secret': config.clientSecret,
      ...fields,
    };

    // A stalled token exchange would otherwise hang sign-in, and on startup
    // it would hang the restore that everything else waits behind.
    const timeout = Duration(seconds: 20);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.postUrl(Uri.parse(_tokenEndpoint));
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(
        body.entries
            .map(
              (e) =>
                  '${Uri.encodeQueryComponent(e.key)}='
                  '${Uri.encodeQueryComponent(e.value)}',
            )
            .join('&'),
      );
      final response = await request.close().timeout(timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);

      if (response.statusCode != 200) {
        throw AuthException(_tokenError(text, response.statusCode));
      }
      final json = jsonDecode(text) as Map<String, Object?>;
      final accessToken = json['access_token'] as String?;
      if (accessToken == null) {
        throw const AuthException('Google did not return an access token.');
      }
      return AuthSession(
        accessToken: accessToken,
        refreshToken: json['refresh_token'] as String? ?? '',
        expiresAt: DateTime.now().add(
          Duration(seconds: (json['expires_in'] as num?)?.toInt() ?? 3600),
        ),
      );
    } on TimeoutException {
      throw const AuthException('Google did not respond in time.');
    } finally {
      client.close(force: true);
    }
  }

  String _tokenError(String body, int status) {
    try {
      final json = jsonDecode(body) as Map<String, Object?>;
      final error = json['error'];
      final description = json['error_description'];
      if (error == 'invalid_grant') {
        // The usual cause on a personal project: an unverified consent screen
        // expires refresh tokens after a week.
        return 'Your saved sign-in is no longer valid — sign in again. '
            '(Google expires refresh tokens after 7 days while the OAuth '
            'consent screen is still in Testing.)';
      }
      return 'Google rejected the token request: ${description ?? error}';
    } on FormatException {
      return 'Google rejected the token request (HTTP $status).';
    }
  }

  /// Hands the URL to the desktop's default browser. Shelling out avoids a
  /// dependency for what is one command per platform.
  ///
  /// Notably *not* `cmd /c start` on Windows: `cmd` treats `&` as a command
  /// separator, so an OAuth URL arrives at the browser truncated at its first
  /// query parameter and Google rejects it as malformed. `rundll32` takes the
  /// URL as a single argument with no shell in the way. The Unix launchers
  /// pass argv straight through and were never affected.
  Future<void> _openInBrowser(Uri url) async {
    final (executable, arguments) = switch (Platform.operatingSystem) {
      'windows' => ('rundll32', ['url.dll,FileProtocolHandler', '$url']),
      'macos' => ('open', ['$url']),
      _ => ('xdg-open', ['$url']),
    };
    try {
      final launcher = await Process.start(executable, arguments);
      // Drained, not read: an unread pipe keeps the process's resources
      // pending and can block it on a write once full.
      unawaited(launcher.stdout.drain<void>());
      unawaited(launcher.stderr.drain<void>());
    } on ProcessException {
      throw AuthException(
        'Could not open a browser. Visit this URL to sign in:\n$url',
      );
    }
  }

  static String _randomUrlSafe(int length) {
    const alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
  }

  String _closingPage(bool success) =>
      '<!doctype html><meta charset="utf-8">'
      '<title>Viewmux</title>'
      '<body style="font-family:system-ui;background:#101317;color:#e8ecf1;'
      'display:flex;align-items:center;justify-content:center;height:100vh">'
      '<div style="text-align:center">'
      '<h2>${success ? 'Signed in' : 'Sign-in failed'}</h2>'
      '<p>You can close this tab and return to Viewmux.</p>'
      '</div></body>';
}
