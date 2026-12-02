import 'dart:js_interop';
import 'dart:async';

import 'package:web/web.dart' as web;

import '../config.dart';
import 'ivs_interop.dart';

Future<IvsApi>? _loading;

/// Injects the IVS SDK `<script>` once per page. The Future is memoized, but a
/// failure clears it so Retry can try again.
Future<IvsApi> loadIvs() => _loading ??= _load().catchError((Object e) {
  _loading = null;
  throw e;
});

Future<IvsApi> _load() async {
  if (IvsApi.instance case final api?) return api;
  final script = web.HTMLScriptElement()
    ..src = '$ivsBase/amazon-ivs-player.min.js'
    ..async = true;
  final loaded = Completer<void>();
  script.onload = (web.Event _) {
    loaded.complete();
  }.toJS;
  script.onerror = (web.Event _) {
    loaded.completeError(
      StateError(
        'Could not load $ivsBase/amazon-ivs-player.min.js. '
        'Run tool/fetch_ivs.sh before building.',
      ),
    );
  }.toJS;
  web.document.head!.append(script);
  await loaded.future;
  final api = IvsApi.instance;
  if (api == null) {
    throw StateError('The IVS player script did not define IVSPlayer.');
  }
  return api;
}
