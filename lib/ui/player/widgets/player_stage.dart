import 'dart:async';

import '../../common/live_delivery_warning.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/media_ref.dart';
import '../controllers/controls_controller.dart';
import '../controllers/fullscreen_controller.dart';
import '../controllers/playback_controller.dart';
import '../controllers/stats_controller.dart';
import 'comments_toggle.dart';
import 'playback_bar.dart';
import 'playback_log_dialog.dart';
import 'stats_panel.dart';
import 'video_title_bar.dart';
import 'video_surface.dart';

enum _PlayerMenu { stats, log }

/// The video with its controls floating over it.
///
/// Follows the convention every web player has trained people on: the controls
/// appear when the pointer is over the video, fade out a few seconds after it
/// stops moving, and stay put whenever playback is not running — there is no
/// reason to hide a bar from someone who has paused to use it.
class PlayerStage extends ConsumerStatefulWidget {
  const PlayerStage({
    required this.tabId,
    required this.onTap,
    required this.onDoubleTap,
    this.theaterMode = false,
    this.onToggleTheaterMode,
    super.key,
  });

  final int tabId;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final bool theaterMode;
  final VoidCallback? onToggleTheaterMode;

  @override
  ConsumerState<PlayerStage> createState() => _PlayerStageState();
}

class _PlayerStageState extends ConsumerState<PlayerStage> {
  /// Long enough to move from the video to the bar without it vanishing.
  static const _idleTimeout = Duration(seconds: 3);
  static const _fade = Duration(milliseconds: 180);

  Timer? _idle;
  bool _pointerActive = false;

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  void _wake() {
    _idle?.cancel();
    _idle = Timer(_idleTimeout, () {
      if (mounted) setState(() => _pointerActive = false);
    });
    if (!_pointerActive) setState(() => _pointerActive = true);
  }

  void _leave() {
    _idle?.cancel();
    if (_pointerActive) setState(() => _pointerActive = false);
  }

  /// Right-click menu on the picture, which is where every web player puts
  /// its stats panel.
  Future<void> _showMenu(Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final pin = ref.read(controlsPinnedProvider(widget.tabId).notifier);
    final showing = ref.read(statsVisibleProvider(widget.tabId));
    // The menu renders in the app's overlay, outside this widget's hover
    // region, so without pinning it the controls read the pointer as gone and
    // fade out from under the menu — the same reason the quality menu pins.
    pin.pin(true);
    final chose = await showMenu<_PlayerMenu>(
      context: context,
      position: RelativeRect.fromRect(
        position & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: _PlayerMenu.stats,
          child: Text(showing ? 'Hide stats for nerds' : 'Stats for nerds'),
        ),
        const PopupMenuItem(
          value: _PlayerMenu.log,
          child: Text('Playback log'),
        ),
      ],
    );
    if (!mounted) return;
    pin.pin(false);
    switch (chose) {
      case _PlayerMenu.stats:
        ref.read(statsVisibleProvider(widget.tabId).notifier).toggle();
      case _PlayerMenu.log:
        await showPlaybackLog(context, ref.read(playbackLogProvider));
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final playing = ref.watch(
      playbackProvider(widget.tabId).select((state) => state.isPlaying),
    );
    final pinned = ref.watch(controlsPinnedProvider(widget.tabId));
    final show = _pointerActive || pinned || !playing;
    final stats = ref.watch(statsVisibleProvider(widget.tabId));
    // Hidden rather than disabled on a YouTube broadcast, the same way the
    // speed menu is: there is no comment column to open, and nothing there
    // to explain. A Kick channel opens its live chat instead. Hidden in
    // fullscreen too, where the page has no room beside the video.
    final (:live, :kick) = ref.watch(
      playbackProvider(widget.tabId).select(
        (state) =>
            (live: state.isLive, kick: state.video?.site == MediaSite.kick),
      ),
    );
    final canComment = (kick || !live) && !ref.watch(fullscreenProvider);

    return MouseRegion(
      onEnter: (_) => _wake(),
      onHover: (_) => _wake(),
      onExit: (_) => _leave(),
      // Same trick as a fullscreen video player: once the controls are gone
      // the pointer has nothing to point at, and it reappears on any movement.
      cursor: show ? MouseCursor.defer : SystemMouseCursors.none,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: widget.onTap,
            onDoubleTap: widget.onDoubleTap,
            onSecondaryTapUp: (details) => _showMenu(details.globalPosition),
            child: VideoSurface(tabId: widget.tabId),
          ),
          if (ref.watch(
            playbackProvider(widget.tabId).select((s) => s.deliveryWarning),
          ))
            const LiveDeliveryWarning(),
          if (stats)
            Positioned(
              left: 12,
              // Below the title strip, which owns the top-left corner now.
              top: 56,
              // Bounded on the right so a narrow window wraps the panel
              // rather than running it off the picture, and aligned left so
              // it still hugs the corner when it is narrower than that.
              right: 12,
              child: Align(
                alignment: Alignment.topLeft,
                child: StatsPanel(tabId: widget.tabId),
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !show,
              child: AnimatedOpacity(
                opacity: show ? 1 : 0,
                duration: _fade,
                curve: Curves.easeOut,
                child: _TopScrim(
                  child: Row(
                    children: [
                      // Expanded, and no Spacer beside it. Both would carry
                      // flex 1 and split the free space evenly, and since a
                      // Flexible fits loosely the half the title did not use
                      // became trailing slack — parked after the toggle by
                      // the default start alignment, which left the pill
                      // adrift short of the corner. One greedy child takes
                      // everything going and the toggle sits flush right; a
                      // long title still ellipsises inside it.
                      if (kick && canComment)
                        const Spacer()
                      else
                        Expanded(child: VideoTitleBar(tabId: widget.tabId)),
                      if (canComment && !kick && !widget.theaterMode)
                        CommentsToggle(tabId: widget.tabId, label: 'Comments'),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              ignoring: !show,
              // Not AnimatedOpacity: that keeps the bar built at zero opacity,
              // and the bar watches the position, so it rebuilt five times a
              // second for nobody. Fully faded means not in the tree at all.
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: show ? 1 : 0),
                duration: _fade,
                curve: Curves.easeOut,
                builder: (context, opacity, child) => opacity == 0
                    ? const SizedBox.shrink()
                    : Opacity(opacity: opacity, child: child),
                child: _ControlsScrim(
                  tabId: widget.tabId,
                  theaterMode: widget.theaterMode,
                  onToggleTheaterMode: widget.onToggleTheaterMode,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The mirror of [_ControlsScrim] for the title strip: dark at the top edge,
/// fading out downwards so a bright shot cannot swallow white text.
class _TopScrim extends StatelessWidget {
  const _TopScrim({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3000000), Color(0x00000000)],
        ),
      ),
      child: Padding(padding: const EdgeInsets.only(bottom: 18), child: child),
    );
  }
}

/// Darkens the bottom of the frame so the controls stay readable over a bright
/// shot, without a hard edge across the picture.
class _ControlsScrim extends StatelessWidget {
  const _ControlsScrim({
    required this.tabId,
    required this.theaterMode,
    required this.onToggleTheaterMode,
  });

  final int tabId;
  final bool theaterMode;
  final VoidCallback? onToggleTheaterMode;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xCC000000)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 28, 8, 6),
        child: PlaybackBar(
          tabId: tabId,
          theaterMode: theaterMode,
          onToggleTheaterMode: onToggleTheaterMode,
        ),
      ),
    );
  }
}
