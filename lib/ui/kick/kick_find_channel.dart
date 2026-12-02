import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Asks for a channel name; null if the viewer cancelled.
Future<String?> showKickFindChannelDialog(BuildContext context) =>
    showDialog<String>(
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
