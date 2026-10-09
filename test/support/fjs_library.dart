import 'dart:io';

import 'package:fjs/fjs.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:viewmux/data/services/chat_engine/chat_engine.dart';

/// Why the chat engine tests cannot run, or null when they can.
///
/// `flutter test` runs in `flutter_tester`, which does not bundle plugin
/// libraries, so fjs's native library has to come from somewhere else. The
/// newest one a `flutter build` produced is used (cargokit compiles it as part
/// of the build), or `FJS_LIBRARY` names one explicitly.
final String? fjsUnavailable = _found == null
    ? 'fjs native library not found. Run `flutter build linux` (or windows) '
          'once, or set FJS_LIBRARY to libfjs.so / fjs.dll.'
    : null;

final String? _found = _libraryPath();

/// Loads the library [fjsUnavailable] found. Call from `setUpAll`.
Future<void> loadFjs() => ChatEngine.ensureLibrary(
  () => LibFjs.init(externalLibrary: ExternalLibrary.open(_found!)),
);

String? _libraryPath() {
  final explicit = Platform.environment['FJS_LIBRARY'];
  if (explicit != null) {
    return File(explicit).existsSync() ? File(explicit).absolute.path : null;
  }
  final candidates = [
    for (final mode in ['debug', 'profile', 'release'])
      File('build/linux/x64/$mode/bundle/lib/libfjs.so'),
    for (final mode in ['Debug', 'Profile', 'Release'])
      File('build/windows/x64/runner/$mode/fjs.dll'),
  ].where((f) => f.existsSync()).toList();
  if (candidates.isEmpty) return null;
  candidates.sort(
    (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
  );
  return candidates.first.absolute.path;
}
