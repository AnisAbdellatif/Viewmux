import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

import '../../ui/chat/widgets/channel_points.dart';
import '../../ui/chat/widgets/chat_composer.dart';
import '../../ui/kick/kick_theme.dart';
import '../../ui/kick/rewards/kick_rewards_widgets.dart';
import '../data/web_account_api.dart';
import '../providers.dart';
import 'account_providers.dart';

/// "Sign in" when signed out, else the avatar with a sign-out menu. A failing
/// server just shows "Sign in": the account is optional.
class AccountButton extends ConsumerWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider).value?.account;
    if (account == null) {
      return TextButton(
        onPressed: () => showSignInDialog(context),
        child: const Text('Sign in'),
      );
    }
    return PopupMenuButton<String>(
      tooltip: account.username,
      onSelected: (v) {
        if (v == 'out') ref.read(accountProvider.notifier).signOut();
        if (v == 'token') showSignInDialog(context);
        if (v == 'rewards') showKickRewardsDialog(context);
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: Text(
            '${account.username} · '
            '${account.kind == AccountKind.token ? 'session token' : 'Kick sign-in'}',
          ),
        ),
        if (account.kind == AccountKind.oauth)
          const PopupMenuItem(
            value: 'token',
            child: Text('Add a session token for followed channels'),
          ),
        if (account.kind == AccountKind.token)
          const PopupMenuItem(
            value: 'rewards',
            child: Text('Daily Rewards'),
          ),
        const PopupMenuItem(value: 'out', child: Text('Sign out')),
      ],
      child: CircleAvatar(
        radius: 16,
        backgroundColor: kickSurface,
        foregroundImage: account.avatarUrl == null
            ? null
            : NetworkImage(account.avatarUrl!),
        child: Text(account.username.characters.first.toUpperCase()),
      ),
    );
  }
}

Future<void> showSignInDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _SignInDialog());

class _SignInDialog extends ConsumerStatefulWidget {
  const _SignInDialog();

  @override
  ConsumerState<_SignInDialog> createState() => _SignInDialogState();
}

class _SignInDialogState extends ConsumerState<_SignInDialog> {
  final _token = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(accountProvider.notifier).signInWithToken(_token.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final oauth = ref.watch(accountProvider).value?.oauthAvailable ?? false;
    final api = ref.read(webAccountApiProvider);
    return AlertDialog(
      title: const Text('Sign in'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'With Kick',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                'Approve Viewmux on Kick. You can chat. Kick does not let an '
                'app like this read the channels you follow.',
                style: TextStyle(color: kickMuted),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: oauth
                    ? () => web.window.location.href = api.oauthLoginUrl(
                        web.window.location.pathname,
                      )
                    : null,
                child: Text(
                  oauth ? 'Sign in with Kick' : 'Not set up on this server',
                ),
              ),
              const Divider(height: 32),
              const Text(
                'With a session token',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                'Everything: chat, and your followed channels on the home '
                'page. The token is the `session_token` cookie from kick.com '
                '(browser dev tools, Application, Cookies).',
                style: TextStyle(color: kickMuted),
              ),
              const SizedBox(height: 8),
              const Text(
                'It is a full-account credential. Viewmux\'s server keeps it '
                'in memory only, until you sign out or it restarts. Paste it '
                'only if you trust whoever runs this server.',
                style: TextStyle(color: Color(0xffffb74d)),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _token,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'session_token',
                  errorText: _error,
                ),
                onSubmitted: (_) => _busy ? null : _submit(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: const Text('Use token'),
        ),
      ],
    );
  }
}

/// The box under the chat frame. Signed out it is an invitation; signed in a
/// message goes through the server to Kick, and Kick's own refusal (slow mode,
/// banned, followers-only) is shown as it comes.
class ChatInput extends ConsumerWidget {
  const ChatInput({required this.channel, super.key});
  final String channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(accountProvider).value?.signedIn ?? false;
    if (!signedIn) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: OutlinedButton(
          onPressed: () => showSignInDialog(context),
          child: const Text('Sign in to chat'),
        ),
      );
    }
    return ChatComposer(
      signedIn: true,
      accessory: ChannelPointsPill(channel: channel),
      emotes: kickEmotesProvider(channel),
      onSend: (text) async {
        try {
          await ref.read(webAccountApiProvider).sendChat(channel, text);
          return null;
        } catch (e) {
          return '$e';
        }
      },
    );
  }
}
