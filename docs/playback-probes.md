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
