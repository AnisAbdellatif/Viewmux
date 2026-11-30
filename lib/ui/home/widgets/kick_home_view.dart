import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../auth/widgets/kick_account_button.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../domain/media_link.dart';
import '../../../domain/models/kick_account.dart';
import '../../../domain/models/kick_follow.dart';
import '../../../domain/models/media_ref.dart';
import '../../auth/widgets/kick_session_warning_dialog.dart';
import '../../kick/kick_live_card.dart';
import '../../kick/kick_sidebar.dart';
import '../../kick/kick_theme.dart';
import '../../player/controllers/video_loader.dart';

/// Kick provider home page: header, navigation sidebar, followed live streams,
/// quick channel launcher, and streaming guidance.
class KickHomeView extends ConsumerWidget {
  const KickHomeView({required this.tabId, super.key});

  final int tabId;

  void _openChannel(WidgetRef ref, String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return;
    final media =
        MediaLink.parse(trimmed) ??
        MediaRef.kick(
          trimmed
              .replaceAll(RegExp(r'^https?://(www\.)?kick\.com/'), '')
              .split('/')[0]
              .split('?')[0],
        );
    ref.read(videoLoaderProvider(tabId).notifier).load(media);
  }

  Future<void> _showFindChannelDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final slug = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open Kick channel'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Channel name or URL',
            hintText: 'e.g. xqc or kick.com/channel',
          ),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_\-/:.]')),
          ],
          onSubmitted: (s) {
            if (s.trim().isNotEmpty) Navigator.pop(ctx, s.trim());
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
    if (slug != null && slug.isNotEmpty) {
      _openChannel(ref, slug);
    }
  }

  Widget _buildSuggestedChannels(WidgetRef ref) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          'Suggested channels:',
          style: TextStyle(color: Color(0xffa9adb5), fontSize: 13),
        ),
        for (final slug in const ['xqc', 'trainwreckstv', 'westcol'])
          Container(
            decoration: BoxDecoration(
              color: kickPage,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: kickLine),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(20),
                  ),
                  onTap: () => _openChannel(ref, slug),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.tv, size: 14, color: Colors.white54),
                        const SizedBox(width: 6),
                        Text(
                          slug,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(width: 1, height: 16, color: kickLine),
                Tooltip(
                  message: 'Follow $slug',
                  child: InkWell(
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(20),
                    ),
                    onTap: () {
                      ref
                          .read(preferencesProvider.notifier)
                          .toggleKickFollow(KickFollow(slug: slug, name: slug));
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Icon(Icons.add, size: 16, color: kickGreen),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kickFollows = ref.watch(
      preferencesProvider.select((p) => p.kickFollows),
    );
    final followedChannelsAsync = ref.watch(followedChannelsProvider);
    final kickAuth = ref.watch(kickAuthProvider);

    return Material(
      color: kickPage,
      child: LayoutBuilder(
        builder: (context, box) {
          final desktop = box.maxWidth >= 1024;

          return Column(
            children: [
              // Kick header
              Container(
                height: 60,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: kickLine)),
                ),
                child: Row(
                  children: [
                    const Text(
                      'KICK',
                      semanticsLabel: 'Kick',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 28,
                        letterSpacing: -2,
                        color: kickGreen,
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: kickLine),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                            ),
                            icon: const Icon(Icons.search, size: 18),
                            label: const Text('Find channel'),
                            onPressed: () =>
                                _showFindChannelDialog(context, ref),
                          ),
                        ),
                      ),
                    ),
                    // The button carries the account's own avatar; the bare icon
                    // only stands in for it when there is no room for the button.
                    if (box.maxWidth >= 600)
                      const KickAccountButton()
                    else
                      Tooltip(
                        message: kickAuth.value != null
                            ? 'Connected as @${kickAuth.value?.username ?? 'Kick User'}'
                            : 'Kick accounts are not connected',
                        child: Icon(
                          kickAuth.value != null
                              ? Icons.account_circle
                              : Icons.account_circle_outlined,
                          color: kickAuth.value != null
                              ? kickGreen
                              : Colors.white70,
                        ),
                      ),
                  ],
                ),
              ),

              // Body
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (desktop)
                      _Sidebar(
                        onSelectChannel: (slug) => _openChannel(ref, slug),
                      ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(24),
                        children: [
                          _KickAccountStatusCard(
                            auth: kickAuth,
                            onConnect: () =>
                                showKickSessionWarningDialog(context),
                            onSync: () => ref
                                .read(kickAuthProvider.notifier)
                                .syncFollows(),
                            onDisconnect: () =>
                                ref.read(kickAuthProvider.notifier).signOut(),
                            suggestedChannels: kickFollows.isEmpty
                                ? _buildSuggestedChannels(ref)
                                : null,
                          ),
                          if (kickFollows.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            // Followed streams preview / states
                            followedChannelsAsync.when(
                              loading: () => Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 48,
                                ),
                                alignment: Alignment.center,
                                child: const CircularProgressIndicator(
                                  color: kickGreen,
                                ),
                              ),
                              error: (err, _) => Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: kickSurface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: kickLine),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline,
                                      color: Colors.redAccent,
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Unable to load followed channels',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '$err',
                                            style: const TextStyle(
                                              color: Color(0xffa9adb5),
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    FilledButton.tonalIcon(
                                      onPressed: () => ref
                                          .read(
                                            followedChannelsProvider.notifier,
                                          )
                                          .refresh(),
                                      icon: const Icon(Icons.refresh, size: 16),
                                      label: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                              data: (channels) {
                                final live = channels
                                    .where((c) => c.isLive)
                                    .toList();
                                final offline = channels
                                    .where((c) => !c.isLive)
                                    .toList();

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            const Text(
                                              'Live Streams',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 18,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            if (live.isNotEmpty) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: kickGreen,
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                                child: Text(
                                                  '${live.length}',
                                                  style: const TextStyle(
                                                    color: Colors.black,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        IconButton(
                                          tooltip: 'Refresh followed channels',
                                          icon: const Icon(
                                            Icons.refresh,
                                            size: 18,
                                            color: Colors.white70,
                                          ),
                                          onPressed: () {
                                            // Previews change under a fixed
                                            // address; drop the cached ones.
                                            PaintingBinding.instance.imageCache
                                                .clear();
                                            ref
                                                .read(
                                                  followedChannelsProvider
                                                      .notifier,
                                                )
                                                .refresh();
                                          },
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    if (live.isEmpty)
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(24),
                                        decoration: BoxDecoration(
                                          color: kickSurface,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(color: kickLine),
                                        ),
                                        child: const Center(
                                          child: Text(
                                            'None of your followed channels are live right now.',
                                            style: TextStyle(
                                              color: Color(0xffa9adb5),
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                      )
                                    else
                                      _LiveStreamsGrid(
                                        channels: live,
                                        onOpen: (slug) =>
                                            _openChannel(ref, slug),
                                      ),
                                    if (offline.isNotEmpty) ...[
                                      const SizedBox(height: 32),
                                      Row(
                                        children: [
                                          const Text(
                                            'Offline Channels',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: kickSurface,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: kickLine,
                                              ),
                                            ),
                                            child: Text(
                                              '${offline.length}',
                                              style: const TextStyle(
                                                color: Color(0xffa9adb5),
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 12,
                                        runSpacing: 12,
                                        children: [
                                          for (final channel in offline)
                                            Material(
                                              color: kickSurface,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                onTap: () => _openChannel(
                                                  ref,
                                                  channel.slug,
                                                ),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 14,
                                                        vertical: 10,
                                                      ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      CircleAvatar(
                                                        radius: 14,
                                                        backgroundColor:
                                                            kickPage,
                                                        backgroundImage:
                                                            channel.avatarUrl !=
                                                                null
                                                            ? NetworkImage(
                                                                channel
                                                                    .avatarUrl!,
                                                              )
                                                            : null,
                                                        child:
                                                            channel.avatarUrl ==
                                                                null
                                                            ? Text(
                                                                (channel.name ??
                                                                        channel
                                                                            .slug)
                                                                    .characters
                                                                    .first
                                                                    .toUpperCase(),
                                                                style: const TextStyle(
                                                                  color: Colors
                                                                      .white70,
                                                                  fontSize: 12,
                                                                ),
                                                              )
                                                            : null,
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          Text(
                                                            channel.name ??
                                                                channel.slug,
                                                            style:
                                                                const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontSize: 13,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w500,
                                                                ),
                                                          ),
                                                          const Text(
                                                            'Offline',
                                                            style: TextStyle(
                                                              color: Color(
                                                                0xffa9adb5,
                                                              ),
                                                              fontSize: 11,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                          ],

                          const SizedBox(height: 24),

                          // Quick channel open action card
                          _QuickOpenCard(
                            onOpen: (channel) => _openChannel(ref, channel),
                          ),

                          const SizedBox(height: 24),

                          // Guidance and features section
                          const Text(
                            'Watching Kick on Viewmux',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final columns = constraints.maxWidth >= 720
                                  ? 3
                                  : 1;
                              final items = [
                                const _FeatureCard(
                                  icon: Icons.speed_rounded,
                                  title: 'Low-Latency HLS',
                                  description: 'AWS IVS live streams rewritten with prefetch segments for edge latency (~2s lag).',
                                ),
                                const _FeatureCard(
                                  icon: Icons.chat_outlined,
                                  title: 'Native Chat Engine',
                                  description: 'QuickJS runtime running BetterChat core with Kick Centrifugo feed, emotes, and user cards.',
                                ),
                                const _FeatureCard(
                                  icon: Icons.memory_outlined,
                                  title: 'Native libmdk Player',
                                  description: 'Direct hardware decoding without heavy browser processes or WebView overhead.',
                                ),
                              ];

                              if (columns == 1) {
                                return Column(
                                  children: [
                                    for (final item in items) ...[
                                      item,
                                      const SizedBox(height: 12),
                                    ],
                                  ],
                                );
                              }

                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (int i = 0; i < items.length; i++) ...[
                                    if (i > 0) const SizedBox(width: 12),
                                    Expanded(child: items[i]),
                                  ],
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LiveStreamsGrid extends StatelessWidget {
  const _LiveStreamsGrid({required this.channels, required this.onOpen});

  final List<KickChannelStatus> channels;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final int columns = width >= 1100 ? 3 : (width >= 640 ? 2 : 1);
        final rows = <List<KickChannelStatus>>[];
        for (var i = 0; i < channels.length; i += columns) {
          rows.add(channels.sublist(i, math.min(i + columns, channels.length)));
        }

        return Column(
          children: [
            for (final row in rows) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final status in row)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: KickLiveCard(
                          status: status,
                          onOpen: () => onOpen(status.slug),
                        ),
                      ),
                    ),
                  for (var i = 0; i < columns - row.length; i++)
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ],
        );
      },
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.onSelectChannel});

  final ValueChanged<String> onSelectChannel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final follows = ref.watch(preferencesProvider.select((p) => p.kickFollows));
    final followed = ref.watch(followedChannelsProvider);
    final signedIn = ref.watch(kickAuthProvider).value != null;
    return KickSidebar(
      expanded: true,
      // Until the statuses arrive, the local follows show as offline rows.
      followed:
          followed.value ??
          [
            for (final f in follows)
              KickChannelStatus(
                slug: f.slug,
                name: f.name,
                avatarUrl: f.avatarUrl,
              ),
          ],
      loadingFollowed: followed.isLoading,
      followedHeading: signedIn ? 'FOLLOWED CHANNELS' : 'VIEWMUX FOLLOWS',
      emptyFollowedLabel: 'No followed channels',
      recommended: ref.watch(recommendedChannelsProvider).value ?? const [],
      onSelect: onSelectChannel,
    );
  }
}

class _QuickOpenCard extends StatefulWidget {
  const _QuickOpenCard({required this.onOpen});

  final ValueChanged<String> onOpen;

  @override
  State<_QuickOpenCard> createState() => _QuickOpenCardState();
}

class _QuickOpenCardState extends State<_QuickOpenCard> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isNotEmpty) {
      widget.onOpen(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: kickSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kickLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Open a Kick Channel',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Enter any channel name or full kick.com link to start streaming directly.',
            style: TextStyle(color: Color(0xffa9adb5), fontSize: 13),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'Channel name (e.g. xqc) or kick.com URL',
                    hintStyle: const TextStyle(color: Colors.white38),
                    prefixIcon: const Icon(Icons.tv, color: Colors.white54),
                    filled: true,
                    fillColor: kickPage,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: kickLine),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: kickLine),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: kickGreen),
                    ),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: kickGreen,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: _submit,
                child: const Text(
                  'Watch',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Suggestions:',
                style: TextStyle(color: Color(0xffa9adb5), fontSize: 12),
              ),
              for (final slug in const ['xqc', 'trainwreckstv', 'westcol'])
                ActionChip(
                  label: Text(slug),
                  backgroundColor: kickPage,
                  side: const BorderSide(color: kickLine),
                  labelStyle: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => widget.onOpen(slug),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kickSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kickLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: kickGreen, size: 22),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: const TextStyle(
              color: Color(0xffa9adb5),
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _KickAccountStatusCard extends StatelessWidget {
  const _KickAccountStatusCard({
    required this.auth,
    required this.onConnect,
    required this.onSync,
    required this.onDisconnect,
    this.suggestedChannels,
  });

  final AsyncValue<KickAccount?> auth;
  final VoidCallback onConnect;
  final VoidCallback onSync;
  final VoidCallback onDisconnect;
  final Widget? suggestedChannels;

  @override
  Widget build(BuildContext context) {
    if (auth.isLoading) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: kickSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kickLine),
        ),
        child: const Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: kickGreen,
              ),
            ),
            SizedBox(width: 16),
            Text(
              'Connecting Kick account...',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ],
        ),
      );
    }

    if (auth.value case final account?) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: kickSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kickLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: kickPage,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kickLine),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: account.avatarUrl == null
                      ? const Icon(
                          Icons.account_circle,
                          color: kickGreen,
                          size: 26,
                        )
                      : Image.network(
                          account.avatarUrl!,
                          fit: BoxFit.cover,
                          cacheWidth: 88,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.account_circle,
                            color: kickGreen,
                            size: 26,
                          ),
                        ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Connected as @${account.username ?? 'Kick User'}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          Tooltip(
                            message: 'Using private session token stored in OS keychain.',
                            child: Chip(
                              avatar: const Icon(
                                Icons.warning_amber_rounded,
                                size: 16,
                                color: Colors.amber,
                              ),
                              label: const Text(
                                'Private Session Active',
                                style: TextStyle(
                                  color: Colors.amber,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              backgroundColor: Colors.amber.withValues(
                                alpha: 0.15,
                              ),
                              side: const BorderSide(color: Colors.amber),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Followed channels automatically synced from kick.com.',
                        style: TextStyle(
                          color: Color(0xffa9adb5),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: kickLine),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: onSync,
                      child: const Text('Sync Follows'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xffa9adb5),
                      ),
                      onPressed: onDisconnect,
                      child: const Text('Disconnect'),
                    ),
                  ],
                ),
              ],
            ),
            if (suggestedChannels != null) ...[
              const SizedBox(height: 16),
              const Divider(color: kickLine, height: 1),
              const SizedBox(height: 16),
              suggestedChannels!,
            ],
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: kickSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kickLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: kickPage,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: kickLine),
                ),
                child: const Icon(
                  Icons.account_circle_outlined,
                  color: kickGreen,
                  size: 24,
                ),
              ),
              const SizedBox(width: 16),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Following locally with Viewmux',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'No Kick account needed: follows are stored on this device and their live previews show below. Connect your Kick account only if you want to import the channels you follow on kick.com.',
                      style: TextStyle(color: Color(0xffa9adb5), fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: kickLine),
                  foregroundColor: Colors.white,
                ),
                onPressed: onConnect,
                child: const Text('Connect Kick Account'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const _LocalFollowField(),
          if (suggestedChannels != null) ...[
            const SizedBox(height: 16),
            const Divider(color: kickLine, height: 1),
            const SizedBox(height: 16),
            suggestedChannels!,
          ],
        ],
      ),
    );
  }
}

