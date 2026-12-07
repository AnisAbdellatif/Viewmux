// Repeatable playback benchmarks on top of lib/dev/playback_probe.dart.
//
//   dart run tool/bench.dart scenarios
//   dart run tool/bench.dart run --url <link> [--scenario a,b | --steps ...]
//       [--runs 5] [--warmup 1] [--label name] [--prefs k=v,...] [--steady 15]
//       [--cookies FILE] [--sound] [--cooldown 5] [--mode profile|debug] [--no-build]
//       [--out FILE]
//   dart run tool/bench.dart report FILE...
//   dart run tool/bench.dart compare A.ndjson B.ndjson
//
// Muted unless --sound is given.
// `run` launches the real player, so per AGENTS.md it needs the user's go-ahead.
// macOS and Linux only. A profile build is used by default: debug timings are
// not representative.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:viewmux/dev/bench/bench_scenarios.dart';
import 'package:viewmux/dev/bench/bench_summary.dart';
import 'package:viewmux/dev/bench/cookie_jar.dart';

Future<void> main(List<String> argv) async {
  if (argv.isEmpty) return _usage();
  final args = _Args(argv.skip(1).toList());
  switch (argv.first) {
    case 'scenarios':
      for (final MapEntry(:key, :value) in benchScenarios.entries) {
        stdout.writeln(
          '${key.padRight(13)} ${value.steps}\n'
          '${' ' * 13} needs a video of >= ${value.minDurationS} s: '
          '${value.about}',
        );
      }
    case 'report':
      for (final f in args.rest) {
        final r = loadResults(File(f).readAsStringSync());
        stdout.writeln('== $f ${r.header?['label'] ?? ''}');
        stdout.write(formatReport(r.runs));
      }
    case 'compare':
      if (args.rest.length != 2) return _usage();
      final a = loadResults(File(args.rest[0]).readAsStringSync());
      final b = loadResults(File(args.rest[1]).readAsStringSync());
      stdout.write(
        formatCompare(
          '${a.header?['label'] ?? 'A'}',
          a.runs,
          '${b.header?['label'] ?? 'B'}',
          b.runs,
        ),
      );
    case 'run':
      exitCode = await _run(args);
    default:
      _usage();
  }
}

void _usage() => stderr.writeln(
  'usage: dart run tool/bench.dart scenarios | run --url <link> [...] | '
  'report FILE... | compare A B   (see the header of tool/bench.dart)',
);

final class _Args {
  _Args(List<String> raw) {
    for (var i = 0; i < raw.length; i++) {
      final a = raw[i];
      if (!a.startsWith('--')) {
        rest.add(a);
      } else if (i + 1 < raw.length && !raw[i + 1].startsWith('--')) {
        opts[a.substring(2)] = raw[++i];
      } else {
        opts[a.substring(2)] = 'true';
      }
    }
  }
  final opts = <String, String>{};
  final rest = <String>[];
  String? operator [](String k) => opts[k];
  int intOf(String k, int d) => int.tryParse(opts[k] ?? '') ?? d;
}

String _git(List<String> a) {
  final r = Process.runSync('git', a);
  return r.exitCode == 0 ? (r.stdout as String).trim() : '';
}

Future<String?> _build(String mode) async {
  stdout.writeln('building the probe ($mode)...');
  final p = await Process.start('flutter', [
    'build',
    if (Platform.isMacOS) 'macos' else 'linux',
    '--$mode',
    '-t',
    'lib/dev/playback_probe.dart',
  ], mode: ProcessStartMode.inheritStdio);
  if (await p.exitCode != 0) return null;
  return _binary(mode);
}

String? _binary(String mode) {
  final dir = mode == 'debug' ? 'Debug' : 'Profile';
  if (Platform.isMacOS) {
    final apps = Directory('build/macos/Build/Products/$dir');
    if (!apps.existsSync()) return null;
    for (final e in apps.listSync()) {
      if (e.path.endsWith('.app')) {
        final macos = Directory('${e.path}/Contents/MacOS');
        final bins = macos.listSync().whereType<File>().toList();
        if (bins.isNotEmpty) return bins.first.path;
      }
    }
    return null;
  }
  final bundle = Directory('build/linux');
  if (!bundle.existsSync()) return null;
  for (final e in bundle.listSync(recursive: true)) {
    if (e is File &&
        e.path.contains('/$mode/bundle/') &&
        !e.path.contains('/lib/') &&
        !e.path.contains('/data/') &&
        e.statSync().mode & 0x40 != 0) {
      return e.path;
    }
  }
  return null;
}

/// A yt-dlp wrapper that hands each run its own copy of the jar: yt-dlp
/// rewrites the file it is given, and rotated cookies must not accumulate in
/// the original. Returns the wrapper path; [dir] is deleted by the caller.
Future<String?> _cookieWrapper(String cookiesFile, Directory dir) async {
  final raw = File(cookiesFile).readAsStringSync();
  final jar = repairNetscapeJar(raw);
  if (jar == null) {
    stderr.writeln('--cookies: no Google sign-in cookie found in that file.');
    return null;
  }
  final which = Process.runSync('which', ['yt-dlp']);
  final real = which.exitCode == 0 ? (which.stdout as String).trim() : '';
  if (real.isEmpty) {
    stderr.writeln('--cookies: yt-dlp is not on PATH.');
    return null;
  }
  final jarFile = File('${dir.path}/cookies.txt')..writeAsStringSync(jar);
  Process.runSync('chmod', ['600', jarFile.path]);
  final wrapper = File('${dir.path}/yt-dlp')
    ..writeAsStringSync(
      '#!/bin/sh\n'
      'c=\$(mktemp "${dir.path}/jar.XXXXXX") || exit 1\n'
      'cp "${jarFile.path}" "\$c"\n'
      '"$real" --cookies "\$c" "\$@"\n'
      'r=\$?; rm -f "\$c"; exit \$r\n',
    );
  Process.runSync('chmod', ['700', wrapper.path]);
  return wrapper.path;
}

