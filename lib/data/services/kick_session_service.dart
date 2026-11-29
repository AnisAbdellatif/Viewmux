import 'dart:convert';
import 'dart:io';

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

  Future<List<KickFollow>> fetchFollowedChannels(String sessionToken) async {
    final client = _client ?? HttpClient();
    try {
      final request = await client.getUrl(
        Uri.https('kick.com', '/api/v2/channels/followed'),
      );
      request.headers.set('Cookie', 'session_token=$sessionToken');
      request.headers.set('User-Agent', 'Viewmux/1.0');
      request.headers.set('Accept', 'application/json');

      final response = await request.close();
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const KickAuthException(
          'Kick session token is invalid or expired. Please sign in again.',
        );
      }
      if (response.statusCode != 200) {
        throw KickAuthException(
          'Kick returned HTTP ${response.statusCode} while fetching followed channels.',
        );
      }

      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final List<Object?> rawList;
      if (decoded is List) {
        rawList = decoded;
      } else if (decoded is Map<String, Object?> &&
          decoded['channels'] is List) {
        rawList = decoded['channels']! as List;
      } else {
        rawList = const [];
      }

      final follows = <KickFollow>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        final map = item.cast<String, Object?>();
        final slug =
            (map['channel_slug'] ?? map['slug'] ?? map['user_username'])
                as String?;
        if (slug == null || slug.trim().isEmpty) continue;
        final name = (map['user_username'] ?? map['name']) as String?;
        final avatarUrl = (map['profile_picture'] ?? map['avatar']) as String?;
        follows.add(
          KickFollow(slug: slug.trim(), name: name, avatarUrl: avatarUrl),
        );
      }
      return follows;
    } finally {
      if (_client == null) {
        client.close(force: true);
      }
    }
  }
}
