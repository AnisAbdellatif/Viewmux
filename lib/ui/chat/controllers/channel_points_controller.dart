/// Channel points, behind one seam like [KickChannelSource]: the desktop
/// reaches Kick through kicksdk with the stored session token, the browser
/// through the relay server that holds it. Each entry point overrides
/// [channelPointsSourceProvider].
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/channel_reward.dart';
import '../../../domain/transaction_id.dart';

/// Kick's refusal, in words fit to show ("Not enough points").
final class ChannelPointsException implements Exception {
  const ChannelPointsException(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract interface class ChannelPointsSource {
  /// The channel's rewards, enabled or not. Needs no session.
  Future<List<ChannelReward>> rewards(String slug);

  /// The viewer's balance on [slug].
  Future<int> balance(String slug);

  /// Spends points on [rewardId]. [transactionId] is made once per redeem
  /// attempt and reused when that attempt is retried, so a retry after a
  /// lost answer does not spend twice. [message] only for rewards that ask.
  Future<void> redeem(
    String slug,
    String rewardId, {
    required String transactionId,
    String? message,
  });
}

/// Null while nobody is signed in with a Kick session (or signed in a way
/// that cannot spend points): the views then show nothing.
final channelPointsSourceProvider = Provider<ChannelPointsSource?>(
  (ref) => throw UnimplementedError('Override channelPointsSourceProvider.'),
);

/// Enabled rewards only, in Kick's order: a disabled one is not offered to
/// viewers on kick.com either. Empty when signed out.
final channelRewardsProvider = FutureProvider.autoDispose
    .family<List<ChannelReward>, String>((ref, slug) async {
      final source = ref.watch(channelPointsSourceProvider);
      if (source == null) return const [];
      return [
        for (final r in await source.rewards(slug))
          if (r.isEnabled) r,
      ];
    });

/// The viewer's balance on one channel; null when signed out.
final channelPointsProvider = AsyncNotifierProvider.autoDispose
    .family<ChannelPointsController, int?, String>(ChannelPointsController.new);

class ChannelPointsController extends AsyncNotifier<int?> {
  ChannelPointsController(this.slug);
  final String slug;

  // Reward id -> the id of its unconfirmed attempt; replaced only after a success, so a retry whose answer was lost cannot spend twice.
  final _attempts = <String, String>{};
  var _redeeming = false;

  @override
  Future<int?> build() async {
    final source = ref.watch(channelPointsSourceProvider);
    if (source == null) return null;
    return source.balance(slug);
  }

  /// Fetches the balance again, keeping the old one on screen meanwhile.
  Future<void> refresh() async {
    final source = ref.read(channelPointsSourceProvider);
    if (source == null) return;
    final next = await AsyncValue.guard(() => source.balance(slug));
    if (!ref.mounted) return;
    state = next.hasError && state.hasValue ? state : next;
  }

  /// Redeems [reward]. Null on success, otherwise the sentence to show.
  Future<String?> redeem(ChannelReward reward, {String? message}) async {
    final source = ref.read(channelPointsSourceProvider);
    if (source == null) return 'Sign in to Kick to use channel points.';
    if (_redeeming) return 'A redeem is already in progress.';
    final trimmed = message?.trim();
    if (reward.inputRequired && (trimmed == null || trimmed.isEmpty)) {
      return 'This reward needs a message.';
    }
    final msg = trimmed == null || trimmed.isEmpty ? null : trimmed;
    final transactionId = _attempts[reward.id] ??= newTransactionId();
    _redeeming = true;
    try {
      await source.redeem(
        slug,
        reward.id,
        transactionId: transactionId,
        message: msg,
      );
    } on ChannelPointsException catch (e) {
      return e.message;
    } catch (_) {
      return 'Could not redeem. Try again.';
    } finally {
      _redeeming = false;
    }

    _attempts.remove(reward.id);

    if (ref.mounted) {
      final currentBalance = state.value;
      if (currentBalance != null) {
        state = AsyncData(max(0, currentBalance - reward.cost));
      }
    }
    unawaited(refresh());
    return null;
  }
}
