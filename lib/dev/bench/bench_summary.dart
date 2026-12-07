import 'dart:convert';
import 'dart:math' as math;

typedef Json = Map<String, Object?>;

/// The records one probe run printed: its JSON lines, in order. Flutter's own
/// build and engine output is everything else, and is dropped.
List<Json> parseProbeOutput(String text) {
  final records = <Json>[];
  for (final line in const LineSplitter().convert(text)) {
    if (!line.startsWith('{')) continue;
    try {
      if (jsonDecode(line) case final Map<String, dynamic> map) {
        records.add(map);
      }
    } on FormatException {
      // A line cut short by a kill is not a record.
    }
  }
  return records;
}

/// One seek, reduced from the probe's `beforeSeek` / `afterSeek` pair and its
/// trace. Times are milliseconds from the request.
///
/// [resumeMs] is the figure to compare seeks by: when playback was first seen
/// moving near the target, to the 200 ms the position is published at.
final class SeekSample {
  const SeekSample({
    required this.targetMs,
    required this.fromMs,
    required this.bufferBeforeMs,
    required this.inBuffer,
    required this.flushed,
    required this.stalls,
    this.resumeMs,
    this.settledMs,
    this.seekCallMs,
    this.landedMs,
    this.holdMs,
    this.bufferMinMs,
  });

  factory SeekSample.fromJson(Json j) => SeekSample(
    targetMs: j['targetMs']! as int,
    fromMs: j['fromMs']! as int,
    bufferBeforeMs: j['bufferBeforeMs']! as int,
    inBuffer: j['inBuffer']! as bool,
    flushed: j['flushed']! as bool,
    stalls: j['stalls']! as int,
    resumeMs: j['resumeMs'] as int?,
    settledMs: j['settledMs'] as int?,
    seekCallMs: j['seekCallMs'] as int?,
    landedMs: j['landedMs'] as int?,
    holdMs: j['holdMs'] as int?,
    bufferMinMs: j['bufferMinMs'] as int?,
  );

  final int targetMs;
  final int fromMs;
  final int bufferBeforeMs;

  /// A forward target that lay inside the read-ahead when the seek began.
  final bool inBuffer;

  /// The buffer was emptied by the seek (the demuxer repositioned), as against
  /// seeking in place.
  final bool flushed;

  /// Stalls counted between the request and the confirmed movement.
  final int stalls;
  final int? resumeMs;

  /// When the second movement was seen: `resumeMs` plus the confirmation.
  final int? settledMs;

  /// How long the native seek call took to return.
  final int? seekCallMs;

  /// Where playback really started; compare with [targetMs].
  final int? landedMs;

  /// How long the pre-roll hold lasted, when there was one.
  final int? holdMs;

  /// The lowest read-ahead seen in the 15 s after the request.
  final int? bufferMinMs;

  bool get backward => targetMs < fromMs;

  String get kind => backward
      ? 'backward'
      : inBuffer
      ? 'forward, in buffer'
      : 'forward, past buffer';

  /// Negative when playback started before the target.
  int? get landErrMs => landedMs == null ? null : landedMs! - targetMs;

  Json toJson() => {
    'targetMs': targetMs,
    'fromMs': fromMs,
    'bufferBeforeMs': bufferBeforeMs,
    'inBuffer': inBuffer,
    'flushed': flushed,
    'stalls': stalls,
    'resumeMs': ?resumeMs,
    'settledMs': ?settledMs,
    'seekCallMs': ?seekCallMs,
    'landedMs': ?landedMs,
    'holdMs': ?holdMs,
    'bufferMinMs': ?bufferMinMs,
  };
}

