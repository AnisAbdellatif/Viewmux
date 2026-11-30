import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/kick_rewards.dart';
import 'kick_rewards_controller.dart';

/// Keeps the app-wide auto-claimer alive (listening builds [kickRewardsProvider]);
/// it sits in each app's [MaterialApp.builder], so the [ScaffoldMessenger] is above it.
class KickRewardsListener extends ConsumerWidget {
  const KickRewardsListener({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(kickRewardsProvider.select((s) => s.lastClaim), (prev, next) {
      if (next == null || identical(prev, next)) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 420,
          duration: const Duration(seconds: 6),
          content: Row(
            children: [
              if (next.result.card?.imageUrl case final url?) ...[
                _CardImage(url, height: 40),
                const SizedBox(width: 12),
              ],
              Expanded(child: Text(next.summary)),
            ],
          ),
          action: SnackBarAction(
            label: 'Rewards',
            onPressed: () => showKickRewardsDialog(context),
          ),
        ),
      );
    });
    return child;
  }
}

class _CardImage extends StatelessWidget {
  const _CardImage(this.url, {required this.height});

  final String url;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Image.network(
      url,
      height: height,
      cacheHeight: (height * MediaQuery.devicePixelRatioOf(context)).round(),
      errorBuilder:
          (_, _, _) => SizedBox(
            width: height * 0.7,
            height: height,
            child: const Icon(Icons.card_giftcard),
          ),
    );
  }
}

String _until(BuildContext context, DateTime? endsAt) => endsAt == null
    ? ''
    : 'at ${TimeOfDay.fromDateTime(endsAt.toLocal()).format(context)}';

class _ChallengeTile extends StatelessWidget {
  const _ChallengeTile(this.challenge);

  final KickChallenge challenge;

  @override
  Widget build(BuildContext context) {
    final status = challenge.status;
    final winner = challenge.winner;
    final leading =
        (status == KickChallengeStatus.claimed && winner?.imageUrl != null)
            ? _CardImage(winner!.imageUrl!, height: 48)
            : null;

    final Widget subtitle = switch (status) {
      KickChallengeStatus.inProgress => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${challenge.progress ?? 0} of ${challenge.threshold ?? 60} min watched on Kick',
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value:
                (challenge.threshold == null || challenge.threshold == 0)
                    ? null
                    : (challenge.progress ?? 0) / challenge.threshold!,
          ),
        ],
      ),
      KickChallengeStatus.claimable => const Text('Ready — claiming…'),
      KickChallengeStatus.claimed => Text(
        challenge.endsAt == null
            ? 'Claimed'
            : 'Claimed · next one ${_until(context, challenge.endsAt)}',
      ),
      KickChallengeStatus.unknown => const Text('Status unknown'),
    };

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: leading,
      title: Text(challenge.title),
      subtitle: subtitle,
    );
  }
}

/// A self-contained panel for Kick's Daily Rewards.
class KickRewardsPanel extends ConsumerWidget {
  const KickRewardsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(kickRewardsProvider);
    if (!state.active) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sign in to Kick with a session token to claim Daily Rewards automatically.',
          ),
        ],
      );
    }

    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Daily Rewards', style: theme.textTheme.titleSmall),
            const Spacer(),
            IconButton(
              tooltip: 'Check now',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.read(kickRewardsProvider.notifier).check(),
            ),
          ],
        ),
        if (state.checkedAt == null && state.error == null) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 4),
          const Text('Checking with Kick…'),
          const SizedBox(height: 8),
        ],
        if (state.error != null) ...[
          Text(state.error!, style: TextStyle(color: theme.colorScheme.error)),
          const SizedBox(height: 8),
        ],
        if (state.level case final level?) ...[
          Text('Level ${level.level}'),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: level.fraction),
          const SizedBox(height: 2),
          Text(
            '${level.progressXp} / ${level.progressXp + level.xpToNextLevel} XP',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
        ],
        for (final c in state.challenges) _ChallengeTile(c),
        if (state.challenges.isNotEmpty) const SizedBox(height: 8),
        if (state.history.isNotEmpty) ...[
          Text('Claimed in this session', style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          for (final claim in state.history) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  if (claim.result.card?.imageUrl case final url?) ...[
                    _CardImage(url, height: 32),
                    const SizedBox(width: 8),
                  ],
                  Expanded(child: Text(claim.summary)),
                  const SizedBox(width: 8),
                  Text(
                    TimeOfDay.fromDateTime(
                      claim.claimedAt.toLocal(),
                    ).format(context),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
        ],
        Text(
          'Kick counts watch time itself; claims happen automatically while you are signed in.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

Future<void> showKickRewardsDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder:
      (context) => AlertDialog(
        content: const SizedBox(
          width: 380,
          child: SingleChildScrollView(child: KickRewardsPanel()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
);
