import 'dart:async';
import 'dart:io';

import 'package:viewmux_relay/account_routes.dart';
import 'package:viewmux_relay/accounts.dart';
import 'package:viewmux_relay/kick_gateway.dart';
import 'package:viewmux_relay/relay_server.dart';
import 'package:viewmux_relay/session_seal.dart';

Future<void> main() async {
  final config = RelayConfig.fromEnv(Platform.environment);
  final accountConfig = AccountConfig.fromEnv(Platform.environment);
  final keyed =
      accountConfig.sessionKey.length >= AccountConfig.minSessionKeyLength;
  if (!keyed) {
    stderr.writeln(
      'accounts: SESSION_KEY unset or shorter than '
      '${AccountConfig.minSessionKeyLength} characters: sessions end when '
      'this server restarts',
    );
  }
  final accounts = AccountService(
    KickSdkGateway(accountConfig),
    accountConfig,
    sealer: keyed ? SessionSealer(accountConfig.sessionKey) : null,
  );
  final routes = AccountRoutes(accounts, config);
  final server = RelayServer(config, extraRoutes: routes.handle);
  await server.start();
  stderr.writeln(
    accountConfig.oauthEnabled ? 'accounts: session token and Kick OAuth' : 'accounts: session token only (KICK_CLIENT_ID/_SECRET/KICK_REDIRECT_URI unset)',
  );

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
