import 'dart:io';

import 'secure_storage_service.dart';

/// The viewer's YouTube sign-in: a cookie jar kept in the OS keychain.
///
/// yt-dlp can only read cookies from a file or a browser profile, so the jar
/// leaves the keychain for the length of one yt-dlp run, as a copy in a private
/// temp directory that is deleted afterwards ([withJar]). Whatever yt-dlp
/// changed (YouTube rotates session cookies) is written back, so the session
/// outlives the browser it was captured from.
final class YoutubeSessionService {
  YoutubeSessionService({required SecureStorageService storage})
    : _storage = storage;

  final SecureStorageService _storage;

  static const storageKey = 'youtube.cookies';

  /// Cookies that only a signed-in account has.
  static const _loginCookies = {'SID', '__Secure-3PSID', 'SAPISID'};

  /// Memory copy, so a yt-dlp run does not ask the keychain every time.
  String? _jar;
  bool _loaded = false;

  Future<String?> _read() async {
    if (!_loaded) {
      _jar = await _storage.read(storageKey);
      _loaded = true;
    }
    return _jar;
  }

  Future<bool> get isSignedIn async => await _read() != null;

  /// The stored jar, for the viewer to look at.
  Future<String?> read() => _read();

  /// Keeps the YouTube and Google lines of a Netscape [cookies] jar and stores
  /// them. Throws when the jar holds no sign-in, which is what a profile that
  /// was never signed into looks like.
  Future<void> save(String cookies) async {
    final kept = filter(cookies);
    if (!_hasLogin(kept)) {
      throw const YoutubeSessionException(
        'No YouTube sign-in found in those cookies. Sign in to YouTube first.',
      );
    }
    await _storage.write(storageKey, kept);
    _jar = kept;
    _loaded = true;
  }

  Future<void> clear() async {
    await _storage.delete(storageKey);
    _jar = null;
    _loaded = true;
  }

  /// Runs [body] with the `--cookies` argument yt-dlp needs, or none when
  /// signed out. Only the arguments are lent out; the file is gone once [body]
  /// returns.
  Future<T> withJar<T>(Future<T> Function(List<String> arguments) body) async {
    final jar = await _read();
    if (jar == null) return body(const []);
    final dir = await Directory.systemTemp.createTemp('viewmux_yt_');
    final file = File('${dir.path}/cookies.txt');
    try {
      await file.writeAsString(jar);
      final result = await body(['--cookies', file.path]);
      await _writeBack(file, jar);
      return result;
    } finally {
      await dir.delete(recursive: true);
    }
  }

  Future<void> _writeBack(File file, String before) async {
    try {
      final after = await file.readAsString();
      // `_jar == before` drops the write when a sign-out, a new sign-in or a
      // parallel run got there first.
      if (after == before || !_isJar(after) || _jar != before) return;
      _jar = after;
      await _storage.write(storageKey, after);
    } on FileSystemException {
      // yt-dlp was killed mid-write; the stored jar is still good.
    }
  }

  /// The lines of [netscape] for YouTube and Google hosts — the rest of a
  /// browser profile's jar is nothing yt-dlp needs and not ours to keep.
  static String filter(String netscape) {
    final kept = <String>[];
    for (final line in netscape.split('\n')) {
      final fields = line.trimRight().split('\t');
      if (fields.length != 7) continue;
      final host = fields[0].replaceFirst('#HttpOnly_', '');
      if (host.contains('youtube.') || host.contains('google.')) {
        kept.add(line.trimRight());
      }
    }
    return kept.isEmpty
        ? ''
        : '# Netscape HTTP Cookie File\n${kept.join('\n')}\n';
  }

  static bool _hasLogin(String jar) => jar
      .split('\n')
      .any(
        (line) => _loginCookies.contains(line.split('\t').elementAtOrNull(5)),
      );

  /// Complete enough to trust over what is stored: every cookie line whole.
  static bool _isJar(String text) {
    final lines = text
        .split('\n')
        .where((l) => l.isNotEmpty && !l.startsWith('# '));
    return lines.isNotEmpty && lines.every((l) => l.split('\t').length == 7);
  }
}

final class YoutubeSessionException implements Exception {
  const YoutubeSessionException(this.message);

  final String message;

  @override
  String toString() => message;
}
