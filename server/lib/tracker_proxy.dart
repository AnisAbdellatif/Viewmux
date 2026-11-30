/// `GET /tracker/<path>`: KickTracker's read API for the web app's stats
/// section. KickTracker sends no CORS headers, and its key must stay off the
/// page, so this holds the key and forwards a fixed handful of read paths —
/// the same idea as KickPlus's background worker, which allow-lists the paths
/// its content script may ask for.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'relay_server.dart' show FetchResult;

const trackerOrigin = 'https://kicktracker.anisabdellatif.me';

final _trackerPath = RegExp(
  r'^channels/([A-Za-z0-9_-]{1,40})(?:/(streams|viewers|heatmap))?$',
);
const _periods = {'24h', '7d', '30d', '90d'};

/// The KickTracker path (under `/api/v1/`) a request after `/tracker/` maps
/// to, or null. Only the slug and two whitelisted query values reach
/// KickTracker, and the query is rebuilt from them: anything else in the
/// request is dropped, so this cannot be steered at other endpoints.
String? trackerUpstream(String path, Map<String, String> query) {
  final m = _trackerPath.firstMatch(path);
  if (m == null) return null;
  final sub = m.group(2);
  final period = query['period'];
  final limit = int.tryParse(query['limit'] ?? '');
  final params = {
    if ((sub == 'streams' || sub == 'viewers') && _periods.contains(period))
      'period': period!,
    if (sub == 'streams' && limit != null && limit >= 1 && limit <= 100)
      'limit': '$limit',
  };
  final base =
      'channels/${m.group(1)!.toLowerCase()}${sub == null ? '' : '/$sub'}';
  return params.isEmpty ? base : '$base?${Uri(queryParameters: params).query}';
}

/// One GET to KickTracker with the key; throws on network error, timeout or
/// a body over [maxBytes].
typedef TrackerFetcher = Future<FetchResult> Function(Uri url, String key);

Future<FetchResult> trackerHttpFetch(Uri url, String key) async {
  const maxBytes = 1024 * 1024;
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..userAgent = 'Viewmux/1.0';
  try {
    final req = await client.getUrl(url).timeout(const Duration(seconds: 10));
    req
      ..followRedirects = false
      ..headers.set(HttpHeaders.acceptHeader, 'application/json')
      ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
    final res = await req.close().timeout(const Duration(seconds: 10));
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 10))) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) throw StateError('body too large');
    }
    return (
      status: res.statusCode,
      body: utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  } finally {
    client.close(force: true);
  }
}

/// KickTracker's answers, cached a minute per path and coalesced: its figures
/// move once a minute, so many viewers of one channel cost one request each.
final class TrackerProxy {
  TrackerProxy(
    this._fetch,
    this._key, {
    this.ttl = const Duration(minutes: 1),
    DateTime Function()? now,
    void Function(String)? log,
  }) : _now = now ?? DateTime.now,
       _log = log ?? ((_) {});

  final TrackerFetcher _fetch;
  final String _key;
  final Duration ttl;
  final DateTime Function() _now;
  final void Function(String) _log;
  final _cache = <String, (DateTime, FetchResult)>{};
  final _inflight = <String, Future<FetchResult>>{};

  Future<FetchResult> get(String upstream) {
    final hit = _cache[upstream];
    if (hit != null && _now().difference(hit.$1) < ttl) {
      return Future.value(hit.$2);
    }
    return _inflight[upstream] ??= _load(upstream).whenComplete(() {
      _inflight.remove(upstream);
    });
  }

  Future<FetchResult> _load(String upstream) async {
    final FetchResult r;
    try {
      r = await _fetch(Uri.parse('$trackerOrigin/api/v1/$upstream'), _key);
    } on Object catch (e) {
      _log('tracker $upstream: upstream failure (${e.runtimeType})');
      return (status: 502, body: '');
    }
    // KickTracker's own answers the client reads; anything else (a 401 from
    // a bad key, a 5xx) is our problem, not the viewer's.
    final result = switch (r.status) {
      200 || 403 || 404 || 429 => r,
      _ => (status: 502, body: ''),
    };
    _log('tracker $upstream: ${r.status}');
    // Rate limits pass through uncached, so the next minute asks again.
    if (result.status == 429) return result;
    final now = _now();
    // shortcut: expiry sweep only when large, enough for random-slug floods.
    if (_cache.length > 500) {
      _cache.removeWhere((_, v) => now.difference(v.$1) >= ttl);
    }
    _cache[upstream] = (now, result);
    return result;
  }
}
