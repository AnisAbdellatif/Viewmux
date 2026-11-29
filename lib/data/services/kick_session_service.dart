import 'dart:convert';
import 'dart:io';

import 'package:kicksdk/io.dart' as sdk;

import '../../domain/models/kick_follow.dart';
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

  Future<String?> getStoredSession() => secureStorage.read(sessionKey);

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

      return token;
    } finally {
      try {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  /// The account's own username, or null if Kick will not say.
  ///
  /// Never fatal: a missing name only costs the greeting.
  Future<String?> fetchUsername(String sessionToken) async {
    final own = _client == null;
    final http = _client ?? (HttpClient()..userAgent = 'Viewmux/1.0');
    try {
      final user = await sdk.fetchSessionUser(sessionToken, http: http);
      return user['username'] as String?;
    } on Object {
      return null;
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
