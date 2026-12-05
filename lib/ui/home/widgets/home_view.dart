import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/providers.dart';
import '../../../domain/models/feed_video.dart';
import '../../../domain/models/subscribed_channel.dart';
import '../../common/widgets/video_grid.dart';
import '../../player/controllers/video_loader.dart';
import '../../shell/controllers/tabs_controller.dart';
import '../controllers/youtube_home.dart';

class HomeView extends ConsumerStatefulWidget {
  const HomeView({required this.onOpenVideo, super.key});
  final ValueChanged<FeedVideo> onOpenVideo;

  @override
  ConsumerState<HomeView> createState() => _HomeState();
}

class _HomeState extends ConsumerState<HomeView> {
  SubscribedChannel? channel;
  bool liveOnly = false;

  void select(SubscribedChannel? value) => setState(() {
    channel = value;
    liveOnly = false;
  });

  @override
  Widget build(BuildContext context) {
    // A different account's subscriptions would not contain the open channel.
    ref.listen(youtubeSignedInProvider, (_, _) {
      if (channel != null) select(null);
    });
    final active = channel;
    return LayoutBuilder(
      builder: (context, size) {
        final wide = size.maxWidth >= 850;
        Widget sidebar(bool drawer) => _Sidebar(
          channel: active,
          onSelect: (value) {
            if (drawer) Navigator.of(context).pop();
            select(value);
          },
        );
        return Scaffold(
          drawer: wide ? null : Drawer(child: sidebar(true)),
          body: Row(
            children: [
              if (wide) SizedBox(width: 212, child: sidebar(false)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          if (!wide)
                            Builder(
                              builder: (ctx) => IconButton(
                                tooltip: 'Open navigation',
                                icon: const Icon(Icons.menu),
                                onPressed: Scaffold.of(ctx).openDrawer,
                              ),
                            ),
                          Expanded(
                            child: Text(
                              active?.title ?? 'Home',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: _feed(active)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _feed(SubscribedChannel? active) {
    Widget setup(String title, String detail) => Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListMessage(
              icon: Icons.smart_display_outlined,
              title: title,
              detail: detail,
            ),
            TextButton(
              onPressed: () => ref.read(tabsProvider.notifier).openSettings(),
              child: const Text('Open Settings'),
            ),
          ],
        ),
      ),
    );
    if (!ref.watch(canResolveProvider)) {
      return setup(
        'Install yt-dlp to browse videos',
        'Download yt-dlp in Settings.',
      );
    }
    if (active == null && !ref.watch(youtubeSignedInProvider)) {
      return setup(
        'Get your YouTube recommendations',
        'Sign in to YouTube under Settings → YouTube Account to see your recommendations.',
      );
    }
    final provider = homeVideosProvider(active?.id);
    return ref
        .watch(provider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListMessage(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load videos',
            detail: '$e',
            onRetry: () => ref.invalidate(provider),
          ),
          data: (videos) {
            if (videos.isEmpty) {
              return setup(
                'No videos to show',
                active == null
                    ? 'Check your YouTube sign-in and watch history, then refresh Home.'
                    : 'This channel has no videos in its Videos tab.',
              );
            }
            final hasLive = videos.any((v) => v.isLive);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('All'),
                        selected: !liveOnly || !hasLive,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => liveOnly = false),
                      ),
                      if (hasLive)
                        ChoiceChip(
                          label: const Text('Live'),
                          selected: liveOnly,
                          showCheckmark: false,
                          onSelected: (v) => setState(() => liveOnly = v),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: VideoGrid(
                    videos: liveOnly && hasLive
                        ? videos.where((v) => v.isLive).toList()
                        : videos,
                    onOpenVideo: widget.onOpenVideo,
                  ),
                ),
              ],
            );
          },
        );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.channel, required this.onSelect});
  final SubscribedChannel? channel;
  final ValueChanged<SubscribedChannel?> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(youtubeSignedInProvider);
    final channels = signedIn ? ref.watch(subscriptionsProvider) : null;
    final list = channels?.value ?? const <SubscribedChannel>[];
    return Column(
      children: [
        const ListTile(
          leading: Icon(
            Icons.smart_display,
            color: Color(0xffff0033),
            size: 32,
          ),
          title: Text(
            'YouTube',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.home_rounded),
          title: const Text('Home'),
          selected: channel == null,
          onTap: () => onSelect(null),
        ),
        const Divider(),
        const ListTile(
          title: Text(
            'Subscriptions',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        if (channels == null)
          TextButton(
            onPressed: () => ref.read(tabsProvider.notifier).openSettings(),
            child: const Text('Sign in to YouTube in Settings'),
          )
        else if (channels.isLoading)
          const LinearProgressIndicator()
        else if (channels.hasError) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Text(
              '${channels.error}',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          TextButton(
            onPressed: () => ref.invalidate(subscriptionsProvider),
            child: const Text('Retry subscriptions'),
          ),
        ] else if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('No subscriptions found'),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (context, i) {
              final c = list[i];
              return ListTile(
                dense: true,
                selected: c.id == channel?.id,
                leading: ClipOval(
                  child: SizedBox.square(
                    dimension: 28,
                    child: c.avatar == null
                        ? const Icon(Icons.account_circle_outlined)
                        : Image.network(
                            c.avatar!,
                            cacheWidth: 64,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.account_circle_outlined),
                          ),
                  ),
                ),
                title: Text(
                  c.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => onSelect(c),
              );
            },
          ),
        ),
      ],
    );
  }
}
