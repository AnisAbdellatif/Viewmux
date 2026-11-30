import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../account/account_widgets.dart';

const kickPage = Color(0xff090b0f);
const kickSurface = Color(0xff181b1f);
const kickLine = Color(0xff24272c);
const kickGreen = Color(0xff53fc18);
const kickMuted = Color(0xffa9adb5);

String compactCount(int n) => switch (n) {
  >= 1000000 => '${(n / 1000000).toStringAsFixed(1)}M',
  >= 1000 => '${(n / 1000).toStringAsFixed(1)}K',
  _ => '$n',
}.replaceFirst('.0', '');

/// Wordmark (to the home page) and the one input the site has: a channel name.
class KickHeader extends StatelessWidget {
  const KickHeader({super.key});

  Future<void> _find(BuildContext context) async {
    final slug = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open Kick channel'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Channel name'),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9_-]')),
          ],
          onSubmitted: (s) {
            if (s.isNotEmpty) Navigator.pop(ctx, s);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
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
