/// KickTracker's figures for a channel, cached for the session. Web-safe: the
/// transport is the only platform part (dart:io on the desktop, the relay in
/// the browser, since KickTracker sends no CORS headers and the key must not
/// reach a page).
library;

import '../../domain/models/kick_tracker.dart';

/// One answer from KickTracker's read API: the HTTP status and the decoded
/// JSON body (null unless 200).
typedef KickTrackerReply = ({int status, Object? body});

abstract interface class KickTrackerTransport {
  /// GET `/api/v1/<path>` (path and query, no leading slash). Throws
  /// [KickTrackerException] with [KickTrackerFailure.notConfigured] when there
  /// is no key, and anything else on a network failure.
  Future<KickTrackerReply> get(String path);
}

enum KickTrackerFailure {
  /// No key was built in (desktop) or set on the relay (web).
  notConfigured('KickTracker is not configured in this build.'),

  /// 404: KickTracker does not track the channel, or the key does not reach
  /// it — its API makes the two look the same on purpose.
  untracked('KickTracker does not track this channel.'),

  /// KickTracker shows this channel only while it is live: no history.
  liveOnly('KickTracker keeps no history for this channel.'),
  busy('KickTracker is busy. Try again in a minute.'),
  unreachable('KickTracker could not be reached.');

  const KickTrackerFailure(this.message);
  final String message;

  /// Worth a retry button: the other answers come back the same every time.
  bool get transient => this == busy || this == unreachable;
}

final class KickTrackerException implements Exception {
  const KickTrackerException(this.failure);
  final KickTrackerFailure failure;
  @override
  String toString() => failure.message;
}

final class KickTrackerRepository {
  KickTrackerRepository(this._transport);

  final KickTrackerTransport _transport;

  // Successes only: a failure is asked again the next time someone looks.
  final _cache = <String, KickTrackerStats>{};
  final _inflight = <String, Future<KickTrackerStats>>{};

  /// Four requests on a miss (channel, streams, viewers, heatmap), none after.
  Future<KickTrackerStats> stats(String slug) {
    final key = slug.toLowerCase();
    if (_cache[key] case final hit?) return Future.value(hit);
    // Block body: an arrow would return remove()'s future from whenComplete,
    // which then waits on itself (see AGENTS.md, Kick follows).
    return _inflight[key] ??= _load(key).whenComplete(() {
      _inflight.remove(key);
    });
  }

  /// The stream on air, for the live chart: `/now`, then the stream's
  /// readings and one chatters answer per window, in parallel. Never cached:
  /// it is asked once a minute while the chart is open. [now] is for tests.
  Future<KickTrackerLive> live(String slug, {DateTime? now}) async {
    final path = 'channels/${Uri.encodeComponent(slug.toLowerCase())}/now';
    final r = await _get(path);
    if (r.status != 200 || r.body is! Map) {
      throw KickTrackerException(_failureOf(r.status));
    }
    final body = r.body! as Map;
    if (body['live'] != true) {
      return const KickTrackerLive.offline();
    }
    final id = body['stream_id'];
    if (id is! int) {
      throw const KickTrackerException(KickTrackerFailure.liveOnly);
    }
    // Floored to the minute so the relay's one-minute cache (keyed on the path)
    // is hit by every viewer asking in the same minute.
    final currentSec = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    final from = (currentSec - KickTrackerLive.historyMinutes * 60) ~/ 60 * 60;

    final [stream, ...windows] = await Future.wait([
      _get('streams/$id?from=$from'),
      for (final w in KickTrackerLive.windows)
        _get('streams/$id/chatters?window=$w&from=$from'),
    ]);
    if (stream.status != 200) {
      throw KickTrackerException(_failureOf(stream.status));
    }
    final viewers = KickTrackerSeries.fromJson(
      stream.body is Map ? (stream.body! as Map)['viewers'] : null,
    );
    return KickTrackerLive(
      live: true,
      viewersNow: (body['viewers'] as num?)?.toInt(),
      chattersNow: (body['active_chatters'] as num?)?.toInt(),
      viewers: viewers,
      chatters: viewers == null
          ? const {}
          : KickTrackerLive.alignChatters(viewers.t, {
              for (var i = 0; i < windows.length; i++)
                KickTrackerLive.windows[i]: windows[i].status == 200
                    ? windows[i].body
                    : null,
            }),
    );
  }

  Future<KickTrackerStats> _load(String slug) async {
    final path = 'channels/${Uri.encodeComponent(slug)}';
    final channel = await _get(path);
    if (channel.status != 200 || channel.body is! Map) {
      throw KickTrackerException(_failureOf(channel.status));
    }
    final c = channel.body! as Map;
    if (c['access'] == 'live') {
      throw const KickTrackerException(KickTrackerFailure.liveOnly);
    }
    final scopes = {...?(c['scopes'] as List?)?.whereType<String>()};

    // A part the key cannot read is left out rather than failing the rest.
    Future<Object?> part(String scope, String sub) async {
      if (!scopes.contains(scope)) return null;
      final r = await _get('$path/$sub');
      if (r.status == 429) {
        throw const KickTrackerException(KickTrackerFailure.busy);
      }
      return r.status == 200 ? r.body : null;
    }

    // Future.wait rethrows the first failure itself (a busy answer).
    final [streams, viewers, heatmap] = await Future.wait([
      part(
        'channels',
        'streams?period=${KickTrackerStats.streamsPeriod}&limit=${KickTrackerStats.streamsLimit}',
      ),
      part('viewers', 'viewers?period=${KickTrackerStats.viewersPeriod}'),
      part('viewers', 'heatmap'),
    ]);

    final stats = KickTrackerStats(
      slug: slug,
      live: c['live'] == true,
      trackedSince: DateTime.tryParse('${c['tracked_since']}'),
      timezone: c['timezone'] as String?,
      streams: switch (streams) {
        {'streams': final List list} => [
          for (final s in list) ?KickTrackerStream.fromJson(s),
        ],
        _ => null,
      },
      viewers: KickTrackerSeries.fromJson(viewers),
      heatmap: KickTrackerStats.heatmapFromJson(heatmap),
    );
    _cache[slug] = stats;
    return stats;
  }

  Future<KickTrackerReply> _get(String path) async {
    try {
      return await _transport.get(path);
    } on KickTrackerException {
      rethrow;
    } on Object {
      throw const KickTrackerException(KickTrackerFailure.unreachable);
    }
  }

  static KickTrackerFailure _failureOf(int status) => switch (status) {
    403 => KickTrackerFailure.untracked,
    404 => KickTrackerFailure.untracked,
    429 => KickTrackerFailure.busy,
    _ => KickTrackerFailure.unreachable,
  };
}
