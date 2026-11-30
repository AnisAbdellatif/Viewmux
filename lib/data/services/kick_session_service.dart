import 'dart:convert';
import 'dart:io';

import 'package:kicksdk/io.dart' as sdk;

import '../../domain/models/kick_follow.dart';
import '../../domain/models/kick_gamification.dart';
import 'managed_browser_service.dart';
import 'secure_storage_service.dart';

final class KickAuthException implements Exception {
  const KickAuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

class KickSessionService {
  KickSessionService({
    required this.managedBrowser,
    required this.secureStorage,
    HttpClient? client,
  }) : _client = client;

  final ManagedBrowserService managedBrowser;
  final SecureStorageService secureStorage;
  final HttpClient? _client;

  static const sessionKey = 'kick.session_token';

  /// What a browser shows is not what Kick wants as a bearer token. The
  /// cookie is percent-encoded (`123%7Cabc`, the `|` as `%7C`), and people
  /// paste it with quotes, a `session_token=` prefix or a `Bearer ` prefix.
  /// kicksdk sends whatever it is given verbatim, so an encoded token comes
  /// back 401 as "invalid or expired" however fresh it is.
  static String normalizeToken(String raw) {
    var token = raw.trim();
    if (token.length > 1 && token.startsWith('"') && token.endsWith('"')) {
      token = token.substring(1, token.length - 1);
    }
    token = token.replaceFirst(
      RegExp(r'^(bearer\s+|session_token=)', caseSensitive: false),
      '',
    );
    try {
      return Uri.decodeComponent(token).trim();
    } on ArgumentError {
      return token; // a stray % that is not an escape; leave it alone
    }
  }

  Future<String?> getStoredSession() async {
    final stored = await secureStorage.read(sessionKey);
    return stored == null ? null : normalizeToken(stored);
  }

  Future<void> saveSession(String token) =>
      secureStorage.write(sessionKey, token);

  Future<void> clearSession() => secureStorage.delete(sessionKey);

  Future<void> openKickSignIn() => managedBrowser.openKickSignIn();

  Future<void> closeKickSignIn() => managedBrowser.close();

  Future<String?> extractSessionToken() async {
    final cookieDb = File(
      '${managedBrowser.profileDirectory.path}/cookies.sqlite',
    );
    if (!cookieDb.existsSync()) {
      throw const KickAuthException(
        'No browser profile found. Open the integrated browser and log into Kick first.',
      );
    }

    final tempDir = await Directory.systemTemp.createTemp('kick_cookies_');
    try {
      final tempFile = File('${tempDir.path}/cookies.sqlite');
      await cookieDb.copy(tempFile.path);

      final walFile = File(
        '${managedBrowser.profileDirectory.path}/cookies.sqlite-wal',
      );
      if (walFile.existsSync()) {
        await walFile.copy('${tempDir.path}/cookies.sqlite-wal');
      }

      final shmFile = File(
        '${managedBrowser.profileDirectory.path}/cookies.sqlite-shm',
      );
      if (shmFile.existsSync()) {
        await shmFile.copy('${tempDir.path}/cookies.sqlite-shm');
      }

      String? token;

      // Try reading via sqlite3 CLI
      try {
        final result = await Process.run('sqlite3', [
          tempFile.path,
          "SELECT value FROM moz_cookies WHERE (host LIKE '%kick.com') AND name = 'session_token' ORDER BY lastAccessed DESC LIMIT 1;",
        ]);
        if (result.exitCode == 0) {
          final out = result.stdout.toString().trim();
          if (out.isNotEmpty) {
            token = out;
          }
        }
      } catch (_) {
        // sqlite3 CLI unavailable or failed
      }

      // Fallback: search raw file bytes with regex
      if (token == null || token.isEmpty) {
        final regex = RegExp(
          r'session_token[\x00-\x20]*([a-zA-Z0-9_\-%]{20,})',
        );
        final bytes = await tempFile.readAsBytes();
        final content = latin1.decode(bytes);
        final match = regex.firstMatch(content);
        if (match != null) {
          token = match.group(1);
        } else if (walFile.existsSync()) {
          final tempWal = File('${tempDir.path}/cookies.sqlite-wal');
          if (tempWal.existsSync()) {
            final walBytes = await tempWal.readAsBytes();
            final walContent = latin1.decode(walBytes);
            final walMatch = regex.firstMatch(walContent);
            if (walMatch != null) {
              token = walMatch.group(1);
            }
          }
        }
      }

      if (token == null || token.isEmpty) {
        throw const KickAuthException(
          'No Kick session_token found in browser cookies. Ensure you are logged in on kick.com.',
        );
      }

      return normalizeToken(token);
    } finally {
      try {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  /// The account's own username and picture, null where Kick will not say.
  ///
  /// Never fatal: a missing name or picture only costs the greeting.
  Future<({String? username, String? avatarUrl, String? channelSlug})> fetchProfile(
    String sessionToken,
  ) async {
    final own = _client == null;
    final http = _client ?? (HttpClient()..userAgent = 'Viewmux/1.0');
    try {
      final user = await sdk.fetchSessionUser(sessionToken, http: http);
      return (
        username: user['username'] as String?,
        avatarUrl: user['profile_picture'] as String?,
        channelSlug: user['channel_slug'] as String?,
      );
    } on Object {
      return (username: null, avatarUrl: null, channelSlug: null);
    } finally {
      if (own) http.close(force: true);
    }
  }

  /// Undocumented web.kick.com endpoints, read from kick.com's bundle.
  Future<KickLevel?> fetchLevel(String sessionToken) async {
    final own = _client == null;
    final http = _client ?? (HttpClient()..userAgent = 'Viewmux/1.0');
    try {
      final raw = await sdk.fetchLevel(sessionToken, http: http);
      return KickLevel.fromJson(raw);
    } finally {
      if (own) http.close(force: true);
    }
  }

  /// Undocumented web.kick.com endpoints, read from kick.com's bundle.
  Future<KickStreak> fetchStreak(String sessionToken) async {
    final own = _client == null;
    final http = _client ?? (HttpClient()..userAgent = 'Viewmux/1.0');
    try {
      final raw = await sdk.fetchStreak(sessionToken, http: http);
      return KickStreak.fromJson(raw);
    } finally {
      if (own) http.close(force: true);
    }
  }

  /// Every followed channel, paged through by kicksdk (Kick returns five a page).
  Future<List<KickFollow>> fetchFollowedChannels(String sessionToken) async {
    final List<Map<String, dynamic>> channels;
    // An honest User-Agent: Kick's Cloudflare rejects a spoofed browser one.
    final own = _client == null;
    final http = _client ?? (HttpClient()..userAgent = 'Viewmux/1.0');
    try {
      channels = await sdk.fetchAllFollowed(sessionToken, http: http);
    } on sdk.KickException catch (e) {
      if (e.status == 401 || e.status == 403) {
        throw const KickAuthException(
          'Kick session token is invalid or expired. Please sign in again.',
        );
      }
      throw KickAuthException(
        'Kick failed while fetching followed channels: ${e.message}',
      );
    } finally {
      if (own) http.close(force: true);
    }
    return [
      for (final c in channels)
        if ((c['channel_slug'] ?? c['slug']) case final String slug
            when slug.trim().isNotEmpty)
          KickFollow(
            slug: slug.trim(),
            name: (c['user_username'] ?? c['username']) as String?,
            avatarUrl: c['profile_picture'] as String?,
          ),
    ];
  }
}
