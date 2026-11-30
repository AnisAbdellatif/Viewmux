import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/kick_tracker_repository.dart';
import '../../domain/models/kick_tracker.dart';
import 'kick_theme.dart';
import 'kick_tracker_controller.dart';

const _chattersColor = Color(0xffb18cff); // KickPlus's chatters line

/// KickTracker's figures for the channel, under its header: a collapsed bar
/// until clicked, so nobody pays four requests for a section they never open.
/// While live, the top chart refreshes once a minute, and only while the
/// section is expanded.
/// Not built at all while "Show KickTracker stats" is off. Both builds draw it.
class KickTrackerSection extends ConsumerStatefulWidget {
  const KickTrackerSection({required this.slug, super.key});
  final String slug;

  @override
  ConsumerState<KickTrackerSection> createState() => _KickTrackerSectionState();
}

class _KickTrackerSectionState extends ConsumerState<KickTrackerSection> {
  bool _expanded = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(kickTrackerEnabledProvider)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: kickSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              expanded: _expanded,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _toggle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.insights, color: kickGreen, size: 20),
                      const SizedBox(width: 10),
                      const Text(
                        'Channel stats',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'from KickTracker',
                        style: TextStyle(color: kickMuted, fontSize: 13),
                      ),
                      const Spacer(),
                      AnimatedRotation(
                        turns: _expanded ? .5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: const Icon(Icons.expand_more, color: kickMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                      child: _Body(slug: widget.slug),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.slug});
  final String slug;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  @override
  void initState() {
    super.initState();
    // After the frame, once build has watched the provider: a load started
    // on an autoDispose provider nobody watches yet could be thrown away.
    // Re-opening after a failure asks again; after a success it is free.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(kickTrackerStatsProvider(widget.slug).notifier).load();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = kickTrackerStatsProvider(widget.slug);
    final controller = ref.read(provider.notifier);
    return switch (ref.watch(provider)) {
      AsyncData(value: final stats?) => _Stats(stats: stats),
      AsyncError(:final error) => _Failure(
        error,
        onRetry: controller.canRetry ? controller.load : null,
      ),
      _ => const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(
          color: kickGreen,
          backgroundColor: kickLine,
        ),
      ),
    };
  }
}

class _Failure extends StatelessWidget {
  const _Failure(this.error, {this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.info_outline, color: kickMuted, size: 18),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          switch (error) {
            KickTrackerException(:final failure) => failure.message,
            _ => KickTrackerFailure.unreachable.message,
          },
          style: const TextStyle(color: kickMuted),
        ),
      ),
      if (onRetry != null)
        TextButton(onPressed: onRetry, child: const Text('Retry')),
    ],
  );
}

class _Stats extends StatelessWidget {
  const _Stats({required this.stats});
  final KickTrackerStats stats;

  @override
  Widget build(BuildContext context) {
    final counted = stats.counted.toList();
    final airtime = counted.fold(Duration.zero, (a, s) => a + s.airtime);
    // Average over the streams that recorded viewers: Σ hours watched over
    // their airtime. Unknown figures are left out, never counted as zero.
    final watched = counted.where((s) => s.hoursWatched != null);
    final watchedHours = watched.fold(0.0, (a, s) => a + s.hoursWatched!);
    final watchedAirtime = watched.fold(
      0.0,
      (a, s) => a + s.airtime.inSeconds / 3600,
    );
    final peaks = counted.map((s) => s.peakViewers).nonNulls;
    final streams = stats.streams;
    final viewers = stats.viewers;
    final heatmap = stats.heatmap;
    final window = stats.streamsCapped
        ? 'latest ${KickTrackerStats.streamsLimit} streams'
        : 'last 30 days';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LiveSection(slug: stats.slug),
        if (streams != null)
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _Tile('Streams', '${counted.length}', window),
              _Tile('Airtime', _duration(airtime), window),
              _Tile(
                'Avg viewers',
                watchedAirtime > 0
                    ? groupedCount((watchedHours / watchedAirtime).round())
                    : '—',
                'across streams',
              ),
              _Tile(
                'Peak viewers',
                peaks.isEmpty ? '—' : groupedCount(peaks.reduce(math.max)),
                window,
              ),
              _Tile(
                'Hours watched',
                watched.isEmpty ? '—' : compactCount(watchedHours.round()),
                window,
              ),
            ],
          ),
        if (viewers != null && viewers.hasData) ...[
          const _Heading('Viewers', 'last 7 days, your time'),
          _Chart(data: _weekChart(viewers)),
        ],
        if (streams != null && streams.isNotEmpty) ...[
          const _Heading('Recent streams', null),
          _StreamList(streams: streams.take(8).toList()),
        ],
        if (heatmap != null && heatmap.any((r) => r.any((v) => v != null))) ...[
          _Heading(
            'When they stream',
            'average viewers by hour, ${stats.timezone ?? 'UTC'}',
          ),
          _Heatmap(values: heatmap),
        ],
        if (streams == null && viewers == null && heatmap == null)
          const Text(
            'KickTracker has nothing to show for this channel yet.',
            style: TextStyle(color: kickMuted),
          ),
        if (stats.trackedSince case final since?)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              'Tracked since ${_date(since.toLocal())}. Gaps are stretches '
              'KickTracker was not recording.',
              style: const TextStyle(color: kickMuted, fontSize: 12),
            ),
          ),
      ],
    );
  }
}

