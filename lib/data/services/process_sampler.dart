import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../../domain/models/resource_usage.dart';

/// Reads CPU time, memory and network counters for this app's process tree.
///
/// Dart has no portable API for any of it (`ProcessInfo` knows only this
/// process's RSS), so each OS is asked in its own way, with no plugin and no
/// FFI: macOS through `ps` and `nettop`, Linux through `/proc`, Windows
/// through one PowerShell call. The parsers are plain functions so tests can
/// feed them recorded output.
abstract interface class ProcessSampler {
  factory ProcessSampler.forPlatform() {
    if (Platform.isMacOS) return MacProcessSampler();
    if (Platform.isLinux) return LinuxProcessSampler();
    if (Platform.isWindows) return WindowsProcessSampler();
    throw UnsupportedError('No process sampler for ${Platform.operatingSystem}');
  }

  /// [rootPid] and everything below it. Throws if the OS tool is unusable.
  Future<ResourceSample> sample(int rootPid);
}

/// [rootPid] with all its descendants, however deep. A process whose parent
/// has gone is not included: the OS reparents it to init, so it is no longer
/// ours to report.
List<ProcessSample> descendantsOf(int rootPid, Iterable<ProcessSample> all) {
  final children = <int, List<ProcessSample>>{};
  ProcessSample? root;
  for (final p in all) {
    if (p.pid == rootPid) root = p;
    children.putIfAbsent(p.parentPid, () => []).add(p);
  }
  if (root == null) return const [];
  final tree = <ProcessSample>[];
  final queue = [root];
  while (queue.isNotEmpty) {
    final p = queue.removeLast();
    tree.add(p);
    queue.addAll(children[p.pid] ?? const []);
  }
  return tree;
}

