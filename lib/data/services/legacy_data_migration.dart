import 'dart:io';

/// Carries data over from when this app was called BetterYT.
///
/// The rename moved everything keyed on the app's name: the managed browser's
/// folder, and on Windows the preferences file, which lives under
/// `%APPDATA%\<CompanyName>\<ProductName>`. Without this a viewer would lose
/// their settings, a 160 MB browser download and its signed-in profile.
///
/// Runs once, before anything reads those places, and never overwrites: if
/// the new location already exists, it wins. Linux builds never shipped under
/// the old name, so only the browser folder is checked there.
///
/// Not carried over: the Google sign-in. The OS keychain entry is keyed on the
/// old name, and signing in again costs less than reaching into it.
///
/// Delete this file once nobody is running a BetterYT build any more.
abstract final class LegacyDataMigration {
  static const _legacyName = 'BetterYT';
  static const _legacyCompany = 'dev.betteryt';
  static const _legacyBrowserSentinel = 'betteryt-browser';

  static void run({
    required Directory managedBrowserHome,
    required String browserSentinel,
  }) {
    try {
      _adoptBrowserHome(managedBrowserHome);
      if (Platform.isWindows) _adoptWindowsPreferences(browserSentinel);
    } on FileSystemException {
      // A migration that fails leaves the viewer exactly where a fresh
      // install would; that is no reason to stop the app from starting.
    }
  }

  static void _adoptBrowserHome(Directory home) {
    final legacy = Directory('${home.parent.path}/$_legacyName');
    if (home.existsSync() || !legacy.existsSync()) return;
    legacy.renameSync(home.path);
  }

  /// shared_preferences on Windows keeps one JSON file in the application
  /// support folder, which is named from `Runner.rc`'s CompanyName and
  /// ProductName — both of which the rename changed.
  static void _adoptWindowsPreferences(String browserSentinel) {
    final appData = Platform.environment['APPDATA'];
    if (appData == null) return;
    final legacy = File(
      '$appData\\$_legacyCompany\\$_legacyName\\shared_preferences.json',
    );
    final current = File(
      '$appData\\io.github.anisabdellatif\\Viewmux\\shared_preferences.json',
    );
    if (current.existsSync() || !legacy.existsSync()) return;
    current.parent.createSync(recursive: true);
    // The managed-browser choice is stored as a sentinel that carried the old
    // name; carried over verbatim it would match nothing and quietly sign
    // yt-dlp out.
    current.writeAsStringSync(
      legacy.readAsStringSync().replaceAll(
        '"$_legacyBrowserSentinel"',
        '"$browserSentinel"',
      ),
    );
  }
}