/// KickPlus's live chart: viewers and active chatters over the last few
/// minutes, refreshed by [kickTrackerLiveProvider] while the channel is live.
/// Built only while the section is expanded, which is what keeps the refresh
/// running only while someone can see it.
class _LiveSection extends ConsumerStatefulWidget {
  const _LiveSection({required this.slug});
  final String slug;

  @override
  ConsumerState<_LiveSection> createState() => _LiveSectionState();
}

class _LiveSectionState extends ConsumerState<_LiveSection> {
  int _window = KickTrackerLive.defaultWindow;

  @override
  Widget build(BuildContext context) {
    final provider = kickTrackerLiveProvider(widget.slug);
    final controller = ref.read(provider.notifier);
    return switch (ref.watch(provider)) {
      AsyncData(:final value) when !value.live => const Padding(
        padding: EdgeInsets.only(bottom: 16),
        child: Row(
          children: [
            Icon(Icons.sensors_off, color: kickMuted, size: 18),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Not live right now. Live viewers and chatters show here while the channel streams.',
                style: TextStyle(color: kickMuted),
              ),
            ),
          ],
        ),
      ),
      AsyncData(:final value)
          when value.viewers == null || !value.viewers!.hasData =>
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Heading('Live now', null, top: 0),
            Text(
              'No readings for this stream yet. KickTracker reads once a minute.',
              style: TextStyle(color: kickMuted),
            ),
            SizedBox(height: 16),
          ],
        ),
      AsyncData(:final value) => _live(value),
      AsyncError(:final error) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _Failure(
          error,
          onRetry: controller.canRetry ? controller.retry : null,
        ),
      ),
      _ => const Padding(
        padding: EdgeInsets.only(bottom: 16),
        child: LinearProgressIndicator(
          color: kickGreen,
          backgroundColor: kickLine,
        ),
      ),
    };
  }

  Widget _live(KickTrackerLive live) {
    final v = live.viewers!;
    final chatters = live.chatters[_window];
    final to = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final from = to - _window * 60;
    final idx = [for (var i = 0; i < v.t.length; i++) if (v.t[i] >= from) i];

    final slicedT = [for (final i in idx) v.t[i]];
    final slicedViewers = [for (final i in idx) v.avg[i]];
    final slicedChatters = chatters == null
        ? null
        : [for (final i in idx) chatters[i]?.toDouble()];

    final avgNonNull = v.avg.nonNulls;
    final viewersCount =
        live.viewersNow ?? (avgNonNull.isNotEmpty ? avgNonNull.last.round() : null);
    final chattersNonNull = chatters?.nonNulls;
    final chattersCount =
        (chattersNonNull != null && chattersNonNull.isNotEmpty)
            ? chattersNonNull.last
            : null;
    final viewersLabel =
        viewersCount != null ? groupedCount(viewersCount) : null;
    final chattersLabel =
        chattersCount != null ? groupedCount(chattersCount) : null;

    final chartData = _ChartData(
      t: slicedT,
      from: from,
      to: to,
      gaps: v.gaps,
      axis: _TimeAxis.minutes,
      left: [
        (
          values: slicedViewers,
          color: kickGreen,
          width: 2,
          fill: true,
        ),
      ],
      right: slicedChatters == null
          ? null
          : (
              values: slicedChatters,
              color: _chattersColor,
              width: 2,
              fill: false,
            ),
      tooltip: (j) {
        final viewer = slicedViewers[j];
        final c = chatters?[idx[j]];
        return [
          _clock(DateTime.fromMillisecondsSinceEpoch(slicedT[j] * 1000)),
          if (viewer != null)
            '${groupedCount(viewer.round())} viewers'
          else
            'Viewers not recorded',
          if (chatters != null)
            if (c != null)
              '${groupedCount(c)} chatters in $_window min'
            else
              'Chatters not recorded',
        ];
      },
      semantics: [
        'Live viewers and active chatters over the last $_window minutes',
        if (viewersLabel != null) 'now $viewersLabel viewers',
        if (chattersLabel != null) '$chattersLabel chatters',
      ].join(', '),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Heading(
          'Live now',
          'viewers and active chatters, last $_window minutes',
          top: 0,
        ),
        // A Wrap, not a Row: the web build can be phone-narrow.
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _Legend(
              color: kickGreen,
              text: '${viewersLabel ?? '—'} viewers',
            ),
            _Legend(
              color: _chattersColor,
              text: '${chattersLabel ?? '—'} chatters',
            ),
            SegmentedButton<int>(
              segments: [
                for (final w in KickTrackerLive.windows)
                  ButtonSegment(value: w, label: Text('${w}m')),
              ],
              selected: {_window},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _window = s.first),
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: kickMuted,
                selectedForegroundColor: Colors.black,
                selectedBackgroundColor: kickGreen,
                side: const BorderSide(color: kickLine),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _Chart(data: chartData, height: 180),
        if (chatters == null)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'KickTracker has no chatter counts for this stream.',
              style: TextStyle(color: kickMuted, fontSize: 12),
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: const SizedBox(width: 10, height: 10),
      ),
      const SizedBox(width: 6),
      Text(
        text,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    ],
  );
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, this.caption);
  final String label, value, caption;

  @override
  Widget build(BuildContext context) => Container(
    width: 150,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: kickPage,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: kickLine),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: kickMuted, fontSize: 12)),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            color: kickGreen,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(caption, style: const TextStyle(color: kickMuted, fontSize: 11)),
      ],
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.caption, {this.top = 24});
  final String title;
  final String? caption;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: top, bottom: 10),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          if (caption != null)
            TextSpan(
              text: '  $caption',
              style: const TextStyle(color: kickMuted, fontSize: 12),
            ),
        ],
      ),
    ),
  );
}

