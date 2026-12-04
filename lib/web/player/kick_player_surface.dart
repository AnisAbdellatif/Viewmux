import 'dart:async';

import '../../ui/common/live_delivery_warning.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../ui/player/widgets/buffered_track_shape.dart';
import 'kick_player_controller.dart';

/// The video plus every overlay. Thin: all state lives in the controller.
class KickPlayerSurface extends StatefulWidget {
  const KickPlayerSurface({
    required this.controller,
    required this.viewType,
    required this.theaterMode,
    required this.onToggleTheaterMode,
    super.key,
  });
  final KickPlayerController controller;
  final String viewType;
  final bool theaterMode;
  final VoidCallback onToggleTheaterMode;

  @override
  State<KickPlayerSurface> createState() => _KickPlayerSurfaceState();
}

class _KickPlayerSurfaceState extends State<KickPlayerSurface> {
  final _focus = FocusNode();
  bool _hover = false;

  KickPlayerController get _c => widget.controller;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  // Keys count only while the pointer is over the player, so typing a chat
  // message elsewhere never triggers them.
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (!_hover || e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.space) {
      _c.togglePlay();
    } else if (k == LogicalKeyboardKey.keyF) {
      _c.toggleFullscreen();
    } else if (k == LogicalKeyboardKey.keyI) {
      _c.toggleStats();
    } else if (k == LogicalKeyboardKey.keyM) {
      _c.toggleMute();
    } else if (_c.isVod && k == LogicalKeyboardKey.arrowLeft) {
      _c.seek(_c.position - 10);
    } else if (_c.isVod && k == LogicalKeyboardKey.arrowRight) {
      _c.seek(_c.position + 10);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final visible = _c.controlsVisible;
        return Focus(
          focusNode: _focus,
          onKeyEvent: _onKey,
          child: MouseRegion(
            cursor: visible ? MouseCursor.defer : SystemMouseCursors.none,
            onEnter: (_) => _hover = true,
            onExit: (_) => _hover = false,
            onHover: (_) => _c.pointerActivity(),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Colors.black),
                HtmlElementView(viewType: widget.viewType),
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () {
                    _focus.requestFocus();
                    _c.togglePlay();
                  },
                  onDoubleTap: _c.toggleFullscreen,
                  onSecondaryTap: _c.toggleStats,
                ),
                if (_c.buffering && !_c.ended)
                  const Center(child: CircularProgressIndicator()),
                if (_c.deliveryWarning &&
                    !_c.ended &&
                    !_c.reconnecting &&
                    _c.error == null)
                  const LiveDeliveryWarning(),
                if (_c.statsOpen) _StatsPanel(controller: _c),
                if (_c.needsUnmute) _UnmuteButton(onPressed: _c.unmute),
                if (_c.ended || _c.error != null) _Message(controller: _c),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    ignoring: !visible,
                    child: AnimatedOpacity(
                      opacity: visible ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: _Controls(
                        controller: _c,
                        theaterMode: widget.theaterMode,
                        onToggleTheaterMode: widget.onToggleTheaterMode,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _UnmuteButton extends StatelessWidget {
  const _UnmuteButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: FilledButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.volume_off),
      label: const Text('Click to unmute'),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.controller});
  final KickPlayerController controller;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black87,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            controller.error ??
                (controller.isVod ? 'Video ended' : 'Stream ended'),
            style: const TextStyle(color: Colors.white, fontSize: 18),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: controller.retry,
            child: Text(
              controller.isVod && controller.error == null ? 'Replay' : 'Retry',
            ),
          ),
        ],
      ),
    ),
  );
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.controller,
    required this.theaterMode,
    required this.onToggleTheaterMode,
  });
  final KickPlayerController controller;
  final bool theaterMode;
  final VoidCallback onToggleTheaterMode;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    const white = TextStyle(color: Colors.white);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black87],
        ),
      ),
      child: IconTheme(
        data: const IconThemeData(color: Colors.white),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 24, 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (c.isVod && c.duration > 0) _Scrubber(controller: c),
              Row(
                children: [
                  IconButton(
                    tooltip: c.paused ? 'Play (space)' : 'Pause (space)',
                    onPressed: c.togglePlay,
                    icon: Icon(c.paused ? Icons.play_arrow : Icons.pause),
                  ),
                  IconButton(
                    tooltip: 'Mute (m)',
                    onPressed: c.toggleMute,
                    icon: Icon(
                      c.muted || c.volume == 0
                          ? Icons.volume_off
                          : Icons.volume_up,
                    ),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 100),
                            child: Slider(
                              value: c.muted ? 0 : c.volume.clamp(0, 1),
                              onChanged: c.setVolume,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (c.isVod)
                          Text(
                            '${KickPlayerController.clock(c.position)} / ${KickPlayerController.clock(c.duration)}',
                            style: white,
                          )
                        else ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              c.latency > 0
                                  ? 'LIVE · ${c.latency.toStringAsFixed(1)} s'
                                  : 'LIVE',
                              style: white.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (c.catchingUp && c.catchRate > 1)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Text(
                                'Catching up ${c.catchRate}x',
                                style: white.copyWith(
                                  color: Colors.amber,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          if (c.behindLive)
                            TextButton(
                              onPressed: c.goLive,
                              child: const Text('Go live'),
                            ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Stats for nerds (i, or right-click)',
                    onPressed: c.toggleStats,
                    icon: Icon(
                      Icons.query_stats,
                      color: c.statsOpen ? Colors.red : Colors.white,
                    ),
                  ),
                  if (!c.isVod)
                    PopupMenuButton<double>(
                      tooltip: 'Latency target',
                      icon: const Icon(Icons.timer_outlined),
                      onOpened: () => c.setMenuOpen(true),
                      onCanceled: () => c.setMenuOpen(false),
                      onSelected: (v) {
                        c.setMenuOpen(false);
                        c.setLatencyTarget(v);
                      },
                      itemBuilder: (_) => [
                        for (final v in KickPlayerController.latencyTargets)
                          CheckedPopupMenuItem<double>(
                            value: v,
                            checked: v == c.latencyTarget,
                            child: Text('${v.toStringAsFixed(0)} s'),
                          ),
                      ],
                    ),
                  PopupMenuButton<double>(
                    tooltip: 'Playback speed',
                    onOpened: () => c.setMenuOpen(true),
                    onCanceled: () => c.setMenuOpen(false),
                    onSelected: (v) {
                      c.setMenuOpen(false);
                      c.setSpeed(v);
                    },
                    itemBuilder: (_) => [
                      for (final v in KickPlayerController.speeds)
                        CheckedPopupMenuItem<double>(
                          value: v,
                          checked: v == c.speed,
                          child: Text(v == 1 ? 'Normal' : '${v}x'),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        '${c.speed}x',
                        style: white.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  PopupMenuButton<int>(
                    tooltip: 'Quality',
                    icon: const Icon(Icons.settings),
                    onOpened: () => c.setMenuOpen(true),
                    onCanceled: () => c.setMenuOpen(false),
                    // A null value would read as a dismissal, so Auto is -1.
                    onSelected: (q) {
                      c.setMenuOpen(false);
                      c.selectQuality(q < 0 ? null : c.qualities[q]);
                    },
                    itemBuilder: (_) => [
                      CheckedPopupMenuItem<int>(
                        value: -1,
                        checked: c.autoQuality,
                        child: const Text('Auto'),
                      ),
                      for (final (i, q) in c.qualities.indexed)
                        CheckedPopupMenuItem<int>(
                          value: i,
                          checked: !c.autoQuality && q.name == c.quality?.name,
                          child: Text(q.name),
                        ),
                    ],
                  ),
                  if (!c.fullscreen)
                    IconButton(
                      tooltip: theaterMode
                          ? 'Exit theater mode'
                          : 'Theater mode',
                      onPressed: onToggleTheaterMode,
                      icon: Icon(
                        theaterMode
                            ? Icons.crop_landscape
                            : Icons.crop_landscape_outlined,
                      ),
                    ),
                  IconButton(
                    tooltip: 'Fullscreen (f)',
                    onPressed: c.toggleFullscreen,
                    icon: Icon(
                      c.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Scrubber extends StatefulWidget {
  const _Scrubber({required this.controller});
  final KickPlayerController controller;

  @override
  State<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<_Scrubber> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final theme = Theme.of(context);
    final buffered = c.bufferedRange;
    final ranges = buffered != null && c.duration > 0
        ? [(start: buffered.start / c.duration, end: buffered.end / c.duration)]
        : const <({double start, double end})>[];
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        secondaryActiveTrackColor: BufferedTrackShape.secondaryTrackColor(
          theme,
        ),
        trackShape: BufferedTrackShape(ranges: ranges),
      ),
      child: Slider(
        value: (_drag ?? c.position).clamp(0, c.duration),
        max: c.duration,
        semanticFormatterCallback: KickPlayerController.clock,
        onChangeStart: (_) => c.setMenuOpen(true),
        onChanged: (v) => setState(() => _drag = v),
        onChangeEnd: (v) {
          setState(() => _drag = null);
          c.setMenuOpen(false);
          c.seek(v);
        },
      ),
    );
  }
}

/// "Stats for nerds": polls the controller once a second while open.
class _StatsPanel extends StatefulWidget {
  const _StatsPanel({required this.controller});
  final KickPlayerController controller;

  @override
  State<_StatsPanel> createState() => _StatsPanelState();
}

class _StatsPanelState extends State<_StatsPanel> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(color: Colors.white70, fontSize: 12, height: 1.5);
    const value = TextStyle(
      color: Colors.white,
      fontSize: 12,
      height: 1.5,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final rows = widget.controller.stats();
    return Positioned(
      left: 12,
      top: 12,
      right: 12,
      child: Align(
        alignment: Alignment.topLeft,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
            child: Stack(
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'Stats for nerds',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        SizedBox(width: 48, height: 48),
                      ],
                    ),
                    const SizedBox(height: 4),
                    for (final (k, v) in rows)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(width: 130, child: Text(k, style: label)),
                          Flexible(child: SelectableText(v, style: value)),
                        ],
                      ),
                  ],
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    tooltip: 'Close stats',
                    iconSize: 13,
                    style: IconButton.styleFrom(
                      fixedSize: const Size(48, 48),
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: widget.controller.toggleStats,
                    icon: const Icon(Icons.close, color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
