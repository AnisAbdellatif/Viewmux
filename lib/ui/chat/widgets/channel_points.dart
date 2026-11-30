import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/channel_reward.dart';
import '../controllers/channel_points_controller.dart';

/// Compact count for the pill: 950, 1.2K, 12K, 3.4M.
String compactPoints(int n) {
  if (n < 1000) return '$n';
  final double value;
  final String unit;
  if (n < 1000000) {
    value = n / 1000;
    unit = 'K';
  } else {
    value = n / 1000000;
    unit = 'M';
  }
  final String formatted;
  if (value < 10) {
    final s = value.toStringAsFixed(1);
    formatted = s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  } else {
    formatted = value.toStringAsFixed(0);
  }
  return '$formatted$unit';
}

String _grouped(int n) {
  if (n < 0) return '-${_grouped(-n)}';
  final s = n.toString();
  final buffer = StringBuffer();
  final len = s.length;
  for (var i = 0; i < len; i++) {
    if (i > 0 && (len - i) % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(s[i]);
  }
  return buffer.toString();
}

Color _parseColor(String? hex) {
  const fallback = Color(0xFF53FC18);
  if (hex == null || !hex.startsWith('#') || hex.length != 7) return fallback;
  try {
    final value = int.parse(hex.substring(1), radix: 16);
    return Color(0xFF000000 | value);
  } on FormatException {
    return fallback;
  }
}

/// The viewer's balance on [channel], beside the chat input. Draws nothing
/// while signed out; opens [ChannelRewardsSheet] on tap.
class ChannelPointsPill extends ConsumerWidget {
  const ChannelPointsPill({required this.channel, super.key});

  final String channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(channelPointsSourceProvider) == null) {
      return const SizedBox.shrink();
    }
    final points = ref.watch(channelPointsProvider(channel));
    return switch (points) {
      AsyncData(value: null) => const SizedBox.shrink(),
      AsyncValue(:final value?) => Tooltip(
        message: '$value channel points',
        child: Material(
          color: const Color(0xFF1B1F26),
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () {
              ref.read(channelPointsProvider(channel).notifier).refresh();
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                backgroundColor: const Color(0xFF12151B),
                constraints: const BoxConstraints(maxWidth: 480),
                builder: (_) => ChannelRewardsSheet(channel: channel),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.toll, size: 18, color: Color(0xFF53FC18)),
                  const SizedBox(width: 6),
                  Text(
                    compactPoints(value),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      AsyncLoading() => const Material(
        color: Color(0xFF1B1F26),
        shape: StadiumBorder(),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.toll, size: 18, color: Color(0xFF53FC18)),
              SizedBox(width: 6),
              SizedBox.square(
                dimension: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
          ),
        ),
      ),
      _ => Tooltip(
        message: points.error is ChannelPointsException
            ? 'Channel points unavailable: ${points.error}. Tap to retry.'
            : 'Channel points unavailable. Tap to retry.',
        child: Material(
          color: const Color(0xFF1B1F26),
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => ref.invalidate(channelPointsProvider(channel)),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Icon(Icons.toll, size: 18, color: Color(0xFF53FC18)),
            ),
          ),
        ),
      ),
    };
  }
}

/// The channel's rewards, with what each costs and whether it can be
/// redeemed now.
class ChannelRewardsSheet extends ConsumerStatefulWidget {
  const ChannelRewardsSheet({required this.channel, super.key});

  final String channel;

  @override
  ConsumerState<ChannelRewardsSheet> createState() =>
      _ChannelRewardsSheetState();
}

class _ChannelRewardsSheetState extends ConsumerState<ChannelRewardsSheet> {
  ChannelReward? _selectedReward;
  final _message = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _redeem(ChannelReward reward) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await ref
        .read(channelPointsProvider(widget.channel).notifier)
        .redeem(
          reward,
          message: _message.text,
        );
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      SnackBar(content: Text('Redeemed ${reward.title}')),
    );
  }

  Widget _buildRedeemPanel(BuildContext context, ChannelReward reward) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (reward.inputRequired) ...[
            TextField(
              controller: _message,
              maxLength: 500,
              autofocus: true,
              onSubmitted: (_) => _busy ? null : _redeem(reward),
              decoration: InputDecoration(
                hintText: reward.prompt ?? 'Your message',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
          ],
          FilledButton(
            onPressed: _busy ? null : () => _redeem(reward),
            child: _busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text('Redeem for ${_grouped(reward.cost)}'),
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                error,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final balance = ref.watch(channelPointsProvider(widget.channel)).value;
    final rewardsAsync = ref.watch(channelRewardsProvider(widget.channel));

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Text(
                      'Channel points',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      balance != null ? _grouped(balance) : '…',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: const Color(0xFFA9ADB5),
                      ),
                    ),
                  ],
                ),
              ),
              rewardsAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text("Could not load this channel's rewards."),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => ref.invalidate(
                          channelRewardsProvider(widget.channel),
                        ),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
                data: (rewards) {
                  if (rewards.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('This channel has no rewards.'),
                      ),
                    );
                  }
                  return Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: rewards.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final reward = rewards[index];
                        final isSelected = _selectedReward?.id == reward.id;
                        final disabled = reward.isPaused ||
                            (balance != null && reward.cost > balance);
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _RewardTile(
                              reward: reward,
                              balance: balance,
                              selected: isSelected,
                              disabled: disabled,
                              onTap: (disabled || _busy)
                                  ? null
                                  : () {
                                      setState(() {
                                        if (isSelected) {
                                          _selectedReward = null;
                                        } else {
                                          _selectedReward = reward;
                                          _message.clear();
                                          _error = null;
                                        }
                                      });
                                    },
                            ),
                            if (isSelected)
                              _buildRedeemPanel(context, reward),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RewardTile extends StatelessWidget {
  const _RewardTile({
    required this.reward,
    required this.balance,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  final ChannelReward reward;
  final int? balance;
  final bool selected;
  final bool disabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stripColor = _parseColor(reward.color);

    String? statusLine;
    if (reward.isPaused) {
      statusLine = 'Paused by the streamer';
    } else if (balance != null && reward.cost > balance!) {
      statusLine = '${_grouped(reward.cost - balance!)} more points needed';
    }

    Widget content = Material(
      color: const Color(0xFF1B1F26),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 6,
                height: 40,
                decoration: BoxDecoration(
                  color: stripColor,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      reward.title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (statusLine != null)
                      Text(
                        statusLine,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: const Color(0xFFA9ADB5),
                        ),
                      )
                    else if (reward.description != null)
                      Text(
                        reward.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.toll, size: 14, color: Color(0xFF53FC18)),
                  const SizedBox(width: 4),
                  Text(
                    _grouped(reward.cost),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (disabled) {
      content = Opacity(opacity: 0.5, child: content);
    }
    return content;
  }
}
