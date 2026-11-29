import 'dart:async';
import 'dart:math' as math;

import '../../domain/models/kick_follow.dart';
import '../services/kick_api_client.dart';

/// Asks Kick about one channel. `KickApiClient.channelStatus` in the app; a
/// fake in tests, which is why this is a function rather than the client.
typedef KickStatusFetcher = Future<KickChannelStatus> Function(String slug);

/// Source of truth for whether followed Kick channels are live.
///
/// There is no endpoint that answers for a list of channels without an
/// account, so this asks `/api/v2/channels/<slug>` once per follow — a few
/// at a time, never all at once, so a long list neither trips Cloudflare
/// nor opens dozens of sockets. One channel failing costs that channel its
/// status, never the list.
final class KickFollowsRepository {
  KickFollowsRepository({
    required KickStatusFetcher fetch,
    this.concurrency = defaultConcurrency,
    this.maxAge = defaultMaxAge,
    DateTime Function()? clock,
  }) : _fetch = fetch,
       _clock = clock ?? DateTime.now;

  /// Requests in flight at once.
  static const defaultConcurrency = 4;

  /// How long an answer is reused. Kick's own response says
  /// `cache-control: max-age=15` and its viewer counts move about once a
  /// minute, so this is short enough to show a change at the next poll and
  /// long enough that going Home and back, or unfollowing from the list,
  /// does not ask again for everything.
  static const defaultMaxAge = Duration(seconds: 30);

  final KickStatusFetcher _fetch;
  final DateTime Function() _clock;
  final int concurrency;
  final Duration maxAge;

  /// Last answer per slug. Bounded by the follows list, since only follows
  /// are ever asked about.
  final _cache = <String, ({KickChannelStatus status, DateTime at})>{};

  /// One request per channel at a time, however many callers ask.
  final _inFlight = <String, Future<KickChannelStatus>>{};

  /// The last answer Kick gave for [slug], however old, or null. For drawing
  /// the list before a check has finished, not for deciding anything.
  KickChannelStatus? lastKnown(String slug) => _cache[slug]?.status;

  /// The status of every follow, in the order given. Answers younger than
  /// [maxAge] are reused unless [force] is set. Never throws: a channel Kick
  /// would not answer for comes back with its error and no status.
  Future<List<FollowedChannel>> statuses(
    List<KickFollow> follows, {
    bool force = false,
  }) async {
    final results = List<FollowedChannel?>.filled(follows.length, null);
    // A shared cursor rather than chunks of four: a slow channel holds up
    // only its own worker, not the three that finished beside it.
    var next = 0;
    Future<void> worker() async {
      while (next < follows.length) {
        final index = next++;
        results[index] = await _check(follows[index], force: force);
      }
    }

    await Future.wait([
      for (var i = 0; i < math.min(concurrency, follows.length); i++) worker(),
    ]);
    return [for (final result in results) result!];
  }

  Future<FollowedChannel> _check(
    KickFollow follow, {
    required bool force,
  }) async {
    final cached = _cache[follow.slug];
    if (!force && cached != null && _clock().difference(cached.at) < maxAge) {
      return FollowedChannel(follow: follow, status: cached.status);
    }
    try {
      return FollowedChannel(
        follow: follow,
        status: await _fetchFresh(follow.slug),
      );
    } on Object catch (e) {
      // Not cached: offline, a Cloudflare 403 and a timeout all pass, and the
      // next poll should be allowed to succeed.
      return FollowedChannel(
        follow: follow,
        error: e is KickException ? e.message : 'Could not reach Kick.',
      );
    }
  }

  /// Asks Kick about one channel that is not followed yet, so a typed name
  /// can be checked before it is added. Unlike [statuses] this throws — a
  /// `KickException` naming the problem, such as no channel by that name —
  /// because the caller is deciding whether to follow at all. A success is
  /// cached, so the list it joins draws at once.
  Future<KickChannelStatus> lookup(String slug) => _fetchFresh(slug);

  Future<KickChannelStatus> _fetchFresh(String slug) async {
    final status = await (_inFlight[slug] ??= _fetch(slug).whenComplete(() {
      // A block, not an arrow: `remove` returns this very future, and
      // whenComplete waits on a future its callback returns — an arrow
      // here has the request wait on itself forever.
      _inFlight.remove(slug);
    }));
    _cache[slug] = (status: status, at: _clock());
    return status;
  }

  /// Drops what is kept for channels no longer followed.
  void retainOnly(Iterable<String> slugs) {
    final keep = slugs.toSet();
    _cache.removeWhere((slug, _) => !keep.contains(slug));
  }
}
