import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:kicksdk/io.dart' as sdk;

import '../../domain/models/delivery_stats.dart';
import '../../domain/models/live_wall_clock.dart';

/// Serves live HLS playlists to libmdk with their prefetched segments made
/// visible, which is what low latency on Kick (and Twitch) is made of.
///
/// AWS IVS, which serves both, lists the segments still being encoded at the
/// end of each playlist as `#EXT-X-PREFETCH:<url>`. Fetching one returns the
/// segment as it is produced, so a player that reads them sits a couple of
/// seconds behind the broadcaster. FFmpeg's HLS demuxer does not know the tag
/// and skips it: it starts three *finished* segments back and never reads
/// past the last finished one, which on Kick's 2–4 second segments is ten
/// seconds or more behind.
///
/// This rewrites each prefetch line into an ordinary segment entry — the same
/// trick streamlink uses for Twitch — and hands libmdk a loopback URL for the
/// rewritten playlist. Only the playlist passes through here: segment URLs
/// are made absolute and point straight at the CDN, unless a bandwidth cap
/// is set. Kick recordings also route segments here for a short seek history
/// and a read-ahead, and Kick broadcasts for a rewind buffer (see [wrap]).
///
/// It is not an open proxy. It serves only playlists registered through
/// [wrap], under unguessable tokens, and listens on loopback only.
final class LowLatencyHlsProxy {
  LowLatencyHlsProxy({HttpClient? client, this.maxBytesPerSecond})
    : _client = client ?? (HttpClient()..connectionTimeout = _timeout);

  final HttpClient _client;

  /// The viewer's hard cap, read on every playlist reload, or null for none.
  /// With a cap, segments are fetched through here and handed to libmdk no
  /// faster than this; without one they go straight to the CDN. HLS segments
  /// arrive in bursts — a 2 MB segment in 0.15 s is 100 Mbps — and only
  /// pacing the body can flatten that: neither libmdk nor FFmpeg has a
  /// rate-limit option. Pacing applies per segment request, which is enough
  /// while the demuxer reads one at a time (`http_multiple` is off for live).
  final int? Function()? maxBytesPerSecond;

  /// Segment and file URLs handed out under a cap, and their tokens. Capped by
  /// insertion order so a broadcast watched for hours cannot grow the map for
  /// ever. It has to be roomy: a recording's playlist lists every segment and
  /// the viewer can seek to any of them, so a token evicted too soon is a 404
  /// in the middle of a video (a few hours of 5 s segments, video and audio,
  /// is under 6,000).
  static const _maxSegments = 20000;
  final _segmentTokens = <(Uri, _Stream?, int?), String>{};
  final _segments = <String, _Target>{};

  /// A recording keeps this much before the playhead, and a broadcast this
  /// much behind its edge, so both can be moved back without a refetch.
  static const _historyMs = 30000;
  static const _dvrMs = 60000;

  /// Both windows together at a few tens of Mbps fit with room to spare; the
  /// time windows, not this, are what normally bound memory.
  static const _historyBytes = 160 * 1024 * 1024;
  final _saved = <_Target, _SegmentBody>{};
  int _savedBytes = 0;

  /// Segments after the one just asked for that are fetched ahead of the
  /// player on their own connections. A Kick recording's segments come off an
  /// unthrottled CDN, and one flow reaches about half a link; after a seek the
  /// demuxer asks for one segment at a time, so this is what refills faster.
  static const _aheadCount = 3;
  final _inflight = <_Target, Future<void>>{};
  final _transfers = <_Target, _Transfer>{};

  /// Before the first byte an upstream request is repeated this many times;
  /// after one, a broken transfer is continued this many times.
  static const _retries = 2;

  /// A rewind of less than this is not offered: it would be gone before it
  /// was reached.
  static const _minRewind = Duration(seconds: 5);

  static const _maxRewinds = 16;
  final _rewinds = <String, _Rewind>{};

  /// What the viewer is watching has reached [position] of the recording whose
  /// playlist is [playlist]; history older than the window is dropped.
  void updatePlayhead(Uri playlist, Duration position) {
    final stream = _streamOf(playlist);
    if (stream == null || !stream.retain) return;
    final ms = position.inMilliseconds;
    if ((ms - stream.positionMs).abs() < 1000) return;
    stream.positionMs = ms;
    for (final target in _saved.keys.toList()) {
      if (target.stream == stream && !_withinHistory(target)) _evict(target);
    }
  }

  /// What the proxy has measured delivering the stream behind [playlist].
  DeliveryStats? statsFor(Uri playlist) {
    final stream = _streamOf(playlist);
    if (stream == null) return null;
    return stream.stats.snapshot(rewindAvailable: _available(stream));
  }

