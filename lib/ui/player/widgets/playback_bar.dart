import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../playback/fvp_player.dart';
import '../../../playback/playback_stats.dart';
import '../controllers/controls_controller.dart';
import '../controllers/fullscreen_controller.dart';
import '../controllers/playback_controller.dart';
import '../../../config/preferences.dart';
import '../../../domain/models/media_ref.dart';
import '../../../domain/models/preferences.dart';
import 'audio_menu.dart';
import 'latency_menu.dart';
import 'quality_menu.dart';
import 'speed_menu.dart';

/// Transport controls: play/pause, scrubber, elapsed time, quality, volume,
/// fullscreen.
class PlaybackBar extends ConsumerWidget {
  const PlaybackBar({
    required this.tabId,
    this.theaterMode = false,
    this.onToggleTheaterMode,
    super.key,
  });

  final int tabId;
  final bool theaterMode;
  final VoidCallback? onToggleTheaterMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(
      playbackProvider(tabId).select(
        (s) => (
          hasVideo: s.hasVideo,
          isPlaying: s.isPlaying,
          isLive: s.isLive,
          site: s.video?.site,
          audioTracks: s.audioTracks,
          audio: s.audio,
          playbackRate: s.playbackRate,
          catchingUp: s.catchingUp,
          qualities: s.qualities,
          track: s.track,
          volume: s.volume,
        ),
      ),
    );
    final controller = ref.read(playbackProvider(tabId).notifier);
    final fullscreen = ref.watch(fullscreenProvider);

    // Below this the fixed-width controls outgrow the row and the scrubber's
    // Expanded goes negative, so the optional ones drop out.
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 740;
        return Row(
          children: [
            IconButton.filledTonal(
              onPressed: playback.hasVideo ? controller.togglePlayPause : null,
              tooltip: playback.isPlaying ? 'Pause' : 'Play',
              icon: Icon(playback.isPlaying ? Icons.pause : Icons.play_arrow),
            ),
            const SizedBox(width: 8),
            // A broadcast has no length and no position worth naming, so it gets
            // the one thing a viewer wants to know instead: that this is now.
            if (playback.isLive) ...[
              const _LiveBadge(),
              const Spacer(),
            ] else ...[
              Expanded(child: _Scrubber(tabId)),
            ],
            const SizedBox(width: 8),
            // Only videos with dubs get an audio picker; one entry is noise.
            if (!compact && playback.audioTracks.length > 1)
              AudioMenu(
                tracks: playback.audioTracks,
                current: playback.audio,
                onSelected: controller.selectAudio,
                onOpenChanged: (open) =>
                    ref.read(controlsPinnedProvider(tabId).notifier).pin(open),
              ),
            // Hidden on a broadcast, which has no speed worth choosing.
            if (!compact && !playback.isLive)
              SpeedMenu(
                rates: FvpPlayer.playbackRates,
                current: playback.playbackRate,
                onSelected: controller.setPlaybackRate,
                onOpenChanged: (open) =>
                    ref.read(controlsPinnedProvider(tabId).notifier).pin(open),
              ),
            if (!compact && playback.isLive && playback.site == MediaSite.kick)
              LatencyMenu(
                targets: Preferences.offeredKickLatencyTargets,
                current: ref.watch(
                  preferencesProvider.select((p) => p.kickLatencyTarget),
                ),
                catchingUp: playback.catchingUp,
                goLive: controller.goLive,
                onSelected: ref
                    .read(preferencesProvider.notifier)
                    .setKickLatencyTarget,
                onOpenChanged: (open) =>
                    ref.read(controlsPinnedProvider(tabId).notifier).pin(open),
              ),
            QualityMenu(
              tracks: playback.qualities,
              current: playback.track,
              onSelected: controller.selectTrack,
              onOpenChanged: (open) =>
                  ref.read(controlsPinnedProvider(tabId).notifier).pin(open),
            ),
            _VolumeControl(
              volume: playback.volume,
              onChanged: controller.setVolume,
              onToggleMute: controller.toggleMute,
              compact: compact,
            ),
            if (!fullscreen)
              IconButton(
                onPressed: onToggleTheaterMode,
                tooltip: theaterMode
                    ? 'Exit theater mode'
                    : 'Theater mode',
                icon: Icon(
                  theaterMode
                      ? Icons.crop_landscape
                      : Icons.crop_landscape_outlined,
                ),
              ),
            IconButton(
              onPressed: ref.read(fullscreenProvider.notifier).toggle,
              tooltip: fullscreen ? 'Exit fullscreen (Esc)' : 'Fullscreen (F)',
              icon: Icon(fullscreen ? Icons.fullscreen_exit : Icons.fullscreen),
            ),
          ],
        );
      },
    );
  }
}

