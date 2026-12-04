import 'dart:io';

import 'package:viewmux/dev/stream_probe.dart';

Future<void> main(List<String> args) async {
  final offsets = args.skip(1).map(int.tryParse).toList();
  if (args.isEmpty || offsets.any((s) => s == null || s < 0)) {
    stderr.writeln(
      'Usage: dart tool/probe_stream.dart <media-url> [seconds ...]',
    );
    exitCode = 64;
    return;
  }
  try {
    await probeStream(
      Uri.parse(args.first),
      offsets.isEmpty ? [0] : offsets.cast<int>(),
    );
  } on Object catch (error) {
    stderr.writeln(error is StateError ? error.message : error.runtimeType);
    exitCode = 1;
  }
}
