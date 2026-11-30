import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/web_kick_api.dart';
import '../providers.dart';
import 'kick_player_controller.dart';
import 'kick_player_surface.dart';

/// Plays [slug]'s live stream, or the past broadcast [uuid], with the Amazon
/// IVS Player in a `<video>` element, with Flutter controls over it.
class KickPlayer extends ConsumerWidget {
  const KickPlayer({required String this.slug, super.key}) : uuid = null;
  const KickPlayer.video({required String this.uuid, super.key}) : slug = null;

  final String? slug;
  final String? uuid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FutureProvider<WebKickStream> provider = uuid != null
        ? kickVodProvider(uuid!)
        : kickStreamProvider(slug!);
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
                  ? () => ref.read(webKickApiProvider).resolveVideo(uuid!)
                  : () => ref.read(webKickApiProvider).resolve(slug!),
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
    super.key,
  });

  final FutureProvider<WebKickStream> provider;
  final Future<WebKickStream> Function() resolve;

  @override
  ConsumerState<_Player> createState() => _PlayerState();
}

class _PlayerState extends ConsumerState<_Player> {
  late final KickPlayerController _c;
  late final String _viewType = 'kick-player-${_instances++}';
  bool _routeOpen = false;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(widget.provider).requireValue;
    // Resolve through the API directly: invalidating the provider would flip
    // the parent to loading on error and dispose this player mid-backoff.
    _c = KickPlayerController(
      initial: initial,
      resolve: widget.resolve,
    )..addListener(_onChange);
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (_) => _c.video);
    _c.start();
  }

  // A platform view cannot be overlaid on another element, so fullscreen
  // fullscreens the document and moves the player into a full-window route.
  void _onChange() {
    if (!mounted) return;
    if (_c.fullscreen && !_routeOpen) {
      _routeOpen = true;
      Navigator.of(context, rootNavigator: true)
          .push<void>(
            PageRouteBuilder(
              opaque: true,
              pageBuilder: (_, _, _) => Scaffold(
                backgroundColor: Colors.black,
                body: KickPlayerSurface(controller: _c, viewType: _viewType),
              ),
            ),
          )
          .then((_) {
            _routeOpen = false;
            if (_c.fullscreen) _c.toggleFullscreen();
          });
    } else if (!_c.fullscreen && _routeOpen) {
      Navigator.of(context, rootNavigator: true).maybePop();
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
    // One HtmlElementView at a time: the element is shared across both homes.
    builder: (_, _) => _c.fullscreen
        ? const SizedBox.expand()
        : KickPlayerSurface(controller: _c, viewType: _viewType),
  );
}
