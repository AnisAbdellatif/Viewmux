import 'package:material_ui/material_ui.dart';

import '../../ui/kick/kick_theme.dart';
import '../open_external.dart';

/// What stands in for the channel or video page on a fatal error.
class KickUnavailable extends StatelessWidget {
  const KickUnavailable({
    required this.message,
    required this.onRetry,
    super.key,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.tv_off_outlined, size: 40, color: kickMuted),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            children: [
              OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
              FilledButton(
                onPressed: () => Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/',
                  (_) => false,
                ),
                child: const Text('Back to home'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

Widget openOnKickButton(Uri url) => FilledButton.icon(
  style: FilledButton.styleFrom(
    backgroundColor: kickGreen,
    foregroundColor: Colors.black,
    minimumSize: const Size(0, 48),
  ),
  onPressed: () => openExternal(url),
  icon: const Icon(Icons.open_in_new),
  label: const Text('Open on Kick'),
);
