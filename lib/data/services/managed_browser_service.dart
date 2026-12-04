import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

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
  ManagedBrowserService({Directory? profileDirectory, Directory? homeDirectory})
    : _profileDirectory = profileDirectory,
      _homeDirectory = homeDirectory;

  final Directory? _profileDirectory;
  final Directory? _homeDirectory;

  static bool get _hasUnixPermissions => Platform.isMacOS || Platform.isLinux;

  /// The window opened by [openUrl], kept so [close] can end it.
  Process? _browser;

  /// Forgejo API on LibreWolf's own host; `tag_name` is the version that
  /// builds the download URL. Resolved each time rather than pinned, since a
  /// pinned version rots into a dead link.
  static const _releasesApi =
      'https://librewolf.dev/api/v1/repos/librewolf/bsys6/releases/latest';

  static const _downloadHost = 'https://dl.librewolf.net/librewolf';

  /// Where the browser and its profile live. Deliberately outside the app
  /// directory so an app update does not wipe a signed-in profile.
  Directory get home {
    if (_homeDirectory case final directory?) return directory;
    final base =
        Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['XDG_DATA_HOME'] ??
        '${Platform.environment['HOME']}/.local/share';
    return Directory('$base/Viewmux');
  }

  Directory get profileDirectory =>
      _profileDirectory ?? Directory('${home.path}/browser-profile');

  Directory get _installDirectory => Directory('${home.path}/librewolf');

  /// Every desktop target has a LibreWolf build we can unpack ourselves: the
  /// portable zip (Windows), the .dmg (macOS) and the package tarball (Linux).
  bool get canInstall =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  /// LibreWolf's `<os>-<arch>` asset naming, from the Dart VM's own
  /// `<os>_<arch>` tag (e.g. `macos_arm64`, `linux_x64`).
  String get _platformTag {
    final arch = Platform.version.contains('arm64') ? 'arm64' : 'x86_64';
    final os = Platform.isWindows
        ? 'windows'
        : Platform.isMacOS
        ? 'macos'
        : 'linux';
    return '$os-$arch';
  }

  /// The asset suffix after the version and platform tag.
  String get _assetKind => Platform.isWindows
      ? 'portable.zip'
      : Platform.isMacOS
      ? 'package.dmg'
      : 'package.tar.xz';

  /// Our own copy first, then a Gecko browser the viewer already has.
  String? get executable {
    final candidates = <String>[
      ..._managedExecutables(),
      if (Platform.isWindows) ...[
        r'C:\Program Files\LibreWolf\librewolf.exe',
        r'C:\Program Files\Mozilla Firefox\firefox.exe',
        r'C:\Program Files (x86)\Mozilla Firefox\firefox.exe',
      ] else if (Platform.isMacOS) ...[
        '/Applications/LibreWolf.app/Contents/MacOS/librewolf',
        '/Applications/Firefox.app/Contents/MacOS/firefox',
        '${Platform.environment['HOME']}/Applications/LibreWolf.app/Contents/MacOS/librewolf',
        '${Platform.environment['HOME']}/Applications/Firefox.app/Contents/MacOS/firefox',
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

  /// Our own downloaded copy, as opposed to a browser the viewer already had.
  bool get isManagedInstalled => _managedExecutables().isNotEmpty;

  /// Beside the install directory, not in it: [install] replaces that whole
  /// directory, and the profile next to it must survive an update.
  File get _versionFile => File('${home.path}/librewolf.version');

  /// The release tag of the managed copy, or null when it is not installed or
  /// predates this file — the caller then offers an update once.
  String? get installedVersion {
    if (!isManagedInstalled || !_versionFile.existsSync()) return null;
    final version = _versionFile.readAsStringSync().trim();
    return version.isEmpty ? null : version;
  }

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

  /// Protects an existing profile, including one just migrated from BetterYT.
  Future<void> protectExistingProfile() async {
    if (!_hasUnixPermissions) return;
    await _protectDirectory(home, create: false);
    await _protectDirectory(profileDirectory, create: false);
  }

  Future<void> _protectDirectory(
    Directory directory, {
    bool create = true,
  }) async {
    const failure = BrowserSetupException(
      'Could not secure the managed browser directory.',
    );
    final path = directory.absolute.path.replaceFirst(RegExp(r'/+$'), '');
    // A trailing slash or dot can make a no-follow lookup traverse a link.
    if (path.isEmpty || path.endsWith('/.') || path.endsWith('/..')) {
      throw failure;
    }
    try {
      var type = await FileSystemEntity.type(path, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        if (!create) return;
        await Directory(path).create(recursive: true);
        type = await FileSystemEntity.type(path, followLinks: false);
      }
      if (type != FileSystemEntityType.directory) throw failure;
      final result = await Process.run('/bin/chmod', ['700', path]);
      if (result.exitCode != 0) throw failure;
    } on FileSystemException {
      throw failure;
    } on ProcessException {
      throw failure;
    }
  }

  /// Opens YouTube in the managed profile so the viewer can sign in.
  Future<void> openSignIn() => openUrl('https://www.youtube.com/');

  /// Opens Kick login in the managed profile so the viewer can sign in.
  Future<void> openKickSignIn() => openUrl('https://kick.com/login');

  /// Opens [url] in the managed profile.
  ///
  /// `-no-remote` keeps this from being handed to an already-running instance,
  /// which would open a tab in their profile instead of ours.
  Future<void> openUrl(String url) async {
    if (_hasUnixPermissions) {
      if (_profileDirectory == null) await _protectDirectory(home);
      await _protectDirectory(profileDirectory);
    }
    // Zero setup: a missing browser is fetched on first use rather than
    // reported. Callers that can show progress install first themselves.
    if (executable == null && canInstall) await install();
    final binary = executable;
    if (binary == null) {
      throw const BrowserSetupException('The browser is not set up yet.');
    }
    if (!_hasUnixPermissions) await profileDirectory.create(recursive: true);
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
    _browser = browser;
    unawaited(
      browser.exitCode.then((_) {
        if (_browser == browser) _browser = null;
      }),
    );
  }

  /// Closes the window [openUrl] opened, if it is still open. SIGTERM is the
  /// browser's normal quit, so the profile is flushed rather than left dirty.
  /// A window the viewer already closed is a no-op.
  Future<void> close() async {
    final browser = _browser;
    if (browser == null) return;
    _browser = null;
    browser.kill();
    await browser.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        browser.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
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
  Future<void> install({
    void Function(double? progress)? onProgress,
    void Function(String status)? onStatus,
  }) async {
    if (!canInstall) {
      throw const BrowserSetupException(
        'Automatic setup is not available on this platform. Install '
        'LibreWolf or Firefox normally and it will be found.',
      );
    }
    if (_hasUnixPermissions) {
      await _protectDirectory(home);
    } else {
      await home.create(recursive: true);
    }
    onStatus?.call('Looking up the latest LibreWolf version…');
    final version = await latestVersion();
    final assetName = 'librewolf-$version-$_platformTag-$_assetKind';
    final assetUrl = '$_downloadHost/$version/$assetName';
    final archive = File('${home.path}/$assetName');

    try {
      onStatus?.call('Downloading LibreWolf $version…');
      await _download(Uri.parse(assetUrl), archive, onProgress: onProgress);
      onProgress?.call(null);
      onStatus?.call('Verifying the download…');
      await _verify(Uri.parse('$assetUrl.sha256sum'), archive);

      // An open window holds its files, and Windows refuses to delete them.
      await close();
      if (await _installDirectory.exists()) {
        await _installDirectory.delete(recursive: true);
      }
      await _installDirectory.create(recursive: true);
      onStatus?.call('Unpacking the browser…');
      await _unpack(archive);
      if (_managedExecutables().isEmpty) {
        throw const BrowserSetupException(
          'The archive unpacked but no browser executable was found inside it.',
        );
      }
      await _versionFile.writeAsString(version);
      onStatus?.call('Browser ready.');
    } finally {
      if (await archive.exists()) await archive.delete();
    }
  }

  /// Unpacks with tools every target already ships, so there is no archiver
  /// dependency: Expand-Archive, hdiutil+ditto, tar.
  Future<void> _unpack(File archive) async {
    final dest = _installDirectory.path;
    if (Platform.isWindows) {
      await _run('powershell', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        'Expand-Archive -LiteralPath "${archive.path}" '
            '-DestinationPath "$dest" -Force',
      ]);
    } else if (Platform.isMacOS) {
      final mount = await Directory.systemTemp.createTemp('viewmux-dmg');
      await _run('hdiutil', [
        'attach',
        '-nobrowse',
        '-readonly',
        '-mountpoint',
        mount.path,
        archive.path,
      ]);
      try {
        final app = mount.listSync().whereType<Directory>().firstWhere(
          (d) => d.path.endsWith('.app'),
          orElse: () =>
              throw const BrowserSetupException('The disk image held no app.'),
        );
        await _run('ditto', [app.path, '$dest/${app.path.split('/').last}']);
      } finally {
        await Process.run('hdiutil', ['detach', '-force', mount.path]);
        await mount.delete();
      }
    } else {
      await _run('tar', ['-xJf', archive.path, '-C', dest]);
    }
  }

  Future<void> _run(String command, List<String> args) async {
    final result = await Process.run(command, args);
    if (result.exitCode != 0) {
      throw BrowserSetupException(
        'Unpacking failed: ${result.stderr.toString().trim()}',
      );
    }
  }

  /// LibreWolf publishes `<hash>  <file>` beside every asset. Checking it
  /// catches a truncated or tampered download before anything is executed.
  Future<void> _verify(Uri sumUrl, File archive) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final response = await (await client.getUrl(sumUrl)).close();
      if (response.statusCode != 200) {
        throw BrowserSetupException(
          'Could not fetch the checksum (HTTP ${response.statusCode}).',
        );
      }
      final expected = (await response.transform(utf8.decoder).join())
          .trim()
          .split(RegExp(r'\s+'))
          .first
          .toLowerCase();
      final actual = (await sha256.bind(archive.openRead()).first).toString();
      if (expected != actual) {
        throw const BrowserSetupException(
          'The download did not match its checksum.',
        );
      }
    } on SocketException {
      throw const BrowserSetupException('Could not reach the checksum host.');
    } finally {
      client.close(force: true);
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
    if (await _versionFile.exists()) await _versionFile.delete();
  }

  /// The newest release tag, e.g. `147.0.1-1`.
  Future<String> latestVersion() async {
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
