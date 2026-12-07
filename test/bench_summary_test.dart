import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:viewmux/dev/bench/bench_scenarios.dart';
import 'package:viewmux/dev/bench/bench_summary.dart';
import 'package:viewmux/dev/bench/cookie_jar.dart';

String _run({required int resume, required List<List<Object>> trace}) {
  final lines = [
    {'step': 'startup', 'resumeMs': 900, 'decoder': 'VT'},
    {'step': 'steady', 'stallCount': 0, 'decoder': 'VT'},
    {
      'step': 'beforeSeek',
      'positionMs': 20000,
      'bufferAheadMs': 200000,
      'stallCount': 0,
    },
    {
      'step': 'afterSeek',
      'targetMs': 60000,
      'resumeMs': resume,
      'elapsedMs': resume + 400,
      'landedMs': 60000,
      'stallCount': 0,
      'trace': trace,
    },
  ];
  return 'flutter: noise\n${lines.map(jsonEncode).join('\n')}\n{broken';
}

void main() {
  test('parses probe output and drops noise and cut lines', () {
    expect(parseProbeOutput(_run(resume: 100, trace: [])).length, 4);
  });

  test('classifies an in-buffer forward seek', () {
    final s = summarizeRun(
      0,
      parseProbeOutput(
        _run(
          resume: 150,
          trace: [
            ['cachedSeekReturned:true', 30, 20000, 200000],
            ['tick', 200, 60000, 190000],
          ],
        ),
      ),
    );
    final seek = s.seeks.single;
    expect(seek.kind, 'forward, in buffer');
    expect(seek.flushed, isFalse);
    expect(seek.seekCallMs, 30);
    expect(seek.resumeMs, 150);
    expect(s.startupMs, 900);
  });

  test('flags a flushed buffer', () {
    final s = summarizeRun(
      0,
      parseProbeOutput(
        _run(
          resume: 1700,
          trace: [
            ['tick', 100, 20000, 1000],
          ],
        ),
      ),
    );
    expect(s.seeks.single.flushed, isTrue);
  });

  test('statsOf uses nearest-rank percentiles', () {
    final s = statsOf([5, 1, 3, 2, 4, null])!;
    expect((s.n, s.min, s.median, s.p90, s.max), (5, 1.0, 3.0, 5.0, 5.0));
    expect(statsOf(const <num?>[null]), isNull);
  });

  test('compare only claims a difference when ranges are disjoint', () {
    RunSummary r(int ms) => summarizeRun(
      0,
      parseProbeOutput(_run(resume: ms, trace: [])),
      scenario: 's',
    );
    final fast = [
      for (final m in [100, 110, 120]) r(m),
    ];
    final slow = [
      for (final m in [1000, 1100, 1200]) r(m),
    ];
    final mixed = [
      for (final m in [110, 1000, 115]) r(m),
    ];
    expect(formatCompare('a', fast, 'b', slow), contains('b slower'));
    expect(formatCompare('a', fast, 'b', mixed), contains('no clear'));
    expect(
      formatCompare('a', fast.take(2).toList(), 'b', slow),
      contains('too few'),
    );
  });

  test('results round-trip through json', () {
    final s = summarizeRun(
      1,
      parseProbeOutput(_run(resume: 150, trace: [])),
      scenario: 'x',
    );
    final back = loadResults(
      '${jsonEncode({
        'header': {'label': 'l'},
      })}\n'
      '${jsonEncode(s.toJson())}\n',
    );
    expect(back.header!['label'], 'l');
    expect(back.runs.single.seeks.single.resumeMs, 150);
  });

  test('repairs a flattened cookie jar and refuses a logged-out one', () {
    const flat =
        '.youtube.com\tFALSE\t/\tTRUE\t1900000000\tSID\tabc '
        '.google.com\tTRUE\t/\tTRUE\t1900000000\tHSID\tdef';
    final jar = repairNetscapeJar(flat)!;
    expect(jar.split('\n').where((l) => l.contains('\t')).length, 2);
    expect(jar, contains('.youtube.com\tTRUE'));
    expect(repairNetscapeJar('.google.com\tTRUE\t/\tTRUE\t1\tNID\tx'), isNull);
  });

  test('every scenario is valid probe step syntax', () {
    final step = RegExp(
      r'^(seek|wait|quality|rewind):\d+$|^(live|pause|play)$',
    );
    for (final s in benchScenarios.values) {
      for (final part in s.steps.split(',')) {
        expect(step.hasMatch(part), isTrue, reason: part);
      }
    }
  });
}
