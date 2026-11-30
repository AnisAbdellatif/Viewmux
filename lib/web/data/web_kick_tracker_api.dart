import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../data/repositories/kick_tracker_repository.dart';
import '../config.dart';

/// KickTracker through the relay (`server/`, `GET /tracker/<path>`).
/// KickTracker sends no CORS headers, and its key must not reach a page, so
/// the relay holds the key and forwards only the few paths the section reads.
final class WebKickTrackerApi implements KickTrackerTransport {
  static const _timeout = Duration(seconds: 20);

  @override
  Future<KickTrackerReply> get(String path) async {
    final response = await web.window
        .fetch(
          '$hlsBase/tracker/$path'.toJS,
          web.RequestInit(
            credentials: 'omit',
            headers: {'Accept': 'application/json'}.jsify()! as web.HeadersInit,
          ),
        )
        .toDart
        .timeout(_timeout);
    // The relay answers 503 when it has no key.
    if (response.status == 503) {
      throw const KickTrackerException(KickTrackerFailure.notConfigured);
    }
    final text = (await response.text().toDart.timeout(_timeout)).toDart;
    return (
      status: response.status,
      body: response.status == 200 ? jsonDecode(text) : null,
    );
  }
}
