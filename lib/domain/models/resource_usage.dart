import 'dart:math' as math;

/// One process as the OS reported it at a single instant.
final class ProcessSample {
  const ProcessSample({
    required this.pid,
    required this.parentPid,
    required this.name,
    required this.rssBytes,
    required this.cpuTime,
  });

  final int pid;
  final int parentPid;
  final String name;

  /// Resident set (Windows: working set). Shared pages count in every
  /// process that maps them, like the OS's own task managers.
  final int rssBytes;

  /// CPU time spent since the process started, user plus system. Usage is the
  /// difference between two samples; no OS gives a trustworthy instant figure.
  final Duration cpuTime;
}

/// Bytes moved since start, as cumulative counters. Keyed by pid for a
/// per-process reading, by [systemKey] for a whole-machine one.
final class NetworkCounters {
  const NetworkCounters({
    required this.systemWide,
    required this.bytes,
    this.perSocket = false,
  });

  static const systemKey = 0;

  /// True when the OS offers no per-process figure and this is every
  /// application's traffic on the machine.
  final bool systemWide;
  final Map<int, ({int received, int sent})> bytes;

  /// Keys are connections, not processes: a connection starts at zero, so one
  /// absent from the earlier sample is all new traffic, not a missing baseline.
  /// One that closed simply leaves the map, its last interval unseen.
  final bool perSocket;
}

/// GPU time per process, cumulative, where the OS exposes it (macOS, Linux and
/// Windows, each from its own driver counters). Time is summed over a
/// process's clients, so like CPU it is read as a difference between samples.
final class GpuCounters {
  const GpuCounters({
    required this.busyTime,
    this.decodeTime,
    this.deviceUtilizationPercent,
  });

  /// Graphics and compute engines.
  final Map<int, Duration> busyTime;

  /// The fixed-function video decoder, counted apart from [busyTime] because a
  /// hardware-decoded stream barely touches the engines above. Null where the
  /// OS has no such counter (macOS), so the view shows no column rather than
  /// a zero that would claim the decoder is idle.
  final Map<int, Duration>? decodeTime;

  /// The whole GPU's load, every process included; null if not reported.
  final int? deviceUtilizationPercent;
}

/// How long the Apple video decoder has asked for more than its lowest voltage
/// floor, against all the time measured: cumulative, in the OS's own ticks, so
/// only their ratio between two samples means anything. System-wide, and an
/// activity signal, not a utilization. See `MediaEngineReader`.
final class MediaEngineCounters {
  const MediaEngineCounters({
    required this.busyTicks,
    required this.totalTicks,
  });

  final int busyTicks;
  final int totalTicks;
}

/// What the sampler read at [at], a monotonic offset, for the app's process
/// and every descendant of it (yt-dlp, the managed browser).
final class ResourceSample {
  const ResourceSample({
    required this.at,
    required this.processes,
    this.network,
    this.gpu,
    this.mediaEngine,
  });

  final Duration at;
  final List<ProcessSample> processes;
  final NetworkCounters? network;
  final GpuCounters? gpu;
  final MediaEngineCounters? mediaEngine;
}

final class ProcessUsage {
  const ProcessUsage({
    required this.pid,
    required this.name,
    required this.isApp,
    required this.rssBytes,
    this.cpuPercent,
    this.gpuPercent,
    this.decodePercent,
  });

  final int pid;
  final String name;
  final bool isApp;
  final int rssBytes;

  /// Share of one second of GPU time per second, like [cpuPercent]. Null when
  /// the OS reports no GPU time or there is no earlier sample.
  final double? gpuPercent;

  /// The same for the video decode engine.
  final double? decodePercent;

  /// 100 is one core fully busy, so a multi-threaded process can pass it.
  /// Null until a second sample exists, and never a guess.
  final double? cpuPercent;
}

final class NetworkRate {
  const NetworkRate({
    required this.downBytesPerSecond,
    required this.upBytesPerSecond,
    required this.systemWide,
  });

  final double downBytesPerSecond;
  final double upBytesPerSecond;
  final bool systemWide;
}

final class ResourceUsage {
  const ResourceUsage({
    required this.processes,
    required this.rssBytes,
    this.cpuPercent,
    this.network,
    this.hasGpu = false,
    this.gpuPercent,
    this.gpuDevicePercent,
    this.hasDecode = false,
    this.decodePercent,
    this.hasMediaEngine = false,
    this.mediaEnginePercent,
  });

  /// The app first, then its children by memory, largest first.
  final List<ProcessUsage> processes;
  final int rssBytes;
  final double? cpuPercent;
  final NetworkRate? network;

  /// Whether this OS reports GPU time at all, so the view can leave the
  /// column out instead of showing a dash that will never fill in.
  final bool hasGpu;
  final double? gpuPercent;

