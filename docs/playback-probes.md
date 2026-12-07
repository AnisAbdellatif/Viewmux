# Playback probes (desktop)

Run from the repo root. These tools don't start Viewmux's full UI and aren't part of its release entry points. Output is one JSON object per line (Flutter also prints its normal build logs). A failed probe exits nonzero; `flutter run` may report the player process exiting as a lost connection, so check the JSON for an `error` record.

## Stream only

Requires FFmpeg on `PATH`. Pass a **media** URL, ideally the exact HLS variant (not the master playlist). Offsets are whole seconds; no offsets means start only.

```sh
dart tool/probe_stream.dart 'https://…/variant.m3u8' 0 600 5
```

If you only have a Kick or YouTube **page** link, run the production resolver first using the alternate desktop target. This loads the same preferences, quality selection, and proxy routing as Viewmux, but doesn't open libmdk. It checks offset zero and each supplied offset.

```sh
flutter run -d macos -t lib/dev/playback_probe.dart \
  --dart-define=PROBE_MODE=stream \
  --dart-define=PROBE_URL='https://kick.com/CHANNEL/videos/UUID' \
  --dart-define=PROBE_SEEKS=600,5
```

Each offset starts a separate FFmpeg process, with a 30-second deadline, and tries to decode up to five seconds. Check `ok`, `decodedMs`, `frames`, and `elapsedMs`; a short decode can mean end of media. Offset zero passing and a later offset failing points to the delivery/demux path, not necessarily a missing segment. This is a fetch-plus-decode check, **not** a real-time stutter or cache measurement. FFmpeg errors are suppressed because they can contain signed media URLs.

## Player only

```sh
flutter run -d macos -t lib/dev/playback_probe.dart \
  --dart-define=PROBE_URL='https://kick.com/CHANNEL/videos/UUID' \
  --dart-define=PROBE_SEEKS=600,5,600
```

Use the actual failing timestamp in place of `600` and a recording that extends at least four seconds beyond it. Use `-d linux` or `-d windows` on those hosts. Leave out `PROBE_SEEKS` for a startup and 10-second steady-playback check (also works for live links).

The probe uses the production desktop resolver and `FvpPlayer` with a bare video texture. It doesn't start the shell, chat, or the loader's automatic reconnect loop. It waits for the playback clock to advance near each target rather than trusting the scrubber jump. Compare `beforeSeek` and `afterSeek` for rebuffer time and packet-cache ranges; the `steady` record shows normal playback stall counts before seeking. Try the same run with a finite cache window and with both cache limits set to Unlimited: finite limits deliberately discard older regions, and Unlimited can use substantial memory. The probe reads settings without changing them. The ranges show what libmdk reports holding, not whether a particular seek fetched a segment again.

Clock movement and stall counts do not measure dropped frames. This does not exercise the web player.

## Benchmarks

`tool/bench.dart` repeats the player-mode probe and summarises it. It launches
the real player, so it needs the user's go-ahead (AGENTS.md rule 3). macOS and
Linux only; builds `--profile` by default (debug timings mislead).

```
dart run tool/bench.dart scenarios
dart run tool/bench.dart run --url <youtube link> --cookies cookies.txt \
    --runs 5 --label baseline
dart run tool/bench.dart run --url <link> --scenario back-short --prefs startBuffer=1000 \
    --label sb1000 --no-build
dart run tool/bench.dart report bench/results/*.ndjson
dart run tool/bench.dart compare bench/results/a.ndjson bench/results/b.ndjson
```

- Runs are muted; pass `--sound` to hear them.
- One session per scenario per run; the first `--warmup` (1) run is discarded.
  Scenarios need a video at least as long as `minDurationS` (see `scenarios`).
- `resumeMs` is the figure to compare: time from the request to confirmed
  forward movement near the target. It is read from a position published every
  200 ms, so differences under ~200 ms are noise.
- `compare` claims a difference only when the two runs' ranges are disjoint
  with at least 3 runs each; otherwise it says so.
- Every probe has a hard deadline (`PROBE_DEADLINE`, default 300 s) and exits 2,
  and the tool kills a hung process; two failed runs in a row abort.
- `--cookies` takes a Netscape jar (flattened pastes are repaired); each run
  gets a private copy through a wrapper in a 0700 temp dir, removed afterwards.
  Cookie values are never printed. Results go to `bench/results/` (gitignored).
- Unverified: launching the profile binary directly (macOS path
  `Profile/*.app/Contents/MacOS/*`), the Linux bundle lookup, and audio sync
  after an in-cache forward seek (the probe cannot hear: listen on 1440p/4K).
