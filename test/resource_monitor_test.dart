import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/process_sampler.dart';
import 'package:viewmux/domain/models/resource_usage.dart';
import 'package:viewmux/ui/resources/format.dart';

ProcessSample proc(int pid, int ppid, int cpuMs, {int rss = 1024}) =>
    ProcessSample(
      pid: pid,
      parentPid: ppid,
      name: 'p$pid',
      rssBytes: rss,
      cpuTime: Duration(milliseconds: cpuMs),
    );

void main() {
  group('parsers', () {
    test('ps: path with spaces, every time form', () {
      final out = '''
    1     0  18464  10:59.38 /sbin/launchd
  337   100   1408   1:02:03.50 /Applications/Libre Wolf.app/Contents/MacOS/librewolf
  338   100   1408   2-01:00:00 /usr/bin/x
''';
      final p = parsePs(out);
      expect(p.map((e) => e.pid), [1, 337, 338]);
      expect(p[1].name, 'librewolf');
      expect(p[1].parentPid, 100);
      expect(p[0].rssBytes, 18464 * 1024);
      expect(
        p[0].cpuTime,
        const Duration(minutes: 10, seconds: 59, milliseconds: 380),
      );
      expect(
        p[1].cpuTime,
        const Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 500),
      );
      expect(p[2].cpuTime, const Duration(days: 2, hours: 1));
    });

    test('nettop: header skipped, dotted names split at the last dot', () {
      final m = parseNettop(
        ',bytes_in,bytes_out,\ncurl.16992,840345,520,\nMy.App.7,1,2,\n',
      );
      expect(m[16992], (received: 840345, sent: 520));
      expect(m[7], (received: 1, sent: 2));
      expect(m.length, 2);
    });

    test('proc stat: name with spaces and parentheses', () {
      final s = parseProcStat(
        '42 (my (odd) name) S 7 42 42 0 -1 4194560 100 0 0 0 150 50 0 0 20 0 1 0 1 1 1',
      )!;
      expect(s.pid, 42);
      expect(s.parentPid, 7);
      expect(s.name, 'my (odd) name');
      expect(s.cpuTime, const Duration(seconds: 2)); // (150+50) ticks of 10 ms
      expect(parseProcStat(null), isNull);
    });

    test('proc status, net/dev', () {
      expect(parseVmRss('Name:\tx\nVmRSS:\t   2048 kB\n'), 2048 * 1024);
      expect(parseVmRss('Name:\tkthreadd\n'), isNull);
      const dev = '''
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo: 1000 1 0 0 0 0 0 0 1000 1 0 0 0 0 0 0
  eth0: 500 5 0 0 0 0 0 0 70 2 0 0 0 0 0 0
  eth1: 5 5 0 0 0 0 0 0 3 2 0 0 0 0 0 0
''';
      expect(parseProcNetDev(dev), (received: 505, sent: 73));
    });

    test('ioreg gpu: clients of one pid add up, device load read', () {
      const out = '''
+-o AGXAcceleratorG17G <class AGXAcceleratorG17G, id 0x1, registered>
  | "PerformanceStatistics" = {"Tiler Utilization %"=8,"Device Utilization %"=50}
  +-o AGXDeviceUserClient <class AGXDeviceUserClient, id 0x2>
  | "AppUsage" = ({"API"="Metal","lastSubmittedTime"=1,"accumulatedGPUTime"=2000000},{"API"="Metal","accumulatedGPUTime"=1000000})
  | "IOUserClientCreator" = "pid 410, WindowServer"
  +-o AGXDeviceUserClient <class AGXDeviceUserClient, id 0x3>
  | "AppUsage" = ({"API"="Metal","accumulatedGPUTime"=3000000})
  | "IOUserClientCreator" = "pid 410, WindowServer"
  +-o AGXDeviceUserClient <class AGXDeviceUserClient, id 0x4>
  | "AppUsage" = ()
  | "IOUserClientCreator" = "pid 415, runningboardd"
''';
      final g = parseIoregGpu(out);
      expect(g.busyTime[410], const Duration(milliseconds: 6));
      expect(g.busyTime[415], Duration.zero);
      expect(g.deviceUtilizationPercent, 50);
    });

    test('windows rows, with GPU engines', () {
      final w = parseWindows(
        'P,10,4,2048,20000000,Viewmux.exe\nP,11,10,100,10000,a,b.exe\nP,0,0,,0,Idle\nN,100,50\n'
        'GS\nG,pid_10_luid_0x0_0x1_phys_0_eng_0_engtype_3D,12.5\n'
        'G,pid_10_luid_0x0_0x1_phys_0_eng_3_engtype_VideoDecode,30\n',
      );
      expect(w.processes.map((e) => e.pid), [10, 11]);
      expect(w.processes[0].cpuTime, const Duration(seconds: 2));
      expect(w.processes[1].name, 'a,b.exe');
      expect(w.network!.systemWide, isTrue);
      expect(w.network!.bytes[0], (received: 100, sent: 50));
      expect(w.gpu, [
        (pid: 10, engine: '3D', percent: 12.5),
        (pid: 10, engine: 'VideoDecode', percent: 30.0),
      ]);
      // Without the marker there are no GPU counters; with it and no rows,
      // the GPU is idle.
      expect(parseWindows('P,10,4,1,1,x\n').gpu, isNull);
      expect(parseWindows('GS\n').gpu, isEmpty);
    });

    test('drm fdinfo: decode apart from graphics, one client once', () {
      const i915 = '''
pos:\t0
drm-driver:\ti915
drm-pdev:\t0000:00:02.0
drm-client-id:\t42
drm-engine-render:\t2000000 ns
drm-engine-copy:\t1000000 ns
drm-engine-video:\t5000000 ns
drm-engine-capacity-video:\t2
drm-engine-video-enhance:\t1000000 ns
''';
      final c = parseDrmFdInfo(i915)!;
      expect(c.key, '0000:00:02.0/42');
      expect(c.decode, const Duration(milliseconds: 5));
      expect(c.busy, const Duration(milliseconds: 4));
      expect(
        parseDrmFdInfo(
          'drm-driver: amdgpu\ndrm-client-id: 1\ndrm-engine-gfx: 3000 ns\ndrm-engine-dec: 4000 ns',
        )!.decode,
        const Duration(microseconds: 4),
      );
      expect(parseDrmFdInfo('pos:\t0\nflags:\t02\n'), isNull);
      expect(parseDrmFdInfo(null), isNull);
    });

    test('ss: own sockets only, per connection, acked bytes as sent', () {
      const out = '''
ESTAB 0 0 10.0.0.2:5000 1.2.3.4:443 users:(("viewmux",pid=7,fd=9))
\t cubic wscale:7,7 bytes_sent:900 bytes_acked:800 bytes_received:5000 segs_out:3
ESTAB 0 0 10.0.0.2:5001 1.2.3.4:443 users:(("other",pid=99,fd=3))
\t cubic bytes_acked:1 bytes_received:2
ESTAB 0 0 10.0.0.2:5002 1.2.3.4:443
\t cubic bytes_acked:1 bytes_received:2
''';
      final m = parseSs(out, {7});
      expect(m.length, 1);
      expect(m.values.single, (received: 5000, sent: 800));
    });

    test('tree: descendants only', () {
      final t = descendantsOf(10, [
        proc(10, 1, 0),
        proc(11, 10, 0),
        proc(12, 11, 0),
        proc(13, 1, 0),
      ]);
      expect(t.map((e) => e.pid).toSet(), {10, 11, 12});
      expect(descendantsOf(99, [proc(10, 1, 0)]), isEmpty);
    });

    test(
      'tree: excludePids omits excluded processes and their descendants',
      () {
        final all = [
          proc(10, 1, 0),
          proc(11, 10, 0),
          proc(12, 11, 0),
          proc(13, 10, 0),
          proc(14, 13, 0),
        ];
        final t = descendantsOf(10, all, excludePids: {11});
        expect(t.map((e) => e.pid).toSet(), {10, 13, 14});
        expect(descendantsOf(10, all, excludePids: {10}), isEmpty);
      },
    );
  });

  group('ResourceUsage.between', () {
    ResourceSample at(int s, List<ProcessSample> p, [NetworkCounters? n]) =>
        ResourceSample(
          at: Duration(seconds: s),
          processes: p,
          network: n,
        );

    test('first sample: sizes known, rates unknown', () {
      final u = ResourceUsage.between(
        null,
        at(0, [proc(1, 0, 0, rss: 5)]),
        appPid: 1,
      );
      expect(u.rssBytes, 5);
      expect(u.cpuPercent, isNull);
      expect(u.network, isNull);
    });

    test('cpu is a percent of one core, sorted app first then by memory', () {
      final u = ResourceUsage.between(
        at(0, [
          proc(1, 0, 0, rss: 1),
          proc(2, 1, 0, rss: 9),
          proc(3, 1, 0, rss: 5),
        ]),
        at(2, [
          proc(1, 0, 1000, rss: 1),
          proc(2, 1, 4000, rss: 9),
          proc(3, 1, 0, rss: 5),
        ]),
        appPid: 1,
      );
      expect(u.processes.map((e) => e.pid), [1, 2, 3]);
      expect(u.processes[0].cpuPercent, closeTo(50, 0.01));
      expect(u.processes[1].cpuPercent, closeTo(200, 0.01));
      expect(u.cpuPercent, closeTo(250, 0.01));
    });

    test('a reused pid and a new pid have no cpu figure', () {
      final u = ResourceUsage.between(
        at(0, [proc(1, 0, 5000)]),
        at(1, [proc(1, 0, 10), proc(2, 1, 10)]),
        appPid: 1,
      );
      expect(u.cpuPercent, isNull);
    });

    test('gpu: percent of one second, no client reads zero', () {
      ResourceSample g(int s, Map<int, Duration> t) => ResourceSample(
        at: Duration(seconds: s),
        processes: [proc(1, 0, 0), proc(2, 1, 0)],
        gpu: GpuCounters(
          busyTime: t,
          decodeTime: {1: Duration(milliseconds: 500 * s)},
          deviceUtilizationPercent: 40,
        ),
      );
      final u = ResourceUsage.between(
        g(0, {1: const Duration(seconds: 1)}),
        g(2, {1: const Duration(seconds: 2)}),
        appPid: 1,
      );
      expect(u.hasGpu, isTrue);
      expect(u.processes[0].gpuPercent, closeTo(50, 0.01));
      expect(u.processes[1].gpuPercent, 0);
      expect(u.gpuPercent, closeTo(50, 0.01));
      expect(u.gpuDevicePercent, 40);
      expect(u.hasDecode, isTrue);
      expect(u.processes[0].decodePercent, closeTo(50, 0.01));
      expect(u.processes[1].decodePercent, 0);
      final first = ResourceUsage.between(null, g(0, {}), appPid: 1);
      expect(first.hasGpu, isTrue);
      expect(first.gpuPercent, isNull);
    });

    test('media engine: share of time above the lowest floor', () {
      ResourceSample m(int s, int busy, int total) => ResourceSample(
        at: Duration(seconds: s),
        processes: [proc(1, 0, 0)],
        mediaEngine: MediaEngineCounters(busyTicks: busy, totalTicks: total),
      );
      final u = ResourceUsage.between(
        m(0, 100, 1000),
        m(2, 400, 2000),
        appPid: 1,
      );
      expect(u.hasMediaEngine, isTrue);
      expect(u.mediaEnginePercent, closeTo(30, 0.01));
      expect(
        ResourceUsage.between(null, m(0, 1, 2), appPid: 1).mediaEnginePercent,
        isNull,
      );
      // A counter that went backwards is a different boot of the channel.
      expect(
        ResourceUsage.between(
          m(0, 500, 1000),
          m(2, 400, 2000),
          appPid: 1,
        ).mediaEnginePercent,
        isNull,
      );
    });

    test('network: bytes per second, exits and new keys never go negative', () {
      NetworkCounters c(Map<int, ({int received, int sent})> b) =>
          NetworkCounters(systemWide: false, bytes: b);
      final u = ResourceUsage.between(
        at(0, [
          proc(1, 0, 0),
        ], c({1: (received: 1000, sent: 100), 2: (received: 50, sent: 0)})),
        at(
          2,
          [proc(1, 0, 0)],
          c({1: (received: 5000, sent: 300), 3: (received: 9999, sent: 9999)}),
        ),
        appPid: 1,
      );
      expect(u.network!.downBytesPerSecond, 2000);
      expect(u.network!.upBytesPerSecond, 100);
    });
  });

  test('formatting', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(1536), '1.50 KB');
    expect(formatBytes(312 * 1024 * 1024), '312 MB');
    expect(formatRate(2 * 1024 * 1024), '2.00 MB/s');
    expect(formatPercent(7.25), '7.3%'); // 7.25 rounds to even in binary
    expect(formatPercent(120), '120%');
  });

  // The real OS, once: proves the macOS tools' output still matches the
  // parsers. Skipped elsewhere; Linux and Windows are covered by fixtures only.
  test('macOS sampler sees this process', () async {
    final s = MacProcessSampler();
    final a = await s.sample(pid);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final b = await s.sample(pid);
    expect(a.processes.map((p) => p.pid), contains(pid));
    final names = a.processes.map((p) => p.name);
    expect(names, isNot(contains('ps')));
    expect(names, isNot(contains('nettop')));
    expect(names, isNot(contains('ioreg')));
    expect(a.processes.first.rssBytes, greaterThan(0));
    final u = ResourceUsage.between(a, b, appPid: pid);
    expect(u.cpuPercent, isNotNull);
    expect(a.network, isNotNull);
    expect(a.gpu, isNotNull);
    // Present on an M-series Mac whose IOReport has the decoder channel; the
    // reader returns null, not a zero, on one that does not.
    final media = a.mediaEngine;
    if (media != null) {
      expect(media.totalTicks, greaterThan(0));
      expect(media.busyTicks, inInclusiveRange(0, media.totalTicks));
    }
  }, skip: !Platform.isMacOS);
}
