import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Shows [token] only after a warning has been accepted.
///
/// Also used for the YouTube session cookies, which are the same kind of
/// secret: [title], [warning] and [reveal] say what this one is.
Future<void> showKickSessionTokenDialog(
  BuildContext context,
  String token, {
  String title = 'Your Kick session token',
  String warning =
      'This token is your Kick login. Anyone who has it can act as '
      'you on Kick — read your account, follow channels, chat — '
      'without a password, and Kick will not ask them for one.\n\n'
      'Never paste it into a website, chat or screenshot, and make '
      'sure nobody can see this screen or your recording. If it '
      'leaks, log out of Kick everywhere to invalidate it.',
  String reveal = 'Show token',
  Widget? summary,
  VoidCallback? onExport,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _KickSessionTokenDialog(
      token: token,
      title: title,
      warning: warning,
      reveal: reveal,
      summary: summary,
      onExport: onExport,
    ),
  );
}

/// Two steps in one dialog: the warning, then the token. The token is not in
/// the widget tree until the viewer has pressed "Show token", so it cannot be
/// glimpsed over a shoulder or caught by a screen share before that.
class _KickSessionTokenDialog extends StatefulWidget {
  const _KickSessionTokenDialog({
    required this.token,
    required this.title,
    required this.warning,
    required this.reveal,
    this.summary,
    this.onExport,
  });

  final String token;
  final String title;
  final String warning;
  final String reveal;

  /// A readable account of what [token] holds. When given, the raw text moves
  /// behind a tile: it is for copying, not for reading.
  final Widget? summary;

  /// Writes [token] to a file; the button shows only once it is revealed.
  final VoidCallback? onExport;

  @override
  State<_KickSessionTokenDialog> createState() =>
      _KickSessionTokenDialogState();
}

class _KickSessionTokenDialogState extends State<_KickSessionTokenDialog> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final raw = SelectableText(
      widget.token,
      style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
    );
    return AlertDialog(
      title: Text(_revealed ? widget.title : 'Before you look'),
      content: SizedBox(
        width: 460,
        child: _revealed
            ? SingleChildScrollView(
                child: switch (widget.summary) {
                  final summary? => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      summary,
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Raw text'),
                        children: [raw],
                      ),
                    ],
                  ),
                  null => raw,
                },
              )
            : Text(
                widget.warning,
                style: TextStyle(color: theme.colorScheme.error),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_revealed ? 'Close' : 'Cancel'),
        ),
        if (_revealed && widget.onExport != null)
          OutlinedButton.icon(
            onPressed: widget.onExport,
            icon: const Icon(Icons.download, size: 18),
            label: const Text('Export'),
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
            child: Text(widget.reveal),
          ),
      ],
    );
  }
}