// ---- Chart ------------------------------------------------------------------

enum _TimeAxis { days, minutes }

/// One line on a [_Chart], its values aligned with the chart's `t`.
typedef _Line = ({List<double?> values, Color color, double width, bool fill});

/// What a [_Chart] draws: readings at [t] (unix seconds) placed over
/// [from]..[to], [left] lines on one scale (left axis) and optionally [right]
/// on its own (right axis), with [gaps] shaded and breaking the lines.
final class _ChartData {
  const _ChartData({
    required this.t,
    required this.from,
    required this.to,
    required this.left,
    required this.axis,
    required this.tooltip,
    required this.semantics,
    this.right,
    this.gaps = const [],
  });
  final List<int> t;
  final int from, to;
  final List<_Line> left;
  final _Line? right;
  final List<(int, int)> gaps;
  final _TimeAxis axis;
  /// The tooltip's lines for reading [i].
  final List<String> Function(int i) tooltip;
  final String semantics;
}

class _Chart extends StatefulWidget {
  const _Chart({required this.data, this.height = 220});
  final _ChartData data;
  final double height;

  @override
  State<_Chart> createState() => _ChartState();
}

class _ChartState extends State<_Chart> {
  int? _hover;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: LayoutBuilder(
      builder: (context, box) => Semantics(
        label: widget.data.semantics,
        child: MouseRegion(
          onHover: (e) => setState(
            () => _hover = _ChartPainter.indexAt(
              widget.data,
              e.localPosition.dx,
              box.maxWidth,
            ),
          ),
          onExit: (_) => setState(() => _hover = null),
          child: CustomPaint(
            size: Size(box.maxWidth, box.maxHeight),
            painter: _ChartPainter(widget.data, _hover),
          ),
        ),
      ),
    ),
  );
}

