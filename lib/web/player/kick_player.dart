import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/web_kick_api.dart';
import '../providers.dart';
import 'kick_player_controller.dart';
import 'kick_player_surface.dart';

/// Plays [slug]'s live stream, or the past broadcast [uuid], with the Amazon
/// IVS Player in a `<video>` element, with Flutter controls over it.
class KickPlayer extends ConsumerWidget {
  const KickPlayer({
    required this.slug,
    required this.onToggleTheaterMode,
    this.theaterMode = false,
    super.key,
  }) : uuid = null;
  const KickPlayer.video({
    required this.slug,
    required String this.uuid,
    required this.onToggleTheaterMode,
    this.theaterMode = false,
    super.key,
  });

  final String slug;
  final String? uuid;
  final bool theaterMode;
  final VoidCallback onToggleTheaterMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FutureProvider<WebKickStream> provider = uuid != null
        ? kickVodProvider((channel: slug, uuid: uuid!))
        : kickStreamProvider(slug);
    return ColoredBox(
      color: Colors.black,
      child: ref
          .watch(provider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$e', style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => ref.invalidate(provider),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
            data: (_) => _Player(
              key: ValueKey(uuid ?? slug),
              provider: provider,
              resolve: uuid != null
                  ? () => ref.read(webKickApiProvider).resolveVideo(slug, uuid!)
                  : () => ref.read(webKickApiProvider).resolve(slug),
              theaterMode: theaterMode,
              onToggleTheaterMode: onToggleTheaterMode,
            ),
          ),
    );
  }
}

int _instances = 0;

class _Player extends ConsumerStatefulWidget {
  const _Player({
    required this.provider,
    required this.resolve,
    required this.theaterMode,
    required this.onToggleTheaterMode,
    super.key,
  });

  final FutureProvider<WebKickStream> provider;
  final Future<WebKickStream> Function() resolve;
  final bool theaterMode;
  final VoidCallback onToggleTheaterMode;

  @override
  ConsumerState<_Player> createState() => _PlayerState();
}

class _PlayerState extends ConsumerState<_Player> {
  late final KickPlayerController _c;
  late final String _viewType = 'kick-player-${_instances++}';
  final _surfaceKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final initial = ref.read(widget.provider).requireValue;
    // Resolve through the API directly: invalidating the provider would flip
    // the parent to loading on error and dispose this player mid-backoff.
    _c = KickPlayerController(initial: initial, resolve: widget.resolve)
      ..addListener(_onChange);
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (_) => _c.video);
    _c.start();
  }

  final _portal = OverlayPortalController();

  // Moving the <video> between two DOM homes (the old pushed route) made the
  // browser pause it and the player reload. The surface now keeps one element
  // and one GlobalKey, and only its place in the tree changes: inline, or in
  // the root overlay for fullscreen.
  void _onChange() {
    if (!mounted) return;
    if (_c.fullscreen) {
      _portal.show();
    } else {
      _portal.hide();
    }
  }

  @override
  void dispose() {
    _c
      ..removeListener(_onChange)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (_, _) {
      final surface = KickPlayerSurface(
        key: _surfaceKey,
        controller: _c,
        viewType: _viewType,
        theaterMode: widget.theaterMode,
        onToggleTheaterMode: widget.onToggleTheaterMode,
      );
      return OverlayPortal(
        overlayLocation: OverlayChildLocation.rootOverlay,
        controller: _portal,
        overlayChildBuilder: (_) => Positioned.fill(
          child: ColoredBox(color: Colors.black, child: surface),
        ),
        child: _c.fullscreen ? const SizedBox.expand() : surface,
      );
    },
  );
}
