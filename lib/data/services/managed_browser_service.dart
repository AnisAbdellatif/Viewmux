import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A browser that belongs to Viewmux, used only as a place to sign in to
/// YouTube so yt-dlp has cookies to read.
///
/// **LibreWolf**, not Chrome or Brave: Chromium browsers encrypt their cookie
/// store so nothing else can read it, and lock it while running. LibreWolf is
/// Gecko, so its profile holds an ordinary `cookies.sqlite` that yt-dlp's
/// Firefox reader understands — we point that reader at a path rather than
/// naming a browser, so it never needs to know LibreWolf exists.
///
/// LibreWolf rather than Firefox itself because Mozilla publishes no portable
/// build — the only options there are an installer or an MSI to unpack, where
/// LibreWolf ships a plain zip. It keeps cookies between sessions by default,
/// so a sign-in survives closing the window.
///
/// Nothing is bundled in the repository: a browser is far too large to vendor,
/// and redistributing one raises questions that downloading does not.
final class ManagedBrowserService {
  ManagedBrowserService({Directory? profileDirectory})
    : _profileDirectory = profileDirectory;

  final Directory? _profileDirectory;

  /// Forgejo API on LibreWolf's own host; `tag_name` is the version that
  /// builds the download URL. Resolved each time rather than pinned, since a
  /// pinned version rots into a dead link.
  static const _releasesApi =
      'https://librewolf.dev/api/v1/repos/librewolf/bsys6/releases/latest';

  static const _downloadHost = 'https://dl.librewolf.net/librewolf';

  /// Where the browser and its profile live. Deliberately outside the app
  /// directory so an app update does not wipe a signed-in profile.
  Directory get home {
    final base =
        Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['XDG_DATA_HOME'] ??
        '${Platform.environment['HOME']}/.local/share';
    return Directory('$base/Viewmux');
  }

  Directory get profileDirectory =>
      _profileDirectory ?? Directory('${home.path}/browser-profile');

  Directory get _installDirectory => Directory('${home.path}/librewolf');

  /// Only Windows can be set up automatically: the portable zip LibreWolf
  /// publishes is a Windows build. Elsewhere an installed Gecko browser is
  /// found instead.
  bool get canInstall => Platform.isWindows;

