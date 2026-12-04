import 'dart:convert';
import 'dart:io';

/// Independent opens, not seeks in a running player. No playback cache.
Future<void> probeStream(Uri video, List<int> offsets, {Uri? audio}) async {
  List<String> input(Uri uri, int offset) {
    if (!const {'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
      throw StateError('Expected an HTTP(S) media URL.');
    }
    return [
      '-protocol_whitelist',
      'http,https,tcp,tls,crypto',
      '-rw_timeout',
      '10000000',
      if (offset > 0) ...['-ss', '$offset'],
      '-i',
      uri.toString(),
    ];
  }

  var failed = false;
  for (final offset in offsets) {
    final timer = Stopwatch()..start();
    final process = await Process.start('ffmpeg', [
      '-nostdin',
      '-hide_banner',
      '-loglevel',
      'error',
      '-xerror',
      '-progress',
      'pipe:1',
      '-nostats',
      ...input(video, offset),
      if (audio != null) ...input(audio, offset),
      '-map',
      '0:v:0',
      '-map',
      audio == null ? '0:a:0?' : '1:a:0',
      '-t',
      '5',
      '-f',
      'null',
      '-',
    ]);
    var mediaUs = 0;
    var frames = 0;
    final output = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach((line) {
          if (line.startsWith('out_time_us=')) {
            mediaUs = int.tryParse(line.substring(12)) ?? mediaUs;
          } else if (line.startsWith('frame=')) {
            frames = int.tryParse(line.substring(6)) ?? frames;
          }
        });
    // FFmpeg errors can include signed segment URLs. Don't echo them.
    final errors = process.stderr.drain<void>();
    final status = await process.exitCode.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    await Future.wait([output, errors]);
    final ok = status == 0 && frames > 0 && mediaUs > 0;
    failed |= !ok;
    stdout.writeln(
      jsonEncode({
        'offsetSeconds': offset,
        'ok': ok,
        'elapsedMs': timer.elapsedMilliseconds,
        'decodedMs': mediaUs ~/ 1000,
        'frames': frames,
        'ffmpegExit': status == -1 ? 'timeout' : status,
      }),
    );
  }
  if (failed) throw StateError('One or more stream offsets failed.');
}
