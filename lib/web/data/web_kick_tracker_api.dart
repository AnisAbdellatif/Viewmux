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
    final text = (await response.text().toDart.timeout(_timeout)).toDart;
    // A 503 from a proxy in front of the relay is an outage, not a missing key
    // (the repository maps it to unreachable).
    if (response.status == 503 &&
        text.startsWith('kicktracker not configured')) {
      throw const KickTrackerException(KickTrackerFailure.notConfigured);
    }
    return (
      status: response.status,
      body: response.status == 200 ? jsonDecode(text) : null,
    );
  }
}
