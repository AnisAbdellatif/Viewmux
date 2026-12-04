import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../../domain/models/resource_usage.dart';
import 'media_engine_reader.dart';
import 'phys_footprint.dart';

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
    throw UnsupportedError(
      'No process sampler for ${Platform.operatingSystem}',
    );
  }

  /// [rootPid] and everything below it. Throws if the OS tool is unusable.
  Future<ResourceSample> sample(int rootPid);

  /// Frees whatever a sampler keeps between calls (Windows: a PowerShell
  /// process). A later [sample] starts it again.
  Future<void> close();
}

/// [rootPid] with all its descendants, however deep. A process whose parent
/// has gone is not included: the OS reparents it to init, so it is no longer
/// ours to report. Any pid in [excludePids] is skipped along with its subtree.
List<ProcessSample> descendantsOf(
  int rootPid,
  Iterable<ProcessSample> all, {
  Set<int> excludePids = const {},
}) {
  if (excludePids.contains(rootPid)) return const [];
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
    for (final child in children[p.pid] ?? const <ProcessSample>[]) {
      if (!excludePids.contains(child.pid)) queue.add(child);
    }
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

  /// Null on a Mac where IOReport does not have the decoder channel.
  final _media = MediaEngineReader.open();

  /// Null if libproc does not answer; memory then falls back to `ps`'s RSS.
  final _footprint = PhysFootprintReader.open();

  @override
  Future<void> close() async {}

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
    final at = _clock.elapsed;
    if (ps.exitCode != 0) throw ProcessException('ps', [], '${ps.stderr}');
    final netResult = await net;
    final gpuResult = await gpu;
    // Exclude this sampler's own short-lived helper children (`ps`, `nettop`,
    // `ioreg`) so the monitor does not report its own measurement overhead.
    final tree = [
      for (final p in descendantsOf(
        rootPid,
        parsePs('${ps.stdout}'),
        excludePids: {ps.pid, ?netResult?.pid, ?gpuResult?.pid},
      ))
        ProcessSample(
          pid: p.pid,
          parentPid: p.parentPid,
          name: p.name,
          rssBytes: _footprint?.read(p.pid) ?? p.rssBytes,
          cpuTime: p.cpuTime,
        ),
    ];

    NetworkCounters? counters;
    if (netResult != null && netResult.exitCode == 0) {
      final all = parseNettop('${netResult.stdout}');
      counters = NetworkCounters(
        systemWide: false,
        bytes: {for (final p in tree) p.pid: ?all[p.pid]},
      );
    }
    return ResourceSample(
      at: at,
      processes: tree,
      network: counters,
      gpu: gpuResult != null && gpuResult.exitCode == 0
          ? parseIoregGpu('${gpuResult.stdout}')
          : null,
      mediaEngine: _media?.read(),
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
      int.parse(m[2]!): (received: int.parse(m[3]!), sent: int.parse(m[4]!)),
};

// --- Linux ---------------------------------------------------------------

final class LinuxProcessSampler implements ProcessSampler {
  final _clock = Stopwatch()..start();

  @override
  Future<void> close() async {}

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

    final gpu = await _readGpu([for (final p in withRss) p.pid]);

    final net = await _readNetwork({for (final p in withRss) p.pid});
    return ResourceSample(at: at, processes: withRss, network: net, gpu: gpu);
  }

  /// Per-app traffic from `ss`, else the whole machine's from `/proc/net/dev`.
  /// The kernel keeps byte counters per TCP socket only, so this is per
  /// connection, TCP only (no QUIC), and a connection that opens and closes
  /// between two samples is not seen. `ss -p` shows only our own sockets
  /// without root, which is all that is asked for.
  Future<NetworkCounters?> _readNetwork(Set<int> pids) async {
    try {
      final r = await Process.run('ss', ['-tinpH']);
      if (r.exitCode == 0) {
        return NetworkCounters(
          systemWide: false,
          perSocket: true,
          bytes: parseSs('${r.stdout}', pids),
        );
      }
    } on ProcessException {
      // No iproute2: fall through to the whole-machine reading.
    }
    final dev = await _read('/proc/net/dev');
    if (dev == null) return null;
    return NetworkCounters(
      systemWide: true,
      bytes: {NetworkCounters.systemKey: parseProcNetDev(dev)},
    );
  }

  /// Per-process GPU time from DRM fdinfo (kernel 5.19+: amdgpu, i915, xe and
  /// others). Null when none of the tree's processes holds a DRM client, which
  /// is also what NVIDIA's proprietary driver looks like: it exposes nothing
  /// here, and a zero would claim an idle GPU.
  Future<GpuCounters?> _readGpu(List<int> pids) async {
    final busy = <int, Duration>{};
    final decode = <int, Duration>{};
    var seen = false;
    await Future.wait([
      for (final pid in pids)
        () async {
          final List<FileSystemEntity> fds;
          try {
            fds = await Directory('/proc/$pid/fdinfo').list().toList();
          } on FileSystemException {
            return;
          }
          final infos = await Future.wait([
            for (final fd in fds) _read(fd.path).then(parseDrmFdInfo),
          ]);
          // One client reached through several fds (dup, fork) is one client.
          final keys = <String>{};
          for (final c in infos) {
            if (c == null || !keys.add(c.key)) continue;
            seen = true;
            busy.update(pid, (d) => d + c.busy, ifAbsent: () => c.busy);
            decode.update(pid, (d) => d + c.decode, ifAbsent: () => c.decode);
          }
        }(),
    ]);
    return seen ? GpuCounters(busyTime: busy, decodeTime: decode) : null;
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

final _ssPid = RegExp(r'pid=(\d+)');
final _ssReceived = RegExp(r'\bbytes_received:(\d+)');
final _ssSent = RegExp(r'\bbytes_acked:(\d+)');

/// `ss -tinpH`: a socket line (`ESTAB 0 0 local peer users:((...,pid=N,...))`)
/// followed by an indented line of TCP info. Keyed by a hash of pid and both
/// endpoints, since the counters belong to the connection. Sent is
/// `bytes_acked`, what the peer confirmed, not `bytes_sent`, which counts
/// retransmits. Sockets of other pids, or with no counters, are left out.
Map<int, ({int received, int sent})> parseSs(String out, Set<int> pids) {
  final result = <int, ({int received, int sent})>{};
  String? socket;
  for (final line in const LineSplitter().convert(out)) {
    if (line.isEmpty) continue;
    if (line.startsWith(RegExp(r'\s'))) {
      final head = socket;
      socket = null;
      if (head == null) continue;
      final pid = int.tryParse(_ssPid.firstMatch(head)?[1] ?? '');
      final rx = int.tryParse(_ssReceived.firstMatch(line)?[1] ?? '');
      if (pid == null || !pids.contains(pid) || rx == null) continue;
      final tx = int.tryParse(_ssSent.firstMatch(line)?[1] ?? '') ?? 0;
      final f = head.trim().split(RegExp(r'\s+'));
      if (f.length < 5) continue;
      result[Object.hash(pid, f[3], f[4])] = (received: rx, sent: tx);
    } else {
      socket = line;
    }
  }
  return result;
}

/// One DRM client's accumulated engine time, from a `fdinfo` file.
typedef DrmClient = ({String key, Duration busy, Duration decode});

final _drmEngine = RegExp(r'^drm-engine-(?!capacity-)([\w-]+):\s*(\d+)\s*ns');

/// A `/proc/<pid>/fdinfo/<fd>` file that belongs to a DRM client, else null.
/// `drm-engine-<name>: <n> ns` is cumulative. Which engine is the decoder
/// depends on the driver: `video` on i915/xe, `dec` and `vcn*` on amdgpu.
/// Every other engine, including encode and `video-enhance`, counts as graphics.
DrmClient? parseDrmFdInfo(String? info) {
  if (info == null || !info.contains('drm-driver:')) return null;
  String? value(String key) =>
      RegExp('^$key:\\s*(.+?)\\s*\$', multiLine: true).firstMatch(info)?[1];
  final id = value('drm-client-id');
  if (id == null) return null;
  var busy = 0;
  var decode = 0;
  for (final line in const LineSplitter().convert(info)) {
    final m = _drmEngine.firstMatch(line);
    if (m == null) continue;
    final ns = int.parse(m[2]!);
    final name = m[1]!;
    if (name == 'video' || name == 'dec' || name.startsWith('vcn')) {
      decode += ns;
    } else {
      busy += ns;
    }
  }
  return (
    key: '${value('drm-pdev') ?? value('drm-driver')}/$id',
    busy: Duration(microseconds: busy ~/ 1000),
    decode: Duration(microseconds: decode ~/ 1000),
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

  // Sent as -EncodedCommand (UTF-16LE base64) so no quoting can mangle it. It
  // is a loop: one line on stdin asks for one reading, which ends with `END`.
  // Starting PowerShell costs far more CPU than the reading itself, so it is
  // started once and kept for as long as the monitor is open.
  static final _script = base64.encode(
    _utf16le(r'''
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
while ($null -ne [Console]::In.ReadLine()) {
  Get-CimInstance Win32_Process | ForEach-Object {
    'P,{0},{1},{2},{3},{4}' -f $_.ProcessId, $_.ParentProcessId, $_.WorkingSetSize, ([int64]$_.KernelModeTime + [int64]$_.UserModeTime), $_.Name
  }
  $r = 0; $t = 0
  Get-NetAdapterStatistics | ForEach-Object { $r += $_.ReceivedBytes; $t += $_.SentBytes }
  'N,{0},{1}' -f $r, $t
  # The WMI class, not Get-Counter: counter paths are translated on non-English
  # Windows, class names are not. No rows at all means no WDDM 2 GPU counters.
  $g = Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine
  if ($g) {
    'GS'
    $g | Where-Object { $_.UtilizationPercentage -gt 0 } | ForEach-Object { 'G,{0},{1}' -f $_.Name, $_.UtilizationPercentage }
  }
  'END'
}
'''),
  );

  static const _readTimeout = Duration(seconds: 20);

  Process? _shell;
  StreamIterator<String>? _lines;

  @override
  Future<void> close() async {
    final shell = _shell;
    _shell = null;
    _lines = null;
    _gpuBusy.clear();
    _gpuDecode.clear();
    _gpuAt = null;
    // Closing stdin ends the loop; the kill is for one stuck mid-reading.
    shell?.kill();
  }

  Future<String> _read() async {
    var shell = _shell;
    if (shell == null) {
      shell = await Process.start('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-EncodedCommand',
        _script,
      ]);
      // Nobody reads stderr; an unread pipe would eventually block the child.
      shell.stderr.drain<void>();
      _shell = shell;
      _lines = StreamIterator(
        shell.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
    }
    final lines = _lines!;
    final out = StringBuffer();
    try {
      shell.stdin.writeln();
      await shell.stdin.flush();
      while (await lines.moveNext().timeout(_readTimeout)) {
        if (lines.current == 'END') return '$out';
        out.writeln(lines.current);
      }
      throw const ProcessException('powershell', [], 'exited unexpectedly');
    } on Object {
      // A dead or wedged shell is replaced on the next sample.
      await close();
      rethrow;
    }
  }

  // Windows reports GPU load as a percentage over the last second, not as
  // time spent, so it is integrated here into the cumulative counters the
  // other platforms give, and the one derivation in ResourceUsage serves all.
  final _gpuBusy = <int, Duration>{};
  final _gpuDecode = <int, Duration>{};
  Duration? _gpuAt;

  @override
  Future<ResourceSample> sample(int rootPid) async {
    final out = await _read();
    final at = _clock.elapsed;
    final parsed = parseWindows(out);
    final tree = descendantsOf(rootPid, parsed.processes);
    return ResourceSample(
      at: at,
      processes: tree,
      network: parsed.network,
      gpu: _integrate(parsed.gpu, {for (final p in tree) p.pid}, at),
    );
  }

  GpuCounters? _integrate(
    List<GpuEngineLoad>? loads,
    Set<int> pids,
    Duration at,
  ) {
    if (loads == null) return null;
    final dt = at - (_gpuAt ?? at);
    _gpuAt = at;
    for (final l in loads) {
      if (!pids.contains(l.pid)) continue;
      final spent = Duration(
        microseconds: (l.percent / 100 * dt.inMicroseconds).round(),
      );
      // The encoder is not what this app does; leave it out of graphics too.
      final target = switch (l.engine) {
        'VideoDecode' => _gpuDecode,
        'VideoEncode' => null,
        _ => _gpuBusy,
      };
      target?.update(l.pid, (d) => d + spent, ifAbsent: () => spent);
    }
    return GpuCounters(
      busyTime: Map.of(_gpuBusy),
      decodeTime: Map.of(_gpuDecode),
    );
  }
}

/// One GPU engine instance's load for one process, as Windows words it:
/// `pid_4568_luid_0x00000000_0x0000B4D8_phys_0_eng_0_engtype_3D`.
typedef GpuEngineLoad = ({int pid, String engine, double percent});

List<int> _utf16le(String s) => [
  for (final unit in s.codeUnits) ...[unit & 0xff, unit >> 8],
];

/// `P,pid,ppid,workingSet,cpu100ns,name` rows, one `N,received,sent` row, and
/// `G,<engine instance>,<percent>` rows after a `GS` marker (the marker is how
/// "no GPU counters" differs from "GPU idle", when no G row is printed).
/// Adapter counters are every application's traffic: Windows keeps none per
/// process without ETW, so the reading is system-wide, and says so.
({
  List<ProcessSample> processes,
  NetworkCounters? network,
  List<GpuEngineLoad>? gpu,
})
parseWindows(String out) {
  final processes = <ProcessSample>[];
  NetworkCounters? net;
  List<GpuEngineLoad>? gpu;
  final engine = RegExp(r'^pid_(\d+)_.*_engtype_(\w+)$');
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
    } else if (f.length == 1 && f[0] == 'GS') {
      gpu = [];
    } else if (f.length == 3 && f[0] == 'G' && gpu != null) {
      final m = engine.firstMatch(f[1]);
      final percent = double.tryParse(f[2]);
      if (m != null && percent != null) {
        gpu.add((pid: int.parse(m[1]!), engine: m[2]!, percent: percent));
      }
    }
  }
  return (processes: processes, network: net, gpu: gpu);
}
