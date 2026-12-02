import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/kick_tracker_repository.dart';
import '../../domain/models/kick_tracker.dart';
import 'kick_theme.dart';
import 'kick_tracker_controller.dart';

const _chattersColor = Color(0xffb18cff); // KickPlus's chatters line

/// KickTracker's figures for the channel, under its header: a collapsed bar
/// until clicked, so nobody pays for requests in a section they never open.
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
        child: Text(switch (error) {
          KickTrackerException(:final failure) => failure.message,
          _ => KickTrackerFailure.unreachable.message,
        }, style: const TextStyle(color: kickMuted)),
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
    final cur = stats.current;
    final prev = stats.previous;
    final since = stats.currentSince;
    final caption = since != null
        ? 'only since ${_date(since.toLocal())}'
        : stats.previous != null
        ? 'compared with the 30 days before'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LiveSection(slug: stats.slug),
        if (stats.streams != null) ...[
          _Heading('Last 30 days', caption, top: 0),
          _StatGrid(
            cards: [
              _StatCard(
                'Streams',
                Icons.videocam_outlined,
                groupedCount(cur.streams),
                percentChange(cur.streams, prev?.streams),
              ),
              _StatCard(
                'Airtime',
                Icons.schedule,
                _duration(cur.airtime),
                percentChange(cur.airtime.inSeconds, prev?.airtime.inSeconds),
              ),
              if (cur.avgViewers case final avgViewers?)
                _StatCard(
                  'Avg viewers',
                  Icons.visibility_outlined,
                  groupedCount(avgViewers.round()),
                  percentChange(avgViewers, prev?.avgViewers),
                ),
              if (cur.peakViewers case final peakViewers?)
                _StatCard(
                  'Peak viewers',
                  Icons.show_chart,
                  groupedCount(peakViewers),
                  percentChange(peakViewers, prev?.peakViewers),
                ),
              if (cur.hoursWatched case final hoursWatched?)
                _StatCard(
                  'Hours watched',
                  Icons.hourglass_bottom,
                  compactCount(hoursWatched.round()),
                  percentChange(hoursWatched, prev?.hoursWatched),
                ),
              if (cur.followerGain case final g?)
                _StatCard(
                  'Follower gain',
                  Icons.person_add_alt,
                  '${g > 0 ? '+' : ''}${groupedCount(g)}',
                  percentChange(g, prev?.followerGain),
                ),
              if (cur.messages case final messages?)
                _StatCard(
                  'Messages',
                  Icons.chat_bubble_outline,
                  compactCount(messages),
                  percentChange(messages, prev?.messages),
                ),
              if (cur.avgUniqueChatters case final avgUniqueChatters?)
                _StatCard(
                  'Avg unique chatters / stream',
                  Icons.people_outline,
                  groupedCount(avgUniqueChatters.round()),
                  percentChange(avgUniqueChatters, prev?.avgUniqueChatters),
                ),
              if (cur.messagesPerHour case final messagesPerHour?)
                _StatCard(
                  'Messages per hour live',
                  Icons.speed,
                  groupedCount(messagesPerHour.round()),
                  percentChange(messagesPerHour, prev?.messagesPerHour),
                ),
            ],
          ),
        ],
        if (stats.streams == null)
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
    final idx = [
      for (var i = 0; i < v.t.length; i++)
        if (v.t[i] >= from) i,
    ];

    final slicedT = [for (final i in idx) v.t[i]];
    final slicedViewers = [for (final i in idx) v.avg[i]];
    final slicedChatters = chatters == null
        ? null
        : [for (final i in idx) chatters[i]?.toDouble()];

    final avgNonNull = v.avg.nonNulls;
    final viewersCount =
        live.viewersNow ??
        (avgNonNull.isNotEmpty ? avgNonNull.last.round() : null);
    final chattersNonNull = chatters?.nonNulls;
    final chattersCount =
        (chattersNonNull != null && chattersNonNull.isNotEmpty)
        ? chattersNonNull.last
        : null;
    final viewersLabel = viewersCount != null
        ? groupedCount(viewersCount)
        : null;
    final chattersLabel = chattersCount != null
        ? groupedCount(chattersCount)
        : null;

    final chartData = _ChartData(
      t: slicedT,
      from: from,
      to: to,
      gaps: v.gaps,
      left: [(values: slicedViewers, color: kickGreen, width: 2, fill: true)],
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
            _Legend(color: kickGreen, text: '${viewersLabel ?? '—'} viewers'),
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

class _StatGrid extends StatelessWidget {
  const _StatGrid({required this.cards});
  final List<_StatCard> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final cols = math.max(1, (constraints.maxWidth + 12) ~/ (220 + 12));
      final width = (constraints.maxWidth - 12 * (cols - 1)) / cols;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [for (final c in cards) SizedBox(width: width, child: c)],
      );
    },
  );
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.label, this.icon, this.value, this.change);
  final String label;
  final IconData icon;
  final String value;
  final double? change;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label:
        '$label $value${change == null ? '' : ', ${change!.toStringAsFixed(1)} percent vs previous'}',
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: kickPage,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kickLine),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ColoredBox(color: kickGreen, child: SizedBox(height: 3)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: kickGreen.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SizedBox(
                          width: 32,
                          height: 32,
                          child: Icon(icon, color: kickGreen, size: 18),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kickMuted,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Scaled down rather than clipped on a phone-narrow page.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (change != null) ...[
                    const SizedBox(height: 10),
                    _TrendPill(change!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TrendPill extends StatelessWidget {
  const _TrendPill(this.change);
  final double change;

  @override
  Widget build(BuildContext context) {
    final color = change > 0
        ? kickGreen
        : change < 0
        ? kickRed
        : kickMuted;
    final icon = change > 0
        ? Icons.trending_up
        : change < 0
        ? Icons.trending_down
        : Icons.trending_flat;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: color.withValues(alpha: .15),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: color),
                  const SizedBox(width: 4),
                  Text(
                    '${change.abs().toStringAsFixed(1)}%',
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'vs previous',
            style: TextStyle(color: kickMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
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
    final top = [for (final line in d.left) ...line.values].nonNulls
        .fold(0.0, math.max);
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
          canvas.drawCircle(
            Offset(hx, yLeft(v)),
            4,
            Paint()..color = line.color,
          );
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

// ---- Formats ----------------------------------------------------------------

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
