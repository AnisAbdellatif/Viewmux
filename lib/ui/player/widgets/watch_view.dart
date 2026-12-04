import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/media_ref.dart';
import 'kick_channel_view.dart';
import '../../comments/controllers/comments_panel_controller.dart';
import '../../comments/widgets/comments_panel.dart';
import '../controllers/fullscreen_controller.dart';
import '../controllers/playback_controller.dart';
import 'player_stage.dart';

/// The watch route: the video, what it is, and the comments under it.
///
/// One scroll for the whole page, with the video as its first item — nesting a
/// comment list inside a scrolling page would give two scrollbars fighting
/// over the wheel.
class WatchView extends ConsumerStatefulWidget {
  const WatchView({required this.tabId, super.key});

  final int tabId;

  @override
  ConsumerState<WatchView> createState() => _WatchViewState();
}

class _WatchViewState extends ConsumerState<WatchView> {
  /// Keyboard shortcuts need a focused descendant to receive key events.
  /// Clicking the video moves focus here so the transport shortcuts work
  /// without a text field swallowing them.
  final _shortcutsFocus = FocusNode(debugLabel: 'player shortcuts');
  bool _theaterMode = false;

  static const _skip = Duration(seconds: 10);

  /// How wide the comments column may get, and the share of a narrow window
  /// it is allowed to take. The video keeps the rest.
  static const _panelWidth = 380.0;
  static const _maxPanelFraction = 0.4;

  @override
  void dispose() {
    _shortcutsFocus.dispose();
    super.dispose();
  }

  void _toggleFullscreen() {
    ref.read(fullscreenProvider.notifier).toggle();
    _shortcutsFocus.requestFocus();
  }

  void _toggleTheaterMode() {
    setState(() => _theaterMode = !_theaterMode);
    _shortcutsFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final tabId = widget.tabId;
    // Just the things the page structure depends on. This subtree holds the
    // comment list, and watching the whole snapshot rebuilt all of it on
    // every position tick.
    final page = ref.watch(
      playbackProvider(tabId).select(
        (state) => (
          videoId: state.video?.id,
          isLive: state.isLive,
          site: state.video?.site,
          kind: state.video?.kind,
          channelId: state.video?.channelId,
        ),
      ),
    );
    final fullscreen = ref.watch(fullscreenProvider);
    // The column holds comments for a YouTube video, live chat for a Kick
    // channel, and nothing for a Kick past broadcast. A YouTube broadcast has
    // neither — its chat is not something the Data API serves — so it never
    // reserves the space.
    final isKick = page.site == MediaSite.kick;
    final commentsOpen =
        ref.watch(commentsPanelProvider(tabId)) && (isKick || !page.isLive);
    final controller = ref.read(playbackProvider(tabId).notifier);

    final stage = PlayerStage(
      tabId: tabId,
      theaterMode: _theaterMode,
      onToggleTheaterMode: _toggleTheaterMode,
      onTap: _shortcutsFocus.requestFocus,
      onDoubleTap: _toggleFullscreen,
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space):
            controller.togglePlayPause,
        const SingleActivator(LogicalKeyboardKey.keyF): _toggleFullscreen,
        const SingleActivator(LogicalKeyboardKey.f11): _toggleFullscreen,
        const SingleActivator(LogicalKeyboardKey.escape): ref
            .read(fullscreenProvider.notifier)
            .exit,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            controller.skip(-_skip),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            controller.skip(_skip),
        // `<` and `>`, the pair every web player uses for speed. Declared as
        // shifted comma and period because that is what the keyboard actually
        // reports; there is no bare `<` key to bind.
        const SingleActivator(LogicalKeyboardKey.comma, shift: true): () =>
            controller.nudgePlaybackRate(-1),
        const SingleActivator(LogicalKeyboardKey.period, shift: true): () =>
            controller.nudgePlaybackRate(1),
      },
      child: Focus(
        focusNode: _shortcutsFocus,
        // Fullscreen is nothing but picture: no scroll, no chrome, no
        // comments underneath.
        // The video takes the height it is given and letterboxes inside it —
        // no aspect box around the stage, which would have left bars above
        // and below drawn by the page rather than by the player. Comments sit
        // beside it when asked for, never under it.
        child: fullscreen
            ? stage
            : LayoutBuilder(
                builder: (context, constraints) {
                  if (page.videoId case final id? when isKick) {
                    // A past broadcast hangs off its channel's page; the channel's slug is
                    // ResolvedVideo.channelId there, not the id (which is the video's uuid).
                    return page.kind == MediaKind.video
                        ? KickChannelView.video(
                            key: ValueKey((tabId, id)),
                            tabId: tabId,
                            channel: page.channelId ?? id,
                            stage: stage,
                            currentVideo: id,
                            theaterMode: _theaterMode,
                          )
                        : KickChannelView(
                            key: ValueKey((tabId, id)),
                            tabId: tabId,
                            channel: id,
                            stage: stage,
                            theaterMode: _theaterMode,
                          );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: _theaterMode
                              ? EdgeInsets.zero
                              : const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: ClipRRect(
                            borderRadius: _theaterMode
                                ? BorderRadius.zero
                                : BorderRadius.circular(8),
                            child: stage,
                          ),
                        ),
                      ),
                      if (page.videoId case final id?
                          when commentsOpen && !_theaterMode)
                        SizedBox(
                          width: (constraints.maxWidth * _maxPanelFraction)
                              .clamp(0.0, _panelWidth),
                          // Keyed so opening another video in this tab starts
                          // the column over rather than leaving the previous
                          // video's comments sitting there.
                          child: CommentsPanel(
                            key: ValueKey(id),
                            videoId: id,
                            tabId: tabId,
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}
