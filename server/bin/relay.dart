import 'dart:async';
import 'dart:io';

import 'package:viewmux_relay/chat_hub.dart';
import 'package:viewmux_relay/kicksdk_connector.dart';
import 'package:viewmux_relay/relay_server.dart';

Future<void> main() async {
  final config = RelayConfig.fromEnv(Platform.environment);
  final hub = ChatHub(connect: connectKicksdk, log: stderr.writeln);
  final server = RelayServer(config, hub);
  await server.start();

  final stopped = Completer<void>();
  for (final sig in [ProcessSignal.sigint, ProcessSignal.sigterm]) {
    sig.watch().listen((_) {
      if (!stopped.isCompleted) stopped.complete();
    });
  }
  await stopped.future;
  stderr.writeln('shutting down');
  await server.stop();
  exit(0);
}
