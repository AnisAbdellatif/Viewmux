import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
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
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text('Connected'),
      ),
    );
  }
}
