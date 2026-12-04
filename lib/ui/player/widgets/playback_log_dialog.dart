import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/providers.dart';
import '../../../data/repositories/playback_log.dart';

class AppLogsView extends ConsumerWidget {
  const AppLogsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: _LogContent(log: ref.watch(playbackLogProvider)),
  );
}

Future<void> showPlaybackLog(BuildContext context, PlaybackLog log) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        content: SizedBox(width: 660, child: _LogContent(log: log)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );

class _LogContent extends StatelessWidget {
  const _LogContent({required this.log});

  final PlaybackLog log;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: log,
    builder: (context, _) {
      final text = log.text;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('App logs', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text(
            'The last 200 app and playback events, kept on this device. '
            'New entries use local time. Older UTC timestamps end in Z.',
          ),
          if (log.storageFailed)
            const Text('Could not save the log to this device.'),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: text.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: text));
                        if (!context.mounted) return;
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          const SnackBar(content: Text('Diagnostics copied')),
                        );
                      },
                child: const Text('Copy diagnostics'),
              ),
              TextButton(
                onPressed: text.isEmpty && !log.storageFailed
                    ? null
                    : () async => log.clear(),
                child: const Text('Clear log'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (text.isEmpty)
            const Text('No events recorded yet.')
          else
            SelectableText(text, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
    },
  );
}
