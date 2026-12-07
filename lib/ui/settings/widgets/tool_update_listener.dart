import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../config/preferences.dart';
import '../controllers/librewolf_update_controller.dart';
import '../controllers/tool_update_state.dart';
import '../controllers/yt_dlp_update_controller.dart';
import 'settings_layout.dart';

/// Reports what the update checks of yt-dlp and LibreWolf found, and asks
/// once whether to download yt-dlp when there is none. Sits in
/// [MaterialApp.builder] like `KickRewardsListener`, so it only uses the
/// [ScaffoldMessenger] above it, and reaches the navigator (for the dialog,
/// which the builder's own context is above) through [navigatorKey]. Listening
/// is what starts the checks.
class ToolUpdateListener extends ConsumerWidget {
  const ToolUpdateListener({
    required this.navigatorKey,
    required this.child,
    super.key,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(ytDlpUpdateProvider, (prev, next) {
      if (prev?.phase == next.phase) return;
      if (next.phase == ToolUpdatePhase.available && next.installed == null) {
        _offerFirstDownload(ref);
        return;
      }
      _report(
        context,
        ref,
        prev,
        next,
        name: 'yt-dlp',
        stale: 'An old one can stop YouTube from playing.',
        install: ref.read(ytDlpUpdateProvider.notifier).install,
        watch: ytDlpUpdateProvider,
      );
    });
    ref.listen(libreWolfUpdateProvider, (prev, next) {
      if (prev?.phase == next.phase) return;
      _report(
        context,
        ref,
        prev,
        next,
        name: 'LibreWolf',
        stale: 'Updates carry browser security fixes.',
        install: ref.read(libreWolfUpdateProvider.notifier).install,
        watch: libreWolfUpdateProvider,
      );
    });
    return child;
  }

  /// yt-dlp is missing altogether: explain and ask, once. A refusal is
  /// remembered so it is not asked again at every launch; Settings still
  /// offers the download.
  Future<void> _offerFirstDownload(WidgetRef ref) async {
    final store = ref.read(sharedPreferencesProvider);
    if (store.getBool(PreferenceKeys.ytDlpDeclined) ?? false) return;
    final context = navigatorKey.currentContext;
    if (context == null) return;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Download yt-dlp?'),
        content: const Text(
          'YouTube links need yt-dlp, a free open-source tool that looks up '
          'a video\'s streams so Viewmux can play them. It is not installed '
          'on this computer.\n\n'
          'Viewmux can download it from its official GitHub release into its '
          'own app data folder and keep it up to date. Nothing is installed '
          'system-wide. Kick works without it, and you can download it later '
          'from Settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Download'),
          ),
        ],
      ),
    );
    if (accepted ?? false) {
      await ref.read(ytDlpUpdateProvider.notifier).install();
    } else {
      await store.setBool(PreferenceKeys.ytDlpDeclined, true);
    }
  }

  void _report(
    BuildContext context,
    WidgetRef ref,
    ToolUpdateState? prev,
    ToolUpdateState next, {
    required String name,
    required String stale,
    required Future<void> Function() install,
    required ProviderListenable<ToolUpdateState> watch,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    void say(
      String text, {
      Widget? content,
      SnackBarAction? action,
      Duration? duration,
    }) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            width: 460,
            duration: duration ?? const Duration(seconds: 6),
            // Flutter 3.38+ persists snackbars with an action by default,
            // ignoring duration unless persist: false is passed.
            persist: false,
            content: content ?? Text(text),
            action: action,
          ),
        );
    }

    switch (next.phase) {
      case ToolUpdatePhase.available:
        // The periodic check lands here every time, and a release already
        // announced is not news again.
        if (prev?.latest == next.latest) return;
        final installed = next.installed;
        say(
          installed == null
              ? '$name ${next.latest} is available. $stale'
              : '$name ${next.latest} is available (you have $installed). '
                    '$stale',
          duration: const Duration(seconds: 30),
          action: SnackBarAction(
            label: 'Update',
            // After this returns the action hides its own snackbar, which
            // would take the progress one down with it if install() showed
            // it synchronously.
            onPressed: () => Future.microtask(install),
          ),
        );
      case ToolUpdatePhase.installing:
        // Stays up until the result replaces it.
        say(
          '',
          content: _InstallProgress(name: name, provider: watch),
          duration: const Duration(minutes: 10),
        );
      case ToolUpdatePhase.upToDate
          when prev?.phase == ToolUpdatePhase.installing:
        say('$name updated to ${next.installed}.');
      case ToolUpdatePhase.failed
          when prev?.phase == ToolUpdatePhase.installing:
        say('$name update failed: ${next.error}');
      default:
    }
  }
}

/// The Settings side of one tool's controller: current version, a manual
/// check, and the update button.
class ToolUpdateRow extends ConsumerWidget {
  const ToolUpdateRow({
    required this.name,
    required this.provider,
    required this.onCheck,
    required this.onInstall,
    this.source = 'GitHub',
    super.key,
  });

  final String name;
  final ProviderListenable<ToolUpdateState> provider;
  final VoidCallback onCheck;
  final VoidCallback onInstall;

  /// Where the release feed lives, for the "Checking …" line.
  final String source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(provider);
    final theme = Theme.of(context);
    final busy =
        state.phase == ToolUpdatePhase.checking ||
        state.phase == ToolUpdatePhase.installing;

    final status = switch (state.phase) {
      ToolUpdatePhase.idle => 'Not checked yet',
      ToolUpdatePhase.checking => 'Checking $source…',
      ToolUpdatePhase.upToDate => 'Up to date (${state.installed})',
      ToolUpdatePhase.available =>
        state.installed == null
            ? 'Version unknown, ${state.latest} is available'
            : '${state.installed}, ${state.latest} is available',
      ToolUpdatePhase.installing => _downloading(name, state),
      ToolUpdatePhase.failed => state.error ?? 'The check failed',
    };

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: SettingsRow(
                label: 'Version',
                value: status,
                tone: state.phase == ToolUpdatePhase.failed
                    ? theme.colorScheme.error
                    : null,
              ),
            ),
            if (state.phase == ToolUpdatePhase.available ||
                (state.phase == ToolUpdatePhase.failed && state.latest != null))
              FilledButton(onPressed: onInstall, child: const Text('Update'))
            else
              TextButton(
                onPressed: busy ? null : onCheck,
                child: const Text('Check now'),
              ),
          ],
        ),
        if (state.phase == ToolUpdatePhase.installing)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: LinearProgressIndicator(value: state.progress),
          ),
      ],
    );
  }
}

String _downloading(String name, ToolUpdateState state) =>
    'Downloading $name ${state.latest}'
    '${state.progress == null ? '…' : ' ${(state.progress! * 100).round()}%'}';

/// The snackbar body while downloading. Its own consumer, because a snackbar's
/// content is built once and would not follow the state otherwise.
class _InstallProgress extends ConsumerWidget {
  const _InstallProgress({required this.name, required this.provider});

  final String name;
  final ProviderListenable<ToolUpdateState> provider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(provider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_downloading(name, state)),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: state.progress),
      ],
    );
  }
}
