import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../controllers/yt_dlp_update_controller.dart';
import 'settings_layout.dart';

/// Asks once per launch when a newer yt-dlp exists, and reports how an update
/// went. Sits in [MaterialApp.builder] like `KickRewardsListener`, so it only
/// uses the [ScaffoldMessenger] above it; listening is what starts the check.
class YtDlpUpdateListener extends ConsumerWidget {
  const YtDlpUpdateListener({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(ytDlpUpdateProvider, (prev, next) {
      if (prev?.phase == next.phase) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      void say(String text, {SnackBarAction? action, Duration? duration}) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              width: 460,
              duration: duration ?? const Duration(seconds: 6),
              content: Text(text),
              action: action,
            ),
          );
      }

      switch (next.phase) {
        case YtDlpUpdatePhase.available:
          final installed = next.installed;
          say(
            installed == null
                ? 'yt-dlp is missing, and YouTube needs it. Download ${next.latest}?'
                : 'yt-dlp ${next.latest} is available (you have $installed). '
                      'An old one can stop YouTube from playing.',
            duration: const Duration(seconds: 30),
            action: SnackBarAction(
              label: 'Update',
              onPressed: ref.read(ytDlpUpdateProvider.notifier).install,
            ),
          );
        case YtDlpUpdatePhase.upToDate
            when prev?.phase == YtDlpUpdatePhase.installing:
          say('yt-dlp updated to ${next.installed}.');
        case YtDlpUpdatePhase.failed
            when prev?.phase == YtDlpUpdatePhase.installing:
          say('yt-dlp update failed: ${next.error}');
        default:
      }
    });
    return child;
  }
}

/// The Settings side of the same controller: current version, a manual check,
/// and the update button.
class YtDlpUpdateRow extends ConsumerWidget {
  const YtDlpUpdateRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(ytDlpUpdateProvider);
    final controller = ref.read(ytDlpUpdateProvider.notifier);
    final theme = Theme.of(context);
    final busy =
        state.phase == YtDlpUpdatePhase.checking ||
        state.phase == YtDlpUpdatePhase.installing;

    final status = switch (state.phase) {
      YtDlpUpdatePhase.idle => 'Not checked yet',
      YtDlpUpdatePhase.checking => 'Checking GitHub…',
      YtDlpUpdatePhase.upToDate => 'Up to date (${state.installed})',
      YtDlpUpdatePhase.available =>
        state.installed == null
            ? 'Not installed, ${state.latest} is available'
            : '${state.installed}, ${state.latest} is available',
      YtDlpUpdatePhase.installing =>
        'Downloading ${state.latest}'
            '${state.progress == null ? '…' : ' ${(state.progress! * 100).round()}%'}',
      YtDlpUpdatePhase.failed => state.error ?? 'The check failed',
    };

    return Row(
      children: [
        Expanded(
          child: SettingsRow(
            label: 'Version',
            value: status,
            tone: state.phase == YtDlpUpdatePhase.failed
                ? theme.colorScheme.error
                : null,
          ),
        ),
        if (state.phase == YtDlpUpdatePhase.available ||
            (state.phase == YtDlpUpdatePhase.failed && state.latest != null))
          FilledButton(
            onPressed: controller.install,
            child: const Text('Update'),
          )
        else
          TextButton(
            onPressed: busy ? null : controller.check,
            child: const Text('Check now'),
          ),
      ],
    );
  }
}