SeekSample? _sample(Json before, Json after) {
  final target = after['targetMs'];
  final from = before['positionMs'];
  if (target is! int || from is! int) return null;
  final trace = [
    for (final m in (after['trace'] as List<Object?>? ?? const []))
      if (m is List<Object?> && m.length >= 4) m,
  ];
  int? markMs(bool Function(String label) test) {
    for (final m in trace) {
      if (m[0] is String && test(m[0]! as String)) return m[1] as int?;
    }
    return null;
  }

  final bufferBefore = before['bufferAheadMs'] as int? ?? 0;
  final ticks = [
    for (final m in trace)
      if (m[0] == 'tick' && m[3] is int) m[3]! as int,
  ];
  final bufferMin = ticks.isEmpty ? null : ticks.reduce(math.min);
  final drained = trace.any((m) => m[0] == 'bufferDrained');
  final released = markMs((l) => l == 'released');
  final armed = markMs((l) => l == 'preRollArmed');
  return SeekSample(
    targetMs: target,
    fromMs: from,
    bufferBeforeMs: bufferBefore,
    inBuffer: target > from && target - from < bufferBefore,
    flushed:
        drained ||
        (bufferMin != null &&
            bufferBefore > 0 &&
            bufferMin < bufferBefore * 0.25),
    stalls:
        (after['stallCount'] as int? ?? 0) -
        (before['stallCount'] as int? ?? 0),
    resumeMs: after['resumeMs'] as int?,
    settledMs: after['elapsedMs'] as int?,
    seekCallMs: markMs(
      (l) => l.startsWith('seekReturned') || l.startsWith('cachedSeekReturned'),
    ),
    landedMs: after['landedMs'] as int?,
    holdMs: released != null && armed != null ? released - armed : null,
    bufferMinMs: bufferMin,
  );
}

/// One probe session: what it measured, or why it did not.
final class RunSummary {
  const RunSummary({
    required this.run,
    required this.seeks,
    this.scenario,
    this.startupMs,
    this.steadyStalls,
    this.decoder,
    this.error,
  });

  factory RunSummary.fromJson(Json j) => RunSummary(
    run: j['run']! as int,
    scenario: j['scenario'] as String?,
    startupMs: j['startupMs'] as int?,
    steadyStalls: j['steadyStalls'] as int?,
    decoder: j['decoder'] as String?,
    error: j['error'] as String?,
    seeks: [
      for (final s in (j['seeks'] as List<Object?>? ?? const []))
        SeekSample.fromJson(s! as Json),
    ],
  );

  final int run;
  final String? scenario;

  /// Time to the first confirmed movement after opening.
  final int? startupMs;

  /// Stalls in the steady period, before any seek.
  final int? steadyStalls;
  final String? decoder;
  final String? error;
  final List<SeekSample> seeks;

  Json toJson() => {
    'run': run,
    'scenario': ?scenario,
    'startupMs': ?startupMs,
    'steadyStalls': ?steadyStalls,
    'decoder': ?decoder,
    'error': ?error,
    'seeks': [for (final s in seeks) s.toJson()],
  };
}

RunSummary summarizeRun(int run, List<Json> records, {String? scenario}) {
  final seeks = <SeekSample>[];
  Json? before;
  Json? startup;
  Json? steady;
  String? error;
  for (final r in records) {
    if (r['error'] is String) error ??= r['error']! as String;
    switch (r['step']) {
      case 'startup':
        startup = r;
      case 'steady':
        steady = r;
      case 'beforeSeek':
        before = r;
      case 'afterSeek':
        if (before != null) {
          if (_sample(before, r) case final sample?) seeks.add(sample);
        }
        before = null;
    }
  }
  return RunSummary(
    run: run,
    scenario: scenario,
    startupMs: (startup?['resumeMs'] ?? startup?['elapsedMs']) as int?,
    steadyStalls: steady?['stallCount'] as int?,
    decoder: (steady ?? startup)?['decoder'] as String?,
    error: error,
    seeks: seeks,
  );
}

typedef Stats = ({int n, double min, double median, double p90, double max});

/// Order statistics of [values], ignoring nulls; null when there are none.
/// The 90th percentile is the nearest rank, which for a handful of runs is
/// nearly the maximum, and is meant to be read that way.
Stats? statsOf(Iterable<num?> values) {
  final v = [for (final x in values) ?x?.toDouble()]..sort();
  if (v.isEmpty) return null;
  final mid = v.length ~/ 2;
  return (
    n: v.length,
    min: v.first,
    median: v.length.isOdd ? v[mid] : (v[mid - 1] + v[mid]) / 2,
    p90: v[(0.9 * v.length).ceil() - 1],
    max: v.last,
  );
}

/// Seeks of the clean runs, grouped as `scenario · kind`.
Map<String, List<SeekSample>> _groups(List<RunSummary> runs) {
  final groups = <String, List<SeekSample>>{};
  for (final run in runs) {
    if (run.error != null) continue;
    for (final s in run.seeks) {
      final key = run.scenario == null ? s.kind : '${run.scenario} · ${s.kind}';
      (groups[key] ??= []).add(s);
    }
  }
  return groups;
}

String _ms(num? v) => v == null ? '-' : v.round().toString();

