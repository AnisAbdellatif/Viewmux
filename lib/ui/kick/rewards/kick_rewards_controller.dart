/// Kick rewards controller and pure scheduling logic.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/kick_gamification.dart';
import '../../../domain/models/kick_rewards.dart';
import 'kick_rewards_data.dart';

const rewardsMinDelay = Duration(minutes: 1);

/// Timers drift across sleep; a check every three hours bounds the error cheaply.
const rewardsMaxDelay = Duration(hours: 3);
const rewardsResetGrace = Duration(minutes: 1);
const rewardsIdleDelay = Duration(hours: 1);

/// A window Kick still lists after it ended: ask again, but not every minute.
const rewardsExpiredDelay = Duration(minutes: 15);

/// When to ask Kick again, from what Kick said — never a blind poll.
/// Backs off when progress stalls or when a challenge's window has expired.
Duration nextRewardsCheck(
  List<KickChallenge> challenges,
  DateTime now, {
  List<KickChallenge> previous = const [],
  Duration? lastDelay,
}) {
  Duration? best;
  for (final c in challenges) {
    final untilReset = c.endsAt?.add(rewardsResetGrace).difference(now);
    Duration d;
    if (untilReset != null && untilReset <= Duration.zero) {
      d = rewardsExpiredDelay;
    } else {
      if (c.status == KickChallengeStatus.inProgress &&
          c.threshold != null &&
          c.progress != null) {
        final remaining = Duration(minutes: max(1, c.threshold! - c.progress!));
        final stalled =
            lastDelay != null &&
            previous.any(
              (prev) =>
                  prev.id == c.id &&
                  prev.status == KickChallengeStatus.inProgress &&
                  prev.progress == c.progress,
            );
        if (stalled) {
          final doubled = lastDelay * 2;
          d = remaining > doubled ? remaining : doubled;
        } else {
          d = remaining;
        }
      } else {
        d = switch (c.status) {
          KickChallengeStatus.claimable => rewardsMinDelay,
          KickChallengeStatus.inProgress => const Duration(minutes: 15),
          KickChallengeStatus.claimed => untilReset ?? rewardsIdleDelay,
          KickChallengeStatus.unknown => rewardsIdleDelay,
        };
      }
      if (untilReset != null && untilReset < d) d = untilReset;
    }
    best = best == null || d < best ? d : best;
  }
  final r = best ?? rewardsIdleDelay;
  return r < rewardsMinDelay
      ? rewardsMinDelay
      : (r > rewardsMaxDelay ? rewardsMaxDelay : r);
}

const Object _keep = Object();

// shortcut: history is in memory for the session; Kick keeps none. Persist it if viewers ask.
final class KickRewardsState {
  const KickRewardsState({
    this.active = false,
    this.challenges = const [],
    this.level,
    this.history = const [],
    this.lastClaim,
    this.error,
    this.checkedAt,
    this.nextCheck,
  });

  final bool active; // a source exists (signed in with a session token)
  final List<KickChallenge> challenges;
  final KickLevel? level;

  /// Newest first, at most 50, this session only.
  final List<KickRewardClaim> history;

  /// The newest claim; the listener notifies on a change.
  final KickRewardClaim? lastClaim;
  final String? error;
  final DateTime? checkedAt; // null until the first answer
  final DateTime? nextCheck;

