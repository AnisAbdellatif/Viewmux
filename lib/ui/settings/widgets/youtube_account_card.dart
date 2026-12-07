import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/providers.dart';
import '../../../data/services/youtube_session_service.dart';
import '../../auth/controllers/youtube_account_controller.dart';
import '../../auth/widgets/kick_session_token_dialog.dart';
import '../controllers/managed_browser_controller.dart';
import 'settings_layout.dart';

/// How Viewmux is signed in to YouTube, laid out like the Kick account card.
///
/// There is no Google account to connect: the session is a cookie jar that
/// yt-dlp reads, captured from a LibreWolf profile (or an imported cookies.txt)
/// and kept in the OS keychain. It unlocks the personalised pages and
/// member-only formats; playing, searching and comments work without it.
class YoutubeAccountCard extends ConsumerStatefulWidget {
  const YoutubeAccountCard({super.key});

  @override
  ConsumerState<YoutubeAccountCard> createState() => _YoutubeAccountCardState();
}

class _YoutubeAccountCardState extends ConsumerState<YoutubeAccountCard> {
  /// The sign-in window is open and the next step is the viewer's: close it,
  /// then press the button that reads the session. View-local on purpose.
  bool _waiting = false;

  YoutubeAccountController get _account =>
      ref.read(youtubeAccountProvider.notifier);

  Future<void> _connect() async {
    final browser = ref.read(managedBrowserProvider.notifier);
    if (!ref.read(managedBrowserProvider).installed) {
      await browser.install();
      if (ref.read(managedBrowserProvider).error != null) return;
    }
    await browser.signIn();
    if (mounted && ref.read(managedBrowserProvider).error == null) {
      setState(() => _waiting = true);
    }
  }

  Future<void> _read() async {
    await _account.connectFromBrowser();
    if (mounted && ref.read(youtubeAccountProvider).value?.error == null) {
      setState(() => _waiting = false);
    }
  }

  Future<void> _showCookies() async {
    final jar = await ref.read(youtubeSessionServiceProvider).read();
    if (jar == null || !mounted) return;
    await showKickSessionTokenDialog(
      context,
      jar,
      title: 'Your YouTube session cookies',
      reveal: 'Show cookies',
      onExport: _exportJar,
      summary: _CookieSummaryView(YoutubeSessionService.summarize(jar)),
      warning:
          'These cookies are your YouTube login. Anyone who has them can '
          'act as you on YouTube and Google — read your account, '
          'subscriptions and history — without a password, and they may '
          'work even with two-step verification on.\n\n'
          'Never paste them into a website, chat or screenshot, and make '
          'sure nobody can see this screen or your recording. If they '
          'leak, sign out of Google everywhere to invalidate them.',
    );
  }

