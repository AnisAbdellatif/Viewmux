import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../kick/rewards/kick_rewards_widgets.dart';
import 'kick_session_warning_dialog.dart';

/// The header's Kick account control: "Log in" when signed out, and when
/// signed in a menu naming the account with a Disconnect entry.
class KickAccountButton extends ConsumerWidget {
  const KickAccountButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(kickAuthProvider).value;
    if (account == null) {
      return TextButton(
        onPressed: () => showKickSessionWarningDialog(context),
        child: const Text('Log in'),
      );
    }
    return PopupMenuButton<void>(
      tooltip: 'Account',
      itemBuilder: (context) => [
        PopupMenuItem<void>(
          enabled: false,
          child: Text('Connected as @${account.username ?? 'Kick User'}'),
        ),
        PopupMenuItem<void>(
          onTap: () => WidgetsBinding.instance.addPostFrameCallback(
            (_) => showKickRewardsDialog(context),
          ),
          child: const Row(
            children: [
              Icon(Icons.redeem, size: 18),
              SizedBox(width: 8),
              Text('Daily Rewards'),
            ],
          ),
        ),
        PopupMenuItem<void>(
          onTap: () => ref.read(kickAuthProvider.notifier).signOut(),
          child: const Row(
            children: [
              Icon(Icons.logout, size: 18),
              SizedBox(width: 8),
              Text('Disconnect'),
            ],
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 12,
              backgroundImage: account.avatarUrl != null
                  ? NetworkImage(account.avatarUrl!)
                  : null,
              child: account.avatarUrl == null
                  ? const Icon(Icons.person, size: 14)
                  : null,
            ),
            const SizedBox(width: 8),
            const Text('Connected'),
          ],
        ),
      ),
    );
  }
}
