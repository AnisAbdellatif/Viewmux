import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/cache_limit.dart';
import '../../../playback/playback_stats.dart';
import '../controllers/playback_controller.dart';
import '../controllers/stats_controller.dart';
import 'speed_menu.dart';

/// The "stats for nerds" overlay.
///
/// Polls rather than watching playback state: the numbers here come from
/// libmdk's `mediaInfo`, which is too expensive to read on every position
/// tick, and a panel that updates once a second reads better than one whose
/// digits flicker five times a second anyway.
class StatsPanel extends ConsumerStatefulWidget {
  const StatsPanel({required this.tabId, super.key});

  final int tabId;

  @override
  ConsumerState<StatsPanel> createState() => _StatsPanelState();
}

class _StatsPanelState extends ConsumerState<StatsPanel> {
  static const _refresh = Duration(seconds: 1);

  Timer? _timer;
  PlaybackStats? _stats;

  /// libmdk's `bitRate` is bytes read over the span of media read so far, not
  /// a wire rate: when a segment lands whole, or the span is momentarily
  /// short, a single reading can be hundreds of times the stream's bitrate
  /// (4000+ Mbps seen). The median of the last ten readings is the figure
  /// that means something.
  static const _window = 10;
  final _recent = <int>[];

  @override
  void initState() {
    super.initState();
    _read();
    _timer = Timer.periodic(_refresh, (_) => _read());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _read() {
    if (!mounted) return;
    final stats = ref.read(playbackProvider(widget.tabId).notifier).stats();
    if (stats?.measuredBitrateKbps case final kbps?) {
      _recent
        ..add(kbps)
        ..removeRange(0, (_recent.length - _window).clamp(0, _window));
    }
    setState(() => _stats = stats);
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    if (stats == null) return const SizedBox.shrink();

    final rows = <(String, String)>[
      ('Video ID', stats.videoId),
      if (stats.track case final track?)
        ('Quality', '${track.label} · ${track.codecLabel}'),
      if (stats.decodedLabel case final decoded?) ('Decoded', decoded),
      ('Codecs', _codecs(stats)),
      if (stats.decoder case final decoder?)
        (
          'Decoder',
          '$decoder${stats.isHardwareDecoded ?? false ? ' (hardware)' : ' (software)'}',
        ),
      if (stats.pixelFormat case final format?) ('Pixel format', format),
      ('Delivery', _delivery(stats)),
      if (stats.container case final container?) ('Container', container),
      ('Bitrate', _bitrate(stats)),
      if (_audioFormat(stats) case final audio?) ('Audio format', audio),
      if (stats.isLive) ...[
        if (stats.rewound case final back?)
          ('Rewound', '${_seconds(back)} behind live'),
        (
          stats.rewound == null
              ? 'Behind newest data read'
              : 'Behind live edge',
          _seconds(stats.liveLag),
        ),
        if (stats.kickLive) ('Playable buffer', _seconds(stats.buffered)),
        ('Automatic live seeks', '${stats.autoLiveSeeks}'),
        if (stats.wallClockLatency case final wall?)
          ('Ingest latency', '${_seconds(wall)} (wall clock)'),
      ] else ...[
        ('Buffer health', '${_seconds(stats.buffered)} forward'),
        ('Cache', _cache(stats)),
        // Shown even at zero: an empty list is the clearest possible signal
        // that the packet cache is not retaining anything.
        ('Cached regions', _cached(stats)),
        ('Position', '${_clock(stats.position)} / ${_clock(stats.duration)}'),
      ],
      if (stats.delivery case final delivery? when delivery.segments > 0) ...[
        ('Download speed', _speed(delivery.bytesPerSecond)),
        if (delivery.firstByte case final wait?)
          ('Response time', '${wait.inMilliseconds} ms'),
        (
          'Segments',
          '${delivery.segments} · ${delivery.cacheHits} from memory',
        ),
        (
          'Recovered',
          '${delivery.retries} retries · ${delivery.resumes} resumed · '
              '${delivery.refreshes} refreshed · ${delivery.failures} failed',
        ),
        if (delivery.rewindAvailable > Duration.zero)
          ('Rewind buffer', _seconds(delivery.rewindAvailable)),
      ],
      ('Stalled (total)', _stalled(stats.stalledTotal, stats.stallCount)),
      (
        'Stalled (last ${stats.stallWindow.inSeconds} s)',
        _stalled(stats.stalledRecent, stats.stallCountRecent),
      ),
      ('Volume', '${(stats.volume * 100).round()}%'),
      // Only when it is not normal: a row that always reads 1x is noise, but
      // a forgotten 2x is exactly the kind of thing this panel is opened to
      // find.
      if (stats.playbackRate != 1)
        ('Speed', SpeedMenu.label(stats.playbackRate)),
    ];

    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: Colors.white70,
      height: 1.5,
    );
    final valueStyle = theme.textTheme.labelSmall?.copyWith(
      color: Colors.white,
      height: 1.5,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  // Without this the row takes the full width it is offered, and
                  // a Column sizes itself to its widest child — so one greedy row
                  // stretched the whole panel across the window. Every other
                  // child here already sizes to its content.
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Stats for nerds',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 48, height: 48),
                  ],
                ),
                const SizedBox(height: 4),
                // Selectable so a video id or codec string can be copied out into
                // a bug report, which is most of what this panel is for.
                SelectionArea(
                  child: Table(
                    columnWidths: const {
                      0: IntrinsicColumnWidth(),
                      1: IntrinsicColumnWidth(),
                    },
                    children: [
                      for (final (label, value) in rows)
                        TableRow(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 14),
                              child: Text(label, style: labelStyle),
                            ),
                            Text(value, style: valueStyle),
                          ],
                        ),
                    ],
                  ),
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
                onPressed: ref
                    .read(statsVisibleProvider(widget.tabId).notifier)
                    .hide,
                icon: const Icon(Icons.close, color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// `vp9 (628) / mp4a (234)` — codec then itag, the way YouTube writes it.
  static String _codecs(PlaybackStats stats) {
    final video = switch (stats.track) {
      final track? => '${track.codecLabel} (${track.formatId})',
      _ => 'unknown',
    };
    final audio = switch (stats.audio) {
      // yt-dlp cannot name a live stream's HLS audio codec without reading a
      // segment, so the itag alone is all there is to show.
      final track? when track.codec == null => '(${track.formatId})',
      final track? => '${track.codecLabel} (${track.formatId})',
      _ => 'muxed',
    };
    return '$video / $audio';
  }

  static String _delivery(PlaybackStats stats) {
    if (stats.isLive) {
      return stats.isLowLatency ? 'HLS · live · low latency' : 'HLS · live';
    }
    return switch (stats.track?.isAdaptive) {
      true => 'HLS',
      false => 'progressive file',
      _ => 'unknown',
    };
  }

  /// What the format claimed against what libmdk is measuring now.
  String _bitrate(PlaybackStats stats) {
    final nominal = stats.track?.bitrateKbps;
    final sorted = [..._recent]..sort();
    // libmdk's figure is unusable on a broadcast: it read 2000–5000 Mbps on a
    // Kick stream whose real download was steady at the nominal rate. Leave
    // it out rather than show a number that is not a measurement of anything
    // the viewer would recognise.
    final measured = stats.isLive || sorted.isEmpty
        ? null
        : sorted[sorted.length ~/ 2];
    final parts = [
      if (nominal != null) '${_mbps(nominal)} nominal',
      if (measured != null) '${_mbps(measured.toDouble())} now (median)',
    ];
    return parts.isEmpty ? 'unknown' : parts.join(' · ');
  }

  static String? _audioFormat(PlaybackStats stats) {
    final channels = stats.audioChannels;
    final rate = stats.audioSampleRate;
    if (channels == null || rate == null || channels <= 0 || rate <= 0) {
      return null;
    }
    return '$channels ch · ${(rate / 1000).toStringAsFixed(1)} kHz';
  }

  /// `3 regions · 1:12 held` — the answer to "is it really cached?".
  static String _cached(PlaybackStats stats) {
    final count = stats.cachedRanges.length;
    if (count == 0) return 'none';
    return '$count ${count == 1 ? 'region' : 'regions'} · '
        '${_clock(stats.cachedTotal)} held';
  }

  static String _cache(PlaybackStats stats) => [
    if (stats.cacheLimit.megabytes case final mb?)
      '${CacheLimit.sizeLabel(mb)} across tabs',
    if (stats.readAheadLimit == null) 'Unlimited',
    if (stats.readAheadLimit case final ahead?) '${_seconds(ahead)} forward',
  ].join(' · ');

  static String _mbps(double kbps) => kbps >= 1000
      ? '${(kbps / 1000).toStringAsFixed(1)} Mbps'
      : '${kbps.round()} kbps';

  static String _stalled(Duration d, int count) =>
      '${_seconds(d)} · $count ${count == 1 ? 'stall' : 'stalls'}';

  static String _speed(double? bytesPerSecond) => bytesPerSecond == null
      ? 'not measured yet'
      : '${(bytesPerSecond * 8 / 1e6).toStringAsFixed(1)} Mbps';

  static String _seconds(Duration d) =>
      '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';

  static String _clock(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }
}