  Future<void> _exportJar() async {
    final jar = await ref.read(youtubeSessionServiceProvider).read();
    if (jar == null || !mounted) return;
    final home =
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '';
    final controller = TextEditingController(text: '$home/viewmux-cookies.txt');
    final path = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export cookies.txt'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              helperText:
                  'Written in Netscape format, readable only by you. It is '
                  'your YouTube login: delete it when you are done.',
              helperMaxLines: 3,
            ),
            onSubmitted: (value) => Navigator.of(context).pop(value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Export'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (path == null || path.trim().isEmpty || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = File(path.trim());
      // Created empty and locked down first, so the secret is never briefly
      // world-readable.
      await file.writeAsString('');
      if (!Platform.isWindows) await Process.run('chmod', ['600', file.path]);
      await file.writeAsString(jar);
      messenger.showSnackBar(
        SnackBar(content: Text('Exported to ${file.path}')),
      );
    } on FileSystemException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not export: ${e.message}')),
      );
    }
  }

  Future<void> _importFile() async {
    final controller = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import cookies.txt'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: '/path/to/cookies.txt',
              helperText:
                  'A Netscape-format export from a browser you are signed '
                  'in to YouTube with.',
              helperMaxLines: 2,
            ),
            onSubmitted: (value) => Navigator.of(context).pop(value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (path != null && path.trim().isNotEmpty) {
      await _account.connectFromFile(path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(youtubeAccountProvider);
    final browser = ref.watch(managedBrowserProvider);
    final theme = Theme.of(context);

    return SettingsSection(
      title: 'YouTube Account',
      children: [
        switch (account) {
          AsyncLoading() => const SettingsRow(
            label: 'Status',
            value: 'Checking YouTube session…',
          ),
          AsyncError(:final error) => SettingsRow(
            label: 'Error',
            value: '$error',
            tone: theme.colorScheme.error,
          ),
          AsyncData(value: final state) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingsRow(
                label: 'Status',
                value: switch (state) {
                  YoutubeAccount(busy: true) => 'Reading your YouTube session…',
                  YoutubeAccount(signedIn: true) => 'Connected',
                  _ => 'Not connected',
                },
              ),
              if (state.signedIn)
                const SettingsRow(
                  label: 'Session',
                  value: 'Private session active (OS keychain)',
                ),
              if (state.error ?? browser.error case final message?)
                SettingsRow(
                  label: 'Error',
                  value: message,
                  tone: theme.colorScheme.error,
                ),
              if (_waiting && !state.busy)
                const SettingsRow(
                  label: 'Next',
                  value:
                      'Sign in to YouTube in the window that opened, close '
                      'it, then press “I’ve signed in”.',
                ),
              const SizedBox(height: 8),
              if (browser.busy)
                Row(
                  children: [
                    SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        value: browser.progress,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      browser.progress == null
                          ? 'Unpacking…'
                          : 'Downloading LibreWolf '
                                '${(browser.progress! * 100).round()}%',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                )
              else if (state.busy)
                const SizedBox.shrink()
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_waiting) ...[
                      FilledButton.icon(
                        onPressed: _read,
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('I’ve signed in'),
                      ),
                      OutlinedButton(
                        onPressed: () => setState(() => _waiting = false),
                        child: const Text('Cancel'),
                      ),
                    ] else ...[
                      if (browser.canInstall || browser.installed)
                        if (state.signedIn)
                          OutlinedButton.icon(
                            onPressed: _connect,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('Sign in again'),
                          )
                        else
                          FilledButton.icon(
                            onPressed: _connect,
                            icon: const Icon(Icons.login, size: 18),
                            label: const Text('Connect'),
                          ),
                      OutlinedButton.icon(
                        onPressed: _importFile,
                        icon: const Icon(Icons.upload_file, size: 18),
                        label: const Text('Import cookies.txt'),
                      ),
                      if (state.signedIn)
                        OutlinedButton.icon(
                          onPressed: _showCookies,
                          icon: const Icon(Icons.key, size: 18),
                          label: const Text('Show cookies'),
                        ),
                      if (state.signedIn)
                        OutlinedButton.icon(
                          onPressed: _account.disconnect,
                          icon: const Icon(Icons.logout, size: 18),
                          label: const Text('Disconnect'),
                        ),
                      if (browser.installed)
                        TextButton.icon(
                          onPressed: ref
                              .read(managedBrowserProvider.notifier)
                              .remove,
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('Remove browser'),
                        ),
                    ],
                  ],
                ),
            ],
          ),
        },
      ],
    );
  }
}

/// What the jar holds, one line per cookie and no values.
class _CookieSummaryView extends StatelessWidget {
  const _CookieSummaryView(this.cookies);

  final List<CookieSummary> cookies;

  static String _date(DateTime d) => d.toIso8601String().substring(0, 10);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mono = theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace');
    final login = cookies.where((c) => c.login).length;
    final dated = cookies.map((c) => c.expires).nonNulls;
    final soonest = dated.isEmpty
        ? null
        : dated.reduce((a, b) => a.isBefore(b) ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${cookies.length} cookies · '
          '${login == 0 ? 'no login cookie, this will not sign in' : '$login login'}'
          '${soonest == null ? '' : ' · first expires ${_date(soonest)}'}',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        for (final c in cookies)
          Text(
            '${c.login ? '● ' : '  '}${c.name}  ${c.host}  '
            '${c.expires == null ? 'session' : _date(c.expires!)}',
            style: c.login ? mono?.copyWith(fontWeight: FontWeight.bold) : mono,
          ),
      ],
    );
  }
}