  /// A playlist that starts [back] before the live edge of the broadcast
  /// behind [playlist], or null when it was not wrapped with `rewind` or the
  /// proxy holds less than [_minRewind]. [back] is shortened to what is held.
  /// The playlist keeps growing as the broadcast does, so playing it stays
  /// that far behind.
  Future<Uri?> rewind(Uri playlist, Duration back) async {
    final stream = _streamOf(playlist);
    if (stream == null || !stream.dvr) return null;
    final server = await _server;
    if (server == null) return null;
    final wanted = _available(stream) < back ? _available(stream) : back;
    if (wanted < _minRewind) return null;
    var seen = Duration.zero;
    _DvrEntry? start;
    for (final entry in stream.entries.values.toList().reversed) {
      if (!_held(stream, entry)) break;
      start = entry;
      seen += entry.duration;
      if (seen >= wanted) break;
    }
    if (start == null) return null;
    final token = _newToken();
    _rewinds[token] = _Rewind(stream, start.seq);
    if (_rewinds.length > _maxRewinds) _rewinds.remove(_rewinds.keys.first);
    return _local(server, '/$token.m3u8');
  }

  /// Whether [entry] can still be served: its body is in memory, or the CDN's
  /// own playlist still lists it.
  bool _held(_Stream stream, _DvrEntry entry) =>
      _saved.containsKey(entry.target) || stream.listed.contains(entry.uri);

  /// The contiguous run of held segments ending at the live edge.
  Duration _available(_Stream stream) {
    if (!stream.dvr) return Duration.zero;
    var total = Duration.zero;
    for (final entry in stream.entries.values.toList().reversed) {
      if (!_held(stream, entry)) break;
      total += entry.duration;
    }
    return total;
  }

  _Stream? _streamOf(Uri playlist) {
    final path = playlist.path;
    if (!path.endsWith('.m3u8')) return null;
    final token = path.substring(1, path.length - 5);
    return _rewinds[token]?.stream ?? _upstreams[token];
  }

  /// Whether [target]'s body is kept once it has been read.
  bool _keeps(_Target target) {
    final stream = target.stream;
    if (stream == null) return false;
    return stream.dvr || (stream.retain && target.endMs != null);
  }

  bool _withinHistory(_Target target) {
    final stream = target.stream!;
    return stream.dvr
        ? stream.targets.contains(target)
        : target.endMs! > stream.positionMs - _historyMs;
  }

  void _evict(_Target target) {
    _savedBytes -= _saved.remove(target)?.length ?? 0;
  }

  bool _reserve(int bytes) {
    while (_savedBytes + bytes > _historyBytes && _saved.isNotEmpty) {
      _evict(_saved.keys.first);
    }
    if (_savedBytes + bytes > _historyBytes) return false;
    _savedBytes += bytes;
    return true;
  }

  /// One line shared by every request, so video and audio, the prefetch
  /// connection and several tabs add up to the cap instead of each getting it.
  final _pace = Stopwatch()..start();
  Duration _lineFree = Duration.zero;

  /// Same honest User-Agent as `KickApiClient`, for the same Cloudflare
  /// reason.
  static const _userAgent = 'Viewmux/1.0';

  /// FFmpeg reloads a live playlist roughly once a segment; a reload that
  /// takes longer than this has already cost more than it can win back.
  static const _timeout = Duration(seconds: 5);

  /// Never pruned. Entries are a URL each, and a variant that has not been
  /// requested for an hour is still the one a quality switch will ask for —
  /// dropping it would break that switch with a 404 deep inside FFmpeg.
  final _upstreams = <String, _Stream>{};

  Future<HttpServer>? _server;
  final _random = Random.secure();

  /// A loopback URL that serves [upstream], with its prefetch segments listed
  /// when [prefetch] is true (low latency) and left alone otherwise — a cap
  /// alone must not change how far behind the broadcast plays.
  ///
  /// [clock], when given, learns from every playlist served where the playhead
  /// is on the broadcaster's wall clock.
  ///
  /// [honestAgent] sends Kick the same `Viewmux/1.0` as everywhere else (see
  /// [_userAgent]); false hands upstream the player's own User-Agent, which is
  /// what googlevideo has always been asked with.
  ///
  /// [retainSegments] is for a recording: finished segments are kept for
  /// [_historyMs] behind the playhead and the next few are fetched ahead.
  ///
  /// [rewind] is for a broadcast: the last [_dvrMs] of segments are kept so
  /// [LowLatencyHlsProxy.rewind] can serve them again.
  ///
  /// [refresh], for a broadcast, returns the playlist URL again when Kick
  /// refuses the one held (its token lasts ten minutes); null when it cannot.
  Future<Uri> wrap(
    Uri upstream, {
    bool prefetch = true,
    LiveWallClock? clock,
    bool honestAgent = true,
    bool retainSegments = false,
    bool rewind = false,
    Future<Uri?> Function()? refresh,
  }) async {
    final server = await (_server ??= _start());
    final token = _newToken();
    _upstreams[token] = _Stream(
      url: upstream,
      prefetch: prefetch,
      clock: clock,
      honestAgent: honestAgent,
      retain: retainSegments,
      dvr: rewind,
      refresh: refresh,
    );
    return _local(server, '/$token.m3u8');
  }