class _Scrubber extends ConsumerStatefulWidget {
  const _Scrubber(this.tabId);

  final int tabId;

  @override
  ConsumerState<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends ConsumerState<_Scrubber> {
  /// Set while a drag is in flight so the slider follows the thumb instead of
  /// the player's own position updates.
  double? _scrubbing;

  /// Where the pointer is over the scrubber, for the time preview. Null when
  /// it is somewhere else.
  double? _hoverX;

  /// Material insets a slider's track by half the overlay width at each end
  /// (`BaseSliderTrackShape.getPreferredRect`), and the default overlay is 48
  /// wide. Mapping a pointer straight across the full width would be two
  /// dozen pixels out at both ends — half a minute on a long video.
  static const _trackInset = 24.0;

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(
      playbackProvider(widget.tabId).select(
        (s) => (
          hasVideo: s.hasVideo,
          position: s.position,
          duration: s.duration,
          cachedRanges: s.cachedRanges,
          bufferedTo: s.bufferedTo,
        ),
      ),
    );
    final controller = ref.read(playbackProvider(widget.tabId).notifier);
    final theme = Theme.of(context);

    final durationMs = playback.duration.inMilliseconds;
    final positionMs = playback.position.inMilliseconds
        .clamp(0, durationMs == 0 ? 0 : durationMs)
        .toDouble();
    final enabled = playback.hasVideo && durationMs > 0;
    final sliderMax = durationMs == 0 ? 1.0 : durationMs.toDouble();

    final timeStyle = theme.textTheme.labelMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Row(
      children: [
        Text(
          _format(Duration(milliseconds: (_scrubbing ?? positionMs).round())),
          style: timeStyle,
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => MouseRegion(
              onEnter: (event) =>
                  setState(() => _hoverX = event.localPosition.dx),
              onHover: (event) =>
                  setState(() => _hoverX = event.localPosition.dx),
              onExit: (_) => setState(() => _hoverX = null),
              // Clip.none so the preview can sit above the track, in the
              // scrim's own padding, rather than inside the slider.
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  SliderTheme(
                    // The default secondary track is barely distinguishable from the
                    // inactive one, and a buffer you cannot see is not worth
                    // drawing.
                    data: SliderTheme.of(context).copyWith(
                      secondaryActiveTrackColor: theme.colorScheme.primary
                          .withValues(alpha: 0.35),
                      // Material's Slider draws exactly one secondary stretch, so
                      // it can show the read-ahead but not the disjoint regions
                      // left behind by seeking around. This paints those on top.
                      trackShape: _CachedRangesTrackShape(
                        ranges: playback.cachedRanges,
                        duration: playback.duration,
                      ),
                    ),
                    child: Slider(
                      value: _scrubbing ?? positionMs,
                      max: sliderMax,
                      // How far the read-ahead reaches. Clamped to the track: the
                      // Slider asserts a secondary value inside its own range.
                      secondaryTrackValue: switch (playback.bufferedTo) {
                        final end? =>
                          end.inMilliseconds.clamp(0, durationMs).toDouble(),
                        _ => null,
                      },
                      onChanged: enabled
                          ? (value) => setState(() => _scrubbing = value)
                          : null,
                      onChangeEnd: enabled
                          ? (value) {
                              // Not awaited. `seek` publishes the new position
                              // synchronously before it touches the player, so the
                              // thumb can be handed straight back — waiting for the
                              // whole seek left it pinned to the drag value, and
                              // with a pre-roll on an uncached target that is now
                              // seconds rather than milliseconds.
                              unawaited(
                                controller.seek(
                                  Duration(milliseconds: value.round()),
                                ),
                              );
                              setState(() => _scrubbing = null);
                            }
                          : null,
                    ),
                  ),
                  if (_hoverX case final x? when enabled)
                    Positioned(
                      left: x.clamp(0.0, constraints.maxWidth),
                      bottom: 38,
                      child: FractionalTranslation(
                        // Centred on the pointer rather than starting at
                        // it, so the time sits over the spot it describes.
                        translation: const Offset(-0.5, 0),
                        child: IgnorePointer(
                          child: _HoverTime(
                            label: _format(
                              _timeAt(x, constraints.maxWidth, durationMs),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Text(_format(playback.duration), style: timeStyle),
      ],
    );
  }

  /// The point in the video under a pointer [x] pixels across the scrubber.
  static Duration _timeAt(double x, double width, int durationMs) {
    final usable = width - _trackInset * 2;
    if (usable <= 0 || durationMs <= 0) return Duration.zero;
    final fraction = ((x - _trackInset) / usable).clamp(0.0, 1.0);
    return Duration(milliseconds: (fraction * durationMs).round());
  }

  static String _format(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }
}

/// The timestamp under the pointer, so a click is not a guess.
class _HoverTime extends StatelessWidget {
  const _HoverTime({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Colors.white,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// Draws libmdk's cached regions along the track, past the ordinary
/// Material track underneath.
///
/// Seek forward, let it buffer, then seek back, and there is a stretch of
/// video already held somewhere ahead of the playhead. `secondaryTrackValue`
/// cannot say so — it is a single number — so without this the scrubber
/// claims that region has to be fetched again when it does not.
class _CachedRangesTrackShape extends RoundedRectSliderTrackShape {
  const _CachedRangesTrackShape({required this.ranges, required this.duration});

  final List<CachedRange> ranges;
  final Duration duration;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );

    final total = duration.inMilliseconds;
    final colour = sliderTheme.secondaryActiveTrackColor;
    if (total <= 0 || ranges.isEmpty || colour == null) return;

    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final paint = Paint()..color = colour;

    for (final range in ranges) {
      final from = track.left + track.width * _fraction(range.start, total);
      final to = track.left + track.width * _fraction(range.end, total);
      // Clipped to the right of the thumb. Everything behind it is already
      // painted as the played portion, and washing that over with the cache
      // colour would only muddy the one part of the bar people actually read.
      final left = from > thumbCenter.dx ? from : thumbCenter.dx;
      if (to <= left) continue;
      context.canvas.drawRect(
        Rect.fromLTRB(left, track.top, to, track.bottom),
        paint,
      );
    }
  }

  static double _fraction(Duration at, int total) =>
      (at.inMilliseconds / total).clamp(0.0, 1.0);
}

/// The red dot every streaming service uses to mean "this is happening now".
class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.circle, size: 9, color: Color(0xFFFF0033)),
        const SizedBox(width: 6),
        Text(
          'LIVE',
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
      ],
    );
  }
}

class _VolumeControl extends StatelessWidget {
  const _VolumeControl({
    required this.volume,
    required this.onChanged,
    required this.onToggleMute,
    required this.compact,
  });

  final double volume;
  final ValueChanged<double> onChanged;
  final VoidCallback onToggleMute;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final muted = volume == 0;
    return Row(
      children: [
        IconButton(
          tooltip: muted ? 'Unmute' : 'Mute',
          icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
          onPressed: onToggleMute,
        ),
        // The slider is continuous, so its precision is however many pixels it
        // spans: a longer track is a finer one.
        if (!compact)
          SizedBox(
            width: 160,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              ),
              child: Slider(value: volume, onChanged: onChanged),
            ),
          ),
      ],
    );
  }
}
