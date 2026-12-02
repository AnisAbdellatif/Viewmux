import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Shows [token] only after a warning has been accepted.
Future<void> showKickSessionTokenDialog(BuildContext context, String token) {
  return showDialog<void>(
    context: context,
    builder: (context) => _KickSessionTokenDialog(token: token),
  );
}

/// Two steps in one dialog: the warning, then the token. The token is not in
/// the widget tree until the viewer has pressed "Show token", so it cannot be
/// glimpsed over a shoulder or caught by a screen share before that.
class _KickSessionTokenDialog extends StatefulWidget {
  const _KickSessionTokenDialog({required this.token});

  final String token;

  @override
  State<_KickSessionTokenDialog> createState() =>
      _KickSessionTokenDialogState();
}

class _KickSessionTokenDialogState extends State<_KickSessionTokenDialog> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(_revealed ? 'Your Kick session token' : 'Before you look'),
      content: SizedBox(
        width: 460,
        child: _revealed
            ? SelectableText(
                widget.token,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                ),
              )
            : Text(
                'This token is your Kick login. Anyone who has it can act as '
                'you on Kick — read your account, follow channels, chat — '
                'without a password, and Kick will not ask them for one.\n\n'
                'Never paste it into a website, chat or screenshot, and make '
                'sure nobody can see this screen or your recording. If it '
                'leaks, log out of Kick everywhere to invalidate it.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_revealed ? 'Close' : 'Cancel'),
        ),
        if (_revealed)
          FilledButton.icon(
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: widget.token)),
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copy'),
          )
        else
          FilledButton(
            onPressed: () => setState(() => _revealed = true),
            child: const Text('Show token'),
          ),
      ],
    );
  }
}
