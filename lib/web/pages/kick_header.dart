import 'package:flutter/material.dart';

import '../../ui/kick/kick_find_channel.dart';
import '../../ui/kick/kick_theme.dart';
import '../account/account_widgets.dart';

/// Wordmark (to the home page) and the one input the site has: a channel name.
class KickHeader extends StatelessWidget {
  const KickHeader({super.key});

  Future<void> _find(BuildContext context) async {
    final slug = await showKickFindChannelDialog(context);
    if (context.mounted && slug != null) {
      await Navigator.pushNamed(context, '/$slug');
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    height: 60,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: kickLine)),
    ),
    child: Row(
      children: [
        InkWell(
          onTap: () =>
              Navigator.pushNamedAndRemoveUntil(context, '/', (_) => false),
          child: Text(
            MediaQuery.sizeOf(context).width < 768 ? 'K' : 'KICK',
            semanticsLabel: 'Kick, home',
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 30,
              letterSpacing: -2,
              color: kickGreen,
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.search, size: 18),
                label: const Text('Find channel'),
                onPressed: () => _find(context),
              ),
            ),
          ),
        ),
        const AccountButton(),
      ],
    ),
  );
}
