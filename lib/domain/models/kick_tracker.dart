/// What KickTracker (kicktracker.anisabdellatif.me, its read API `/api/v1`)
/// knows about a Kick channel. KickTracker is not Kick: it is a separate site
/// that polls the channels it tracks once a minute. Web-safe.
///
/// Its contract: `null` means unknown, never zero — a figure it did not record
/// stays null here and is never summed or drawn as 0.
library;

import 'dart:math' as math;

/// One series from `/channels/<slug>/viewers`: bucket starts in unix seconds,
/// each bucket's average and peak, and the stretches KickTracker was not
/// collecting (drawn as breaks, not lines across).
final class KickTrackerSeries {
  const KickTrackerSeries({
    required this.t,
    required this.avg,
    required this.max,
    this.gaps = const [],
  });

  final List<int> t;
  final List<double?> avg;
  final List<double?> max;
  final List<(int, int)> gaps;

  bool get hasData => avg.any((v) => v != null);

  static KickTrackerSeries? fromJson(Object? json) {
    if (json is! Map) return null;
    final t = _ints(json['t']);
    if (t == null) return null;
    final avg = _numbers(json['avg'], t.length);
    final max = _numbers(json['max'], t.length);
    return KickTrackerSeries(
      t: t,
      avg: avg,
      max: max,
      gaps: [
        for (final g in json['gaps'] as List? ?? const [])
          if (g case [final num from, final num to]) (from.toInt(), to.toInt()),
      ],
    );
  }
}

/// One row of `/channels/<slug>/streams`.
final class KickTrackerStream {
  const KickTrackerStream({
    required this.id,
    required this.startedAt,
    required this.airtime,
    this.endedAt,
    this.category,
    this.avgViewers,
    this.peakViewers,
    this.hoursWatched,
    this.messages,
    this.uniqueChatters,
    this.followerGain,
    this.excluded = false,
  });

  final int id;
  final DateTime startedAt;

  /// Null while the stream is live.
  final DateTime? endedAt;
  final Duration airtime;
  final String? category;
  final double? avgViewers;
  final int? peakViewers;
  final double? hoursWatched;
  final int? messages;
  final int? uniqueChatters;

  /// Follower gain over the stream; may be negative.
  final int? followerGain;

  /// Left out of the channel's figures by KickTracker's admins (a restream,
  /// a test).
  final bool excluded;

  bool get live => endedAt == null;

  static KickTrackerStream? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final started = DateTime.tryParse('${json['started_at']}');
    if (id is! int || started == null) return null;
    return KickTrackerStream(
      id: id,
      startedAt: started,
      endedAt: DateTime.tryParse('${json['ended_at']}'),
      airtime: Duration(seconds: (json['airtime_s'] as num?)?.toInt() ?? 0),
      category: json['category'] as String?,
      avgViewers: (json['avg_viewers'] as num?)?.toDouble(),
      peakViewers: (json['peak_viewers'] as num?)?.toInt(),
      hoursWatched: (json['hours_watched'] as num?)?.toDouble(),
      messages: (json['messages'] as num?)?.toInt(),
      uniqueChatters: (json['unique_chatters'] as num?)?.toInt(),
      followerGain: (json['follower_gain'] as num?)?.toInt(),
      excluded: json['excluded'] == true,
    );
  }
}

/// Everything the stats section draws for one channel. A part the key cannot
/// read (or that failed) is null, and the section leaves it out.
final class KickTrackerStats {
  const KickTrackerStats({
    required this.slug,
    required this.live,
    this.trackedSince,
    this.streams,
    this.streamsFrom,
    this.streamsTo,
  });

  final String slug;
  final bool live;
  final DateTime? trackedSince;

  /// Newest first, over [streamsPeriod].
  final List<KickTrackerStream>? streams;

  final int? streamsFrom;
  final int? streamsTo;

  static const periodDays = 30;

  /// Covers the current period and the one before it; the API's next period down
  /// (30d) would not.
  static const streamsPeriod = '90d';

  /// The API's maximum.
  static const streamsLimit = 500;

