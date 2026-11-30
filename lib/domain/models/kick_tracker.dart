/// What KickTracker (kicktracker.anisabdellatif.me, its read API `/api/v1`)
/// knows about a Kick channel. KickTracker is not Kick: it is a separate site
/// that polls the channels it tracks once a minute. Web-safe.
///
/// Its contract: `null` means unknown, never zero — a figure it did not record
/// stays null here and is never summed or drawn as 0.
library;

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
    this.timezone,
    this.streams,
    this.viewers,
    this.heatmap,
  });

  final String slug;
  final bool live;
  final DateTime? trackedSince;

  /// IANA name; the heatmap's days and hours are in it.
  final String? timezone;

  /// Newest first, over [streamsPeriod].
  final List<KickTrackerStream>? streams;

  /// Over [viewersPeriod].
  final KickTrackerSeries? viewers;

  /// Average viewers, 7 rows (Monday first) × 24 hours.
  final List<List<int?>>? heatmap;

  static const streamsPeriod = '30d';

  /// The relay's maximum; a channel streaming more often than this in 30 days
  /// is reported as its latest 100.
  static const streamsLimit = 100;

  static const viewersPeriod = '7d';

  /// The streams that count toward the channel's figures.
  Iterable<KickTrackerStream> get counted =>
      (streams ?? const []).where((s) => !s.excluded);

  bool get streamsCapped => (streams?.length ?? 0) >= streamsLimit;

  static List<List<int?>>? heatmapFromJson(Object? json) {
    final rows = json is Map ? json['values'] : null;
    if (rows is! List || rows.length != 7) return null;
    return [
      for (final row in rows)
        if (row is List && row.length == 24)
          [for (final v in row) (v as num?)?.round()]
        else
          List<int?>.filled(24, null),
    ];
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
