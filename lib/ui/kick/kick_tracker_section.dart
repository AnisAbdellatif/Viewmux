import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/kick_tracker_repository.dart';
import '../../domain/models/kick_tracker.dart';
import 'kick_theme.dart';
import 'kick_tracker_controller.dart';

/// KickTracker's figures for the channel, under its header: a collapsed bar
/// until clicked, so nobody pays four requests for a section they never open.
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
      AsyncError(:final error) => Row(
        children: [
          const Icon(Icons.info_outline, color: kickMuted, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              error is KickTrackerException
                  ? error.failure.message
                  : KickTrackerFailure.unreachable.message,
              style: const TextStyle(color: kickMuted),
            ),
          ),
          if (controller.canRetry)
            TextButton(onPressed: controller.load, child: const Text('Retry')),
        ],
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
          _ViewersChart(series: viewers),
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
  const _Heading(this.title, this.caption);
  final String title;
  final String? caption;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 10),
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

// ---- Viewers over time ------------------------------------------------------

class _ViewersChart extends StatefulWidget {
  const _ViewersChart({required this.series});
  final KickTrackerSeries series;

  @override
  State<_ViewersChart> createState() => _ViewersChartState();
}

class _ViewersChartState extends State<_ViewersChart> {
  int? _hover;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 220,
    child: LayoutBuilder(
      builder: (context, box) => Semantics(
        label: _summary(widget.series),
        child: MouseRegion(
          onHover: (e) => setState(
            () => _hover = _ViewersPainter.indexAt(
              widget.series,
              e.localPosition.dx,
              box.maxWidth,
            ),
          ),
          onExit: (_) => setState(() => _hover = null),
          child: CustomPaint(
            size: Size(box.maxWidth, box.maxHeight),
            painter: _ViewersPainter(widget.series, _hover),
          ),
        ),
      ),
    ),
  );
}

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

class _ViewersPainter extends CustomPainter {
  _ViewersPainter(this.s, this.hover);
  final KickTrackerSeries s;
  final int? hover;

  static const _left = 44.0, _bottom = 22.0, _top = 8.0;
  static const _label = TextStyle(color: kickMuted, fontSize: 11);

  static int? indexAt(KickTrackerSeries s, double x, double width) {
    if (s.t.isEmpty || x < _left) return null;
    final t0 = s.t.first, span = math.max(1, s.t.last - t0);
    final t = t0 + (x - _left) / (width - _left) * span;
    var best = 0;
    for (var i = 1; i < s.t.length; i++) {
      if ((s.t[i] - t).abs() < (s.t[best] - t).abs()) best = i;
    }
    return best;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(_left, _top, size.width, size.height - _bottom);
    final t0 = s.t.first, span = math.max(1, s.t.last - t0);
    final top = [...s.avg, ...s.max].nonNulls.fold(0.0, math.max);
    final step = _niceStep(math.max(top, 4) / 4);
    final yMax = step * 4;
    double x(int t) => plot.left + (t - t0) / span * plot.width;
    double y(double v) => plot.bottom - v / yMax * plot.height;

    // Horizontal grid with the count beside it.
    final grid = Paint()
      ..color = kickLine
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final gy = y(step * i);
      canvas.drawLine(Offset(plot.left, gy), Offset(plot.right, gy), grid);
      _text(
        canvas,
        compactCount((step * i).round()),
        Offset(plot.left - 6, gy),
        align: Alignment.centerRight,
      );
    }

    // A label at each local midnight.
    var day = DateTime.fromMillisecondsSinceEpoch(t0 * 1000);
    day = DateTime(day.year, day.month, day.day + 1);
    while (day.millisecondsSinceEpoch ~/ 1000 < s.t.last) {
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

    for (final (from, to) in s.gaps) {
      final cFrom = from.clamp(s.t.first, s.t.last);
      final cTo = to.clamp(s.t.first, s.t.last);
      if (cTo <= cFrom) continue;
      canvas.drawRect(
        Rect.fromLTRB(x(cFrom), plot.top, x(cTo), plot.bottom),
        Paint()..color = kickLine.withValues(alpha: .35),
      );
    }

    // Each run of known values is its own path, so a gap is a break.
    void series(List<double?> values, Paint stroke, {Paint? fill}) {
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
        if (fill != null) {
          final area = Path.from(line)
            ..lineTo(run.last.dx, plot.bottom)
            ..lineTo(run.first.dx, plot.bottom)
            ..close();
          canvas.drawPath(area, fill);
        }
        canvas.drawPath(line, stroke);
        run = [];
      }

      for (var i = 0; i < s.t.length; i++) {
        final v = values[i];
        if (v == null) {
          flush();
        } else {
          if (i > 0) {
            for (final (from, to) in s.gaps) {
              if (from < s.t[i] && to > s.t[i - 1]) {
                flush();
                break;
              }
            }
          }
          run.add(Offset(x(s.t[i]), y(v)));
        }
      }
      flush();
    }

    series(
      s.max,
      Paint()
        ..color = kickGreen.withValues(alpha: .35)
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke,
    );
    series(
      s.avg,
      Paint()
        ..color = kickGreen
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
      fill: Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            kickGreen.withValues(alpha: .28),
            kickGreen.withValues(alpha: 0),
          ],
        ).createShader(plot),
    );

    final i = hover;
    if (i == null) return;
    final hx = x(s.t[i]);
    canvas.drawLine(
      Offset(hx, plot.top),
      Offset(hx, plot.bottom),
      Paint()..color = kickMuted.withValues(alpha: .6),
    );
    if (s.avg[i] case final v?) {
      canvas.drawCircle(Offset(hx, y(v)), 4, Paint()..color = kickGreen);
    }
    final at = DateTime.fromMillisecondsSinceEpoch(s.t[i] * 1000);
    final lines = [
      '${_weekdays[at.weekday - 1]} ${_date(at)}, ${_clock(at)}',
      switch ((s.avg[i], s.max[i])) {
        (final avg?, final max?) =>
          '${groupedCount(avg.round())} avg · ${groupedCount(max.round())} peak',
        (final avg?, null) => '${groupedCount(avg.round())} avg',
        _ => 'Offline or not recorded',
      },
    ];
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
  }) {
    final p = TextPainter(
      text: TextSpan(text: text, style: _label),
      textDirection: TextDirection.ltr,
    )..layout();
    if (maxRight != null &&
        (at - align.alongSize(p.size)).dx + p.width > maxRight) {
      return;
    }
    p.paint(canvas, at - align.alongSize(p.size));
  }

  @override
  bool shouldRepaint(_ViewersPainter old) => old.s != s || old.hover != hover;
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