  /// The streams that count toward the channel's figures.
  Iterable<KickTrackerStream> get counted =>
      (streams ?? const []).where((s) => !s.excluded);

  int get _end => streamsTo ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  int get _currentStart => _end - periodDays * 86400;
  int get _previousStart => _end - 2 * periodDays * 86400;
  int _sec(KickTrackerStream s) => s.startedAt.millisecondsSinceEpoch ~/ 1000;

  /// The answer was cut by [streamsLimit] somewhere after [since] (unix s):
  /// it is full and its oldest stream started at or after [since].
  bool _cutAfter(int since) {
    final list = streams ?? const [];
    return list.length >= streamsLimit && _sec(list.last) >= since;
  }

  /// The last [periodDays] days, over the streams that count.
  KickTrackerPeriod get current => KickTrackerPeriod.of(
    counted.where((s) => _sec(s) >= _currentStart && _sec(s) < _end),
  );

  /// The [periodDays] days before [current]; null when the answer does not
  /// cover all of them (the key is clamped, or the limit cut it), because a
  /// part of a period compared with a whole one would be a wrong percentage.
  KickTrackerPeriod? get previous {
    if (streams == null) return null;
    final from = streamsFrom;
    if (from == null || from > _previousStart || _cutAfter(_previousStart)) {
      return null;
    }
    return KickTrackerPeriod.of(
      counted.where(
        (s) => _sec(s) >= _previousStart && _sec(s) < _currentStart,
      ),
    );
  }

  /// When [current] covers less than [periodDays] days: the start of what it
  /// does cover. Null when it is complete.
  DateTime? get currentSince {
    if (streams == null) return null;
    final start = _currentStart;
    if (streamsFrom != null && streamsFrom! > start) {
      return DateTime.fromMillisecondsSinceEpoch(
        streamsFrom! * 1000,
        isUtc: true,
      );
    } else if (_cutAfter(start)) {
      return streams!.last.startedAt;
    } else {
      return null;
    }
  }
}

/// One period's figures over the streams that started in it. A figure no
/// stream recorded is null — unknown, never zero — and each figure is taken
/// over the streams that have it.
final class KickTrackerPeriod {
  const KickTrackerPeriod({
    required this.streams,
    required this.airtime,
    this.avgViewers,
    this.peakViewers,
    this.hoursWatched,
    this.followerGain,
    this.messages,
    this.avgUniqueChatters,
    this.messagesPerHour,
  });

  factory KickTrackerPeriod.of(Iterable<KickTrackerStream> streams) {
    final list = streams.toList();
    final totalAirtime = list.fold(Duration.zero, (a, s) => a + s.airtime);

    final w = list.where((s) => s.hoursWatched != null);
    final wHours = w.fold(0.0, (a, s) => a + s.airtime.inSeconds / 3600);
    final double? avgViewers = w.isEmpty || wHours == 0
        ? null
        : w.fold(0.0, (a, s) => a + s.hoursWatched!) / wHours;

    final peaks = list.map((s) => s.peakViewers).nonNulls;
    final int? peakViewers = peaks.isEmpty ? null : peaks.reduce(math.max);

    final hw = list.map((s) => s.hoursWatched).nonNulls;
    final double? hoursWatched = hw.isEmpty ? null : hw.reduce((a, b) => a + b);

    final fg = list.map((s) => s.followerGain).nonNulls;
    final int? followerGain = fg.isEmpty ? null : fg.reduce((a, b) => a + b);

    final msgs = list.map((s) => s.messages).nonNulls;
    final int? messages = msgs.isEmpty ? null : msgs.reduce((a, b) => a + b);

    final chatters = list.map((s) => s.uniqueChatters).nonNulls;
    final double? avgUniqueChatters = chatters.isEmpty
        ? null
        : chatters.reduce((a, b) => a + b) / chatters.length;

    final m = list.where(
      (s) => s.messages != null && s.airtime > Duration.zero,
    );
    final mHours = m.fold(0.0, (a, s) => a + s.airtime.inSeconds / 3600);
    final double? messagesPerHour = m.isEmpty || mHours == 0
        ? null
        : m.fold(0, (a, s) => a + s.messages!) / mHours;

    return KickTrackerPeriod(
      streams: list.length,
      airtime: totalAirtime,
      avgViewers: avgViewers,
      peakViewers: peakViewers,
      hoursWatched: hoursWatched,
      followerGain: followerGain,
      messages: messages,
      avgUniqueChatters: avgUniqueChatters,
      messagesPerHour: messagesPerHour,
    );
  }