/// Adds a channel to Viewmux's own follow list, no Kick account involved.
class _LocalFollowField extends ConsumerStatefulWidget {
  const _LocalFollowField();

  @override
  ConsumerState<_LocalFollowField> createState() => _LocalFollowFieldState();
}

class _LocalFollowFieldState extends ConsumerState<_LocalFollowField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final input = _controller.text.trim();
    if (input.isEmpty) return;
    final slug = switch (MediaLink.parse(input)) {
      MediaRef(site: MediaSite.kick, :final id) => id,
      // A bare word never parses as Kick (it could be a search), but here
      // the field only takes channels, so a bare word is a slug.
      _ => input.split('/').last.split('?').first,
    };
    if (slug.isEmpty) return;
    final prefs = ref.read(preferencesProvider.notifier);
    // toggle would unfollow an existing channel; this field only adds.
    if (!prefs.isKickFollowed(slug)) {
      prefs.toggleKickFollow(KickFollow(slug: slug, name: slug));
    }
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_\-/:.]')),
            ],
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Follow a channel: name or kick.com link',
              hintStyle: TextStyle(color: Color(0xff6b7079)),
              border: OutlineInputBorder(),
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: kickLine),
              ),
            ),
            onSubmitted: (_) => _submit(),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: kickGreen,
            foregroundColor: Colors.black,
          ),
          onPressed: _submit,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Follow'),
        ),
      ],
    );
  }
}
