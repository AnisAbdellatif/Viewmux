import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/kick_follow.dart';
import 'kick_follows_controller.dart';

/// The follows list as the Home section draws it.
final class FollowedChannels {
  const FollowedChannels({this.channels = const [], this.refreshing = false});

  /// Live channels first, then the rest; each group in the order the
  /// channels were followed, so the list does not reshuffle every time a
  /// viewer count moves.
  factory FollowedChannels.ordered(
    Iterable<FollowedChannel> channels, {
    bool refreshing = false,
  }) => FollowedChannels(
    channels: List.unmodifiable([
      ...channels.where((channel) => channel.isLive),
      ...channels.where((channel) => !channel.isLive),
    ]),
    refreshing: refreshing,
  );

  final List<FollowedChannel> channels;

  /// A check is running. The list stays on screen meanwhile.
  final bool refreshing;

  Iterable<FollowedChannel> get live =>
      channels.where((channel) => channel.isLive);

  Iterable<FollowedChannel> get notLive =>
      channels.where((channel) => !channel.isLive);

  /// Every channel failed its last check: Kick, or the network, is down —
  /// not one channel. Worth one line of explanation rather than a row each.
  bool get unreachable =>
      channels.isNotEmpty && channels.every((channel) => channel.error != null);

  FollowedChannels copyWith({bool? refreshing}) => FollowedChannels(
    channels: channels,
    refreshing: refreshing ?? this.refreshing,
  );
}

/// Polls Kick for the followed channels while the Home section is on screen.
///
/// `autoDispose` is the whole of the scoping: only the Home section watches
/// this, only the active tab is mounted, so the timer exists exactly while a
/// viewer can see the list and is cancelled the moment it goes — another
/// route, another tab, settings. Never `keepAlive` it, and never read it from
/// anything that outlives the section, or a background tab polls Kick
/// forever for a list nobody is looking at.
final class FollowedChannelsController extends Notifier<FollowedChannels> {
  /// Kick's viewer counts move about once a minute; polling faster would
  /// mostly fetch the same numbers.
  static const pollInterval = Duration(seconds: 60);

  /// Bumped by every refresh and by dispose. Only the newest round may
  /// publish: a slow round finishing after a manual refresh, or after the
  /// section has gone, would otherwise overwrite fresher news or touch a
  /// dead ref.
  int _round = 0;

  @override
  FollowedChannels build() {
    // Which channels are followed decides what to ask. A name written back
    // by `remember` changes the list without changing that, and must not set
    // off another round — so this watches the slugs, then reads the rest.
    ref.watch(
      kickFollowsProvider.select(
        (follows) => follows.map((follow) => follow.slug).join('\n'),
      ),
    );
    final follows = ref.read(kickFollowsProvider);
    final repository = ref.watch(kickFollowsRepositoryProvider);
    repository.retainOnly(follows.map((follow) => follow.slug));

    // The first check cannot run inside build, which may not set state; a
    // timer rather than a microtask so that it, too, is cancelled if the
    // section is gone before it fires.
    final first = follows.isEmpty ? null : Timer(Duration.zero, refresh);
    final poll = Timer.periodic(pollInterval, (_) => refresh());
    ref.onDispose(() {
      first?.cancel();
      poll.cancel();
      _round++;
    });

    // Drawn straight away from what is stored and what was last heard, so
    // the list is there before the network answers, or if it never does.
    return FollowedChannels.ordered([
      for (final follow in follows)
        FollowedChannel(
          follow: follow,
          status: repository.lastKnown(follow.slug),
        ),
    ], refreshing: follows.isNotEmpty);
  }

  /// Checks every followed channel now. [force] skips the repository's short
  /// cache — the refresh button means "ask Kick", not "show me the same".
  Future<void> refresh({bool force = false}) async {
    final round = ++_round;
    final follows = ref.read(kickFollowsProvider);
    if (follows.isEmpty) {
      state = const FollowedChannels();
      return;
    }
    state = state.copyWith(refreshing: true);
    final channels = await ref
        .read(kickFollowsRepositoryProvider)
        .statuses(follows, force: force);
    if (round != _round) return;
    state = FollowedChannels.ordered(channels);
    ref.read(kickFollowsProvider.notifier).remember([
      for (final channel in channels) ?channel.status,
    ]);
  }
}

final followedChannelsProvider =
    NotifierProvider.autoDispose<FollowedChannelsController, FollowedChannels>(
      FollowedChannelsController.new,
    );
