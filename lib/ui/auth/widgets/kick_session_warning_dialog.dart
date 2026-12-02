import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';

/// Shows the [KickSessionWarningDialog].
Future<void> showKickSessionWarningDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const KickSessionWarningDialog(),
  );
}

/// A modal dialog that explains the risks and storage mechanics of using a
/// Kick private session token, and provides browser import or manual token entry.
class KickSessionWarningDialog extends ConsumerStatefulWidget {
  const KickSessionWarningDialog({super.key});

  @override
  ConsumerState<KickSessionWarningDialog> createState() =>
      _KickSessionWarningDialogState();
}

class _KickSessionWarningDialogState
    extends ConsumerState<KickSessionWarningDialog> {
  final _tokenController = TextEditingController();
  bool _waitingForBrowser = false;
  bool _showManualInput = false;
  bool _loading = false;
  String? _errorMessage;

  /// Set while the browser is being downloaded: what is happening, and how far
  /// along the download is (null while there is nothing to measure).
  String? _setupStatus;
  double? _setupProgress;

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _launchBrowser() async {
    setState(() {
      _errorMessage = null;
    });
    try {
      final browser = ref.read(managedBrowserServiceProvider);
      if (!browser.isInstalled && browser.canInstall) {
        setState(() => _setupStatus = 'Preparing…');
        await browser.install(
          onStatus: (status) {
            if (mounted) setState(() => _setupStatus = status);
          },
          onProgress: (progress) {
            if (mounted) setState(() => _setupProgress = progress);
          },
        );
      }
      await ref.read(kickSessionServiceProvider).openKickSignIn();
      if (mounted) {
        setState(() {
          _waitingForBrowser = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _setupStatus = null;
          _setupProgress = null;
        });
      }
    }
  }

  Future<void> _importFromBrowser() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      await ref.read(kickAuthProvider.notifier).connectWithBrowser();
      // Best effort: the token is already stored, so a browser that will not
      // close must not turn a successful import into an error.
      unawaited(
        ref
            .read(kickSessionServiceProvider)
            .closeKickSignIn()
            .catchError((_) {}),
      );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Kick account connected and followed channels synced.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  Future<void> _connectWithToken() async {
    final token = _tokenController.text.trim();
    if (token.isEmpty) return;

    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      await ref.read(kickAuthProvider.notifier).connectWithToken(token);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Kick account connected and followed channels synced.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.security_rounded, color: Colors.amber, size: 24),
          SizedBox(width: 10),
          Text('Connect Kick Account'),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Prominent Warning Box
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.shade700),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'A session token grants access to your Kick account as a signed-in viewer. '
                      'Because Kick does not provide a public OAuth follows API, Viewmux extracts your '
                      'session token from the integrated browser.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "Your token is stored encrypted in your operating system's keychain "
                      '(SecureStorageService) and is never shared or logged.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "Using private session cookies is unofficial and may violate Kick's Terms of Service. "
                      'Kick may invalidate the session at any time.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.amber.shade200,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_errorMessage != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: theme.colorScheme.error),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: theme.colorScheme.error,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(
                            color: theme.colorScheme.onErrorContainer,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (_waitingForBrowser)
                        TextButton(
                          onPressed: _loading ? null : _importFromBrowser,
                          child: const Text('Retry'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Stepped flow: Launch browser or Import view
              if (_setupStatus != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Setting up the integrated browser (first time only)',
                        style: theme.textTheme.labelLarge,
                      ),
                      const SizedBox(height: 10),
                      // Null progress is an indeterminate bar: the lookup,
                      // checksum and unpacking steps have nothing to measure.
                      LinearProgressIndicator(value: _setupProgress),
                      const SizedBox(height: 8),
                      Text(
                        _setupProgress == null
                            ? _setupStatus!
                            : '$_setupStatus ${(_setupProgress! * 100).round()}%',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'LibreWolf is about 100–200 MB. It is saved in your '
                        'app data only, and your own browsers are not touched.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ] else if (!_waitingForBrowser) ...[
                FilledButton.icon(
                  onPressed: _loading ? null : _launchBrowser,
                  icon: const Icon(Icons.open_in_browser),
                  label: const Text('Launch Integrated Browser'),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'A browser window has opened. Log in to your Kick account on kick.com.',
                        style: TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        "Once logged in, click 'Import Session Token'.",
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: _loading ? null : _importFromBrowser,
                            icon: _loading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.download_rounded),
                            label: const Text('Import Session Token'),
                          ),
                          TextButton(
                            onPressed: _loading ? null : _launchBrowser,
                            child: const Text('Relaunch'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // Secondary manual token entry action
              if (!_showManualInput)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _showManualInput = true),
                    child: const Text('Or paste token manually'),
                  ),
                )
              else ...[
                const Divider(),
                const SizedBox(height: 8),
                const Text(
                  'Or paste token manually',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _tokenController,
                  decoration: const InputDecoration(
                    labelText: 'session_token',
                    hintText: 'Enter raw session_token value',
                    border: OutlineInputBorder(),
                  ),
                  obscureText: true,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonal(
                    onPressed: _loading ? null : _connectWithToken,
                    child: _loading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Connect with Token'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