  /// A loopback URL for a plain media file (a progressive YouTube format),
  /// served with the same pacing as a segment. No extension on the path: the
  /// container is whatever the bytes say, and a wrong guess from the name
  /// would only bias FFmpeg's probe.
  Future<Uri> wrapFile(Uri upstream) async {
    final server = await (_server ??= _start());
    return _segmentUri(server, upstream, honestAgent: false, extension: '');
  }

  String _newToken() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Uri _local(HttpServer server, String path) => Uri(
    scheme: 'http',
    host: server.address.address,
    port: server.port,
    path: path,
  );

  /// [extension] keeps what the playlist named — FFmpeg's HLS demuxer judges
  /// a segment partly by it, and fragmented MP4 is not `.ts` — falling back to
  /// `.ts`, which is all Kick ever serves.
  Uri _segmentUri(
    HttpServer server,
    Uri upstream, {
    bool honestAgent = true,
    String? extension,
    _Stream? stream,
    int? endMs,
  }) {
    final token = _segmentTokens.putIfAbsent((upstream, stream, endMs), () {
      final token = _newToken();
      final target = (
        url: upstream,
        honestAgent: honestAgent,
        stream: stream,
        endMs: endMs,
      );
      _segments[token] = target;
      if (stream != null && stream.retain && endMs != null) {
        stream.index[target] = stream.order.length;
        stream.order.add(target);
      }
      if (_segments.length > _maxSegments) {
        final removed = _segments.remove(_segments.keys.first)!;
        _segmentTokens.remove((removed.url, removed.stream, removed.endMs));
        _evict(removed);
      }
      return token;
    });
    final ext = extension ?? _extensionOf(upstream) ?? '.ts';
    return _local(server, '/s/$token$ext');
  }

  static String? _extensionOf(Uri url) {
    final name = url.pathSegments.isEmpty ? '' : url.pathSegments.last;
    final dot = name.lastIndexOf('.');
    final ext = dot < 0 ? '' : name.substring(dot);
    return RegExp(r'^\.[A-Za-z0-9]{1,5}$').hasMatch(ext) ? ext : null;
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    for (final transfer in _transfers.values) {
      transfer.abort();
    }
    _client.close(force: true);
    if (server != null) await (await server).close(force: true);
  }