  KickRewardsState copyWith({
    bool? active,
    List<KickChallenge>? challenges,
    Object? level = _keep,
    List<KickRewardClaim>? history,
    Object? lastClaim = _keep,
    Object? error = _keep,
    Object? checkedAt = _keep,
    Object? nextCheck = _keep,
  }) => KickRewardsState(
    active: active ?? this.active,
    challenges: challenges ?? this.challenges,
    level: identical(level, _keep) ? this.level : level as KickLevel?,
    history: history ?? this.history,
    lastClaim: identical(lastClaim, _keep)
        ? this.lastClaim
        : lastClaim as KickRewardClaim?,
    error: identical(error, _keep) ? this.error : error as String?,
    checkedAt: identical(checkedAt, _keep)
        ? this.checkedAt
        : checkedAt as DateTime?,
    nextCheck: identical(nextCheck, _keep)
        ? this.nextCheck
        : nextCheck as DateTime?,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickRewardsState &&
          active == other.active &&
          _listEquals(challenges, other.challenges) &&
          level == other.level &&
          _listEquals(history, other.history) &&
          lastClaim == other.lastClaim &&
          error == other.error &&
          checkedAt == other.checkedAt &&
          nextCheck == other.nextCheck;

  @override
  int get hashCode => Object.hash(
    active,
    Object.hashAll(challenges),
    level,
    Object.hashAll(history),
    lastClaim,
    error,
    checkedAt,
    nextCheck,
  );
}

bool _listEquals<T>(List<T>? a, List<T>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// App-wide on purpose, unlike the follows poll: a reward must be claimed even while
/// no rewards view is open. Watched from each app's root (KickRewardsListener) and
/// scheduled only from Kick's own numbers; a null source (signed out) schedules nothing.
final kickRewardsProvider =
    NotifierProvider<KickRewardsController, KickRewardsState>(
      KickRewardsController.new,
    );

class KickRewardsController extends Notifier<KickRewardsState> {
  KickRewardsController({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  Timer? _timer;
  bool _busy = false;
  Duration _backoff = rewardsMinDelay;
  bool _levelLoaded = false;
  int _generation = 0;
  Duration? _lastDelay;

  @override
  KickRewardsState build() {
    final source = ref.watch(kickRewardsSourceProvider);
    ref.onDispose(() => _timer?.cancel());
    _timer?.cancel();
    _generation++;
    _busy = false;
    _lastDelay = null;
    _backoff = rewardsMinDelay;
    _levelLoaded = false;
    if (source == null) return const KickRewardsState();
    _schedule(Duration.zero, source);
    return const KickRewardsState(active: true);
  }

  /// "Check now": resets the backoff and asks at once. No-op when inactive or busy.
  Future<void> check() async {
    final source = ref.read(kickRewardsSourceProvider);
    if (source == null || _busy) return;
    _backoff = rewardsMinDelay;
    _timer?.cancel();
    await _run(source);
  }

  void _schedule(Duration d, KickRewardsSource source) {
    _timer?.cancel();
    _timer = Timer(d, () => _run(source));
  }

  Future<void> _run(KickRewardsSource source) async {
    if (_busy) return;
    _busy = true;
    final gen = _generation;
    try {
      var list = await source.challenges();
      if (!ref.mounted || ref.read(kickRewardsSourceProvider) != source) return;

      final now = _clock();
      final failedIds = <String>{};
      var claimed = false;
      var history = state.history;
      KickRewardClaim? newestClaim;
      var attemptedClaim = false;

      for (final c in list) {
        if (c.status == KickChallengeStatus.claimable &&
            (c.endsAt == null || c.endsAt!.isAfter(now))) {
          attemptedClaim = true;
          try {
            final r = await source.claim(c.id);
            if (!ref.mounted || ref.read(kickRewardsSourceProvider) != source) {
              return;
            }
            final claim = KickRewardClaim(
              challengeTitle: c.title,
              claimedAt: _clock(),
              result: r,
            );
            history = [claim, ...history];
            if (history.length > 50) {
              history = history.sublist(0, 50);
            }
            newestClaim = claim;
            claimed = true;
            state = state.copyWith(history: history, lastClaim: newestClaim);
            // Including a 401/403: the re-read below decides whether the session is dead.
          } catch (_) {
            if (!ref.mounted || ref.read(kickRewardsSourceProvider) != source) {
              return;
            }
            failedIds.add(c.id);
          }
        }
      }

      if (attemptedClaim) {
        list = await source.challenges();
        if (!ref.mounted || ref.read(kickRewardsSourceProvider) != source) {
          return;
        }
        final stillClaimable = list.any(
          (c) =>
              failedIds.contains(c.id) &&
              c.status == KickChallengeStatus.claimable,
        );
        if (stillClaimable) {
          throw StateError('Kick did not accept the claim.');
        }
      }

      KickLevel? level = state.level;
      if (!_levelLoaded || claimed) {
        try {
          level = await source.level();
          if (!ref.mounted || ref.read(kickRewardsSourceProvider) != source) {
            return;
          }
          _levelLoaded = true;
        } on KickRewardsAuthException {
          rethrow;
        } catch (_) {
          if (!ref.mounted || ref.read(kickRewardsSourceProvider) != source) {
            return;
          }
          /* keep the old level */
        }
      }

      _backoff = rewardsMinDelay;
      final delay = nextRewardsCheck(
        list,
        _clock(),
        previous: state.challenges,
        lastDelay: _lastDelay,
      );
      _lastDelay = delay;
      state = state.copyWith(
        challenges: list,
        level: level ?? state.level,
        history: history,
        lastClaim: newestClaim ?? state.lastClaim,
        error: null,
        checkedAt: _clock(),
        nextCheck: _clock().add(delay),
      );
      _schedule(delay, source);
    } on KickRewardsAuthException catch (e) {
      if (!ref.mounted || ref.read(kickRewardsSourceProvider) != source) return;
      state = state.copyWith(
        error: e.message,
        checkedAt: _clock(),
        nextCheck: null,
      );
    } catch (_) {
      if (!ref.mounted || ref.read(kickRewardsSourceProvider) != source) return;
      state = state.copyWith(
        error:
            "Could not reach Kick's rewards. Retrying in ${_backoff.inMinutes} min.",
        checkedAt: _clock(),
        nextCheck: _clock().add(_backoff),
      );
      _schedule(_backoff, source);
      final nextBackoff = _backoff * 2;
      _backoff = nextBackoff < const Duration(minutes: 30)
          ? nextBackoff
          : const Duration(minutes: 30);
    } finally {
      // A run from before a rebuild must not clear the new run's guard.
      if (gen == _generation) _busy = false;
    }
  }
}