String formatReport(List<RunSummary> runs) {
  final clean = runs.where((r) => r.error == null).length;
  final out = StringBuffer(
    'runs: ${runs.length} ($clean clean, ${runs.length - clean} with an '
    'error)\n',
  );
  for (final run in runs.where((r) => r.error != null)) {
    out.writeln('  run ${run.run}: ${run.error}');
  }
  final startup = statsOf(runs.map((r) => r.startupMs));
  if (startup != null) {
    out.writeln(
      'startup to first movement: median ${_ms(startup.median)} ms '
      '(${_ms(startup.min)}-${_ms(startup.max)})',
    );
  }
  final steady = runs.fold<int>(0, (n, r) => n + (r.steadyStalls ?? 0));
  out.writeln('stalls in steady playback, all runs: $steady');
  final groups = _groups(runs);
  if (groups.isEmpty) return out.toString();
  final width = groups.keys.map((k) => k.length).reduce(math.max);
  out.writeln();
  out.writeln(
    '${'seek'.padRight(width)}   n    min    med    p90    max  '
    'call  hold  flush  err',
  );
  for (final MapEntry(:key, value: seeks) in groups.entries) {
    final resume = statsOf(seeks.map((s) => s.resumeMs));
    final call = statsOf(seeks.map((s) => s.seekCallMs));
    final hold = statsOf(seeks.map((s) => s.holdMs));
    final err = statsOf(seeks.map((s) => s.landErrMs?.abs()));
    final flushed = seeks.where((s) => s.flushed).length;
    out.writeln(
      '${key.padRight(width)}  ${seeks.length.toString().padLeft(2)}'
      ' ${_ms(resume?.min).padLeft(6)} ${_ms(resume?.median).padLeft(6)}'
      ' ${_ms(resume?.p90).padLeft(6)} ${_ms(resume?.max).padLeft(6)}'
      ' ${_ms(call?.median).padLeft(5)} ${_ms(hold?.median).padLeft(5)}'
      ' ${'$flushed/${seeks.length}'.padLeft(6)} ${_ms(err?.median).padLeft(4)}',
    );
  }
  out.writeln(
    '\nms to first movement after the request (200 ms resolution). call: the '
    'native seek call. hold: the pre-roll hold. flush: seeks that emptied the '
    'read-ahead. err: median |landing - target|.',
  );
  return out.toString();
}

String formatCompare(
  String nameA,
  List<RunSummary> a,
  String nameB,
  List<RunSummary> b,
) {
  final ga = _groups(a);
  final gb = _groups(b);
  final keys = {...ga.keys, ...gb.keys}.toList()..sort();
  if (keys.isEmpty) return 'Nothing to compare: no clean runs with seeks.\n';
  final width = keys.map((k) => k.length).reduce(math.max);
  final out = StringBuffer(
    '${'seek'.padRight(width)}  ${nameA.padLeft(12)}  ${nameB.padLeft(12)}  '
    'change   verdict\n',
  );
  for (final key in keys) {
    final sa = statsOf((ga[key] ?? const []).map((s) => s.resumeMs));
    final sb = statsOf((gb[key] ?? const []).map((s) => s.resumeMs));
    String cell(Stats? s) => s == null ? '-' : '${_ms(s.median)} (n=${s.n})';
    var change = '-';
    var verdict = 'only in one run set';
    if (sa != null && sb != null) {
      final delta = sb.median - sa.median;
      change = '${delta >= 0 ? '+' : ''}${delta.round()} ms';
      // Disjoint ranges are the only claim a handful of runs can bear.
      if (sa.n < 3 || sb.n < 3) {
        verdict = 'too few runs';
      } else if (sa.max >= sb.min && sb.max >= sa.min) {
        verdict = 'no clear difference (ranges overlap)';
      } else {
        verdict = sb.median < sa.median ? '$nameB faster' : '$nameB slower';
      }
    }
    out.writeln(
      '${key.padRight(width)}  ${cell(sa).padLeft(12)}  ${cell(sb).padLeft(12)}'
      '  ${change.padLeft(7)}  $verdict',
    );
  }
  return out.toString();
}

/// A results file: a `header` line and one line per run.
({Json? header, List<RunSummary> runs}) loadResults(String text) {
  Json? header;
  final runs = <RunSummary>[];
  for (final line in const LineSplitter().convert(text)) {
    if (line.trim().isEmpty) continue;
    final j = jsonDecode(line);
    if (j is! Map<String, dynamic>) continue;
    if (j['header'] case final Map<String, dynamic> h) {
      header ??= h;
    } else if (j.containsKey('run')) {
      runs.add(RunSummary.fromJson(j));
    }
  }
  return (header: header, runs: runs);
}
