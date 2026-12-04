/// What the loopback HLS proxy measured while delivering one stream: only
/// numbers it observed itself, never an estimate. Null where nothing has been
/// measured yet.
final class DeliveryStats {
  const DeliveryStats({
    this.segments = 0,
    this.bytes = 0,
    this.cacheHits = 0,
    this.retries = 0,
    this.resumes = 0,
    this.refreshes = 0,
    this.failures = 0,
    this.firstByte,
    this.bytesPerSecond,
    this.rewindAvailable = Duration.zero,
  });

  /// Segments (and files) answered, from upstream or from the proxy's memory.
  final int segments;

  /// Bytes read from upstream.
  final int bytes;

  /// Segments answered from memory: retained history, or fetched ahead.
  final int cacheHits;

  /// Upstream requests repeated before a byte reached the player.
  final int retries;

  /// Transfers that broke mid-body and were continued with a `Range`.
  final int resumes;

  /// Times the playlist URL was re-resolved after Kick refused it.
  final int refreshes;

  /// Requests that failed even after retrying; the player saw an error.
  final int failures;

  /// Time from sending the last segment request to its response headers.
  final Duration? firstByte;

  /// Recent download speed, taken while the transfer was running: time spent
  /// waiting on the bandwidth cap is left out, so it is the path's speed and
  /// not the viewer's cap.
  final double? bytesPerSecond;

  /// How far back a live stream can be rewound from what the proxy holds.
  final Duration rewindAvailable;
}