String _basename(String path) {
  final i = math.max(path.lastIndexOf('/'), path.lastIndexOf(r'\'));
  return i < 0 ? path : path.substring(i + 1);
}

// --- macOS ---------------------------------------------------------------

final class MacProcessSampler implements ProcessSampler {
  final _clock = Stopwatch()..start();

  @override
  Future<ResourceSample> sample(int rootPid) async {
    // `nettop` without -p lists every process, which is what lets the two
    // run side by side; it is the only per-process network source that needs
    // no privileges. A failure costs the network line, not the rest.
    final net = Process.run('nettop', [
      '-P',
      '-L',
      '1',
      '-J',
      'bytes_in,bytes_out',
    ]).then<ProcessResult?>((r) => r, onError: (_) => null);
    // The driver's per-client counters, what Activity Monitor's GPU column
    // reads. No privileges, unlike `powermetrics`. Costs the GPU figures only.
    final gpu = Process.run('ioreg', [
      '-c',
      'IOAccelerator',
      '-r',
      '-l',
      '-w0',
    ]).then<ProcessResult?>((r) => r, onError: (_) => null);
    final ps = await Process.run('ps', ['-axo', 'pid=,ppid=,rss=,time=,comm=']);
    if (ps.exitCode != 0) throw ProcessException('ps', [], '${ps.stderr}');
    final at = _clock.elapsed;
    final tree = descendantsOf(rootPid, parsePs('${ps.stdout}'));

    final netResult = await net;
    NetworkCounters? counters;
    if (netResult != null && netResult.exitCode == 0) {
      final all = parseNettop('${netResult.stdout}');
      counters = NetworkCounters(
        systemWide: false,
        bytes: {
          for (final p in tree)
            p.pid: ?all[p.pid],
        },
      );
    }
    final gpuResult = await gpu;
    return ResourceSample(
      at: at,
      processes: tree,
      network: counters,
      gpu: gpuResult != null && gpuResult.exitCode == 0
          ? parseIoregGpu('${gpuResult.stdout}')
          : null,
    );
  }
}

final _gpuCreator = RegExp(r'"IOUserClientCreator" = "pid (\d+),');
final _gpuTime = RegExp(r'"accumulatedGPUTime"=(\d+)');
final _gpuDevice = RegExp(r'"Device Utilization %"=(\d+)');

/// `ioreg -c IOAccelerator -r -l -w0`. Each `+-o` node is one driver client;
/// its `AppUsage` line lists per-API GPU time in nanoseconds and its
/// `IOUserClientCreator` names the owning pid. A process can hold several
/// clients, so times add up. Time of clients that have closed is gone with
/// them, which a difference of two samples simply reads as no GPU use.
GpuCounters parseIoregGpu(String out) {
  final byPid = <int, Duration>{};
  int? pid;
  var nanos = 0;
  void commit() {
    if (pid != null) {
      byPid.update(
        pid!,
        (d) => d + Duration(microseconds: nanos ~/ 1000),
        ifAbsent: () => Duration(microseconds: nanos ~/ 1000),
      );
    }
    pid = null;
    nanos = 0;
  }

  for (final line in const LineSplitter().convert(out)) {
    if (line.contains('+-o ')) {
      commit();
    } else if (_gpuCreator.firstMatch(line) case final m?) {
      pid = int.parse(m[1]!);
    } else if (line.contains('"AppUsage"')) {
      for (final m in _gpuTime.allMatches(line)) {
        nanos += int.parse(m[1]!);
      }
    }
  }
  commit();
  final device = _gpuDevice.firstMatch(out);
  return GpuCounters(
    busyTime: byPid,
    deviceUtilizationPercent: device == null ? null : int.parse(device[1]!),
  );
}

final _psLine = RegExp(r'^\s*(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(.+?)\s*$');

/// `ps -axo pid=,ppid=,rss=,time=,comm=`. `rss` is in kilobytes.
List<ProcessSample> parsePs(String out) => [
  for (final line in const LineSplitter().convert(out))
    if (_psLine.firstMatch(line) case final m?)
      ProcessSample(
        pid: int.parse(m[1]!),
        parentPid: int.parse(m[2]!),
        rssBytes: int.parse(m[3]!) * 1024,
        cpuTime: parsePsTime(m[4]!),
        // `comm` is the full executable path on macOS.
        name: _basename(m[5]!),
      ),
];

/// `[dd-][[hh:]mm:]ss[.cc]`, folded from the right so each form parses alike.
Duration parsePsTime(String s) {
  var days = 0;
  var rest = s;
  final dash = s.indexOf('-');
  if (dash >= 0) {
    days = int.parse(s.substring(0, dash));
    rest = s.substring(dash + 1);
  }
  var seconds = 0.0;
  for (final part in rest.split(':')) {
    seconds = seconds * 60 + double.parse(part);
  }
  return Duration(
    microseconds: ((days * 86400 + seconds) * Duration.microsecondsPerSecond)
        .round(),
  );
}

// `name.pid,bytes_in,bytes_out,`: the name may itself contain dots.
final _nettopLine = RegExp(r'^(.*)\.(\d+),(\d+),(\d+),?\s*$');

/// `nettop -P -L 1 -J bytes_in,bytes_out`, keyed by pid. The header row starts
/// with a comma and is skipped by not matching.
Map<int, ({int received, int sent})> parseNettop(String out) => {
  for (final line in const LineSplitter().convert(out))
    if (_nettopLine.firstMatch(line) case final m?)
      int.parse(m[2]!): (
        received: int.parse(m[3]!),
        sent: int.parse(m[4]!),
      ),
};

// --- Linux ---------------------------------------------------------------

final class LinuxProcessSampler implements ProcessSampler {
  final _clock = Stopwatch()..start();

  @override
  Future<ResourceSample> sample(int rootPid) async {
    final pids = <int>[];
    await for (final e in Directory('/proc').list(followLinks: false)) {
      final pid = int.tryParse(_basename(e.path));
      if (pid != null) pids.add(pid);
    }
    // Processes come and go between listing and reading: a vanished one is
    // skipped, not an error.
    final stats = await Future.wait([
      for (final pid in pids) _read('/proc/$pid/stat').then(parseProcStat),
    ]);
    final at = _clock.elapsed;
    final tree = descendantsOf(rootPid, [for (final s in stats) ?s]);
    final withRss = await Future.wait([
      for (final p in tree)
        _read('/proc/${p.pid}/status').then(
          (s) => ProcessSample(
            pid: p.pid,
            parentPid: p.parentPid,
            name: p.name,
            rssBytes: s == null ? p.rssBytes : parseVmRss(s) ?? p.rssBytes,
            cpuTime: p.cpuTime,
          ),
        ),
    ]);

    NetworkCounters? net;
    final dev = await _read('/proc/net/dev');
    if (dev != null) {
      net = NetworkCounters(
        systemWide: true,
        bytes: {NetworkCounters.systemKey: parseProcNetDev(dev)},
      );
    }
    return ResourceSample(at: at, processes: withRss, network: net);
  }

  Future<String?> _read(String path) =>
      File(path).readAsString().then<String?>((s) => s, onError: (_) => null);
}

/// A line of `/proc/<pid>/stat`. The name sits in parentheses and may hold
/// spaces and parentheses itself, so it is cut at the *last* `)`. RSS is left
/// at zero: this file counts pages, and the page size is not 4 KiB everywhere;
/// `status` gives kilobytes. CPU is in clock ticks, `USER_HZ` = 100.
ProcessSample? parseProcStat(String? stat) {
  if (stat == null) return null;
  final open = stat.indexOf('(');
  final close = stat.lastIndexOf(')');
  if (open < 0 || close < open) return null;
  final fields = stat.substring(close + 2).split(' ');
  // After the name: state, ppid, ..., utime is field 14 and stime 15, both
  // counted from 1 over the whole line, so 11 and 12 from here.
  if (fields.length < 13) return null;
  final utime = int.tryParse(fields[11]);
  final stime = int.tryParse(fields[12]);
  final pid = int.tryParse(stat.substring(0, open).trim());
  final ppid = int.tryParse(fields[1]);
  if (utime == null || stime == null || pid == null || ppid == null) {
    return null;
  }
  return ProcessSample(
    pid: pid,
    parentPid: ppid,
    name: stat.substring(open + 1, close),
    rssBytes: 0,
    cpuTime: Duration(microseconds: (utime + stime) * 10000),
  );
}

/// `VmRSS:   12345 kB` out of `/proc/<pid>/status`; absent for kernel threads.
int? parseVmRss(String status) {
  final m = RegExp(r'^VmRSS:\s+(\d+)\s+kB', multiLine: true).firstMatch(status);
  return m == null ? null : int.parse(m[1]!) * 1024;
}

/// Every interface but loopback, summed, from `/proc/net/dev`.
({int received, int sent}) parseProcNetDev(String dev) {
  var received = 0;
  var sent = 0;
  for (final line in const LineSplitter().convert(dev)) {
    final colon = line.indexOf(':');
    if (colon < 0 || line.substring(0, colon).trim() == 'lo') continue;
    final f = line.substring(colon + 1).trim().split(RegExp(r'\s+'));
    if (f.length < 9) continue;
    received += int.tryParse(f[0]) ?? 0;
    sent += int.tryParse(f[8]) ?? 0;
  }
  return (received: received, sent: sent);
}

// --- Windows -------------------------------------------------------------

final class WindowsProcessSampler implements ProcessSampler {
  final _clock = Stopwatch()..start();

  // Sent as -EncodedCommand (UTF-16LE base64) so no quoting can mangle it.
  static final _script = base64.encode(
    _utf16le(r'''
$ErrorActionPreference = 'SilentlyContinue'
Get-CimInstance Win32_Process | ForEach-Object {
  'P,{0},{1},{2},{3},{4}' -f $_.ProcessId, $_.ParentProcessId, $_.WorkingSetSize, ([int64]$_.KernelModeTime + [int64]$_.UserModeTime), $_.Name
}
$r = 0; $t = 0
Get-NetAdapterStatistics | ForEach-Object { $r += $_.ReceivedBytes; $t += $_.SentBytes }
'N,{0},{1}' -f $r, $t
'''),
  );

  @override
  Future<ResourceSample> sample(int rootPid) async {
    final r = await Process.run('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-EncodedCommand',
      _script,
    ]);
    if (r.exitCode != 0) throw ProcessException('powershell', [], '${r.stderr}');
    final at = _clock.elapsed;
    final (all, net) = parseWindows('${r.stdout}');
    return ResourceSample(
      at: at,
      processes: descendantsOf(rootPid, all),
      network: net,
    );
  }
}

List<int> _utf16le(String s) => [
  for (final unit in s.codeUnits) ...[unit & 0xff, unit >> 8],
];

/// `P,pid,ppid,workingSet,cpu100ns,name` rows and one `N,received,sent` row.
/// Adapter counters are every application's traffic: Windows keeps none per
/// process without ETW, so the reading is system-wide, and says so.
(List<ProcessSample>, NetworkCounters?) parseWindows(String out) {
  final processes = <ProcessSample>[];
  NetworkCounters? net;
  for (final line in const LineSplitter().convert(out)) {
    // The name is last because it is the only field that could hold a comma.
    final f = line.trim().split(',');
    if (f.length >= 6 && f[0] == 'P') {
      final pid = int.tryParse(f[1]);
      final ppid = int.tryParse(f[2]);
      final ws = int.tryParse(f[3]);
      final cpu = int.tryParse(f[4]);
      if (pid == null || ppid == null || ws == null || cpu == null) continue;
      processes.add(
        ProcessSample(
          pid: pid,
          parentPid: ppid,
          name: f.sublist(5).join(','),
          rssBytes: ws,
          cpuTime: Duration(microseconds: cpu ~/ 10),
        ),
      );
    } else if (f.length == 3 && f[0] == 'N') {
      final rx = int.tryParse(f[1]);
      final tx = int.tryParse(f[2]);
      if (rx != null && tx != null) {
        net = NetworkCounters(
          systemWide: true,
          bytes: {NetworkCounters.systemKey: (received: rx, sent: tx)},
        );
      }
    }
  }
  return (processes, net);
}
