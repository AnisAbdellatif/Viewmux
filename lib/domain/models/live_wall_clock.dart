/// Where on the broadcaster's wall clock a live stream's playhead is, learned
/// from the `#EXT-X-PROGRAM-DATE-TIME` tags AWS IVS puts on every segment.
///
/// That tag is the moment IVS ingested the segment, so the figure is
/// ingest-to-screen: the streamer's own encode and upload delay is not in it.
/// It is the same quantity IVS's web player calls live latency, which is what
/// makes it comparable with kick.com in a browser.
///
/// Position zero of a freshly opened libmdk player is the start of the segment
/// the demuxer began on, so the playhead's wall time is that segment's tag plus
/// the position. A discontinuity in the stream would shift it; nothing here
/// notices one.
final class LiveWallClock {
  /// Server clock minus local clock, from the newest playlist's
  /// `X-SERVER-TIME`. Without it a skewed system clock would read as latency.
  Duration _offset = Duration.zero;

  /// Server-clock time of position zero; null until the first playlist after
  /// [restart].
  DateTime? _origin;

  /// IVS stamps `X-SERVER-TIME` once, when it first creates the playlist
  /// session, and repeats it unchanged on every later reload (measured: 11 s of
  /// reloads, one constant value). It only equals "now" at the fetch that
  /// brought a new value, so the offset is taken then and never again.
  DateTime? _seenServerTime;

  /// Forget the anchor. Called whenever a new player is opened, because its
  /// position starts again from zero.
  void restart() => _origin = null;

  /// A playlist was served. [starts] are its segments' start times in order
  /// (prefetched ones included), [startIndex] the negative
  /// `live_start_index` the demuxer will use on it.
  void observe({
    required List<DateTime> starts,
    required int startIndex,
    DateTime? serverTime,
    required DateTime fetchedAt,
  }) {
    if (serverTime != null && serverTime != _seenServerTime) {
      _seenServerTime = serverTime;
      _offset = serverTime.difference(fetchedAt);
    }
    final i = starts.length + startIndex;
    if (_origin == null && i >= 0 && i < starts.length) _origin = starts[i];
  }

  /// How far behind the broadcast [position] is, or null while unknown.
  ///
  /// Signed on purpose: a negative value is impossible, so it means the anchor
  /// is off (or position ran faster than the clock, e.g. catching up), and
  /// hiding it would hide the very thing needed to tell which.
  Duration? latency(Duration position, {DateTime? now}) {
    final origin = _origin;
    if (origin == null) return null;
    final serverNow = (now ?? DateTime.now().toUtc()).add(_offset);
    return serverNow.difference(origin.add(position));
  }
}