  /// The whole GPU's load as the driver states it, other apps included.
  final int? gpuDevicePercent;

  final bool hasDecode;
  final double? decodePercent;

  /// Where the OS has no per-process decoder load, a whole-machine activity
  /// figure for the video decoder instead (macOS). Never both with
  /// [hasDecode], and never presented as this app's own.
  final bool hasMediaEngine;
  final double? mediaEnginePercent;

  /// Rates are differences, so this needs the sample before [current]; with
  /// none, CPU and network come out null rather than zero.
  factory ResourceUsage.between(
    ResourceSample? previous,
    ResourceSample current, {
    required int appPid,
  }) {
    final elapsed = previous == null ? Duration.zero : current.at - previous.at;
    final measurable = elapsed > Duration.zero;
    final before = {
      for (final p in previous?.processes ?? const <ProcessSample>[]) p.pid: p,
    };

    double? cpuOf(ProcessSample p) {
      final old = before[p.pid];
      // A smaller counter means the pid was reused by another process.
      if (!measurable || old == null || p.cpuTime < old.cpuTime) return null;
      return (p.cpuTime - old.cpuTime).inMicroseconds *
          100 /
          elapsed.inMicroseconds;
    }

    double? busyOf(
      Map<int, Duration>? a,
      Map<int, Duration>? b,
      ProcessSample p,
    ) {
      if (!measurable || a == null || b == null) return null;
      final now = b[p.pid];
      // No client at all: the process is not using it.
      if (now == null) return 0;
      final old = a[p.pid];
      if (old == null || now < old) return null;
      return (now - old).inMicroseconds * 100 / elapsed.inMicroseconds;
    }

    double? mediaOf() {
      final a = previous?.mediaEngine;
      final b = current.mediaEngine;
      if (a == null || b == null) return null;
      final total = b.totalTicks - a.totalTicks;
      final busy = b.busyTicks - a.busyTicks;
      return total <= 0 || busy < 0 ? null : busy * 100 / total;
    }

    final rows =
        [
          for (final p in current.processes)
            ProcessUsage(
              pid: p.pid,
              name: p.name,
              isApp: p.pid == appPid,
              rssBytes: p.rssBytes,
              cpuPercent: cpuOf(p),
              gpuPercent: busyOf(
                previous?.gpu?.busyTime,
                current.gpu?.busyTime,
                p,
              ),
              decodePercent: busyOf(
                previous?.gpu?.decodeTime,
                current.gpu?.decodeTime,
                p,
              ),
            ),
        ]..sort((a, b) {
          if (a.isApp != b.isApp) return a.isApp ? -1 : 1;
          return b.rssBytes.compareTo(a.rssBytes);
        });

    final measured = [for (final r in rows) ?r.cpuPercent];
    final gpuMeasured = [for (final r in rows) ?r.gpuPercent];
    final decodeMeasured = [for (final r in rows) ?r.decodePercent];
    return ResourceUsage(
      processes: rows,
      rssBytes: rows.fold(0, (sum, r) => sum + r.rssBytes),
      cpuPercent: measured.isEmpty ? null : measured.reduce((a, b) => a + b),
      network: _rate(previous?.network, current.network, elapsed),
      hasGpu: current.gpu != null,
      gpuPercent: gpuMeasured.isEmpty
          ? null
          : gpuMeasured.reduce((a, b) => a + b),
      gpuDevicePercent: current.gpu?.deviceUtilizationPercent,
      hasMediaEngine: current.mediaEngine != null,
      mediaEnginePercent: mediaOf(),
      hasDecode: current.gpu?.decodeTime != null,
      decodePercent: decodeMeasured.isEmpty
          ? null
          : decodeMeasured.reduce((a, b) => a + b),
    );
  }

  static NetworkRate? _rate(
    NetworkCounters? a,
    NetworkCounters? b,
    Duration elapsed,
  ) {
    if (a == null || b == null || elapsed <= Duration.zero) return null;
    if (a.systemWide != b.systemWide || a.perSocket != b.perSocket) return null;
    var received = 0;
    var sent = 0;
    for (final MapEntry(:key, :value) in b.bytes.entries) {
      final old = a.bytes[key] ?? (b.perSocket ? (received: 0, sent: 0) : null);
      // A key we have not seen has no baseline; counting its lifetime total
      // would be a spike, not a rate. A smaller counter is a restarted one.
      if (old == null) continue;
      received += math.max(0, value.received - old.received);
      sent += math.max(0, value.sent - old.sent);
    }
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    return NetworkRate(
      downBytesPerSecond: received / seconds,
      upBytesPerSecond: sent / seconds,
      systemWide: b.systemWide,
    );
  }
}