  Future<HttpServer> _start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) => unawaited(_serve(request)));
    return server;
  }

  Future<void> _serve(HttpRequest request) async {
    if (request.uri.path.startsWith('/s/')) return _serveSegment(request);
    final response = request.response;
    final path = request.uri.path;
    final token = path.startsWith('/') && path.endsWith('.m3u8')
        ? path.substring(1, path.length - '.m3u8'.length)
        : null;
    final rewind = _rewinds[token];
    final entry = rewind?.stream ?? _upstreams[token];
    try {
      if (request.method != 'GET' || entry == null) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final playlist = await _playlist(entry, observe: rewind == null);
      response.headers.contentType = ContentType(
        'application',
        'vnd.apple.mpegurl',
        charset: 'utf-8',
      );
      response.write(
        rewind == null ? playlist : _rewindPlaylist(entry, rewind),
      );
    } on Exception {
      // FFmpeg treats a failed reload as transient and asks again; a gateway
      // error says what happened without inventing a playlist.
      response.statusCode = HttpStatus.badGateway;
    } finally {
      // The player may already have hung up — a closed tab, a quality
      // switch — and nothing awaits _serve to catch that.
      try {
        await response.close();
      } on Exception {
        // Nobody left to answer.
      }
    }
  }

  /// The upstream playlist, rewritten to point at this proxy, and noted for
  /// the rewind buffer. [observe] is false for a rewound player, whose
  /// position is not the live edge the wall clock describes.
  Future<String> _playlist(_Stream stream, {required bool observe}) async {
    final requestedAt = DateTime.now().toUtc();
    final playlist = await _fetchPlaylist(stream);
    final fetchedAt = DateTime.now().toUtc();
    final capped = (maxBytesPerSecond?.call() ?? 0) > 0;
    final server = await _server!;
    // Byte-range playlists can reuse a URI with implicit offsets.
    final plain = !playlist.contains('#EXT-X-BYTERANGE:');
    final retain = stream.retain && plain;
    final dvr = stream.dvr && plain;
    final rewritten = rewritePrefetch(
      playlist,
      base: stream.url,
      prefetch: stream.prefetch,
      mapSegment: capped || retain || dvr
          ? (u, endMs) => _segmentUri(
              server,
              u,
              honestAgent: stream.honestAgent,
              stream: stream,
              endMs: retain ? endMs : null,
            )
          : null,
    );
    if (dvr) _record(stream, rewritten);
    if (observe && stream.clock != null) {
      final timeline = parseTimeline(rewritten);
      stream.clock!.observe(
        starts: timeline.starts,
        // Kept in step with `live_start_index` in FvpPlayer.open.
        startIndex: stream.prefetch ? -2 : -1,
        serverTime: timeline.serverTime,
        // The server stamped its time somewhere inside the round trip.
        fetchedAt: requestedAt.add(fetchedAt.difference(requestedAt) ~/ 2),
      );
    }
    return rewritten;
  }

  /// Fetches the playlist, repeating a failed or refused attempt: FFmpeg
  /// treats a failed reload as a hiccup, but each one costs it a segment's
  /// worth of waiting. A refusal meaning the token has gone (401, 403, 410)
  /// asks [_Stream.refresh] for a new URL once before giving up.
  Future<String> _fetchPlaylist(_Stream stream) async {
    final clock = Stopwatch()..start();
    var refreshed = false;
    for (var attempt = 0; ; attempt++) {
      try {
        return await _fetch(stream.url);
      } on _Refused catch (e) {
        if (!refreshed && stream.refresh != null && await _refresh(stream)) {
          refreshed = true;
          continue;
        }
        stream.stats.failures++;
        throw HttpException('HTTP ${e.status}', uri: stream.url);
      } on Exception {
        // A slow answer already cost its timeout; one more try at most.
        if (attempt >= _retries || clock.elapsed > _timeout) {
          stream.stats.failures++;
          rethrow;
        }
        stream.stats.retries++;
        await Future<void>.delayed(Duration(milliseconds: 150 * (attempt + 1)));
      }
    }
  }

  /// Asks for a fresh playlist URL, at most once every ten seconds per
  /// stream, and whatever else is waiting shares the answer.
  Future<bool> _refresh(_Stream stream) {
    final running = stream.refreshing;
    if (running != null) return running;
    final last = stream.lastRefresh;
    if (last != null && last.elapsed < const Duration(seconds: 10)) {
      return Future.value(false);
    }
    return stream.refreshing = () async {
      try {
        final url = await stream.refresh!().timeout(const Duration(seconds: 8));
        stream.lastRefresh = Stopwatch()..start();
        if (url == null) return false;
        stream.url = url;
        stream.stats.refreshes++;
        return true;
      } on Exception {
        stream.lastRefresh = Stopwatch()..start();
        return false;
      } finally {
        stream.refreshing = null;
      }
    }();
  }

  /// Notes the segments of a broadcast's [playlist] (already rewritten, so
  /// every URI is one of ours) in order, with the tags that belong to each.
  /// A segment seen again — a prefetched one, now finished — keeps its place
  /// and takes the newer duration.
  void _record(_Stream stream, String playlist) {
    var block = <String>[];
    var duration = Duration.zero;
    final listed = <String>{};
    for (final raw in const LineSplitter().convert(playlist)) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-MAP:')) {
        stream.map = line;
      } else if (line.startsWith('#EXTINF:')) {
        final seconds = double.tryParse(line.substring(8).split(',').first);
        duration = Duration(microseconds: ((seconds ?? 0) * 1e6).round());
        block.add(line);
      } else if (line.startsWith('#EXT-X-PROGRAM-DATE-TIME:') ||
          line.startsWith('#EXT-X-DISCONTINUITY')) {
        block.add(line);
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        listed.add(line);
        final existing = stream.entries[line];
        if (existing != null) {
          existing.duration = duration;
          existing.block = block;
        } else if (_segments[_tokenOf(line)] case final target?) {
          stream.entries[line] = _DvrEntry(
            seq: stream.nextSeq++,
            uri: line,
            target: target,
            duration: duration,
            block: block,
          );
          stream.targets.add(target);
        }
        block = [];
      }
    }
    stream.listed = listed;
    var total = stream.entries.values.fold(
      Duration.zero,
      (sum, e) => sum + e.duration,
    );
    while (total.inMilliseconds > _dvrMs && stream.entries.length > 1) {
      final oldest = stream.entries.remove(stream.entries.keys.first)!;
      total -= oldest.duration;
      stream.targets.remove(oldest.target);
      _evict(oldest.target);
    }
  }

  static String _tokenOf(String localUri) =>
      Uri.parse(localUri).path.substring('/s/'.length).split('.').first;

  /// The recorded segments from where the rewind began, as a playlist that
  /// has no end, so FFmpeg keeps reloading it and the player keeps going
  /// from segment to segment at the pace of the broadcast. The numbering is
  /// the buffer's own and only ever grows, which is what lets reloads agree.
  /// shortcut: `#EXT-X-DISCONTINUITY-SEQUENCE` is not tracked; Kick's streams
  /// carry no discontinuities in practice, add it if one that does turns up.
  String _rewindPlaylist(_Stream stream, _Rewind rewind) {
    final entries = [
      for (final e in stream.entries.values)
        if (e.seq >= rewind.from) e,
    ];
    final longest = entries.fold(
      1,
      (m, e) => max(m, (e.duration.inMilliseconds / 1000).ceil()),
    );
    return [
      '#EXTM3U',
      '#EXT-X-VERSION:3',
      '#EXT-X-TARGETDURATION:$longest',
      '#EXT-X-MEDIA-SEQUENCE:${entries.isEmpty ? stream.nextSeq : entries.first.seq}',
      ?stream.map,
      for (final e in entries) ...[...e.block, e.uri],
      '',
    ].join('\n');
  }

  /// Streams one segment, or a whole file, to libmdk at no more than the cap.
  /// Awaiting the sleep between chunks also stops reading from upstream, so TCP
  /// pushes the limit back and it is the wire rate that is capped, not just
  /// ours. A `Range` is passed on and the answer's range headers copied back:
  /// FFmpeg reads a plain file by range and seeks by asking again.
  Future<void> _serveSegment(HttpRequest request) async {
    final response = request.response;
    final name = request.uri.path.substring('/s/'.length);
    final target = request.method == 'GET'
        ? _segments[name.split('.').first]
        : null;
    final stats = target?.stream?.stats;
    final transfer = _Transfer();
    var reserved = 0;
    Completer<void>? mine;
    try {
      if (target == null) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final range = request.headers.value(HttpHeaders.rangeHeader);
      // FFmpeg asks for whole TS segments as bytes=0-. Other ranges must
      // retain their original upstream semantics.
      final whole = _keeps(target) && (range == null || range == 'bytes=0-');
      if (whole) {
        // A read-ahead already on the wire is the same bytes; wait for it
        // rather than asking twice.
        if (_inflight[target] case final pending?) {
          await pending.timeout(const Duration(seconds: 20), onTimeout: () {});
        }
        _readAhead(target);
      }
      if ((whole ? _saved.remove(target) : null) case final hit?) {
        _saved[target] = hit;
        stats
          ?..segments += 1
          ..cacheHits += 1;
        response.headers.contentType = hit.type;
        response.contentLength = hit.length;
        await response.addStream(Stream.fromIterable(hit.chunks));
        return;
      }
      // A recording's segment is kept reading after the player lets go of it
      // (a seek elsewhere): what has been paid for lands in the history, and
      // the request that comes back for it waits instead of fetching it
      // again beside the first — under a cap that duplicate doubled the time
      // a backward seek took.
      if (whole && target.stream!.retain) {
        mine = Completer<void>();
        _inflight[target] = mine.future;
      }
      final agent = target.honestAgent
          ? _userAgent
          : request.headers.value(HttpHeaders.userAgentHeader) ?? _userAgent;
      final upstreamRange = range != null && !whole ? range : null;
      final from = await _open(target, agent, upstreamRange, transfer);
      response.statusCode = from.statusCode;
      final type = from.headers.contentType;
      if (type != null) response.headers.contentType = type;
      for (final header in const [
        HttpHeaders.contentRangeHeader,
        HttpHeaders.acceptRangesHeader,
      ]) {
        if (from.headers.value(header) case final value?) {
          response.headers.set(header, value);
        }
      }
      // -1 when upstream did not say, which leaves the answer chunked.
      response.contentLength = from.contentLength;
      var chunks =
          whole &&
              from.statusCode == HttpStatus.ok &&
              from.contentLength <= _historyBytes &&
              _withinHistory(target)
          ? <List<int>>[]
          : null;
      final timing = Stopwatch()..start();
      var waited = Duration.zero;
      var read = 0;
      await for (final chunk in _chunks(
        target,
        from,
        agent,
        _resumeStart(upstreamRange),
        transfer,
      )) {
        read += chunk.length;
        if (chunks != null) {
          if (reserved + chunk.length <= _historyBytes &&
              _reserve(chunk.length)) {
            reserved += chunk.length;
            chunks.add(chunk);
          } else {
            _savedBytes -= reserved;
            reserved = 0;
            chunks = null;
          }
        }
        response.add(chunk);
        final before = timing.elapsed;
        await _paced(chunk.length);
        waited += timing.elapsed - before;
      }
      stats
        ?..segments += 1
        ..record(read, timing.elapsed - waited);
      if (chunks != null &&
          reserved > 0 &&
          _withinHistory(target) &&
          (from.contentLength < 0 || from.contentLength == reserved)) {
        _evict(target);
        _saved[target] = (chunks: chunks, length: reserved, type: type);
        reserved = 0;
      }
    } on Exception {
      // The player moved on (closed tab, quality switch) or the CDN dropped
      // us; either way FFmpeg asks again and nothing here can answer better.
      transfer.abort();
      if (transfer.failed) stats?.failures++;
    } finally {
      if (mine != null) {
        // Block body, not an arrow: removing returns the future it holds.
        if (identical(_inflight[target], mine.future)) _inflight.remove(target);
        mine.complete();
      }
      _savedBytes -= reserved;
      try {
        await response.close();
      } on Exception {
        // Nobody left to answer.
      }
    }
  }

  /// Where a transfer asked for with [range] starts, for continuing it; null
  /// when it cannot be continued by an open-ended range (a closed one would
  /// have to be rebuilt, and nothing here asks for those).
  static int? _resumeStart(String? range) {
    if (range == null) return 0;
    final m = RegExp(r'^bytes=(\d+)-$').firstMatch(range);
    return m == null ? null : int.parse(m[1]!);
  }

  /// Asks upstream for [target], and again — [_retries] times, with a short
  /// pause — when the request fails or the CDN answers 5xx, so a blip that is
  /// over in a moment never reaches the player.
  Future<HttpClientResponse> _open(
    _Target target,
    String agent,
    String? range,
    _Transfer transfer,
  ) async {
    final stats = target.stream?.stats;
    for (var attempt = 0; ; attempt++) {
      final clock = Stopwatch()..start();
      try {
        final out = await _client.getUrl(target.url);
        transfer.request = out;
        out.headers.set(HttpHeaders.userAgentHeader, agent);
        if (range != null) out.headers.set(HttpHeaders.rangeHeader, range);
        final from = await out.close();
        if (from.statusCode < 500 || attempt >= _retries) {
          stats?.firstByte = clock.elapsed;
          return from;
        }
        await from.drain<void>();
      } on Exception {
        if (attempt >= _retries || transfer.aborted) {
          transfer.failed = true;
          rethrow;
        }
      }
      stats?.retries++;
      await Future<void>.delayed(Duration(milliseconds: 200 * (attempt + 1)));
    }
  }

  /// The body of [first], continued from where it broke, with `Range:
  /// bytes=start+got-`, if the connection fails halfway and the length is
  /// known. Only a 206 is trusted to be the same bytes; anything else ends
  /// the transfer as failed, as it would have without this.
  Stream<List<int>> _chunks(
    _Target target,
    HttpClientResponse first,
    String agent,
    int? start,
    _Transfer transfer,
  ) async* {
    var response = first;
    var got = 0;
    var resumes = 0;
    while (true) {
      try {
        await for (final chunk in response) {
          got += chunk.length;
          target.stream?.stats.bytes += chunk.length;
          yield chunk;
        }
        return;
      } on Exception {
        if (start == null ||
            first.contentLength < 0 ||
            got >= first.contentLength ||
            resumes >= _retries ||
            transfer.aborted) {
          transfer.failed = true;
          rethrow;
        }
        resumes++;
        target.stream?.stats.resumes++;
        await Future<void>.delayed(Duration(milliseconds: 200 * resumes));
        response = await _open(
          target,
          agent,
          'bytes=${start + got}-',
          transfer,
        );
        if (response.statusCode != HttpStatus.partialContent) {
          transfer.failed = true;
          await response.drain<void>();
          throw HttpException('Not resumable', uri: target.url);
        }
      }
    }
  }

  /// Starts fetching the segments after [target] when the player reads one
  /// of a recording in order, and drops those not wanted when it jumps
  /// (a seek) — their bandwidth belongs to wherever it went.
  void _readAhead(_Target target) {
    final stream = target.stream;
    final at = stream?.index[target];
    if (stream == null || at == null || !target.honestAgent) return;
    // Under a cap the line is shared: bytes fetched ahead are bytes the
    // segment being played does not get (measured: three read-aheads left it
    // a quarter of a 20 Mbps cap and playback never started).
    if ((maxBytesPerSecond?.call() ?? 0) > 0) return;
    for (final entry in _transfers.entries.toList()) {
      final i = entry.key.stream == stream ? stream.index[entry.key] : null;
      if (i != null && (i <= at || i > at + _aheadCount)) {
        entry.value.abort();
      }
    }
    for (
      var i = at + 1;
      i <= at + _aheadCount && i < stream.order.length;
      i++
    ) {
      final next = stream.order[i];
      if (_saved.containsKey(next) || _inflight.containsKey(next)) continue;
      if (!_withinHistory(next)) continue;
      late final Future<void> run;
      run = _fetchAhead(next).whenComplete(() {
        // Block body: an arrow would return the future being removed.
        if (identical(_inflight[next], run)) _inflight.remove(next);
      });
      _inflight[next] = run;
    }
  }

  /// Reads [target] whole into the retained history. It shares the cap's
  /// pacing line, and gives up quietly on any failure: the player will ask
  /// for the segment itself.
  Future<void> _fetchAhead(_Target target) async {
    final transfer = _Transfer();
    _transfers[target] = transfer;
    final stats = target.stream!.stats;
    var reserved = 0;
    try {
      final from = await _open(target, _userAgent, null, transfer);
      if (from.statusCode != HttpStatus.ok ||
          from.contentLength > _historyBytes) {
        await from.drain<void>();
        return;
      }
      final chunks = <List<int>>[];
      final timing = Stopwatch()..start();
      var waited = Duration.zero;
      await for (final chunk in _chunks(
        target,
        from,
        _userAgent,
        0,
        transfer,
      )) {
        if (!_reserve(chunk.length)) {
          _savedBytes -= reserved;
          reserved = 0;
          transfer.abort();
          return;
        }
        reserved += chunk.length;
        chunks.add(chunk);
        final before = timing.elapsed;
        await _paced(chunk.length);
        waited += timing.elapsed - before;
      }
      if (reserved > 0 &&
          _withinHistory(target) &&
          (from.contentLength < 0 || from.contentLength == reserved)) {
        _evict(target);
        _saved[target] = (
          chunks: chunks,
          length: reserved,
          type: from.headers.contentType,
        );
        reserved = 0;
        stats.record(
          chunks.fold(0, (n, c) => n + c.length),
          timing.elapsed - waited,
        );
      }
    } on Exception {
      transfer.abort();
    } finally {
      _savedBytes -= reserved;
      _transfers.remove(target);
    }
  }

  /// Waits until [bytes] fit under the cap. The cap is read each time, so a
  /// change applies to the very next chunk of a transfer already running.
  Future<void> _paced(int bytes) async {
    final rate = maxBytesPerSecond?.call() ?? 0;
    if (rate <= 0) return;
    final now = _pace.elapsed;
    if (_lineFree < now) _lineFree = now;
    _lineFree += Duration(microseconds: bytes * 1000000 ~/ rate);
    final wait = _lineFree - now;
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  Future<String> _fetch(Uri upstream) async {
    final request = await _client.getUrl(upstream).timeout(_timeout);
    request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    try {
      final response = await request.close().timeout(_timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (response.statusCode == HttpStatus.unauthorized ||
          response.statusCode == HttpStatus.forbidden ||
          response.statusCode == HttpStatus.gone) {
        throw _Refused(response.statusCode);
      }
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}', uri: upstream);
      }
      return body;
    } on TimeoutException {
      // `timeout` only stops the waiting. The request itself carries on and
      // keeps its socket until the CDN answers, and FFmpeg asks again every
      // segment — so through an outage they would pile up, one per reload.
      request.abort();
      rethrow;
    }
  }

  /// [playlist] with every `#EXT-X-PREFETCH` turned into a segment entry, and
  /// every segment URI made absolute against [base] — the playlist is served
  /// from loopback, so a relative URI would otherwise resolve there.
  ///
  /// A prefetched segment is given the duration of the last finished one.
  /// The real length is not known until it is finished, and FFmpeg uses the
  /// figure only to pace its playlist reloads; timing comes from the stream.
  ///
  /// Media sequence numbers stay consistent across reloads: the prefetched
  /// segments take the numbers after the last finished one, which are the
  /// numbers they carry once the next playlist lists them as finished.
  ///
  /// The rewrite itself is kicksdk's. [prefetch] false drops the prefetch
  /// entries first, so a bandwidth cap alone does not change how far behind
  /// playback is. [mapSegment], when given, then rewrites every segment URL —
  /// how a cap routes them through here.
  static String rewritePrefetch(
    String playlist, {
    required Uri base,
    bool prefetch = true,
    Uri Function(Uri, int? endMs)? mapSegment,
  }) {
    final source = prefetch
        ? playlist
        : const LineSplitter()
              .convert(playlist)
              .where((l) => !l.trim().startsWith('#EXT-X-PREFETCH'))
              .join('\n');
    final rewritten = sdk.Website.rewriteHlsPrefetch(base.toString(), source);
    if (mapSegment == null) return rewritten;
    var endMs = 0.0;
    int? segmentEnd;
    return '${const LineSplitter().convert(rewritten).map((line) {
      final entry = line.trim();
      // Init segments and keys also need a valid base, but aren't timed media.
      if (entry.startsWith('#EXT-X-MAP:') || entry.startsWith('#EXT-X-KEY:')) {
        return line.replaceFirstMapped(RegExp(r'URI="([^"]*)"'), (m) {
          final url = base.resolve(m[1]!);
          return 'URI="${entry.startsWith('#EXT-X-MAP:') ? mapSegment(url, null) : url}"';
        });
      }
      if (entry.startsWith('#EXTINF:')) {
        final seconds = double.tryParse(entry.substring(8).split(',').first);
        if (seconds != null && seconds.isFinite && seconds > 0) {
          endMs += seconds * 1000;
          segmentEnd = endMs.isFinite ? endMs.round() : null;
        }
      }
      if (entry.isEmpty || entry.startsWith('#')) return line;
      final local = mapSegment(Uri.parse(entry), segmentEnd);
      segmentEnd = null;
      return local.toString();
    }).join('\n')}\n';
  }

  /// When each segment of [playlist] began, from its program date time, and the
  /// server's own clock if the playlist carries one. A segment with no tag of
  /// its own (a prefetched one, once rewritten) starts where the one before it
  /// ended; a playlist with no tag at all yields no starts.
  static ({List<DateTime> starts, DateTime? serverTime}) parseTimeline(
    String playlist,
  ) {
    final starts = <DateTime>[];
    DateTime? tagged, next, serverTime;
    var duration = Duration.zero;
    for (final raw in const LineSplitter().convert(playlist)) {
      final line = raw.trim();
      if (line.startsWith('#EXT-X-PROGRAM-DATE-TIME:')) {
        tagged = DateTime.tryParse(line.substring(25));
      } else if (line.startsWith('#EXTINF:')) {
        final seconds = double.tryParse(line.substring(8).split(',').first);
        duration = Duration(microseconds: ((seconds ?? 0) * 1e6).round());
      } else if (line.startsWith('#EXT-X-DATERANGE:')) {
        final epoch = RegExp(r'X-SERVER-TIME="([\d.]+)"').firstMatch(line);
        final s = double.tryParse(epoch?.group(1) ?? '');
        if (s != null) {
          serverTime = DateTime.fromMicrosecondsSinceEpoch(
            (s * 1e6).round(),
            isUtc: true,
          );
        }
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        final start = tagged ?? next;
        if (start == null) return (starts: const [], serverTime: serverTime);
        starts.add(start);
        next = start.add(duration);
        tagged = null;
      }
    }
    return (starts: starts, serverTime: serverTime);
  }
}

