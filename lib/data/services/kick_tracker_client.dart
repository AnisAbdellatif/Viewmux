import 'dart:convert';
import 'dart:io';

import '../repositories/kick_tracker_repository.dart';

/// KickTracker's read API from the desktop, called directly.
///
/// The key comes from `--dart-define=KICKTRACKER_KEY=...`, never the repo
/// (which is public). KickPlus ships the same public-by-design key: it
/// reaches only public channels and the `channels`, `live`, `viewers` and
/// `chat` scopes, rate-limited per address. Without one the section says
/// KickTracker is not configured.
final class KickTrackerClient implements KickTrackerTransport {
  KickTrackerClient({HttpClient? client, String? key})
    : _client = client ?? HttpClient(),
      _key = key ?? const String.fromEnvironment('KICKTRACKER_KEY') {
    _client.userAgent = 'Viewmux/1.0';
  }

  static const origin = 'https://kicktracker.anisabdellatif.me';
  static const _timeout = Duration(seconds: 15);

  final HttpClient _client;
  final String _key;

  @override
  Future<KickTrackerReply> get(String path) async {
    if (_key.isEmpty) {
      throw const KickTrackerException(KickTrackerFailure.notConfigured);
    }
    final request = await _client
        .getUrl(Uri.parse('$origin/api/v1/$path'))
        .timeout(_timeout);
    request.headers
      ..set(HttpHeaders.acceptHeader, 'application/json')
      ..set(HttpHeaders.authorizationHeader, 'Bearer $_key');
    final response = await request.close().timeout(_timeout);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(_timeout);
    return (
      status: response.statusCode,
      body: response.statusCode == 200 ? jsonDecode(text) : null,
    );
  }
}
