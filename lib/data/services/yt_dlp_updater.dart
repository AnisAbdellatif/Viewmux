import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';

final class YtDlpUpdateException implements Exception {
  const YtDlpUpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Keeps a current copy of yt-dlp in the user's data directory.
///
/// The copy shipped beside the app goes stale within weeks — YouTube breaks
/// yt-dlp often — and an install directory is usually not writable, so an
/// update lands in `<home>/yt-dlp/` instead and [YtDlpService] prefers it over
/// the bundled one. Only the standalone release binaries are used, fetched
/// from yt-dlp's own GitHub release and checked against its `SHA2-256SUMS`.
final class YtDlpUpdater {
  YtDlpUpdater({required this.home});

  /// Viewmux's data directory (the managed browser's parent), kept outside
  /// the app so an app update does not remove it.
  final Directory home;

  static const _releases = 'https://github.com/yt-dlp/yt-dlp/releases';

  /// The release asset for this OS and CPU.
  static String get _asset => switch (Abi.current()) {
    Abi.windowsX64 => 'yt-dlp.exe',
    Abi.windowsArm64 => 'yt-dlp_arm64.exe',
    Abi.macosArm64 || Abi.macosX64 => 'yt-dlp_macos',
    Abi.linuxArm64 => 'yt-dlp_linux_aarch64',
    _ => 'yt-dlp_linux',
  };

  String get managedPath =>
      '${home.path}/yt-dlp/${Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp'}';

  /// The newest release tag (e.g. `2026.08.19`). Read from the redirect that
  /// `/releases/latest` answers with, which costs no API quota.
  Future<String> latestVersion() async {
    final client = _client();
    try {
      final request = await client.getUrl(Uri.parse('$_releases/latest'))
        ..followRedirects = false;
      final response = await request.close();
      await response.drain<void>();
      final tag = response.headers
          .value(HttpHeaders.locationHeader)
          ?.split('/')
          .last;
      if (tag == null || tag.isEmpty) {
        throw const YtDlpUpdateException(
          'GitHub did not name a latest release.',
        );
      }
      return tag;
    } on SocketException {
      throw const YtDlpUpdateException('Could not reach GitHub.');
    } on TimeoutException {
      throw const YtDlpUpdateException('GitHub did not answer in time.');
    } finally {
      client.close(force: true);
    }
  }

  /// What `<binary> --version` prints, or null if it cannot be run.
  static Future<String?> versionOf(String binary) async {
    try {
      final result = await Process.run(binary, [
        '--version',
      ]).timeout(const Duration(seconds: 20));
      if (result.exitCode != 0) return null;
      final version = (result.stdout as String).trim();
      return version.isEmpty ? null : version;
    } on ProcessException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  /// Whether [latest] is a later release than [installed]. Versions are dotted
  /// dates (`2026.08.19`, nightlies add a fourth part), so numeric parts compare.
  static bool isNewer(String latest, String installed) {
    List<int> parts(String v) => [
      for (final p in v.split('.')) int.tryParse(p) ?? 0,
    ];
    final a = parts(latest);
    final b = parts(installed);
    for (var i = 0; i < a.length || i < b.length; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  /// Downloads [version], verifies it and swaps it into [managedPath].
  /// Nothing is replaced unless the new binary matched its checksum and ran.
  Future<void> install(
    String version, {
    void Function(double? progress)? onProgress,
  }) async {
    final target = File(managedPath);
    await target.parent.create(recursive: true);
    final partial = File('${target.path}.part');
    final base = '$_releases/download/$version';
    final client = _client();
    try {
      final sums = await _text(client, Uri.parse('$base/SHA2-256SUMS'));
      final expected = RegExp(
        '^([0-9a-f]{64})\\s+\\*?${RegExp.escape(_asset)}\$',
        multiLine: true,
      ).firstMatch(sums)?.group(1);
      if (expected == null) {
        throw YtDlpUpdateException(
          'Release $version has no checksum for $_asset.',
        );
      }

      await _download(client, Uri.parse('$base/$_asset'), partial, onProgress);
      final actual = (await sha256.bind(partial.openRead()).first).toString();
      if (actual != expected) {
        throw const YtDlpUpdateException(
          'The download did not match its checksum.',
        );
      }

      if (!Platform.isWindows) await Process.run('chmod', ['+x', partial.path]);
      if (await versionOf(partial.path) == null) {
        throw const YtDlpUpdateException(
          'The downloaded yt-dlp would not run.',
        );
      }
      await partial.rename(target.path);
    } on SocketException {
      throw const YtDlpUpdateException('The download connection dropped.');
    } on TimeoutException {
      throw const YtDlpUpdateException('The download timed out.');
    } finally {
      client.close(force: true);
      if (partial.existsSync()) partial.deleteSync();
    }
  }

  HttpClient _client() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..userAgent = 'Viewmux/1.0';

  Future<String> _text(HttpClient client, Uri url) async {
    final response = await (await client.getUrl(url)).close();
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw YtDlpUpdateException(
        'GitHub answered HTTP ${response.statusCode}.',
      );
    }
    return systemEncoding.decodeStream(response);
  }

  Future<void> _download(
    HttpClient client,
    Uri url,
    File target,
    void Function(double? progress)? onProgress,
  ) async {
    final response = await (await client.getUrl(url)).close();
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw YtDlpUpdateException(
        'The download returned HTTP ${response.statusCode}.',
      );
    }
    final total = response.contentLength;
    var received = 0;
    final sink = target.openWrite();
    try {
      await for (final chunk in response) {
        received += chunk.length;
        sink.add(chunk);
        if (total > 0) onProgress?.call(received / total);
      }
    } finally {
      await sink.close();
    }
  }
}