/// One wrapped playlist: where it is upstream, how it is served and what has
/// been remembered about it.
final class _Stream {
  _Stream({
    required this.url,
    required this.prefetch,
    required this.clock,
    required this.honestAgent,
    required this.retain,
    required this.dvr,
    required this.refresh,
  });

  /// Replaced when [refresh] hands back a new one.
  Uri url;
  final bool prefetch;
  final LiveWallClock? clock;
  final bool honestAgent;
  final bool retain;
  final bool dvr;
  final Future<Uri?> Function()? refresh;
  Future<bool>? refreshing;
  Stopwatch? lastRefresh;

  final stats = _Stats();

  // A recording: where the player is, and the segments in playlist order.
  int positionMs = 0;
  final order = <_Target>[];
  final index = <_Target, int>{};

  // A broadcast: its recent segments in order, keyed by the URI served, and
  // which of them the CDN's own playlist still lists.
  final entries = <String, _DvrEntry>{};
  final targets = <_Target>{};
  Set<String> listed = const {};
  String? map;
  int nextSeq = 0;
}

final class _DvrEntry {
  _DvrEntry({
    required this.seq,
    required this.uri,
    required this.target,
    required this.duration,
    required this.block,
  });

  final int seq;
  final String uri;
  final _Target target;
  Duration duration;

