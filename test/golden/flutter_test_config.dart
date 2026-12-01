import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the fonts the app draws with, from the SDK, before any golden test.
/// flutter_test otherwise paints text in Ahem (solid blocks) and icons likewise.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final dir = Directory('$root/bin/cache/artifacts/material_fonts');
    Future<void> load(String family, Iterable<File> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      }
      await loader.load();
    }

    final files = dir.existsSync()
        ? dir.listSync().whereType<File>()
        : <File>[];
    await load(
      'Roboto',
      files.where((f) => RegExp(r'/Roboto-[A-Za-z]+\.ttf$').hasMatch(f.path)),
    );
    await load(
      'MaterialIcons',
      files.where((f) => f.path.endsWith('MaterialIcons-Regular.otf')),
    );
  }
  await testMain();
}