Future<int> _run(_Args a) async {
  final url = a['url'];
  if (url == null) {
    stderr.writeln('--url is required');
    return 64;
  }
  final scenarios = a['steps'] != null
      ? <String, String>{'custom': a['steps']!}
      : {
          for (final n in (a['scenario']?.split(',') ?? defaultBenchScenarios))
            n:
                benchScenarios[n]?.steps ??
                (throw ArgumentError('unknown scenario $n')),
        };
  final runs = a.intOf('runs', 5);
  final warmup = a.intOf('warmup', 1);
  final mode = a['mode'] ?? 'profile';
  final label = a['label'] ?? _git(['rev-parse', '--short', 'HEAD']);
  final out = File(
    a['out'] ??
        'bench/results/${DateTime.now().toUtc().toIso8601String().replaceAll(RegExp('[:.]'), '-')}-$label.ndjson',
  )..parent.createSync(recursive: true);

  final binary = a['no-build'] == 'true' ? _binary(mode) : await _build(mode);
  if (binary == null) {
    stderr.writeln(
      'no probe binary found (build failed or --no-build too early)',
    );
    return 1;
  }

  final tmp = Directory.systemTemp.createTempSync('viewmux-bench-');
  Process.runSync('chmod', ['700', tmp.path]);
  void cleanup() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  }

  final sig = ProcessSignal.sigint.watch().listen((_) {
    cleanup();
    exit(130);
  });
  try {
    String? ytDlp;
    if (a['cookies'] != null) {
      ytDlp = await _cookieWrapper(a['cookies']!, tmp);
      if (ytDlp == null) return 64;
    }
    out.writeAsStringSync(
      '${jsonEncode({
        'header': {
          'label': label,
          'commit': _git(['rev-parse', 'HEAD']),
          'dirty': _git(['status', '--porcelain']).isNotEmpty,
          'mode': mode,
          'url': url,
          'prefs': a['prefs'] ?? '',
          'steady': a.intOf('steady', 15),
          'scenarios': scenarios,
          'warmup': warmup,
          'at': DateTime.now().toUtc().toIso8601String(),
        },
      })}\n',
    );
    var failures = 0;
    for (final MapEntry(key: name, value: steps) in scenarios.entries) {
      for (var i = -warmup; i < runs; i++) {
        final warm = i < 0;
        stdout.write('$name ${warm ? 'warm-up' : 'run ${i + 1}/$runs'}: ');
        final summary = await _once(binary, url, name, steps, a, ytDlp, i);
        stdout.writeln(summary.error ?? 'ok, ${summary.seeks.length} seeks');
        if (!warm) {
          out.writeAsStringSync(
            '${jsonEncode(summary.toJson())}\n',
            mode: FileMode.append,
          );
        }
        failures = summary.error == null ? 0 : failures + 1;
        if (failures >= 2) {
          stderr.writeln(
            'two runs in a row failed; stopping. If yt-dlp reports a bot '
            'check, pass --cookies <jar>.',
          );
          return 1;
        }
        await Future<void>.delayed(Duration(seconds: a.intOf('cooldown', 5)));
      }
    }
    stdout.writeln('\nresults: ${out.path}');
    stdout.write(formatReport(loadResults(out.readAsStringSync()).runs));
    return 0;
  } finally {
    await sig.cancel();
    cleanup();
  }
}

Future<RunSummary> _once(
  String binary,
  String url,
  String name,
  String steps,
  _Args a,
  String? ytDlp,
  int run,
) async {
  final steady = a.intOf('steady', 15);
  final deadline = steady + 180 + 60;
  final p = await Process.start(
    binary,
    const [],
    environment: {
      'PROBE_URL': url,
      'PROBE_STEPS': steps,
      'PROBE_STEADY': '$steady',
      'PROBE_PREFS': a['prefs'] ?? '',
      'PROBE_LABEL': name,
      'PROBE_SOUND': '${a['sound'] == 'true'}',
      'PROBE_DEADLINE': '$deadline',
      'PROBE_YTDLP': ?ytDlp,
    },
  );
  final buf = StringBuffer();
  final sub = p.stdout.transform(utf8.decoder).listen(buf.write);
  // stderr can carry signed URLs; drained so the pipe never fills, not kept.
  unawaited(p.stderr.drain<void>());
  final code = await p.exitCode.timeout(
    Duration(seconds: deadline + 30),
    onTimeout: () {
      p.kill(ProcessSignal.sigkill);
      return -9;
    },
  );
  await sub.cancel();
  final records = parseProbeOutput(buf.toString());
  final s = summarizeRun(run, records, scenario: name);
  if (s.error == null && code != 0) {
    return RunSummary(
      run: run,
      scenario: name,
      seeks: s.seeks,
      error: 'probe exited with code $code',
    );
  }
  return s;
}