  /// The tags that precede the URI in the playlist.
  List<String> block;
}

final class _Rewind {
  _Rewind(this.stream, this.from);

  final _Stream stream;

  /// Sequence number of the first segment it serves.
  final int from;
}

/// One upstream request in flight, so it can be abandoned from outside.
final class _Transfer {
  HttpClientRequest? request;
  bool aborted = false;

  /// Upstream gave out (as opposed to the player hanging up).
  bool failed = false;

  void abort() {
    aborted = true;
    request?.abort();
  }
}

/// The token is no longer accepted: the one case a fresh URL can fix.
final class _Refused implements Exception {
  const _Refused(this.status);
  final int status;
}

final class _Stats {
  int segments = 0;
  int bytes = 0;
  int cacheHits = 0;
  int retries = 0;
  int resumes = 0;
  int refreshes = 0;
  int failures = 0;
  Duration? firstByte;
  double? _speed;

  /// A transfer too small or too quick says little about the path, and would
  /// swing the average by itself.
  void record(int read, Duration active) {
    if (read < 128 * 1024 || active < const Duration(milliseconds: 50)) return;
    final speed = read * 1e6 / active.inMicroseconds;
    _speed = _speed == null ? speed : _speed! * 0.7 + speed * 0.3;
  }

  DeliveryStats snapshot({required Duration rewindAvailable}) => DeliveryStats(
    segments: segments,
    bytes: bytes,
    cacheHits: cacheHits,
    retries: retries,
    resumes: resumes,
    refreshes: refreshes,
    failures: failures,
    firstByte: firstByte,
    bytesPerSecond: _speed,
    rewindAvailable: rewindAvailable,
  );
}

typedef _Target = ({Uri url, bool honestAgent, _Stream? stream, int? endMs});
typedef _SegmentBody = ({
  List<List<int>> chunks,
  int length,
  ContentType? type,
});
