import 'dart:async';
import 'dart:io';

/// Hands an http(s) [url] to the desktop's default browser; anything else is
/// ignored. Shelling out avoids a dependency for one command per platform —
/// and never `cmd /c start`, which cuts a URL at its first `&`.
Future<void> openExternalUrl(Uri url) async {
  if (url.scheme != 'https' && url.scheme != 'http') return;
  final (executable, arguments) = switch (Platform.operatingSystem) {
    'windows' => ('rundll32', ['url.dll,FileProtocolHandler', '$url']),
    'macos' => ('open', ['$url']),
    _ => ('xdg-open', ['$url']),
  };
  try {
    final launcher = await Process.start(executable, arguments);
    unawaited(launcher.stdout.drain<void>());
    unawaited(launcher.stderr.drain<void>());
  } on ProcessException {
    // No launcher: the link simply does nothing.
  }
}