_ChartData _weekChart(KickTrackerSeries s) => _ChartData(
  t: s.t,
  from: s.t.first,
  to: s.t.last,
  gaps: s.gaps,
  axis: _TimeAxis.days,
  left: [
    (
      values: s.max,
      color: kickGreen.withValues(alpha: .35),
      width: 1,
      fill: false,
    ),
    (values: s.avg, color: kickGreen, width: 2, fill: true),
  ],
  tooltip: (i) {
    final at = DateTime.fromMillisecondsSinceEpoch(s.t[i] * 1000);
    return [
      '${_weekdays[at.weekday - 1]} ${_date(at)}, ${_clock(at)}',
      switch ((s.avg[i], s.max[i])) {
        (final avg?, final max?) =>
          '${groupedCount(avg.round())} avg · ${groupedCount(max.round())} peak',
        (final avg?, null) => '${groupedCount(avg.round())} avg',
        _ => 'Offline or not recorded',
      },
    ];
  },
  semantics: _summary(s),
);

String _summary(KickTrackerSeries s) {
  final avg = s.avg.nonNulls;
  final peak = s.max.nonNulls;
  return [
    'Viewers over the last 7 days',
    if (avg.isNotEmpty)
      'average ${groupedCount((avg.reduce((a, b) => a + b) / avg.length).round())}',
    if (peak.isNotEmpty) 'peak ${groupedCount(peak.reduce(math.max).round())}',
  ].join(', ');
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.d, this.hover);
  final _ChartData d;
  final int? hover;

  static const _left = 44.0, _bottom = 22.0, _top = 8.0, _rightAxis = 40.0;
  static const _label = TextStyle(color: kickMuted, fontSize: 11);

  static int? indexAt(_ChartData d, double x, double width) {
    if (d.t.isEmpty || x < _left) return null;
    final plotWidth = width - _left - (d.right == null ? 0.0 : _rightAxis);
    if (plotWidth <= 0) return null;
    final span = math.max(1, d.to - d.from);
    final t = d.from + (x - _left) / plotWidth * span;
    var best = 0;
    for (var i = 1; i < d.t.length; i++) {
      if ((d.t[i] - t).abs() < (d.t[best] - t).abs()) best = i;
    }
    return best;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      _left,
      _top,
      size.width - (d.right == null ? 0.0 : _rightAxis),
      size.height - _bottom,
    );
    final span = math.max(1, d.to - d.from);
    final top = [
      for (final line in d.left) ...line.values,
    ].nonNulls.fold(0.0, math.max);
    final step = _niceStep(math.max(top, 4) / 4);
    final yMax = step * 4;
    double x(int t) => plot.left + (t - d.from) / span * plot.width;
    double yLeft(double v) => plot.bottom - v / yMax * plot.height;

    // Horizontal grid with the count beside it.
    final grid = Paint()
      ..color = kickLine
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final gy = yLeft(step * i);
      canvas.drawLine(Offset(plot.left, gy), Offset(plot.right, gy), grid);
      _text(
        canvas,
        compactCount((step * i).round()),
        Offset(plot.left - 6, gy),
        align: Alignment.centerRight,
      );
    }

    // Right scale (if d.right): its own top/step/yMax
    double Function(double)? yRight;
    if (d.right case final right?) {
      final rTop = right.values.nonNulls.fold(0.0, math.max);
      final rStep = _niceStep(math.max(rTop, 4) / 4);
      final rYMax = rStep * 4;
      yRight = (double v) => plot.bottom - v / rYMax * plot.height;
      for (var i = 0; i <= 4; i++) {
        final gy = yLeft(step * i);
        _text(
          canvas,
          compactCount((rStep * i).round()),
          Offset(plot.right + 6, gy),
          align: Alignment.centerLeft,
          style: TextStyle(color: right.color, fontSize: 11),
        );
      }
    }

    // X axis labels
    switch (d.axis) {
      case _TimeAxis.days:
        var day = DateTime.fromMillisecondsSinceEpoch(d.from * 1000);
        day = DateTime(day.year, day.month, day.day + 1);
        while (day.millisecondsSinceEpoch ~/ 1000 < d.to) {
          final dx = x(day.millisecondsSinceEpoch ~/ 1000);
          canvas.drawLine(Offset(dx, plot.top), Offset(dx, plot.bottom), grid);
          _text(
            canvas,
            '${_weekdays[day.weekday - 1]} ${day.day}',
            Offset(dx + 4, plot.bottom + 4),
            align: Alignment.topLeft,
            maxRight: size.width,
          );
          day = DateTime(day.year, day.month, day.day + 1);
        }
      case _TimeAxis.minutes:
        _text(
          canvas,
          '-${((d.to - d.from) / 60).round()} min',
          Offset(plot.left, plot.bottom + 4),
          align: Alignment.topLeft,
        );
        _text(
          canvas,
          'now',
          Offset(plot.right, plot.bottom + 4),
          align: Alignment.topRight,
        );
    }

    for (final (from, to) in d.gaps) {
      final cFrom = from.clamp(d.from, d.to);
      final cTo = to.clamp(d.from, d.to);
      if (cTo <= cFrom) continue;
      canvas.drawRect(
        Rect.fromLTRB(x(cFrom), plot.top, x(cTo), plot.bottom),
        Paint()..color = kickLine.withValues(alpha: .35),
      );
    }

    // Each run of known values is its own path, so a gap is a break.
    void series(
      List<double?> values,
      Color color,
      double width,
      bool fill,
      double Function(double) y,
    ) {
      final stroke = Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final fillPaint = fill
          ? (Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withValues(alpha: .28),
                color.withValues(alpha: 0),
              ],
            ).createShader(plot))
          : null;

      var run = <Offset>[];
      void flush() {
        if (run.isEmpty) return;
        if (run.length == 1) {
          canvas.drawCircle(
            run.single,
            stroke.strokeWidth + 1,
            Paint()..color = stroke.color,
          );
          run = [];
          return;
        }
        final line = Path()..addPolygon(run, false);
        if (fillPaint != null) {
          final area = Path.from(line)
            ..lineTo(run.last.dx, plot.bottom)
            ..lineTo(run.first.dx, plot.bottom)
            ..close();
          canvas.drawPath(area, fillPaint);
        }
        canvas.drawPath(line, stroke);
        run = [];
      }

      for (var i = 0; i < d.t.length; i++) {
        final v = i < values.length ? values[i] : null;
        if (v == null) {
          flush();
        } else {
          if (i > 0) {
            for (final (from, to) in d.gaps) {
              if (from < d.t[i] && to > d.t[i - 1]) {
                flush();
                break;
              }
            }
          }
          run.add(Offset(x(d.t[i]), y(v)));
        }
      }
      flush();
    }

    if (d.t.isNotEmpty) {
      for (final line in d.left) {
        series(line.values, line.color, line.width, line.fill, yLeft);
      }
      if (d.right case final right?) {
        series(right.values, right.color, right.width, right.fill, yRight!);
      }
    }

    final i = hover;
    if (i == null || i >= d.t.length) return;
    final hx = x(d.t[i]);
    canvas.drawLine(
      Offset(hx, plot.top),
      Offset(hx, plot.bottom),
      Paint()..color = kickMuted.withValues(alpha: .6),
    );
    for (final line in d.left) {
      if (line.width >= 2 && i < line.values.length) {
        if (line.values[i] case final v?) {
          canvas.drawCircle(Offset(hx, yLeft(v)), 4, Paint()..color = line.color);
        }
      }
    }
    if (d.right case final right?) {
      if (right.width >= 2 && i < right.values.length) {
        if (right.values[i] case final v?) {
          canvas.drawCircle(
            Offset(hx, yRight!(v)),
            4,
            Paint()..color = right.color,
          );
        }
      }
    }
    final lines = d.tooltip(i);
    final painter = TextPainter(
      text: TextSpan(
        text: lines.join('\n'),
        style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.4),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final box = Size(painter.width + 16, painter.height + 12);
    // Beside the guide, flipped to its left near the right edge.
    final bx = math.max(
      0.0,
      hx + 10 + box.width > size.width ? hx - 10 - box.width : hx + 10,
    );
    final rect = RRect.fromRectAndRadius(
      Offset(bx, plot.top) & box,
      const Radius.circular(6),
    );
    canvas
      ..drawRRect(rect, Paint()..color = kickPage)
      ..drawRRect(
        rect,
        Paint()
          ..color = kickLine
          ..style = PaintingStyle.stroke,
      );
    painter.paint(canvas, Offset(bx + 8, plot.top + 6));
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at, {
    required Alignment align,
    double? maxRight,
    TextStyle? style,
  }) {
    final p = TextPainter(
      text: TextSpan(text: text, style: style ?? _label),
      textDirection: TextDirection.ltr,
    )..layout();
    if (maxRight != null &&
        (at - align.alongSize(p.size)).dx + p.width > maxRight) {
      return;
    }
    p.paint(canvas, at - align.alongSize(p.size));
  }

  @override
  bool shouldRepaint(_ChartPainter old) => old.d != d || old.hover != hover;
}

