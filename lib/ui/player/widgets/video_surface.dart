import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../playback/fvp_player.dart';
import '../controllers/playback_controller.dart';

/// The video itself, plus whatever should stand in for it right now.
class VideoSurface extends ConsumerWidget {
  const VideoSurface({required this.tabId, super.key});

  final int tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only the three things this actually draws from. Watching the whole
    // snapshot rebuilt the surface five times a second for a position it
    // never reads — and dragged a `mediaInfo` read through the FFI boundary
    // with it, back when the aspect ratio was fetched here on demand.
    final view = ref.watch(
      playbackProvider(tabId).select(
        (state) => (
          phase: state.phase,
          error: state.errorMessage,
          aspectRatio: state.aspectRatio,
          // A new open() swaps the texture without necessarily changing the
          // phase or the ratio; without this the frame stays on the old one.
          generation: state.generation,
          connectionLost: state.connectionLost,
          reconnectReason: state.reconnectReason,
        ),
      ),
    );
    if (view.connectionLost) {
      return ColoredBox(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              _Placeholder(
                icon: Icons.wifi_off_outlined,
                message: switch (view.reconnectReason) {
                  final reason? => 'Reconnecting… $reason',
                  null => 'Connection lost. Reconnecting…',
                },
              ),
            ],
          ),
        ),
      );
    }
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: switch (view.phase) {
          PlaybackPhase.idle => const _Placeholder(
            icon: Icons.smart_display_outlined,
            message: 'Paste a YouTube link above to start watching',
          ),
          PlaybackPhase.failed => _Placeholder(
            icon: Icons.error_outline,
            message: view.error ?? 'Playback failed',
            tone: Theme.of(context).colorScheme.error,
          ),
          _ => _Frame(
            tabId: tabId,
            busy:
                view.phase == PlaybackPhase.opening ||
                view.phase == PlaybackPhase.buffering,
            aspectRatio: view.aspectRatio,
          ),
        },
      ),
    );
  }
}

class _Frame extends ConsumerWidget {
  const _Frame({
    required this.tabId,
    required this.busy,
    required this.aspectRatio,
  });

  final int tabId;
  final bool busy;
  final double aspectRatio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Read the player directly for the texture: libmdk publishes the id on its
    // own notifier as the frame becomes available, which is finer-grained than
    // the snapshot the rest of the UI watches. The wrapper swaps its inner
    // player per video, so this rebuilds — and rebinds — on every open.
    final player = ref.watch(fvpPlayerProvider(tabId));
    return ValueListenableBuilder<int?>(
      valueListenable: player.textureId,
      builder: (context, id, _) {
        if (id == null || id < 0) {
          return const CircularProgressIndicator();
        }
        return Stack(
          alignment: Alignment.center,
          children: [
            AspectRatio(
              aspectRatio: aspectRatio,
              child: Texture(textureId: id),
            ),
            if (busy)
              const DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black45,
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: CircularProgressIndicator(),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.icon, required this.message, this.tone});

  final IconData icon;
  final String message;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final color = tone ?? Colors.white38;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: color),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
