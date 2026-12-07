/// Release identity, injected by `release.yml` with `--dart-define`. A local
/// build has neither, so the About row says so instead of guessing: the
/// pubspec is not readable at runtime and `--build-name` drops the pre-release
/// part (Windows splits it into numeric fields), so the platform's own version
/// would read 0.1.0 for beta.3.
abstract final class BuildInfo {
  static const version = String.fromEnvironment('APP_VERSION');
  static const _builtAt = String.fromEnvironment('BUILD_TIME');

  static String get versionLabel =>
      version.isEmpty ? 'local build' : 'v$version';

  /// The build moment in the viewer's time zone, or null for a local build.
  static String? get builtAtLabel {
    final t = DateTime.tryParse(_builtAt)?.toLocal();
    if (t == null) return null;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}
