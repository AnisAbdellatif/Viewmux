import 'dart:math' as math;

import '../../domain/models/kick_follow.dart';

typedef KickStatusFetcher = Future<KickChannelStatus> Function(String slug);

/// Source of truth for checking if followed Kick channels are live.
///
/// Keeps an in-memory cache with a 30-second TTL and bounds concurrent network
/// requests to avoid hammering the endpoint.
final class KickFollowsRepository {
  KickFollowsRepository({
    required KickStatusFetcher fetch,
    Duration maxAge = const Duration(seconds: 30),
    int concurrency = 4,
    DateTime Function()? now,
  })  : _fetch = fetch,
        _maxAge = maxAge,
        _concurrency = concurrency,
        _now = now ?? DateTime.now;

  final KickStatusFetcher _fetch;
  final Duration _maxAge;
  final int _concurrency;
  final DateTime Function() _now;

  final Map<String, (DateTime fetchedAt, KickChannelStatus status)> _cache = {};

  /// Cached status for [slug] if fetched within [maxAge].
  KickChannelStatus? cached(String slug) {
    final entry = _cache[slug.toLowerCase()];
    if (entry == null) return null;
    if (_now().difference(entry.$1) > _maxAge) return null;
    return entry.$2;
  }

  /// Checks the live status for each follow in [follows].
  ///
  /// Reuses cached results if they are younger than [maxAge].
  /// Network requests are limited to at most [_concurrency] in parallel.
  /// If a fetch throws, falls back to the previous cached value or an offline status.
  Future<List<KickChannelStatus>> check(
    List<KickFollow> follows, {
    bool force = false,
  }) async {
    if (follows.isEmpty) return const [];

    final results = List<KickChannelStatus?>.filled(follows.length, null);
    final needFetchIndices = <int>[];

    for (var i = 0; i < follows.length; i++) {
      final follow = follows[i];
      if (!force) {
        final existing = cached(follow.slug);
        if (existing != null) {
          results[i] = existing;
          continue;
        }
      }
      needFetchIndices.add(i);
    }

    if (needFetchIndices.isEmpty) {
      return results.cast<KickChannelStatus>();
    }

    var cursor = 0;
    Future<void> worker() async {
      while (true) {
        if (cursor >= needFetchIndices.length) break;
        final index = needFetchIndices[cursor++];
        final follow = follows[index];
        results[index] = await _fetchStatus(follow);
      }
    }

    final workerCount = math.min(
      math.max(1, _concurrency),
      needFetchIndices.length,
    );
    await Future.wait(List.generate(workerCount, (_) => worker()));

    return results.cast<KickChannelStatus>();
  }

  Future<KickChannelStatus> _fetchStatus(KickFollow follow) async {
    final slug = follow.slug.toLowerCase();
    try {
      final status = await _fetch(slug);
      _cache[slug] = (_now(), status);
      return status;
    } catch (_) {
      return _cache[slug]?.$2 ??
          KickChannelStatus(
            slug: slug,
            name: follow.name,
            avatarUrl: follow.avatarUrl,
            live: null,
          );
    }
  }
}