  final int streams;
  final Duration airtime;
  final double? avgViewers;
  final int? peakViewers;
  final double? hoursWatched;
  final int? followerGain;
  final int? messages;

  /// Mean of the streams' own distinct-chatter counts: KickTracker has no
  /// distinct count over a period, and summing per-stream counts would
  /// count a regular once per stream.
  final double? avgUniqueChatters;

  /// Messages per hour on air, over the streams that recorded both.
  final double? messagesPerHour;
}

/// Percent change from [previous] to [current]; null when either is unknown
/// or [previous] is not positive (no meaningful base to compare with).
double? percentChange(num? current, num? previous) =>
    current == null || previous == null || previous <= 0
    ? null
    : (current - previous) / previous * 100;

/// The live chart's readings for the stream on air, as KickPlus draws them:
/// the last [historyMinutes] of KickTracker's once-a-minute viewer readings
/// and, per rolling window in [windows], the active chatters at each reading.
final class KickTrackerLive {
  const KickTrackerLive({
    required this.live,
    this.viewersNow,
    this.chattersNow,
    this.viewers,
    this.chatters = const {},
  });

  /// Not live: nothing else is set.
  const KickTrackerLive.offline() : this(live: false);

  final bool live;

  /// `/now`'s latest reading; null when KickTracker's is older than 5 minutes.
  final int? viewersNow;

  /// Distinct chatters in the last 5 whole minutes; null unless KickTracker
  /// was listening to the chat all that time.
  final int? chattersNow;

  /// Readings since [historyMinutes] ago (avg is the reading). Null when the
  /// key cannot read viewers or the answer had none.
  final KickTrackerSeries? viewers;

  /// Window (minutes) → active chatters at each of [viewers]'s readings, the
  /// same length as its `t`. A window whose answer failed is absent.
  final Map<int, List<int?>> chatters;

  /// KickPlus's ranges: each is both the span drawn and the chatter window.
  static const windows = [5, 10, 15];
  static const defaultWindow = 10;
  static const historyMinutes = 15;

  /// KickTracker reads viewers once a minute; asking more often gains nothing.
  static const refresh = Duration(minutes: 1);

  /// A reading takes the count of the minute it was taken in, or of the
  /// minute before when that minute has no entry yet (KickPlus's
  /// `samplesFromApi`). [answers] maps window → decoded chatters body (or
  /// null); malformed or null answers are left out.
  static Map<int, List<int?>> alignChatters(
    List<int> t,
    Map<int, Object?> answers,
  ) {
    final result = <int, List<int?>>{};
    for (final MapEntry(key: window, value: raw) in answers.entries) {
      if (raw case {'t': final List ts, 'chatters': final List cs}) {
        final len = math.min(ts.length, cs.length);
        final byMinute = <int, int?>{
          for (var i = 0; i < len; i++)
            if (ts[i] case final num tn) tn.toInt(): (cs[i] as num?)?.toInt(),
        };
        final aligned = <int?>[];
        for (final sec in t) {
          final m = sec ~/ 60 * 60;
          aligned.add(byMinute.containsKey(m) ? byMinute[m] : byMinute[m - 60]);
        }
        result[window] = aligned;
      }
    }
    return result;
  }
}

List<int>? _ints(Object? json) =>
    json is List ? [for (final v in json) (v as num).toInt()] : null;

/// Padded or cut to [length] so a malformed answer cannot index past the end.
List<double?> _numbers(Object? json, int length) {
  final list = json is List ? json : const [];
  return [
    for (var i = 0; i < length; i++)
      i < list.length ? (list[i] as num?)?.toDouble() : null,
  ];
}
