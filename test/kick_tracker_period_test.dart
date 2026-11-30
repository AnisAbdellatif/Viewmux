import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_tracker.dart';

void main() {
  const t = 1700000000;
  const day = 86400;

  KickTrackerStream makeStream({
    required int id,
    required int secondsAgo,
    Duration airtime = const Duration(hours: 2),
    double? avgViewers,
    int? peakViewers,
    double? hoursWatched,
    int? messages,
    int? uniqueChatters,
    int? followerGain,
    bool excluded = false,
  }) => KickTrackerStream(
    id: id,
    startedAt: DateTime.fromMillisecondsSinceEpoch(
      (t - secondsAgo) * 1000,
      isUtc: true,
    ),
    airtime: airtime,
    avgViewers: avgViewers,
    peakViewers: peakViewers,
    hoursWatched: hoursWatched,
    messages: messages,
    uniqueChatters: uniqueChatters,
    followerGain: followerGain,
    excluded: excluded,
  );

  test('current and previous periods, counts, and aggregations', () {
    final s1 = makeStream(
      id: 1,
      secondsAgo: 1 * day,
      airtime: const Duration(hours: 2),
      hoursWatched: 200,
      peakViewers: 150,
      messages: 600,
      uniqueChatters: 40,
    );
    final s2 = makeStream(
      id: 2,
      secondsAgo: 5 * day,
      airtime: const Duration(hours: 1),
      messages: 999,
      excluded: true,
    );
    final s3 = makeStream(
      id: 3,
      secondsAgo: 10 * day,
      airtime: const Duration(hours: 4),
      hoursWatched: 400,
      peakViewers: 120,
      messages: 600,
      uniqueChatters: 60,
    );
    final s4 = makeStream(
      id: 4,
      secondsAgo: 40 * day,
      airtime: const Duration(hours: 3),
      peakViewers: 80,
      hoursWatched: 150,
      followerGain: 25,
    );
    final s5 = makeStream(
      id: 5,
      secondsAgo: 45 * day,
      airtime: const Duration(hours: 2),
      peakViewers: 90,
      hoursWatched: 100,
      followerGain: -5,
    );

    final stats = KickTrackerStats(
      slug: 'testchannel',
      live: false,
      streamsTo: t,
      streamsFrom: t - 90 * day,
      streams: [s1, s2, s3, s4, s5],
    );

    final cur = stats.current;
    expect(cur.streams, 2);
    expect(cur.airtime, const Duration(hours: 6));
    expect(cur.peakViewers, 150);
    // avgViewers = Σ hoursWatched (600) / Σ hours (6) = 100
    expect(cur.avgViewers, 100.0);
    expect(cur.hoursWatched, 600.0);
    // No stream in current recorded followerGain -> null
    expect(cur.followerGain, isNull);
    expect(cur.messages, 1200);
    // avgUniqueChatters is the arithmetic mean: (40 + 60) / 2 = 50
    expect(cur.avgUniqueChatters, 50.0);
    // messagesPerHour: Σ messages (1200) / Σ hours (6) = 200
    expect(cur.messagesPerHour, 200.0);

    final prev = stats.previous;
    expect(prev, isNotNull);
    expect(prev!.streams, 2);
    expect(prev.airtime, const Duration(hours: 5));
    expect(prev.peakViewers, 90);
    expect(prev.hoursWatched, 250.0);
    expect(prev.followerGain, 20);
    // No stream in previous recorded messages or uniqueChatters -> null
    expect(prev.messages, isNull);
    expect(prev.avgUniqueChatters, isNull);
    expect(prev.messagesPerHour, isNull);
  });

  test('previous is null when streamsFrom > T - 60d or null', () {
    final streams = [
      makeStream(id: 1, secondsAgo: 10 * day),
      makeStream(id: 2, secondsAgo: 40 * day),
    ];

    final clampedStats = KickTrackerStats(
      slug: 'testchannel',
      live: false,
      streamsTo: t,
      streamsFrom: t - 59 * day,
      streams: streams,
    );
    expect(clampedStats.previous, isNull);

    final nullFromStats = KickTrackerStats(
      slug: 'testchannel',
      live: false,
      streamsTo: t,
      streamsFrom: null,
      streams: streams,
    );
    expect(nullFromStats.previous, isNull);
  });

  test('previous is null when 500 streams cut after T - 60d', () {
    // 500 streams all started between T - 50d and T - 1d
    final streams = [
      for (var i = 0; i < KickTrackerStats.streamsLimit; i++)
        makeStream(id: i, secondsAgo: 1 * day + i * 3600),
    ];
    final stats = KickTrackerStats(
      slug: 'testchannel',
      live: false,
      streamsTo: t,
      streamsFrom: t - 90 * day,
      streams: streams,
    );
    expect(stats.previous, isNull);
  });

  test('currentSince is set when streamsFrom > T - 30d, else null', () {
    final streams = [makeStream(id: 1, secondsAgo: 10 * day)];

    final clampedCurrent = KickTrackerStats(
      slug: 'testchannel',
      live: false,
      streamsTo: t,
      streamsFrom: t - 20 * day,
      streams: streams,
    );
    expect(
      clampedCurrent.currentSince,
      DateTime.fromMillisecondsSinceEpoch((t - 20 * day) * 1000, isUtc: true),
    );

    final completeCurrent = KickTrackerStats(
      slug: 'testchannel',
      live: false,
      streamsTo: t,
      streamsFrom: t - 40 * day,
      streams: streams,
    );
    expect(completeCurrent.currentSince, isNull);
  });

  test('percentChange calculations', () {
    expect(percentChange(10, 0), isNull);
    expect(percentChange(15, 10), 50.0);
    expect(percentChange(null, 10), isNull);
    expect(percentChange(10, null), isNull);
    expect(percentChange(10, -5), isNull);
  });
}