  /// Our own copy first, then a Gecko browser the viewer already has.
  String? get executable {
    final candidates = <String>[
      ..._managedExecutables(),
      if (Platform.isWindows) ...[
        r'C:\Program Files\LibreWolf\librewolf.exe',
        r'C:\Program Files\Mozilla Firefox\firefox.exe',
        r'C:\Program Files (x86)\Mozilla Firefox\firefox.exe',
      ] else ...[
        '/usr/bin/librewolf',
        '/usr/bin/firefox',
        '/usr/local/bin/firefox',
        '/snap/bin/firefox',
      ],
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  bool get isInstalled => executable != null;

  /// True once the profile holds a cookie database — as close to "signed in"
  /// as can be told without reading the cookies themselves.
  bool get hasProfile =>
      File('${profileDirectory.path}/cookies.sqlite').existsSync();

  /// The `--cookies-from-browser` argument for this profile.
  ///
  /// `firefox:` because that is yt-dlp's reader for Gecko profiles, and a path
  /// rather than a profile name so it can never collide with one of the
  /// viewer's own.
  String get cookiesArgument => 'firefox:${profileDirectory.path}';

  /// Opens YouTube in the managed profile so the viewer can sign in.
  Future<void> openSignIn() => openUrl('https://www.youtube.com/');

  /// Opens Kick login in the managed profile so the viewer can sign in.
  Future<void> openKickSignIn() => openUrl('https://kick.com/login');

  /// Opens [url] in the managed profile.
  ///
  /// `-no-remote` keeps this from being handed to an already-running instance,
  /// which would open a tab in their profile instead of ours.
  Future<void> openUrl(String url) async {
    final binary = executable;
    if (binary == null) {
      throw const BrowserSetupException('The browser is not set up yet.');
    }
    await profileDirectory.create(recursive: true);
    await _writeProfilePrefs();
    final browser = await Process.start(binary, [
      '-no-remote',
      '-profile',
      profileDirectory.path,
      url,
    ]);
    // Read and thrown away. Nothing here wants Gecko's console chatter, but
    // a pipe nobody reads fills up — 64 KB on Linux — and the browser then
    // blocks on its next write, which can freeze it mid-sign-in. Dart's own
    // docs require both streams drained for the same reason.
    unawaited(browser.stdout.drain<void>());
    unawaited(browser.stderr.drain<void>());
  }

  /// Preferences applied to the managed profile on every launch.
  ///
  /// `user.js` rather than `prefs.js` because Gecko re-applies it at every
  /// startup, so writing it each time is idempotent rather than a one-shot
  /// that drifts.
  ///
  /// The one setting that matters is `security.enterprise_roots`. Gecko trusts
  /// Mozilla's CA store and not the operating system's, so on a machine where
  /// antivirus or a corporate proxy inspects TLS, every site fails with
  /// `MOZILLA_PKIX_ERROR_MITM_DETECTED` — Chromium browsers do not, because
  /// they already read the OS store. Turning this on brings the managed
  /// profile to the same trust level as the browsers on this machine already
  /// operate at; it does mean trusting whatever is doing the intercepting,
  /// which is why the profile exists only to sign in to YouTube.
  Future<void> _writeProfilePrefs() async {
    final file = File('${profileDirectory.path}/user.js');
    await file.writeAsString('''
// Written by Viewmux on every launch. Edits here will be overwritten.
user_pref("security.enterprise_roots.enabled", true);
''');
  }

  /// Downloads the portable build and unpacks it. [onProgress] reports 0–1
  /// while downloading and null while unpacking, which reports nothing.
  Future<void> install({void Function(double? progress)? onProgress}) async {
    if (!canInstall) {
      throw const BrowserSetupException(
        'Automatic setup is Windows-only. Install LibreWolf or Firefox '
        'normally and it will be found.',
      );
    }
    await home.create(recursive: true);
    final version = await _latestVersion();
    final archive = File('${home.path}/librewolf-portable.zip');

    try {
      await _download(
        Uri.parse(
          '$_downloadHost/$version/'
          'librewolf-$version-windows-x86_64-portable.zip',
        ),
        archive,
        onProgress: onProgress,
      );
      onProgress?.call(null);

      if (await _installDirectory.exists()) {
        await _installDirectory.delete(recursive: true);
      }
      await _installDirectory.create(recursive: true);

      // Expand-Archive ships with Windows, so unpacking needs no third-party
      // archiver and no package dependency.
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        'Expand-Archive -LiteralPath "${archive.path}" '
            '-DestinationPath "${_installDirectory.path}" -Force',
      ]);
      if (result.exitCode != 0) {
        throw BrowserSetupException(
          'Unpacking failed: ${result.stderr.toString().trim()}',
        );
      }
      if (_managedExecutables().isEmpty) {
        throw const BrowserSetupException(
          'The archive unpacked but no librewolf.exe was found inside it.',
        );
      }
    } finally {
      if (await archive.exists()) await archive.delete();
    }
  }

  /// Removes the downloaded browser and the profile — signing out by deletion.
  Future<void> remove() async {
    if (await _installDirectory.exists()) {
      await _installDirectory.delete(recursive: true);
    }
    if (await profileDirectory.exists()) {
      await profileDirectory.delete(recursive: true);
    }
  }

  Future<String> _latestVersion() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(Uri.parse(_releasesApi));
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw BrowserSetupException(
          'Could not look up the latest version (HTTP ${response.statusCode}).',
        );
      }
      final tag = (jsonDecode(body) as Map<String, Object?>)['tag_name'];
      if (tag is! String || tag.isEmpty) {
        throw const BrowserSetupException(
          'The release feed did not name a version.',
        );
      }
      return tag;
    } on SocketException {
      throw const BrowserSetupException('Could not reach librewolf.dev.');
    } on TimeoutException {
      throw const BrowserSetupException('Looking up the version timed out.');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _download(
    Uri url,
    File target, {
    void Function(double? progress)? onProgress,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final response = await (await client.getUrl(url)).close();
      if (response.statusCode != 200) {
        throw BrowserSetupException(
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
    } on SocketException {
      throw const BrowserSetupException('The download connection dropped.');
    } on TimeoutException {
      throw const BrowserSetupException('The download timed out.');
    } finally {
      client.close(force: true);
    }
  }

  /// The zip's internal layout is not contractual, so look rather than assume.
  List<String> _managedExecutables() {
    if (!_installDirectory.existsSync()) return const [];
    const names = {'librewolf.exe', 'firefox.exe', 'librewolf', 'firefox'};
    return [
      for (final entity in _installDirectory.listSync(recursive: true))
        if (entity is File && names.contains(entity.uri.pathSegments.last))
          entity.path,
    ];
  }
}

final class BrowserSetupException implements Exception {
  const BrowserSetupException(this.message);

  final String message;

  @override
  String toString() => message;
}