/// 1, 2, 2.5 or 5 times a power of ten, at least [raw].
double _niceStep(double raw) {
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  for (final m in const [1, 2, 2.5, 5, 10]) {
    if (m * mag >= raw) return m * mag;
  }
  return 10 * mag;
}

// ---- Recent streams ---------------------------------------------------------

class _StreamList extends StatelessWidget {
  const _StreamList({required this.streams});
  final List<KickTrackerStream> streams;

  @override
  Widget build(BuildContext context) {
    final top = streams.map((s) => s.peakViewers ?? 0).fold(1, math.max);
    return Column(
      children: [
        for (final s in streams)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Text(
                    _date(s.startedAt.toLocal()),
                    style: const TextStyle(color: kickMuted, fontSize: 13),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              s.category ?? 'No category',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (s.live) const _Badge('LIVE', kickGreen),
                          if (s.excluded) const _Badge('EXCLUDED', kickMuted),
                        ],
                      ),
                      Text(
                        [
                          _duration(s.airtime),
                          if (s.messages case final m?)
                            '${compactCount(m)} messages',
                          if (s.uniqueChatters case final c?)
                            '${compactCount(c)} chatters',
                        ].join(' · '),
                        style: const TextStyle(color: kickMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: Tooltip(
                    message: s.peakViewers == null
                        ? 'Viewers not recorded'
                        : '${groupedCount(s.avgViewers?.round() ?? 0)} average'
                              ' · ${groupedCount(s.peakViewers!)} peak',
                    child: _Bar(
                      avg: (s.avgViewers ?? 0) / top,
                      peak: (s.peakViewers ?? 0) / top,
                      label: s.avgViewers == null
                          ? '—'
                          : compactCount(s.avgViewers!.round()),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 6),
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Colors.black,
        fontSize: 10,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

/// The average as a solid bar over the peak as a faint one, both against
/// the busiest stream in the list.
class _Bar extends StatelessWidget {
  const _Bar({required this.avg, required this.peak, required this.label});
  final double avg, peak;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: SizedBox(
          height: 10,
          child: Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: kickLine,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              FractionallySizedBox(
                widthFactor: peak.clamp(0, 1),
                child: Container(
                  decoration: BoxDecoration(
                    color: kickGreen.withValues(alpha: .3),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
              FractionallySizedBox(
                widthFactor: avg.clamp(0, 1),
                child: Container(
                  decoration: BoxDecoration(
                    color: kickGreen,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      SizedBox(
        width: 48,
        child: Text(
          label,
          textAlign: TextAlign.right,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ],
  );
}

// ---- Weekday × hour heatmap -------------------------------------------------

class _Heatmap extends StatelessWidget {
  const _Heatmap({required this.values});
  final List<List<int?>> values;

  @override
  Widget build(BuildContext context) {
    final top = values.expand((r) => r).nonNulls.fold(1, math.max);
    const label = TextStyle(color: kickMuted, fontSize: 11);
    return Column(
      children: [
        for (var d = 0; d < 7; d++)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              children: [
                SizedBox(width: 36, child: Text(_weekdays[d], style: label)),
                for (var h = 0; h < 24; h++)
                  Expanded(
                    child: Tooltip(
                      message:
                          '${_weekdays[d]} ${h.toString().padLeft(2, '0')}:00 · '
                          '${switch (values[d][h]) {
                            final v? => '${groupedCount(v)} avg viewers',
                            null => 'no readings',
                          }}',
                      child: Container(
                        height: 18,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: switch (values[d][h]) {
                            null => kickPage,
                            // Floor of .12 so the quietest hour on air still
                            // reads apart from an hour with no readings.
                            final v => Color.lerp(
                              kickLine,
                              kickGreen,
                              .12 + .88 * v / top,
                            ),
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Row(
          children: [
            const SizedBox(width: 36),
            for (var h = 0; h < 24; h++)
              Expanded(
                child: Text(
                  h % 6 == 0 ? '${h.toString().padLeft(2, '0')}h' : '',
                  style: label,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ---- Formats ----------------------------------------------------------------

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _date(DateTime d) => '${d.day} ${_months[d.month - 1]}';

String _clock(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _duration(Duration d) => d.inHours > 0
    ? '${d.inHours}h ${d.inMinutes.remainder(60)}m'
    : '${d.inMinutes}m';
