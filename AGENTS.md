# AGENTS.md

Instructions for AI agents working in this repository.

## Ground rules

These are not negotiable and override anything else in this file.

1. **Always follow the latest Flutter/Dart design patterns and conventions.**
   Look them up before you write code — don't work from memory of an older
   Flutter. This project targets the current stable SDK and the official
   [app architecture guide](https://docs.flutter.dev/app-architecture/guide).
   If a convention here has gone stale, say so rather than quietly matching it.

2. **NEVER take a screenshot unless you have asked and the user has explicitly
   said yes.** This includes full-screen captures, window captures, and any
   scripted equivalent (`CopyFromScreen`, `screencapture`, `import`, browser
   screenshot tools). A screenshot of this machine can contain the user's
   private windows. Ask first, every time, with no exceptions for "just
   checking whether it rendered". If you need to know whether something works,
   ask the user to look.

3. **Don't run test campaigns on your own.** Don't launch the app repeatedly,
   don't build harnesses to poke at it, don't iterate on run/observe loops.
   When you finish a change: re-read and re-verify the code you wrote, run
   `flutter analyze`, and then **tell the user exactly what to test and how**.
   Testing is theirs to do. `flutter analyze` and reading your own diff are
   fine; running the app to see what happens is not.

## What this is

A desktop player for YouTube and Kick: paste a link into the field at the top,
it plays below. Built on **fvp** (libmdk). Windows, Linux and macOS only — other
platforms are deliberately out of scope for now. Twitch is the likely next
site; see "Adding a site" below.

## Architecture

Layered the way the Flutter architecture guide describes, with **Riverpod** as
the state layer. Keep the layering intact.

```
lib/
  playback/fvp_player.dart      libmdk wrapped as a ChangeNotifier
  domain/models/                ResolvedVideo, VideoTrack, AudioTrack,
                                KickFollow and a followed channel's status,
                                KickVideo (a past broadcast)
  domain/media_link.dart        which site a pasted link belongs to
  data/services/                yt_dlp_service.dart, kick_api_client.dart,
                                window_service.dart
  data/services/chat_engine/    QuickJS (fjs) runtime + host bridge for the
                                native Kick chat; kick_feed.dart bridges
                                kicksdk's chat feed into it
  data/repositories/            video_repository.dart (session cache)
  ui/player/controllers/        Riverpod notifiers — the view-model layer
  ui/player/widgets/            views; minimal logic, no business rules
  ui/shell/                     tabs: strip, shell, TabsController
  ui/settings/                  the settings tab
  ui/auth/                      Kick sign-in state
  ui/home/                      the empty-tab landing page
  ui/search/                    search results
  ui/comments/                  comments under a video
  ui/chat/                      Kick live chat: reducer, controller, views
  ui/kick/                      the Kick channel page both builds draw:
                                header, About, past broadcasts, offline stage
  ui/follows/                   Kick follows: the Follow pill, Home's list,
                                the polling controller
  ui/common/                    widgets both lists share
  config/providers.dart         composition root: service providers
```

- **No `@riverpod` code generation.** Riverpod's docs call it optional and
  worth adopting only where a project already runs a builder; this one does
  not. Providers are declared by hand. Don't add build_runner without asking.
- Views hold layout and view-local state only (text controllers, drag state).
- Controllers are `Notifier`/`AsyncNotifier` and never import Flutter widgets.
- Repositories are the source of truth; services wrap one external source each.
- `AsyncValue` carries loading/data/error for async work — that is why there is
  no `Command` or `Result` type. Don't reintroduce them alongside it.
- `FvpPlayer` stays a `ChangeNotifier` because it wraps mutable native state.
  `PlaybackController` mirrors it into an immutable `PlaybackState` so the UI
  watches a value, not a listenable.

## Things that will bite you

**Don't "simplify" the player onto `video_player`.** fvp ships a `video_player`
implementation and it looks like the obvious choice. Its extension API has no
way to attach a separate audio track, and YouTube serves video and audio as
distinct DASH streams above 720p — switching would silently cap playback at the
muxed 720p format. `FvpPlayer` drives `mdk.Player` directly for this reason.

**`mediaInfo.audio` is empty during normal playback with sound.** It describes
only the main media, which is the video-only stream. The external audio track
attached via `setMedia(url, MediaType.audio)` never appears there. Do not use
it to decide whether audio is working — it will tell you audio is broken when
it isn't.

**Order matters:** main media first (`player.media = ...`), then the external
audio source. libmdk requires it.

**Never reuse an `mdk.Player` across media.** `FvpPlayer.open()` throws the
player away and builds a new one every time, matching what fvp's own
`video_player` implementation does. Reuse looks like it works and then hangs:
fvp completes the future `updateTexture()` awaits only on the media-status edge
*not-loaded → loaded*, and a second media on the same player never crosses it
because the first left `loaded` set. The symptom is a permanent spinner with no
error anywhere. `textureId` therefore points at a different notifier after each
open — the UI must rebind, which it does because `open()` notifies.

**Never hardcode one platform's decoder list.** `FvpPlayer._videoDecoders` is a
per-platform map. Naming a decoder the host lacks is harmless; handing a host a
list containing none of its decoders breaks playback outright. This bug has
already been shipped once in a sibling project.

**A live stream is HLS-only and yt-dlp will not name its audio codec.** Every
format on a broadcast comes back `m3u8_native`, and the two audio renditions
(`233` / `234`) carry `vcodec: none` with **no `acodec` key at all** — yt-dlp
cannot know it without reading a segment. `_isAudioOnly` therefore tests the
absent video codec, never the present audio one; testing `acodec` is what made
live streams play silent. Neither rendition reports a bitrate either, so the
tie-break is `>=` over yt-dlp's own worst-first ordering, which picks
`Default, high`.

**The seek pre-roll is a Dart-side hold, and it has three exits for a
reason.** libmdk's `min` gates the *first* decode but does not reliably make a
seek wait, so `seek()` pauses the player itself when the target is not held
and the ticker resumes it. Three things end the hold: the buffer reaching
`startBuffer`, ten ticks with the buffer completely flat, or a 12-second
deadline. The stall check is the important one — the hold pauses the player,
and if libmdk's demuxer does not read ahead while paused then the buffer never
fills and every seek would sit out the whole timeout. Do not remove it without
first establishing that a paused player still buffers.

`_setPhase` converts a paused phase to buffering while the hold is on, so the
viewer sees a spinner rather than a play button on a video that is about to
resume by itself. `play()` and `pause()` both cancel the hold: an explicit
click outranks a threshold set once in settings. `_isHeldAt` requires
`startBuffer` of headroom past the target, because a target one frame short of
a cached region's end is cached in bookkeeping and useless in practice.

**`setBufferRange(max:)` on its own does nothing — worse, it resets.** libmdk
documents a negative `min` as "reset `min`, `max` and `drop` to the defaults",
and fvp's binding defaults `min` to `-1`. So the obvious call silently restores
the 4-second default instead of applying the max. `FvpPlayer._applyCachePolicy`
always passes both. A buffer that will not grow is the symptom.

**`min` is the pre-roll, and it is a setting.** libmdk will not decode until
`min` is buffered, which on a fresh video *is* the pause before the picture
appears — so `Preferences.startBuffer` maps straight onto it rather than being
gated in Dart. It is not only a start delay: the same threshold applies again
whenever playback runs dry, so raising it also means recovering from a stall
with more in hand. It is capped to the effective read-ahead limit, because
waiting for more than the player can hold would never be satisfied. Live keeps `min: 0` — a broadcast that waits is a broadcast falling
behind.

The policy is reapplied on every `open()`, because `_recreatePlayer()` hands
back a player on stock defaults. An earlier version of this project set
`setBufferRange(max: 8000)` for no stated reason and it contributed to a seek
bug; if you change these numbers, say why.

**Native cache limits bound read-ahead only; libmdk keeps nothing behind
unless both limits are Unlimited.** Desktop Kick VODs separately reuse complete
HLS segments through the loopback proxy. It retains up to 30 seconds behind the
playhead plus fetched read-ahead, with one shared 64 MiB payload budget. A miss
fetches upstream normally. The per-video time limit keeps the historical forward
half of the saved window. The app-wide size budget is divided equally among
loaded recordings, including paused and background tabs; live and empty tabs
do not take a share. The tighter limit wins, with the existing background cap.
Size converts decimal MB to time using the selected tracks' bitrates, with
conservative fallback rates. It is not a byte or RSS cap. libmdk's backward
range cache has no reliable size bound, so either finite limit turns it off.
Outside the proxy's history, seeking back refetches. Null (unlimited) keeps
`_cacheRanges` native ranges, and says so in its hint.

**The scrubber paints reported ranges, not estimates.** `Slider` draws its
`secondaryTrackValue` from the thumb, including while dragging, so it can fill
in an uncached gap. `BufferedTrackShape` paints only the unplayed parts of
explicit time ranges, in either slider direction. Desktop reads libmdk's
`bufferedTimeRanges()`; web reads the contiguous range IVS `getBuffered()`
reports. If neither source reports a range, there is no highlight. In
particular, libmdk's buffered packet duration does not locate those packets
on the timeline, and finite desktop cache limits can leave no ranges to draw.

**`DurationRange` stays out of this project's API.** It belongs to
`video_player_platform_interface`, which is here only as one of fvp's
transitive dependencies. `FvpPlayer` maps it to the `CachedRange` record at the
boundary — same reason the player does not use fvp's `video_player` shim.

**Two Unlimited cache settings mean unbounded, and that is deliberate.** libmdk reads
`max == 0` as `INT64_MAX`, so Unlimited maps to `max: 0` and caches without a
ceiling. With `drop: false` nothing is released, so the whole compressed stream
can end up resident — tens of gigabytes for a long 4K one. The user asked for
the option; it is not the default, the settings hint says what it costs, and it
should not be quietly capped. If you add a ceiling, make it visible.

**A broadcast gets the exact opposite treatment, and must keep getting it.**
`_applyCachePolicy` branches on `_isLive` before anything else:
`demux.buffer.ranges` off, and `setBufferRange(min: 0, max: 0, drop: true)` —
libmdk's documented low-latency setting, which decodes as data arrives, keeps
at most one key frame, and never accumulates delay. Caching a broadcast would
only buy lag. Paired with `avformat.fflags=+nobuffer`, `fpsprobesize=0` and
`analyzeduration=100000`, the three fvp sets for its own low-latency mode.

**`mediaInfo.duration` means two different things.** On a video it is the
length. On a broadcast libmdk reports how much it has *read so far*, so it is
the live edge — which is why the ticker routes it to `_liveEdge` rather than
`_duration` when live, and why `liveLag` is `_liveEdge - position`. Feeding it
to the scrubber would put a growing bogus total under a stream with no length.

**The live-lag jump needs both its guards.** `_liveEdge` is part of the
ticker's early-return test, not just its payload: when playback stalls the
position stops moving while the edge keeps advancing, and that is exactly the
case the jump exists to catch — leave it out and the tick returns early and
never notices. `_liveJumpCooldown` stops a jump that fails to recover ground
from becoming a loop of jumps. `_jumpToLive` deliberately bypasses `seek()`,
which refuses while live; that guard is there to stop arrow keys wandering into
a rolling window, not to stop this.

**Seek with `keyFrame`. Its absence is not free.** libmdk's header: *"It's
accurate seek without this flag. Accurate seek is slow and implies backward
seek internally."* An accurate seek decodes every frame from the preceding key
frame to the exact target — on a 4K60 stream the audio starts on time and the
picture races after it, dropping frames, until it catches up. `_seekFlags` is
`defaultFlags` less `inCache`; `keyFrame` was lost by accident when `inCache`
was removed, because they arrived together. Do not strip it again. A forward
seek into the native packet buffer tries `inCache` (any VOD, split audio/video
included) when the buffer has `startBuffer` of read-ahead beyond the target; a
failed attempt falls back to the normal seek. Probe of a 4K60 YouTube video
(split streams, uncapped): a plain forward seek flushed 163 s of read-ahead and
took ~1.7 s to move; with `inCache` the seek returned in ~30 ms, the buffer
stayed (172 s) and the position moved within 50-150 ms. **Audio sync after an
in-cache seek on split streams is unverified**, since the probe cannot hear;
if sound lags or drops after a forward seek, restrict this back to muxed
streams. Do not use the flag for backward seeks.

The header also warns that a forward `keyFrame` seek fails with "permission
denied" when no key frame exists past the target, which is exactly what
dragging the scrubber to the far right asks for — hence `_endMargin`. The
`Backward` flag would avoid that outright, but fvp's Dart binding does not
wrap it.

**A backward seek on HLS lands at the segment start, so it is seeked twice.**
libmdk seeks backward whenever the target is behind its current position
(observed, not documented), and FFmpeg's HLS demuxer answers a backward
key-frame seek with the start of the segment holding the target — not the key
frame before it. On a Kick recording (10 s segments, key frames every 2 s)
seeking to 8 s landed at 0.0, 17 s at 10.0, whatever the cap or cache
settings, and an accurate seek instead took 7.6 s and broke A/V sync.
`_landBackwardSeek` follows a landing more than 1 s short with a forward
`keyFrame` seek to the target less 100 ms (a key frame on the target can
decode a frame or two before it), which lands on the first key frame at or
after it: 8 → 8.0, 4 → 4.0, 17 → 18.0. It first waits for libmdk's position
to show the landing, because a stale position made the second seek backward
too. Cost: the segment is read twice — about 50 ms from the capped proxy's
retained history, ~1 s uncapped, where Kick VOD is not proxied. Not measured
on YouTube, whose HLS segments snap the same way and whose plain files may now
also take the second seek when a key-frame interval exceeds 1 s. A forward
`keyFrame` seek to a key frame's own time can skip it (30 s landed at 32.0
with a key frame at 30.0); the forward path is left as it was.

Measure landings with the probe's `returnedMs`/`landedMs`, not `positionMs`:
the latter is taken once playback is within 5 s of the target, and so read
3.5 s for a seek to 8 s that had really landed at 0.

**The seek pre-roll releases when the seek returns, not on a stall.** The hold
used to need `buffered` to be seen below `startBuffer` first (a stale reading
from before the flush could otherwise release it at once). When libmdk kept
reporting a large buffer after the seek, that never happened and the only exits
were the two-second flat-buffer rule or the 12 s deadline: probe traces showed
backward seeks to 4 s frozen for 2.1 s capped and 10.9 s uncapped with 45-115 s
buffered. Once the uncached seek's native calls return, the flush is behind us,
so `_prebufferDrained` is set there and the ticker releases as soon as
`buffered >= startBuffer`. While those calls run (`_seekInFlight`) the stall
rule is off — a seek blocked on a download reads as a flat buffer and released
the hold early, flickering the picture from the segment start; only the
deadline still applies. Measured after: capped seeks 0.9-1.0 s (was 2.7-2.8 s),
uncapped 1.1-1.5 s where the data is warm. What is left is real work: the first
seek call blocks on a segment download (4.6-6.7 s capped for a segment outside
the proxy's history; 1-2 s uncapped). A capped seek libmdk treats as in-cache
(`inCache`, forward, within the buffer) took 6.7 s: see the next paragraph. A
backward seek to an odd second lands on the next key frame (3 s -> 4.0 s), a
forward `keyFrame` snap.

**Head-of-line blocking explains the slow seeks under a cap.** A timestamped
proxy request log (probe lines carry `t`, epoch ms) showed it: libmdk's demuxer
thread sits in a blocking HTTP read of a segment it asked for ahead of the
playhead, and a seek — even one satisfied from its packet buffer — is handled
on that same thread, so it waits for the read to end. At 20 Mbps two parallel
segment reads (`http_multiple`) take ~8.5 s together; a seek to 17 s arriving
while segments 4 and 5 were mid-download returned 6.6 s later, the moment both
finished (the 18 MB 'refetch' was those reads, not the seek). Uncapped the same
reads end in ~1 s, which is why the seek there takes 0.2-0.5 s. The same
mechanism slows an uncached seek: a seek to 30 s waited for segment 3 while an
abandoned segment 2 shared the cap with it (3 finished 4.6 s after the seek;
alone it would have needed about 2.3 s). Tried: `http_multiple` is now off for
a VOD when the cap is at or below `_singleFlowMbps` (25; one connection reached
34 Mbps on the measured path, so it still meets such a cap). A capped seek to a
buffered target then took 0.9 s when the in-flight read was already done and
3.2-4.0 s when it was not, down from 6.7 s; steady playback under the cap was
unchanged (buffer 23 s ahead after 30 s, no extra stalls). What remains is one
10 MB segment at 20 Mbps (~4 s), inherent to the blocking read. Not tried: tell
the proxy when a seek starts and abort the reads the target does not need (the
player-facing request then fails, and what FFmpeg's HLS demuxer does with a cut
segment is unmeasured — it could surface as a playback error). Caps above 25
keep the second connection, unmeasured.

**Never prepare a live stream at a position.** `open()` calls bare
`player.prepare()` when `video.isLive`. Position zero on a live HLS playlist is
the oldest segment YouTube still holds — its DVR window runs an hour — so
asking for it starts the broadcast an hour behind. Left alone, the HLS demuxer
starts at the live edge. For the same reason `seek()` is a no-op while live and
the transport bar shows a LIVE badge in place of the scrubber: scrubbing the
DVR window is a feature that does not exist yet, not one that is switched off.

**A live HLS playlist reports a duration.** It is the length of the retained
window, not of the stream, and it shrinks and grows as segments roll. The
ticker discards it whenever `isLive`; do not "fix" the missing total by
adopting `mediaInfo.duration`.

**yt-dlp's `live_status` is the only source of liveness. Never consult
`mdk.Player.isLive`.** It looks authoritative and it is not: most YouTube
videos now play from an HLS playlist, because that is where the highest
bitrates are, and libmdk decides live-or-not when the stream is *prepared* —
which can be before the demuxer has read far enough to reach the
`#EXT-X-ENDLIST` at the end of a 150 KB playlist. It marked ordinary videos as
broadcasts intermittently, on a timing that varied with the connection, and
because the old ticker OR-ed it in (`_isLive || _player.isLive`) a single wrong
guess latched for the rest of playback. Every video here is resolved by yt-dlp,
which states `live_status` before anything is opened, so there is no case the
demuxer's guess would catch that yt-dlp misses. `_isLive` is assigned in
`open()` and in `stop()`, nowhere else — keep it that way.

**Only `is_live` is live.** Not `post_live`, which is the gap between a
broadcast ending and its recording being published: that is a finished video
still being processed, and badging it LIVE is the same error in a different
coat. `was_live` was never included.

**The stats overlay shows measured values only — never invent a metric.**
`FvpPlayer.stats()` reads libmdk's `mediaInfo` and the formats yt-dlp resolved,
and anything this stack cannot report is simply absent. There is deliberately
no dropped-frame line: the Dart API exposes no counter for it, and a row that
always reads `0` claims something untrue. If you add a field, source it or
leave it out.

**`stats()` is called on demand, not folded into `PlaybackState`.** Reading
`mediaInfo` crosses into native and rebuilds the stream and metadata lists
every call — far too much to do on the 200 ms position tick for a panel that is
closed almost all the time. `StatsPanel` polls it once a second instead.

**`mediaInfo` is expensive and must stay off the hot path.** Every access
makes fvp rebuild the whole graph across the FFI boundary: a `MediaInfo`, a
metadata map filled one entry per native call, and a `StreamInfo` plus a
codec-parameter struct per stream. It was being read *twice per tab per 200 ms
tick* — once in the ticker for the duration, once from the `aspectRatio`
getter inside a build method. `FvpPlayer._readMediaInfo` is now the only
reader, it fetches duration, live edge and frame shape in one pass, and the
ticker calls it only while the answers can still change: a video's length and
shape settle once parsed, a broadcast's live edge never does. `aspectRatio` is
a cached field. Do not reintroduce a `mediaInfo` read in a getter.

**Anything under the player watches a `select`, not the whole snapshot.**
`PlaybackState` changes five times a second because the position does.
Only the VOD scrubber needs position and buffer updates. `PlaybackBar`
selects the transport fields and leaves drag and hover state to the scrubber;
`VideoSurface` and `WatchView` select only the fields they draw. If you add a
field to `PlaybackState`, check who is watching it before assuming the cost is
free.

**Never stop the ticker on a media status. `open()` is the only thing that
starts it.** `MediaStatus.end` is one flag in a bitmask and HLS raises it
transiently — a discontinuity, a short segment — so treating it as terminal
froze the position, the clock and the scrubber permanently, with no way back
short of reopening the video. The tell is which controls survive: quality,
volume and fullscreen kept working because none of them read the position, so
it looked like half the bar had frozen rather than the player. Only `_fail`,
`stop` and `dispose` stop it now, and `play()` restarts it as insurance. A
ticker with nothing to report costs one early return.

**The ticker overrules stale phases, it does not just publish.** If the
position is advancing, the video is neither buffering nor ended, whatever the
last status event claimed — `_syncPhaseWithPlayerState` is called for both. A
status event that never arrives and one that arrives wrong need the same cure.

**A dropout is detected by starvation, and healed by resolving again.**
libmdk reports a dead connection inconsistently — a buffering spinner that
never clears, an `end` on a video halfway through, or `invalid` mid-stream —
so `FvpPlayer._watchConnection` ignores the reports and measures instead: a
stream that should be playing whose position has not moved and that has
received nothing (the buffer for a video, the live edge for a broadcast) for
12 seconds sets `connectionLost`. The player cannot heal itself, because the
old URLs may be dead even once the network is back (googlevideo signs for
the requesting IP; Kick's token lasts ten minutes), so `VideoLoader._reconnect`
resolves again with `fresh: true` and reopens at the same place, retrying with
backoff up to 30 s until it works. A Kick channel that went offline is the
same loop: it reopens when the channel is live again. A broadcast that
re-resolves as no longer live is abandoned and the watchdog switched off until
the next open — otherwise it would re-resolve an ended stream forever. There is
no connectivity API in the tree; a resolve that succeeds *is* the network
coming back.

**Check the reported decoder, not the framerate.** libmdk announces the decoder
it opened via a `decoder.video` event, surfaced in **stats for nerds**
(right-click the video). `FFmpeg` means software decode; `MFT` (Windows) or
`VAAPI` (Linux) means hardware. It used to be on a line under the player; that
line is gone and its space went to the video.

**yt-dlp has the channel's name and id, never its picture.** The `thumbnails`
it returns are the video's. `ChannelRepository` reads the avatar from the
channel page (`YtDlpService.channelAvatar`, the `avatar_uncropped` thumbnail of
a `--flat-playlist --playlist-items 0` run, ~0.65 s measured), caches it for the session
and persists found URLs (`youtube.channelAvatars`, 500 newest, https only) so
they show at once after a relaunch, and returns null on any failure — offline, no yt-dlp. Every caller must draw
something without one.

**A stale yt-dlp fails quietly, and distro packages are stale.** Ubuntu
26.04's package was 2026.03.17 against upstream 2026.08.19, and the difference
was not subtle: **zero HLS formats** for a video where the current build
reports seventeen. Nothing errors — the format ladder is just quietly worse,
losing every high-bitrate tier including 4K, since YouTube keeps those on HLS.
When Linux and Windows behave differently, compare `yt-dlp --version` before
suspecting anything in this codebase; the protocol mix in the format list is
the fastest tell.

**yt-dlp is a hard runtime dependency.** Discovery order: `--dart-define=
YTDLP_PATH`, the managed copy under `ManagedBrowserService.home`, next to the app
executable, then `PATH`. When
missing, the UI shows a banner — keep that path working; don't let it fail
silently.

**googlevideo URLs expire** after a few hours and are IP-signed. A stale URL
fails deep inside the player where the error is hard to explain, which is why
`VideoRepository` caps its cache at two hours.

**The window owns the fullscreen flag, not the view model.** A viewer can leave
fullscreen through the title bar or a window manager shortcut, so `isFullscreen`
reads through `WindowService`, which listens to window_manager. Don't
reintroduce a private bool — it drifts, and the symptom is hidden chrome over a
windowed video.

**`WindowService.initialize()` runs in `main` before `runApp`**, not in the
composition root, so the window's fullscreen state is known before the first
frame. It uses window_manager 0.7's native API (`WindowManager.instance
.getCurrent()`, `window.isFullScreen`, window events); the 0.5 `windowManager`
singleton is gone, and `legacy.dart` is a deprecated bridge — do not go back to it.

**The transport controls overlay the video and auto-hide.** `PlayerStage`
shows them on pointer movement, fades them out three seconds after the pointer
stops, and keeps them up whenever playback is not running. A menu opened from
the bar renders in the app overlay — outside the hover region — so it pins the
controls through `controlsPinnedProvider` for as long as it is open. Anything
else that opens a popup from the bar needs to do the same, or the controls will
fade out from under it.

**Keyboard shortcuts are scoped to the player subtree, not the whole screen.**
`f` and space are printable characters; a binding above the URL field fires
while the viewer is typing a link instead of letting them type it.

**Preferences live in `config/preferences.dart`, not under `ui/settings/`.**
The player provider and the loader both read them, and having them import a
settings *view's* controller would invert the layering.

**Preferences persist through `SharedPreferencesWithCache`**, created in `main`
and injected as an override — that is what lets `PreferencesController.build()`
read synchronously instead of being an `AsyncNotifier` that every caller would
then have to unwrap. Add new keys to `PreferenceKeys.all`: the cache refuses
reads outside its allow-list, which turns a typo into an error rather than a
silent null. Clearing a preference must `remove` the key, not write a zero.

**Never put secrets in preferences.** `SharedPreferences` is plain text on disk.
`SecureStorageService` wraps the OS keychain; the Kick session token and the
YouTube cookie jar live in it.

**YouTube has one sign-in: a cookie jar yt-dlp reads, and nothing else.**
There is no Google OAuth, no Data API and no API key — they were removed once
every use had a yt-dlp equivalent. Cookies gate the personalised pages
(recommendations, the subscription list) and member-only formats, never
playback: pasting a YouTube URL works signed out and must keep working. Comments
and channel avatars are public and are fetched *without* the cookies, because
every use of the session is a chance for YouTube to rotate it.

**The session lives in the keychain, not in a profile.** `YoutubeSessionService`
(`youtube.cookies`, a Netscape jar of the YouTube and Google lines only) is
filled once: after the viewer signs in in the managed browser and presses "I've
signed in", `YtDlpService.exportCookies` has yt-dlp dump the profile's jar,
`save` refuses one with no login cookie (`SID`, `__Secure-3PSID`, `SAPISID`),
and `ManagedBrowserService.forgetCookies` deletes the profile's cookie database
so the keychain holds the only copy. A cookies.txt can be imported the same way
(no path is stored). yt-dlp cannot read the keychain, so `withJar` lends it a
copy in a private temp directory for one run (`--cookies`), deletes it, and
writes back what yt-dlp changed — it saves rotated cookies — unless the file is
not a whole jar or a sign-out/new sign-in got there first. The jar is on disk
only for the seconds of a run. Only `resolve` and the feeds use it; comments
and avatars stay anonymous. `ytDlpServiceProvider` rebuilds when
`youtubeSignedInProvider` flips, which drops `VideoRepository`'s cache. The
old `cookieSource`/`cookieFile` preferences are gone; a viewer who signed in
under the old design has a profile but no keychain entry, and presses Connect
and "I've signed in" once. Unverified on Windows and Linux.

**A YouTube session dies without warning.** Within the
hour of a fresh sign-in yt-dlp began printing "The provided YouTube account
cookies are no longer valid. They have likely been rotated" and every feed went
empty (the old check that `cookies.sqlite` existed said "Signed in" through it,
and the card now says Connected for as long as the keychain holds a jar, which is
no better). Cause unproven: reopening
the profile in LibreWolf, or YouTube rotating a session used from a different
client, are both candidates. yt-dlp only *warns* — a feed comes back empty, or
as "Failed to resolve url" — so `_flatLines` reads stderr for the phrase when the
answer is empty or failed and throws "Your YouTube sign-in has expired". Do not
turn that into a silent empty state, and do not add `--no-warnings` back to
`_flatLines`: it would hide the warning the check reads. Search is not blamed, since it
works signed out.

**Never open a URL through `cmd /c start` on Windows.** `cmd` treats `&` as a
command separator, so a URL with query parameters arrives truncated at the
first one — an OAuth URL launched that way loses `response_type` and Google
rejects it as malformed. Use `rundll32 url.dll,FileProtocolHandler`, which
takes the URL as a single argument with no shell in the way.

**Everything YouTube goes through yt-dlp, and that is the point.**
`YtDlpService.searchVideos` runs `ytsearch<n>:<query>` with `--flat-playlist`.
It needs no account, costs no quota, and returns the duration and view count
the old `search.list` omitted — which is why `VideoDetailsService` no longer
exists. Recommendations (`:ytrec`), subscriptions (`/feed/channels`, with
avatars; needs the cookies) and a channel's videos (the channel root URL, not
`/videos`: stream-only channels have no Videos tab) use the same flat-playlist
path.
`--flat-playlist` is not optional: without it yt-dlp resolves every result's
formats, a request each.

**Search still runs on submit only.** It launches a process and takes a second
or two, so never wire it to a keystroke, a debounce or a suggestion dropdown.
`SearchRepository` caches per query for the session and `searchProvider` is
deliberately **not** `autoDispose`, so history is free.

**yt-dlp's flat lists return no upload date.** `timestamp` and `upload_date` are
both null in flat mode (the card's own fetch above fills it in), so `FeedVideo.publishedAt` is nullable and
`publishedLabel` returns an empty string rather than a guess. Anything drawing
that line must drop it when empty — "just now" on a ten-year-old video is
worse than no date.

**A card's counts and date come from two places, fast one first.** The flat
list has neither, so a built card asks `videoVotesProvider` (Return YouTube
Dislike: likes, dislikes and views in ~100 ms; video id only leaves the machine;
dislikes are an estimate since YouTube stopped publishing them in 2021; rate
limited, so a failure is just no pill) and `videoDetailsProvider` (one watch-page
yt-dlp run, ~1.3 s with `player_client=web_safari`, five at a time via `_slots`,
for `timestamp`/`upload_date` and the counts if the vote service failed). Both are
keyed by id and not autoDispose. `VideoCard` merges them, votes winning, and
draws the vote pill over the thumbnail (nothing until a count is known, so the card never moves). Live cards skip both.
The avatar is an initial in a colour taken from the channel id: yt-dlp has no
channel picture in a list and a per-card fetch is a process each.

**A card's progress bar has two sources, and the further one wins.**
`youtubeProgressProvider` is the account's: `YoutubeProgressService` posts to
youtube.com's own `youtubei/v1/browse` (`FEhistory`, up to 3 pages) with the
session cookies and a `SAPISIDHASH` header, because yt-dlp's lists carry no
resume position, and reads the red-bar percentages. It is one request per
session, shared by every card, refetched when the sign-in flips, and any failure
is an empty map. **Unverified against a live account**: the endpoint, client
version and the two response shapes (`videoRenderer` with
`percentDurationWatched`, `lockupViewModel` with `startPercent`) come from how
the site behaves, not from a recording; the tests use synthetic JSON. If bars
never appear, record a real answer first. The jar goes only to www.youtube.com,
rotated cookies in the answer are not written back, and it is one more use of
the session (see the rotation warning above). `WatchHistoryController`
(`config/watch_history.dart`, preference `youtube.watchProgress`, 500 newest) is
Viewmux's own record, fed by `PlaybackController` for YouTube recordings, because
playback here never reports to YouTube; at most every 5 s plus pause and end,
and a video's first 5 seconds are an open, not watching. 95% counts as watched
(`watchedFraction`). Cards `select` their own entry from both. Channel pictures
on cards are `cardAvatarProvider`: one yt-dlp run per distinct channel, six at a
time, initial until it lands.

**One field, two meanings.** The bar takes a query or a link, and
`YoutubeLink.videoIdOf` decides which. Both the field and the stream resolver
go through it — two answers that disagreed would mean a pasted URL searching
for itself.

**Comments are not loaded until asked for.** `CommentsController.build()`
returns `null` — the state meaning "nobody has pressed the button" — and
`load()` is what fetches. Do not move the fetch back into `build()`: watching
the provider would then spend a request on every video opened, including the
ones nobody scrolls down on. `AsyncData(value: null)` must stay the first arm
of the section's switch, ahead of the arms that would also match it.

**Comments cost a yt-dlp run per page, and most of that run is not the
comments.** `YtDlpService.comments` uses `--write-comments` with
`max_comments=N,N,0,0;comment_sort=top` (no replies, so no reply counts). A page
is the first N comments with N growing by 20, so only what is new is returned
and the controller drops repeats; there is no token. Measured 7 s at first,
2.2 s now: ~4 s of it was the single-file macOS yt-dlp unpacking itself on every
launch (see the updater below), and the rest was fetching the player JS, the
DASH/HLS manifests and the translated subtitles for formats this call discards,
which `player_skip=js;skip=dash,hls,translated_subs` turns off (`configs` too crashes yt-dlp 2026.12.06: "new_player_ytcfg" unbound). Capped
at 200 (`_maxComments`), since each "Show more" re-runs for a longer prefix. A
video with comments turned off and one nobody has commented on look identical,
so one sentence covers both and gets no retry button; `canRetry` makes that
distinction. Comments need no sign-in.

**On macOS yt-dlp is the folder build, never the single-file one.**
`YtDlpUpdater` installs `yt-dlp_macos.zip` into `<home>/yt-dlp/macos/`. The
single-file `yt-dlp_macos` extracts itself to a fresh temp directory on every
run and macOS re-assesses the result each time: `--version` took ~4 s, against
0.18 s for the folder at a fixed path (first run ~3.4 s, once). Every yt-dlp
call pays that, so it is the single biggest cost in search, resolve and
comments. The install runs the binary once before swapping it in, so the
one-time cost is paid during the update, not on a viewer's first search. An older
single-file copy at `<home>/yt-dlp/yt-dlp` is still found, and
`usesLegacyLayout` makes the update check offer a replacement even when the
version is current.

**Live streams get no comment section at all.** Their conversation is live
chat, which yt-dlp's comment extractor does not carry — it would return whatever
was posted before the broadcast, or nothing. `WatchView` shows a one-line notice in
its place rather than a button that fetches something misleading.

**The watch page is a row, and the video is not in an aspect box.** The stage
fills the height it is given and letterboxes inside itself — `VideoSurface`
already centres the texture on black at the stream's own ratio. Wrapping it in
`AspectRatio(16/9)` again would draw a second set of bars, the page's rather
than the player's, and on a 4:3 or vertical video they would nest. Comments are
a fixed-width column beside the video, never a sliver under it.

`CommentsPanel` owns a `CustomScrollView` of its own. `CommentsSection` still
returns slivers, and should: it is the panel's only content, and the slivers
are what let "Show more" append without nesting a list inside a list.
Fullscreen bypasses the row entirely and renders only the stage, which is also
why the Comments pill hides there — there is no room beside a full-screen
video.

**Navigating away from a video inside a tab pauses it** — unlike switching
tabs, which does not. A background tab is still a place you are; a video you
navigated away from is not, and its audio would have no visible source.

**HLS is wanted for both video and audio.** YouTube keeps its highest video
bitrates behind HLS — 1080p60 H.264 at 7.4 Mbps against 3.2 on the plain file —
and every HLS video format it offers is video-only, so they pair with a
separate audio track like any other.

**The highest bitrate is not the best track, and 4K is where that bites.**
HLS is unthrottled, which cuts both ways: itag 628 (2160p60 VP9) wants 28 Mbps
and measured 34.4 Mbps delivered — 1.23x headroom, which stutters on any dip.
The same picture exists as itag 315, plain, 17.2 Mbps, throttled to about 2x
its own bitrate and therefore comfortable. `groupKey` used to collapse the two
and keep only 628, so the only escape from a stuttering 4K stream was dropping
to 1440p. A demanding HLS format (>= `_deliveryMattersKbps`) now forms its own
group; below that threshold they still collapse, or the menu grows a dozen
240p rows nobody would choose between. `defaultTrack` is still the highest
bitrate — do not quietly make it conservative, the high-bitrate tiers were
asked for.

**Plain progressive URLs are throttled; HLS segments are not.** This is the
whole reason audio prefers HLS, and it is worth not re-deriving: googlevideo
serves a plain continuous GET at about **twice the stream's own bitrate**,
measured at 1.97x on a 129 kbps audio track and again on a 3.2 Mbps video one.
The identical audio pulled as HLS segments ran 494 KB/s against 31.9 KB/s —
**fifteen times faster**. Playback needs picture and sound, so one throttled
audio track pins the entire read-ahead to 2x realtime no matter how fast the
video arrives; that alone made the buffer crawl. Parallel connections lift both cases, and FFmpeg gives us exactly one extra:
`avformat.http_multiple` prefetches the next segment on a second connection,
set for videos in `open()`. Measured on 103 MB of identical 4K segments — one
connection 34.4 Mbps, two 45.4, four 54.5, eight 59.4, with the path itself
worth about 60. One flow reaches barely half a link; that is plain single-flow
TCP, not throttling.

**An earlier note here claimed `http_multiple` "does not help — measured
1.03x". That measurement was wrong**: it ran over 12.7 MB of 1080p segments,
about three seconds, nearly all of it TCP slow-start. Benchmark a network
change over tens of seconds and tens of megabytes or the number means nothing.
Going wider than two connections is what yt-dlp's `-N` does with its own
downloader; the HLS demuxer cannot, so ~45 Mbps is the ceiling from inside the
player.

**The old rule "audio must stay on plain files" was wrong, and the reason
matters.** It was believed the HLS renditions carried no language metadata.
That is true only of a video with nothing to label. On a dubbed one YouTube
publishes a rendition per language — `234-2`, `language: de`,
`format_note: "Deutsch - dubbed"`, and `language_preference: 10` on the
original — tagged exactly as the plain formats are. So `_audioTracks` guards on
*coverage*: it takes HLS whenever the HLS languages are a superset of the plain
ones, and falls back to plain only if switching would cost a language the
viewer could otherwise pick. `_isPlayableProtocol` is for video, `_isPlainHttp`
is now only the fallback test for audio; do not collapse them.

**The managed browser is the supported way to sign in.**
`ManagedBrowserService` downloads **LibreWolf** on demand into the user's app
data (never vendored — a browser is far too large for the repo, and
redistributing one raises questions downloading does not) and runs it against a
profile that belongs to Viewmux. Every desktop OS is covered: portable zip
(`Expand-Archive`) on Windows, `.dmg` (`hdiutil` + `ditto`) on macOS, package
tarball (`tar`) on Linux, each checked against LibreWolf's `.sha256sum`.
`openUrl` installs a missing browser itself, so nothing needs setting up first.
**The macOS app sandbox is off, and must stay off.** A sandboxed process cannot
`hdiutil attach` a disk image ("Device not configured") and cannot run a
browser or yt-dlp from outside its bundle, so both entitlements files set
`com.apple.security.app-sandbox` to `false`. Builds are signed with team
`N93HJMG7W4` (`macos/Runner/Configs/AppInfo.xcconfig`). Secure storage uses the
*login* keychain (`usesDataProtectionKeychain: false`): the data-protection one
needs a `keychain-access-groups` entitlement, a restricted one that wants a
provisioning profile, and fails with -34018 without it. The Linux path is still unrun —
verify it.

Gecko, not Chromium: Chromium browsers encrypt their cookie store so nothing
else can read it, and lock it while running. LibreWolf rather than Firefox
because Mozilla publishes no portable build — only an installer or an MSI to
unpack — and LibreWolf keeps cookies between sessions by default, so a sign-in
survives closing the window. A separate profile because signing in must not
touch the browser they actually use.

The managed profile gets a `user.js` written on every launch, setting
`security.enterprise_roots.enabled`. Gecko trusts Mozilla's CA store and not
the OS one, so on a machine where antivirus or a proxy inspects TLS every site
fails with `MOZILLA_PKIX_ERROR_MITM_DETECTED` while the user's Chromium
browsers work fine. Do not remove it, and do not "fix" the same class of
problem by disabling certificate checks — this brings the profile to the trust
level the machine's other browsers already have, and no further.

The version is resolved from LibreWolf's Forgejo API each time rather than
pinned; a pinned version rots into a dead link. `Preferences.managedBrowser` is
a sentinel kept only for `LegacyDataMigration`. The export uses `firefox:<profile
path>`, since `firefox` is yt-dlp's reader for *any* Gecko profile and a path
cannot collide with a profile of the user's own.

**Audio: never pick by bitrate alone.** YouTube publishes dubs as extra audio
formats on the same video — a popular upload can carry a hundred, all at almost
the same bitrate — so "best audio" has to mean a language. yt-dlp marks the
published track with `language_preference: 10` and every dub with `-1`; select
on that, not by matching "original" in `format_note`. The default is the
original, because a dub is indistinguishable from the real thing until it
plays. A requested language a video does not offer falls back to the original,
never to some third language.

**Preferences apply to the next video opened, not to running tabs.** The
default volume is read with `ref.read` when a tab's player is built, precisely
so changing it does not tear down players already running. Keep it that way:
reaching into a playing stream to apply a setting is worse than waiting.

**Settings is a singleton tab.** `TabsController.openSettings()` selects the
existing one instead of opening a second. It is an `AppTab` with
`TabKind.settings`, and its chip deliberately watches none of the player
providers — reading them for a settings tab would build a libmdk player it has
no use for. `release()` and the shell's teardown likewise skip non-player tabs.

**Per-tab state lives in `.family` providers keyed by an int tab id.** A tab is
only an id; the loaded video, the player and the title all hang off providers
under that key, so nothing has to be kept in sync. In Riverpod 3 a family
notifier receives its argument through its **constructor**
(`NotifierProvider.family(MyNotifier.new)` where `MyNotifier(this.tabId)`) —
there is no `FamilyNotifier` base class.

**Closing a tab frees its providers only after the frame.** `TabsController`
pauses the tab immediately, and `AppShell` calls `release(id)` from a
post-frame callback. Invalidating while the tab's view is still subscribed
would rebuild the providers rather than free them, handing the closed tab a
fresh libmdk player nothing would ever dispose. The families are deliberately
*not* `autoDispose`: only the active tab is mounted, so autoDispose would throw
away every background tab's state.

**A tab off screen is read lightly, not paused.** `FvpPlayer.background` (set by
`TabsController` from its active id) caps a video's read-ahead at 8 s, keeps one
cached range instead of eight, and ticks once a second instead of five times.
Memory otherwise grows with playing tabs times the cache window (measured: two
4K tabs added ~400 MB of native heap). Live branches are untouched, they are
already small. Unverified: whether libmdk frees ranges it already holds when the
range count drops, or only stops adding. The ticker's tick-count logic is
expressed in time (`_maxStallStep`, the pre-roll stall check) so a slower tick
does not change it. Likewise the controls bar is unmounted, not just faded, once
fully hidden: it watches the position and rebuilt at 5 Hz for nobody.

**Tabs stream in parallel.** Switching tabs does not touch playback — a
background tab keeps decoding and keeps its audio, like a browser tab; only its
texture stops being painted. That is deliberate, so don't "fix" it by pausing
on switch. Two consequences: several 4K decodes can run at once, which is the
user's call and not something to cap silently; and because sound can come from
a tab you cannot see, the tab strip shows a speaker on any tab that is audible
or muted, and that button mutes it in place. Keep that affordance if you touch
the strip.

**Closing a tab still pauses it immediately.** `release` runs a frame later, so
without the pause its audio would outlive the close.

## Sites

**Everything playable is a `MediaRef`: a `MediaSite`, a `MediaKind` and the
site's own id.** A YouTube video id, a Kick channel slug (`channel`), a Kick
past broadcast's uuid (`video`, with its channel's slug alongside for the
page URL — not part of equality). `WatchRoute`, the loader and
`VideoRepository` all take one, and `ResolvedVideo.site` and `.kind` carry it
into the player. Never route on the shape of an id — an eleven-character Kick
slug is a valid YouTube id, and nothing stops a slug looking like a uuid.

**`MediaLink.parse` is the one place a link is recognised.** YouTube first,
so a bare eleven-character id keeps meaning YouTube. A bare word never means
Kick: a slug is indistinguishable from a search term, so Kick needs the full
`kick.com/<channel>` link. A `kick.com/<channel>/videos/<uuid>` link is a
past broadcast and is checked before the channel form. Clip links are
deliberately *not* recognised rather than quietly opening the live channel.

**An offline Kick channel is a page, not an error.** `KickApiClient` throws
`KickChannelOffline` (web: `WebKickOffline`); `VideoLoader.load` catches it,
leaves whatever the tab held loaded, and navigates to `KickChannelRoute` —
the channel page with an offline stage in place of the player, chat, About
and the past broadcasts. The stage watches the channel's status poll and
offers "Watch live" once it goes live. The web build does the same at
`/<slug>`.

**A past broadcast is a video that happens to be on Kick.** `resolveVideo`
reads `/api/v1/video/<uuid>`; its `source` is an *unsigned* HLS master on
stream.kick.com (no token, `Access-Control-Allow-Origin: *`), whose variants
are `EVENT` playlists closed by `#EXT-X-ENDLIST`. `isLive` is false, and every
Kick-specific branch in `FvpPlayer` is gated on `_isLive`, so a VOD gets the
video policy — cache window, seek, `http_multiple`, no live-lag jump, no
low-latency proxy — without a branch of its own. Keep the Kick branches
gated on liveness, not on the site alone. The page has no chat column: chat
replay is not implemented, and opening live chat beside a recording would be
wrong. The web build plays the master directly, not through server/.

**Kick's video list has no per-video thumbnail; the single answer does.**
`/api/v2/channels/<slug>/videos` puts the channel's *current* live preview in
every item's `thumbnail`, identical across the list (kicksdk leaves it out).
`/api/v1/video/<uuid>` carries the video's own, a signed S3 URL that expires in
300 seconds: `KickChannelSource.videoThumbnail` reads it (kicksdk's
`ChannelVideo.thumbnail_url`), `kickVideoThumbnailProvider` fetches it once per
video and the cards draw it, falling back to the placeholder when it is
missing or fails. Don't cache the URL itself, only the decoded image. `duration` is milliseconds; the list's
`start_time` has no zone and is UTC (`parseKickTime`), the single answer's
has one. The two answers nest the stream and the video the opposite way
round; kicksdk's `ChannelVideo` flattens both (and `_flattenVideo` on web).
The channel page shows only the latest three (`latestShown`); the endpoint
takes no limit, so the rest arrive and are dropped.

**Kick resolves through its own API, not yt-dlp.** `KickApiClient` reads
`/api/v2/channels/<slug>` for `playback_url`, then fetches that HLS master and
turns its variants into muxed `VideoTrack`s (`hasAudio: true`, nothing to
attach). Kick plays with yt-dlp missing, and the banner says so.

**Don't spoof a browser User-Agent for Kick.** Its Cloudflare rules compare
the claimed browser with the TLS fingerprint: a Dart client claiming to be
Chrome gets a 403, while an honest `Viewmux/1.0` is let through.

**Give the player a variant playlist, never the master.** FFmpeg's HLS demuxer
downloads the segments of *every* variant in a master playlist it is handed.

**Kick resolutions are never cached.** The master playlist's token expires ten
minutes after it is issued, and a channel can go offline at any time.
`VideoRepository` caches YouTube only — past broadcasts included: their URL
is unsigned and would keep, but one resolve per click costs nothing and a
cache is one more thing to get wrong.

**A Kick broadcast must not get YouTube's live buffer policy.** YouTube live
runs `setBufferRange(min: 0, max: 0, drop: true)`, which libmdk documents as
"keep at most one key frame". Kick's 2-second segments arrive whole, and the
kick_player prototype measured that dropping — even fvp's gentler
`lowLatency: 2`, a 1-second cap with drop — starves between segments: the
picture stutters and the audio cuts. Kick gets `min: 2000, max: 4000` with no
drop (what `lowLatency: 1` leaves), and a 10-second live-lag jump instead of
5, because a healthy Kick stream already sits four to six seconds behind
what it has read. Both branch on `ResolvedVideo.site` in `FvpPlayer`.

**Kick low latency is a playlist proxy, and only the playlist goes through
it.** AWS IVS lists in-progress segments as `#EXT-X-PREFETCH`; FFmpeg's HLS
demuxer ignores the tag. `LowLatencyHlsProxy` serves libmdk a loopback URL
whose playlist has each prefetch rewritten into an `#EXTINF` entry (the last
finished duration, URIs made absolute), and `FvpPlayer` sets
`avformat.live_start_index` to `-2` so playback starts on the segment being
encoded now (`-1`, the newest finished segment, when low latency is off).
Measured against a live channel with FFmpeg: through the proxy, 8 s of video
took 8.6 s to read — real-time pace, i.e. at the edge — against 5.5 s on the
plain path, which was reading backlog. Things that must stay true:

- `VideoRepository` wraps *every* variant at resolve time, so a quality
  switch keeps the proxy. Registered playlists are never pruned for the same
  reason: an idle variant is the one a later quality switch asks for.
- The proxy serves registered tokens only and binds loopback only. Never let
  it fetch a URL taken from the request — that would be an open proxy.
- Live segments stay direct unless a bandwidth cap is set. Kick VOD segment
  caching does not apply to broadcasts.
- Media sequence numbers are left alone. Prefetched segments take the numbers
  after the last finished one, which is what they are numbered once finished,
  so FFmpeg's reload bookkeeping lines up.

**The bandwidth cap covers every site, and its pacing is one shared line.**
`Preferences.maxMbps` (stored as `playback.kickMaxMbps`, the name from when only
Kick had it — keep the key, saved caps depend on it). When it is set at resolve
time `VideoRepository` routes every stream through `LowLatencyHlsProxy`: HLS
playlists via `wrap` (YouTube with `prefetch: false, honestAgent: false`), plain
progressive YouTube files via `wrapFile`, which forwards `Range` and copies the
range headers back, and Kick recordings too. The repository is rebuilt when the
cap is switched on or off, so its cache never mixes wrapped and direct URLs; a
change of the number alone applies at once (read per chunk), but a stream opened
uncapped is only routed on its next open. Pacing is one clock shared by all
requests (`_paced`), not a stopwatch per request: video and audio, the
`http_multiple` prefetch connection and other tabs would otherwise each get the
full cap. Things that must stay true: a playlist's `#EXT-X-MAP` URI is mapped
too (fragmented MP4 would 404 otherwise); segment tokens keep the playlist's
file extension, files get none; `_maxSegments` is large because a recording's
playlist lists every segment and the viewer can seek to any; googlevideo gets
the player's own User-Agent, Kick the honest `Viewmux/1.0`. Unverified: that
YouTube plays correctly through the proxy on every format — test HLS and
progressive, VOD and live, before relying on it.

**The proxy heals, reads ahead, records and measures — all of it unmeasured
natively so far.** `LowLatencyHlsProxy` keeps one `_Stream` per wrapped
playlist (URL, history, read-ahead order, rewind buffer, stats). Tests drive it
against a loopback CDN (`test/proxy_delivery_test.dart`); none of it has been
run under libmdk, so say so rather than implying the gains are measured.

- *Healing.* A playlist fetch is repeated (2 more tries, 150 ms back-off, no
  more once it has already taken longer than the 5 s timeout). A 401/403/410
  asks `refresh` — `VideoRepository._freshUrl`, which re-resolves the channel
  and matches the variant by `formatId` — at most once per 10 s per stream,
  concurrent asks share one answer. A segment is repeated before its first byte
  (error or 5xx) and, if it breaks halfway with a known length, continued with
  `Range: bytes=<got>-` and trusted only on a 206. Segments are never refreshed
  by URL: the new playlist carries new ones. Only transient failures are
  retried: a 4xx other than the token ones goes to the player.
- *Read ahead.* For a retained recording the three segments after the one
  just asked for are fetched on their own connections into the history
  (`_aheadCount`, `_fetchAhead`), through the same pacing line as everything
  else. A request for a segment already in flight waits for it. A request that
  leaves the window of the fetches in flight is a seek: those outside the new
  window are aborted. Honest-agent (Kick) streams only, and never under a
  bandwidth cap: the pacing line is shared, and in the probe three read-aheads
  left the playing segment a quarter of a 20 Mbps cap — playback never started.
  Measured uncapped on a Kick VOD: no gain over `http_multiple` alone (startup
  ~1.6 s and seeks 0.6-1.7 s either way), so it is a candidate for removal.
  A retained segment served to the player also registers in `_inflight`: the
  player lets go of it on a seek, the download carries on into the history, and
  the request that comes back for it waits instead of fetching it again beside
  the first. Under a 20 Mbps cap that duplicate made a backward seek take 15.9 s
  against 6.0 s. Still unexplained: that seek lands ~4.5 s before its target
  (position 3.5 s for 8 s, 0.35 s for 3 s) — libmdk seeking back to a segment
  start, or the prebuffer hold; not yet instrumented.
- *Rewind (Kick live, `Preferences.kickRewind`, off by default).* `wrap(rewind:
  true)` routes every live segment through the proxy and records them (60 s,
  `_dvrMs`); bodies live in the same `_saved` store as recording history, kept
  while the entry is recorded. `rewind(playlist, back)` returns a playlist URL
  whose entries start `back` earlier (clamped to the contiguous run still
  held, at least 5 s) and which never ends, so FFmpeg keeps reloading it and
  the proxy keeps recording. `FvpPlayer.rewind` reopens on it with
  `live_start_index=0` and sets `_rewound`, which switches off `_catchUp`;
  `goLive` and any quality switch reopen the live URL. `_playlist(observe:
  false)` for a rewound player: the wall clock describes the live edge, not it.
  `#EXT-X-DISCONTINUITY-SEQUENCE` is not tracked. The menu offers 15/30/45 s
  and does not grey out what is not yet held; `rewind` returns false then.
  `liveLag` while rewound is `rewoundLag`, not `_liveEdge - position`: the
  rewound playlist's end is the proxy's newest recording, which libmdk's read
  frontier (`mediaInfo.duration`) trails by the rewind, so that difference only
  shows the buffer. Assumes the rewound playhead starts at zero.
  Unverified: that libmdk plays the growing playlist seamlessly, and that a
  prefetched segment's URL is the same once finished (the recorder keys on it).
- *Stats.* `DeliveryStats` (segments, bytes, cache hits, retries, resumes,
  refreshes, failures, last response time, recent speed) reaches the stats
  panel through `ProxyHooks.stats`. Speed is bytes over the time the transfer
  was running, **minus** the time spent waiting on the viewer's cap, so it is
  the path rather than the cap; transfers under 128 KiB or 50 ms are ignored.
  `bytes` includes read-ahead.

**yt-dlp and LibreWolf are downloaded, not bundled, and kept current in-app.**
Nothing is shipped in any app bundle (the macOS "Bundle yt-dlp" build phase and
`tool/fetch_ytdlp.sh` are gone). Both live under `ManagedBrowserService.home`:
yt-dlp in `<home>/yt-dlp/`, LibreWolf in `<home>/librewolf/` with its release
tag in `<home>/librewolf.version` (beside the install directory, so replacing
the browser leaves the profile alone). `YtDlpService` prefers the managed copy.
`ToolUpdateListener` (in `MaterialApp.builder`, dialog through `navigatorKey`)
asks once, in a dialog, whether to download yt-dlp when none is found anywhere;
a refusal is stored as `tools.ytDlpDeclined` and not asked again, and Settings
still offers the download. `YtDlpUpdateController` and
`LibreWolfUpdateController` check at launch and every `toolCheckInterval` (6 h),
and announce a release once with an Update button; nothing installs without a
click except the first-run accept. LibreWolf is only checked while the managed
copy is installed (a browser the viewer had is theirs), and an install that
predates the version file counts as "unknown" and is offered one update.
Unverified: that the hardened-runtime signature on a downloaded yt-dlp lets its
PyInstaller payload run on macOS, and the LibreWolf update path on Windows/Linux.

**Adding a site** (Twitch, most likely): add a `MediaSite` value, teach
`MediaLink` its links and `MediaRef.pageUrl` its pages, and add a branch in
`VideoRepository.resolve`. yt-dlp already resolves Twitch, so it may need no
new service. Twitch is served from AWS IVS like Kick, so start from Kick's live
buffer policy, not YouTube's, and route its playlists through
`LowLatencyHlsProxy`, which already understands Twitch's
`#EXT-X-PREFETCH-DISCONTINUITY` as well.

**The app was called BetterYT until October 2026.** The rename changed every
place data is keyed on the name: the application id (now
`io.github.anisabdellatif.Viewmux`), Windows' `CompanyName`/`ProductName`
(which name the preferences folder), the managed browser's folder, and the
`viewmux-browser` sentinel stored in preferences. `LegacyDataMigration` moves
the old preferences file and browser folder across once, before the
preference cache is created, and never overwrites. Don't rename any of these
again without the same kind of migration: the symptom is a viewer whose
settings and 160 MB browser download silently vanish.

## Kick chat

Kick chat is BetterChat's own chat logic drawn natively. `ChatEngine`
(`data/services/chat_engine/`) runs config.js, settings.js, kick.js and
core.js — vendored under `assets/betterchat/` — headless in a QuickJS
runtime; `KickChatRepository` loads them and opens a `BetterChatSession` per
chat; `KickChatController` (one per tab) folds the core's op batches into a
`KickChatState` with `reduceChatOps`; `ui/chat/widgets/` draws that. It
replaced a BetterChat webview that cost 200–300 MB; WebKitGTK and WebView2
left with it. A session here costs about 1.3 MB, plus 9–10 MB once per
process for the library and its first runtime (measured in
`test/chat_engine_memory_test.dart` with 100 KB of script). The contract with
core.js is BetterChat's `docs/core-protocol.md`, and `site/app.js`'s
`applyOp` is the reference for what each op means on screen; follow it rather
than re-deriving. `start(options)` is
`createChatSession({...options, host, onOps, onError})` then `start()`, and op
batches come out on `ChatEngine.ops`.

**Kick's chat feed is kicksdk, behind a sentinel URL.** On 2026-10-13 Kick
moved its realtime chat from Pusher to Centrifugo, whose server refuses a
WebSocket whose Origin is not `https://kick.com`. BetterChat's kick.js
answered with `FeedRelay`: it opens `realtimeUrl?chatroom=<id>&channel=<id>`
and speaks a small relay protocol, JSON text frames — `relay:connected`,
`relay:subscribed` (Kick confirmed the chat feed), `relay:unsubscribed`
(Kick dropped and is being remade), `relay:ping`/`relay:pong`, and
`{event, channel, data}` per Kick event. BetterChat's server
(`betterchat/relay.py`) and the KickPlus extension (app.js,
`ParentFeedSocket`) both speak it. Viewmux speaks it in process:
`KickChatRepository` sets `realtimeUrl` to `kickFeedUrl` (`kicksdk:feed`, not
a network address), and when the core opens a socket there `ChatEngine` opens
none. It calls kicksdk's `connectChat` (`package:kicksdk/io.dart`), which
fetches the server and a guest token, connects over dart:io with the Origin
Kick wants, runs the Centrifugo session and reconnects with backoff;
`KickFeedFrames` turns its callbacks into relay frames delivered as
`wsOpen`/`wsMessage`, answers the core's `relay:ping` itself, and the core's
`close()` closes the connection and is reported back as `wsClosed` (FeedRelay
reconnects from `onclose`). Things that must stay true:

- kicksdk (0.2.0 on) never stops on its own; only `close()` does. An
  ordinary drop is retried after 1 s doubling to 30 s; a terminal close
  (Kick refused the token or the connection, or closed with a code meaning
  it would refuse the same client again) after 5, 10, 20, then 30 minutes,
  as a new guest client (kicksdk's docs/KICK.md §6.1). The core only sees
  `relay:unsubscribed` meanwhile. `onDropInfo` logs each drop through the
  engine's log (a terminal one as a warning, with the wait), and `onError`
  routes what kicksdk carried on through — a callback that threw, a failed
  token refresh — there too instead of to stderr. Nothing is called back
  after `close()`.
- `relay:subscribed` means kicksdk lists the chat feed — the first of
  `Realtime.chatChannels`, `chatrooms.<id>.v2` — as subscribed, and is sent
  only on a change. Kick dropping is `relay:unsubscribed`, never a socket
  close: the core's socket stays open across kicksdk's reconnects.
- `data` is passed on as kicksdk got it from Kick (usually a JSON string);
  FeedRelay parses it. kicksdk's typed `event` is not used — the core
  normalizes Kick's payloads itself.
- `KickFeedFrames` stays pure (no I/O), so `test/kick_feed_test.dart` can
  feed it by hand; `ChatEngine.create(connectFeed:)` and
  `KickChatRepository(connectFeed:)` take a fake in tests, so nothing there
  reaches Kick. Any other socket URL keeps the dart:io path.
- The core's op stream did not change with the transport: the reducer,
  models and `chatProtocolVersion` (1) are as they were.

**The scripts are vendored, never edited here.** `tool/sync_betterchat.sh`
copies them from a BetterChat checkout (`../BetterChat` by default) and
writes `assets/betterchat/VERSION`: the commit, whether that checkout had
uncommitted changes (`modified=true` means the commit alone does not name the
files — it does today), a hash of the files, and the core's
`CORE_PROTOCOL_VERSION`. It also copies BetterChat's golden scenarios into
`test/fixtures/betterchat/`. Fix BetterChat and re-sync.

**A core speaking another protocol is refused, not drawn.**
`chatProtocolVersion` in `domain/models/kick_chat.dart` is the version the
models, reducer and views are written against. `KickChatRepository.open`
reads the running core's version and throws `ChatProtocolMismatch`, which
the chat column shows as an error. The protocol only changes version when an
old host would draw the new ops wrongly, so misrendering is the alternative.
`test/kick_chat_assets_test.dart` fails on the same mismatch at sync time.
To move to a new version: re-sync, update models, reducer and views to the
new document, then the constant.

**The reducer is tested against BetterChat's own op streams.**
`test/kick_chat_reducer_test.dart` folds every `*.expected.json` through
`reduceChatOps` and through a naive JSON mirror of the protocol, and checks
them against each other after every batch — and, where a scenario logs the
whole session, against each `trim`'s `keep`, the core's own count of the rows
the host holds. A new BetterChat scenario is picked up by re-syncing.

**The chat belongs to the tab, not to the panel.** Only the active tab is
mounted, so a chat owned by `KickChatPanel` would start over from empty on
every tab switch and every time the column was closed. `kickChatProvider`
is a family keyed by tab id and deliberately not `autoDispose`. The panel
only asks it to `open` the channel (after the frame, as comments load); the
controller closes the session when the tab's video becomes anything other
than that channel, and `TabsController.release` invalidates it with the
tab's other providers. Don't move the session into a widget.

**The moderation log is session-only.** Kick sends
no history of moderation, so `KickChatState.modLog` holds what this chat saw
since it was opened: `mod` lines (bans, timeouts, unbans, chat clears, with the
moderator when Kick names one) and `update { deleted: 'deleted' }` on a message
row, folded in `reduceChatOps`, newest first, at most 200. It lives in the
tab's chat state, not the rows, because trims drop rows and the log should
outlive them; the viewer's own `clear` does not empty it. It depends on the
defaults `showModeration: true` and `deletedMessages: 'gray'`: under 'remove'
a deletion arrives as a bare `remove` with no reason, and is not logged.
Kick does not say who deleted a message. The panel keeps the message list
mounted (an `IndexedStack`) behind the Chat | Moderation switch so it keeps
its scroll and hold. The web build gets the same log from BetterChat's embedded
page: framed with `?embed=1&parent=<this origin>`, the page posts
`{source:'betterchat', type:'ready'|'moderation', v:1, entry}` to that exact
origin (BetterChat's `docs/embed-protocol.md`), derived from the same mod lines
and deletions with the same rules. `WebKickChatPanel` accepts a message only
when `event.origin` is the chat server it framed and `event.source` is that
frame's window, and `parseEmbedMessage` validates every field (unknown `v`, type
or action is dropped). The log is per frame (`webModLogProvider`, keyed by
server and channel, autoDispose with the panel), capped at the same 200, and
drawn over the frame so the frame keeps running. A deployment that predates the
protocol never sends `ready`, and the log says so in one line. It only works
once the BetterChat deployment the viewer picked (Dev/Production, `ChatServer`)
carries it.

**Dispose a session; never just drop it.** A `ChatEngine` holds Dart timers,
an `HttpClient` and kicksdk's connection to Kick's chat feed, and they keep
running — and keep feeding script code — until `dispose()`.
`KickChatController._close` cancels the op subscription and awaits
`dispose()`; every path that ends a chat goes through it, including
`onDispose`. An `open` that finishes after its chat was closed disposes what
it opened (`_generation`).

**Scrolling up holds the chat, and held rows wait out of view.** The list is
a reversed `ListView.builder`, so following costs nothing: offset zero is the
newest row, and trims come off the far end. But in a reversed list every
insert at the bottom pushes what is above it up, under the reader's eyes. So
while held, `reduceChatOps` still appends rows to the state but counts the
newest `heldBack` of them out of `visibleCount`, and they come in when the
viewer returns to the bottom or presses the pill. The core is told through
`setHeld` (it keeps twice the history meanwhile), and the pill's jump also
calls `trim()`, as the web page does. Don't "fix" this by drawing held rows.

**`verify` is a set, not a rewrite.** A `verify` op names a key and applies
to every mention part on screen — rows, the pin, an open user card.
`KickChatState.verified` collects the keys; a mention is drawn as one when
`isVerified(part)` says so. Never test `part.verified` alone, or a name
verified after its message arrived stays plain.

**Chat images are decoded at the size they are drawn.** `ChatImage` passes
`cacheHeight` (and `cacheWidth` for square boxes: badges, avatars) at the
device pixel ratio. Kick's `fullsize` emotes decode at many times the pixels
of a 20 px line otherwise, and the resized cache key is what makes one emote
in a hundred rows one decoded image. Leave an emote's width null so it keeps
its aspect ratio.

**User cards are a Flutter overlay** (`OverlayPortal`), free to spill over
the video now that nothing native sits on top of the column. Its anchor is
view state, so a card left open across a tab switch is closed when the panel
comes back rather than reappearing at a stale spot.

**Settings are BetterChat's, sanitized by settings.js.** Every chat runs on
`defaults.json` today. Per-user settings plug in at
`KickChatRepository(userSettings:)`; hand settings.js the raw values and let
`sanitize` judge them — don't validate them in Dart. The host's half
(timestamps, user cards, pin visibility, font) becomes `ChatViewSettings`,
and the font stack comes from settings.js's own `fontFamilyCss`.

### The engine

**fjs, not flutter_js.** fjs is QuickJS (rquickjs) through
flutter_rust_bridge, with an async driver that pumps Promises and jobs by
itself and a JS→Dart `fjs.bridge_call` that returns a Promise. It met every
need, so flutter_js, the fallback, was not taken further. fjs's cost is a
Rust build; see Build notes.

**Every capability comes from Dart; fjs's builtins stay off except `url`.**
fjs can provide `fetch`, timers, sockets, `fs`, `child_process`. Its fetch
would bypass the allow-list and the User-Agent; its console writes to a
stdout nobody reads. So `JsBuiltinOptions(url: true)` (URL/URLSearchParams
only), and `host_prelude.dart` builds `host` — `fetch`, `WebSocket`,
`setTimeout`, `clearTimeout`, `now` — on dart:io `HttpClient`, `WebSocket` and
`Timer` (and kicksdk, for a `WebSocket` to `kickFeedUrl`). That puts every
socket and timer in maps `dispose()` empties, sends Kick's REST API the same
honest `Viewmux/1.0` as `KickApiClient` (kicksdk sets its own headers on its
own requests), and lets timer, fetch and socket events reach script code
through one serialized evaluation queue.

**The host functions must not be globals.** settings.js chooses how to load
`defaults.json` by testing `typeof fetch`, and kick.js only falls back to
global `fetch`/`WebSocket` when it is not handed its own. A global `fetch`
sends settings.js down the browser path, fetching `/defaults.json` from
nowhere. The host hands `useDefaults` the file instead:
`callGlobal('BetterChatSettings', 'useDefaults', [json])`. `window` and
`self` *are* aliased to `globalThis`: config.js assigns through `window`, and
the UMD wrappers look for `self`.

**The allow-list is enforced in `HttpClient.connectionFactory`, not only at
the call.** `ChatHostPolicy` admits `kick.com` and `*.kick.com`, TLS only
(`ws-*.pusher.com` went with Pusher). Checking the URL script code passed is
not enough: `HttpClient` follows redirects by itself, and `WebSocket.connect`'s
handshake is an ordinary GET that does too. Every connection the client opens
goes through the factory, so a redirect off the list fails there
(`test/chat_engine_test.dart` proves it). Loopback is admitted only by
`ChatHostPolicy.allowingLoopback()`, for tests. Never let the engine fetch a
URL it was not asked for by the bundled scripts — that would be an open proxy.

**kicksdk's connections do not go through the policy, and need not.** A
socket to `kickFeedUrl` is not checked against `ChatHostPolicy`: script code
names only a chatroom (and channel) id, and kicksdk reaches Kick's realtime
API and Centrifugo server with its own `HttpClient` and `WebSocket`, never the
engine's. Don't route a URL from script code into kicksdk; the ids are all it
should take.

**`WebSocket.connect(headers:)` adds, it does not set.** Passing a User-Agent
there sent two (`Viewmux/1.0, Viewmux/1.0`), because the client already has
one. Set it on the `HttpClient` only.

**fjs fails the *next* evaluation with errors from detached JS.** An
unhandled rejection or a throw in a callback is queued and thrown by whatever
`eval` comes next — which would drop the events that eval was delivering.
`_drainBackgroundErrors` empties the queue into the log first, before every
evaluation. Handlers the prelude calls are also wrapped, so a throwing
`onmessage` is a log line, not a dead socket.

**QuickJS's `Error.stack` is only the frames.** The message is not in it, so
the prelude reports `String(e) + stack`. Without that, a failed call read as
a stack trace with no hint of what failed.

**The op stream is single-subscription, so `dispose()` must not await its
`close()`.** That future completes only once a listener has seen the done
event; with nobody listening it never does, and dispose hung forever. It is
single-subscription on purpose: ops emitted between `create` and the first
listen are buffered, not lost.

**Freed QuickJS memory mostly stays in the allocator.** RSS after disposing
five engines is about where it was with five running. That is not a leak:
150 sessions opened and closed in turn plateau at 14–19 MB over baseline,
where a leak would have reached ~200 MB. Measure leaks by churn, not by the
number after one dispose.

## Kick channel points

**Points are a host feature beside the chat, not part of it.** BetterChat's
core knows nothing about them; the pill sits in `ChatComposer`'s `accessory`
slot and the rewards sheet is a Flutter bottom sheet
(`lib/ui/chat/widgets/channel_points.dart`), shared by desktop and web. Data
comes through `ChannelPointsSource`, overridden per entry point like
`KickChannelSource`: the desktop's `ChannelPointsRepository` (kicksdk with the
stored session token), the browser's `WebChannelPoints` (rewards straight from
kick.com, which answers CORS for that GET; balance and redeem through the
relay's `/points/<slug>`, which holds the session). The source is null while
nobody is signed in with a *session token* — Kick OAuth has no points scope —
and the views then draw nothing. Never an error for being signed out.

**Keyed by channel and `autoDispose`, deliberately not per tab.** The tab rule
above exists so a chat does not start over from empty; points hold nothing
that costly. A balance is the account's on a channel, so two tabs on one
channel share it, and a refetch when the column comes back is wanted anyway:
points accrue while watching and Kick's live balance feed is not subscribed.

**The endpoints come from Kick's web bundle, not from a recording with a
session** (kicksdk's KICK.md §5.5): `GET /api/v2/channels/<slug>/rewards`
(recorded, no session), `GET …/points` (`data.points`) and
`POST …/rewards/<id>/redeem` with `{transaction_id, message?}`. If balance or
redeem misbehave, suspect those shapes first.

**A redeem's `transaction_id` is made once per attempt and kept on retry.**
Kick's page makes a ULID when the reward is opened and only replaces it after a
success, so retrying an attempt whose answer was lost cannot spend twice.
`ChannelPointsController` does the same, per reward (`_attempts`), so the id
also survives collapsing the tile or closing and reopening the sheet while the
column is open; it refuses a second redeem while one is in flight.
`newTransactionId` lives in `lib/domain/` because the web build cannot import
kicksdk. Do not mint a new id per button press, and do not move the ids back
into the sheet.

**The relay rate-limits points per Kick account, not per cookie** (redeems 10
a minute, balance reads 30), so signing in twice does not double the
allowance, and every read it relays is one Kick sees from the relay's address.

**No cooldown is shown because Kick does not send one.** The rewards answer
has no cooldown or stock field; Kick's own page learns of one only from a 400
on redeem. Paused and unaffordable rewards are greyed out; anything else is
Kick's refusal, shown in its own words. Don't invent a countdown.

**The live balance feed exists but is not wired.** Kick pushes `PointsUpdated`
on the private `private-channelpoints-<user id>` feed; kicksdk parses the event
and names the feed (`Realtime.pointsChannel`), but subscribing needs a
signed-in realtime token kicksdk does not fetch. Until then the balance is
fetched on opening the column, on opening the sheet, and after a redeem.

## Kick follows

**The local follows list is the source of truth.** When a viewer signs in with
a Kick session token (from the browser or pasted), restores that session, or
chooses Sync, the desktop imports follows from Kick's private endpoint. Kick's
public OAuth API has no follows scope. Each import only appends new channels;
it preserves local order and metadata and never writes follows back to Kick.

**Stored as one preference, `kick.follows`**: a JSON string holding the
ordered list of lower-cased slugs, each with the last name and picture Kick
reported, so Home draws the list before the network answers and still draws
it when it never does. One string rather than a key per channel because the
order is part of the value. Empty removes the key, like every other
preference; a damaged value costs the entries that do not parse, not the
list. `KickFollowsController` is the only thing that edits it, and after each
poll `remember` writes back a changed name or picture — only when one
changed, since it runs every minute.

**Anything that watches `preferencesProvider` must `select`.** Following
writes preferences. `cookieArgumentsProvider` used to watch the whole object,
returned a new list each time, and so rebuilt yt-dlp's service and
`VideoRepository` — dropping its cache — on every write; it selects its two
fields now. The same applies to anything new.

**Polling is scoped by `autoDispose`, and nothing else.**
`followedChannelsProvider` polls every 60 seconds (Kick's viewer counts move
about once a minute) and is watched only by `FollowingSection` on Home. Only
the active tab is mounted, so the timer exists exactly while someone can see
the list, and dies with the section — another route, another tab, settings.
Never `keepAlive` it and never watch it from the shell or the tab strip (a
"live now" badge is the obvious temptation): that would poll Kick for a list
nobody is looking at, from every tab, forever. The first check runs on a
zero-length timer because `build` may not set state, and that timer is
cancelled on dispose like the poll. The refresh button passes `force` and
skips the cache.

**Four requests at a time, one channel's failure is that channel's.** There is
no anonymous endpoint that answers for several channels, so
`KickFollowsRepository` asks `/api/v2/channels/<slug>` per follow, through
`KickApiClient` and its honest User-Agent. Workers share one cursor
(`defaultConcurrency = 4`), so a slow channel holds up only its own worker. A
failure comes back as that channel with an `error` and no status — drawn under
its stored name as "Status unknown", never as offline and never as the last
answer, which could be an hour-old "live". When every channel fails, Home says
Kick could not be reached in one line instead. Answers are reused for 30
seconds (Kick's own `cache-control` is 15), which is what makes going Home and
back, or unfollowing from the list, cost nothing; failures are not cached.
Two callers asking at once share one request per channel.

**`whenComplete(() => map.remove(key))` deadlocks when the map holds that
future.** `remove` returns the future, an arrow returns it from the callback,
and `whenComplete` waits on a future its callback returns — so the request
waits on itself and never completes. The in-flight map uses a block body for
this reason; the repository tests hung until it did.

**`start_time` has no time zone.** Kick writes `2026-09-23 22:02:09`. It is
parsed as UTC — inferred from recorded answers, not documented — so if uptime
is ever off by the viewer's UTC offset, that inference is the first suspect.
The field names (`session_title`, `viewer_count`, `thumbnail.url`,
`categories[].name`, `start_time`) were checked against a recorded live answer,
trimmed into `test/fixtures/kick/channel-live-full.json`; BetterChat's own
channel fixtures carry only a title.

**Thumbnails and avatars are decoded at the size drawn** (`cacheWidth` /
`ResizeImage`), as chat images are: Kick's `profile_pic` is the full-size
upload and a stream thumbnail is a full frame. Kick serves a broadcast's
thumbnail under one URL for the whole broadcast and Flutter's image cache keys
on the URL, so within a session the picture is the first one decoded, not a
fresh frame per poll. Unverified whether Kick tolerates a cache-busting query
string; do not add one without checking.

**The Follow pill sits on the channel page** — live, offline or a past
broadcast. The field on Home is for a channel nobody has opened: it takes a name,
an `@name` or a `kick.com/<channel>` link through `KickLink.channelOrNameOf`,
asks `KickFollowsRepository.lookup` before adding anything, and shows Kick's
refusal under the field — so a typo never becomes a follow stuck on "Status
unknown". `channelOrNameOf` accepts a bare word because that field is about
Kick already; the bar at the top must keep using `channelOf`, where a bare
word is a search. `lookup` throws where `statuses` never does, because its
caller is deciding whether to follow at all, and it caches a success so the
new row draws at once. Clicking a followed channel that is live navigates and then
resolves, as a search result does; any other is resolved from Home, as a
pasted link is, so an offline one lands on its offline channel page and an
unknown one leaves the tab on Home with Kick's answer in the banner.

## KickTracker stats

**KickTracker is not Kick, so none of it goes in kicksdk.** It is a separate
site (kicktracker.anisabdellatif.me, read API `/api/v1`, contract in its repo's
`API.md`) that polls the channels it tracks once a minute. `KickTrackerSection`
(`ui/kick/`, both builds) sits under the channel header; the repository
(`data/repositories/kick_tracker_repository.dart`) is web-safe and the
transport is the only platform part: `KickTrackerClient` (dart:io, desktop)
or `WebKickTrackerApi` (the relay's `/tracker/`).

**The key is never in the repo, which is public.** It is KickPlus's key, public
by design (public channels only; scopes `channels`, `live`, `viewers`, `chat`;
rate-limited per address), but still not ours to publish. Desktop:
`--dart-define=KICKTRACKER_KEY=...`. Release builds take it from the GitHub
Actions secret `KICKTRACKER_KEY` (`release.yml`, passed through `env`, not
interpolated); an unset secret builds a release that says "not configured".
Web: `KICKTRACKER_KEY` in the relay's env (`app.env` on the server, by hand);
KickTracker sends no CORS headers, so the browser cannot call it anyway.
Without a key the section says "not configured". KickPlus's key cannot read
`followers` or `categories` (403 `out_of_scope`). The repository reads
`scopes` from the channel answer and asks only for what the key may read, and
KickTracker leaves out of each stream the figures a scope does not cover — so
the Follower gain card appears exactly when the key has `followers`.

**The relay forwards an allow-list, never a path.** `trackerUpstream` accepts
`channels/<slug>` and its `streams` and `now`, plus
`streams/<digits>` and `streams/<digits>/chatters`; it rebuilds the query from
`period`/`limit` (streams only; `limit` up to 500, the API's maximum) and `from`/`window` (streams) only, parsing each
value. Never let it pass a request path or query through: with the key attached
that is an open proxy into whatever else the key reaches.

**Nothing is fetched until the section is opened**, as comments load: the bar
is collapsed by default and `_Body` calls `load()` after its first frame (a
load on an autoDispose provider nobody watches yet could be thrown away).
Successes are cached per channel for the session in the repository, so
reopening is free; failures are not cached. "Show KickTracker stats" off means
the section is not built at all. The setting is `Preferences.kickTrackerStats`
on the desktop and localStorage (`viewmux.kickTrackerStats`, the gear menu in
the header) on the web; each entry point overrides `kickTrackerEnabledProvider`.

**The live chart is KickPlus's, read the same way.** While the channel is live
the section's top chart draws viewers (left axis) and active chatters (right
axis) over the last 5, 10 or 15 minutes (default 10); the range is both the span
drawn and the chatter window. Each refresh is `channels/<slug>/now` for the
stream id, then `streams/<id>?from=` and
`streams/<id>/chatters?window=<5|10|15>&from=` in parallel, `from` being 15
minutes back floored to the minute so the relay's per-path cache is shared by
everyone asking in the same minute. A chatter count is aligned to the minute its
viewer reading was taken in, or the minute before (KickPlus's
`samplesFromApi`). Nothing is cached in the repository: it is live data.

**The live refresh is scoped by `autoDispose`, like Kick follows' poll.**
`kickTrackerLiveProvider` refreshes once a minute (KickTracker reads once a
minute) and is watched only by the expanded section, so collapsing it, leaving
the channel or switching tabs stops the timer. It stops itself when `/now` says
the stream ended, and has `retry: (_, _) => null`: Riverpod 3 would otherwise
retry a failing build on its own, hammering a rate-limited key. A failed refresh
keeps the chart drawn; only the first answer failing shows the error. Never keep
it alive or watch it from outside the section.

**`null` is unknown, never zero** (KickTracker's own rule). The chart breaks
the line at a null bucket. Each card's figure is taken over the streams that
recorded it, never counting a missing one as 0, and a card whose figure no
stream recorded is not drawn at all.

**Under the live chart are summary cards, and nothing else.** Streams,
airtime, average and peak viewers, hours watched, follower gain, messages,
average unique chatters per stream and messages per hour live, over the last
30 days (`KickTrackerStats.current`, `KickTrackerPeriod`). The 7-day viewers
chart, the recent-streams list and the weekday × hour heatmap were removed at
the user's request, with the `viewers` and `heatmap` requests and their relay
entries; a miss now costs two requests (channel, streams).

**Unique chatters cannot be summed, so the card is an average.** The API has
a distinct-chatter count per stream and none per period; adding the streams'
counts would count a regular once per stream. Hence "Avg unique chatters /
stream". If KickTracker ever adds a period-level distinct count, use that.

**"vs previous" compares two equal periods from one request, or nothing.**
`streams?period=90d&limit=500` (30d would not reach the period before) is
split by `started_at` at the answer's own `to` minus 30 and 60 days; excluded
streams count in neither. `KickTrackerStats.previous` is null — and every pill
hidden — when the answer does not cover the whole previous period: `from` is
later than 60 days back (a clamped key) or the 500-stream limit cut into it. A
part of a period compared with a whole one would be a confident wrong
percentage. A previous figure that is unknown or not positive also hides its
pill (`percentChange`). A current period cut the same way is labelled "only
since <date>".

## Kick Daily Rewards

**The endpoints are kick.com's private gamification API, and none of it has
been recorded here.** `GET web.kick.com/api/v1/gamification/challenges`,
`POST …/challenges/<id>/claim` and `GET …/user/level`, with the session token
as a bearer and `x-app-platform: web`, like every other session call. The
shapes come from kick.com's page scripts as read by third parties (a
userscript and another app's write-up, 2026-11), so kicksdk's parsers are
lenient and its docs say "unrecorded". When one breaks, record a real answer
into kicksdk's fixtures before changing anything here. They live in kicksdk
(`website::challenges_request` …, Dart `fetchChallenges`, `claimChallenge`,
`fetchLevel`), not as HTTP in this repo. The level is the account menu's
(`KickLevel` in `kick_gamification.dart`, the relay's `/gamification/level`):
both branches once read it separately, and one reader is what is left.

**Only a session token can claim.** Kick's OAuth API has no rewards scope, so
the web build offers it only to a session-token sign-in (`canFollowed`), and
the relay answers 403 for an OAuth one. On the web the source is rebuilt from
the account status object, not a bool, so a new token restarts a claimer an
expired one stopped.

**The auto-claimer is app-wide on purpose, the opposite of the follows poll.**
A reward has to be claimed while nobody has a rewards view open, so
`kickRewardsProvider` is not `autoDispose` and `KickRewardsListener` (in each
app's `MaterialApp.builder`) keeps it alive. What keeps that honest is that
it never polls blindly: `nextRewardsCheck` sleeps until the watch time Kick
says is missing could have been watched (progress grows a minute a minute),
or until the day's window ends (00:00 UTC), capped at three hours because
timers drift across sleep. When the watch time has not moved since the last
answer — nobody is watching — the wait doubles from the last one instead, and a
window Kick still lists after it ended is asked about every 15 minutes, never
every minute. A 401/403 on the claim alone is treated as a failed claim; only the
challenge list being refused stops the claimer, because the claim endpoint is
unrecorded and may use 403 for "not eligible". Errors back off 1 minute
doubling to 30; a refused list stops it outright until the account changes. Signing out turns
`kickRewardsSourceProvider` null, which rebuilds the controller with nothing
scheduled. Don't add a fixed-interval timer to it.

**Duplicate claims are stopped at the claim, not by coordinating tabs.** The
desktop has one controller per process. On the web every browser tab runs
its own, so the relay serializes claims per Kick credential (`_claims`, keyed
by the secret, not the cookie, so two devices share it) and re-reads the
challenge before claiming: a second tab gets the same answer or a 409. The
controller treats a failed claim whose challenge then reads `claimed` as
someone else's success, not an error.

**Kick gives a card, not a name.** The winner is `rarity` and `card_url`, and
the name is drawn on the picture, so the notification shows the image and
"new Rare collectible". A card already owned comes back with `consolation`
(`watch_time_minutes`, `next_level_badge`): level progress instead. Kick keeps
no claim history, so the panel's history is this session's claims only
(`// shortcut:` in the controller).

**Whether Viewmux's own playback counts as watch time is unverified.** Kick
counts it itself; libmdk pulling HLS is not kick.com's player. If progress
does not move while watching here, that is the first suspect, not the
scheduler.

**The account menu's "Drops & rewards" is the one way in.** It opens
`KickRewardsPanel` in `showKickRewardsDialog` while a rewards source exists
(a session token is signed in), and kick.com's drops page otherwise. There is
no separate "Daily Rewards" entry; don't add one back.

## Kick account menu

**Gamification endpoints are undocumented.** The viewer's level and streak come
from web.kick.com's `gamification/user/level` and `gamification/streak?window_size=7`,
authenticated by the website bearer session token and reverse-engineered from
kick.com's bundle. With no recorded responses yet, field names are unverified
against a live answer — if the menu shows no level for a signed-in user, the
payload parser is the first suspect. An OAuth sign-in on web cannot reach them,
so both sections hide automatically, and each section also hides on its own
error without breaking the rest of the menu.

**Providers are autoDispose and scoped to the open menu.** `kickLevelProvider`,
`kickStreakProvider`, and their web counterparts are watched only while
`KickAccountMenu` is mounted. Never watch them from the header or buttons: that
would poll Kick on startup and keep polling for a panel nobody opened.

**Drops and rewards go through a single hook.** Clicking "Drops & rewards"
routes through `openKickDrops` (desktop) or `openWebKickDrops` (web), which
open the Daily Rewards panel when `kickRewardsSourceProvider` is non-null and
kick.com's drops page when it is null (signed out, or an OAuth sign-in on the
web). The row's `dropsCount` badge is left unset: the rewards controller claims
anything claimable at once, so it has no count worth showing. Links without native desktop/web screens
open kick.com externally; the web build omits Settings because it has no settings view.

## Resource monitor

The floating panel (not a dialog: it must not block the player; an
`OverlayEntry` toggled by `toggleResourceMonitor`) behind the speed icon in the tab strip: CPU, memory, network, GPU
and decoder load for the app and the processes it started. `ProcessSampler`
(`data/services/process_sampler.dart`) reads cumulative counters per OS with no
plugin; `ResourceUsage.between` (`domain/models/resource_usage.dart`) turns two
samples into rates, the same way for every figure; `resourceMonitorProvider`
polls only while the panel is open (autoDispose, like the follows poll).

**Every figure is a difference of two cumulative counters.** CPU time, GPU time,
network bytes: none of the OSes offers a trustworthy instant value. A counter
that went backwards is a reused pid or a restarted channel and reads as
unknown, never as zero. `null` is "not measured yet" or "this OS cannot say";
a column or tile is left out when the OS never will, so a dash is not a promise.

**Where each number comes from, and what it is not.**
- macOS: `ps` (CPU time), memory from `proc_pid_rusage` `ri_phys_footprint`
  (offset 72, `PhysFootprintReader`; what Activity Monitor shows, RSS is the
  fallback),  `nettop -P -L 1` (per-process network, no root),
  `ioreg -c IOAccelerator` (per-client `accumulatedGPUTime`, what Activity
  Monitor's GPU column reads). `ps`'s `%cpu` is a lifetime decay, not current
  load, which is why `time` is differenced instead.
- Linux: `/proc/<pid>/stat` and `status` (not `statm`: the page size is not 4 KiB
  everywhere), DRM `fdinfo` for GPU and decode (kernel 5.19+; dedupe by
  `drm-client-id`). NVIDIA's proprietary driver exposes none: no column.
- Windows: one persistent PowerShell (`-EncodedCommand` loop: a stdin line asks
  for a reading, `END` ends it; started lazily, `ProcessSampler.close()` from the
  controller's onDispose kills it, and it exits on stdin EOF if the app dies; it
  shows in the table as a child of the app) for `Win32_Process`, adapter
  statistics and the `GPUEngine` WMI class (not `Get-Counter`, whose paths are
  translated on non-English Windows). Percentages are integrated into time so
  the one derivation serves all three.
- Network is per-app on macOS and, via `ss -tinpH`, on Linux: per TCP connection
  (`NetworkCounters.perSocket`: a connection absent before counts from zero), so
  no QUIC, and a connection opened and closed between samples is missed; no `ss`
  falls back to `/proc/net/dev`, whole machine. Windows is whole machine (per
  process needs ETW).
- Windows and Linux code paths have not been run on real systems.

**There is no per-process video-decode counter on macOS, and decoder power is
zero on M5.** The Energy Model channels `VDEC` and `AVE` read 0 mJ while a 4K
HEVC stream is hardware-decoded on an M5; `ioreg`'s `AppleAVDUserClient` names
an owning pid but carries no usage; `powermetrics` needs root and lists no
decoder. What does move is IOReport's `PMP` / `SOC Floor` / `AVD` state channel
(`MediaEngineReader`, `dart:ffi` into `libIOReport.dylib`, a private framework):
the share of time the decoder asks for more than the lowest SoC voltage floor.
Measured: about 4% idle, 34-36% while ffmpeg decoded a 4K60 HEVC file through
VideoToolbox. It is whole-machine and an activity signal, not a utilization:
there is no known ceiling to call it saturated, so the dialog says "activity
estimate". The framework is undocumented; the reader returns null on a chip or
macOS without the channel, and the tile then does not appear. Do not turn it
into a per-app figure or a percentage of capacity.

**Decoder bandwidth (`PMP` / `DCS BW` / `AVD RD+WR`) was probed and rejected.**
It is a histogram of bandwidth bands whose counts accumulate only while active;
the weighted-average GB/s read about 13 idle and 12 decoding, so it does not
separate the two. Sample counts rise ~6x when decoding but have no ceiling.

**GPU time does not include hardware decode on macOS.** A hardware-decoded video
costs the media engine, not the GPU engines, so GPU reads near zero during
playback. That is correct, and why the decoder tile exists.

**Stalls are counted, never explained.** `PlaybackStats.stallCount` is the
number of runs of ticks where the position stood still on a stream that should
move; it says nothing of whether the network or the decoder caused it, and the
stats panel must not claim either.

## Icons

The two platforms work nothing alike, and the Linux half is easy to get wrong.

Windows compiles the icon in: `Runner.rc` references
`resources\app_icon.ico`, so replacing that file is the whole change. Keep
every entry PNG-compressed — all nine sizes come to 53 KB, where raw BMP for
the 256 alone would be 270 KB.

Linux compiles nothing in. `gtk_window_set_default_icon_name(APPLICATION_ID)`
in `my_application.cc` asks the *icon theme* for a name, which only resolves
once `linux/packaging/install.sh` has copied the PNGs into
`~/.local/share/icons/hicolor`. That is why the icon files, the desktop entry
and the GTK call all use the application id verbatim: three places that must
agree, and nothing catches it if they stop agreeing. `StartupWMClass` is the
odd one out — it must be the *binary* name, because X11 matches windows by
WM_CLASS, which GTK takes from the executable rather than the application id.

Regenerate both from `assets/icon/app_icon.png`. Do not hand-edit the
generated PNGs or the `.ico`.

**Add a preference in one place.** `Preferences.copyWith` exists because every
setter used to name all seven fields, and leaving one out of one setter reset
it silently. It takes a `_keep` sentinel for the five nullable fields, since
null is a real value for each of them — no cap, original audio, anonymous,
unlimited cache. `test/preferences_copy_with_test.dart` pins that distinction
down; run it after touching the class.

## Golden tests (UI snapshots)

`test/golden/` renders widgets headlessly to PNGs in `test/golden/goldens/`,
named by area (`chat_`, `kick_`, `shell_`, `settings_`). To see a UI change:
`flutter test --update-goldens --tags golden test/golden/<file>` and open the
PNG; no app launch, no screen capture. `expectGolden` in `golden_harness.dart`
wraps a widget in the app theme; `flutter_test_config.dart` loads Roboto and
the Material icon font from the SDK, since flutter_test otherwise draws text
as Ahem blocks. Goldens are tagged `golden` and **macOS-only**: text
rasterisation differs per OS, so CI runs `flutter test --exclude-tags golden`.
A changed golden in a diff is the visual change; commit the PNG with it. New
visual widget: add a case to the area's file.

## Build notes

- **Keep the project on a short path on Windows.** MSBuild's FileTracker gives
  up well before Windows' own long-path limit and misreports it as
  `No CMAKE_CXX_COMPILER could be found`, which sends you hunting for a Visual
  Studio problem that does not exist.
- **The Linux libmdk SDK is pinned, and must stay pinned.** fvp downloads
  the SDK at configure time and, unpinned, takes *that day's nightly*. The
  2026-10-08 nightly shipped an FFmpeg built without TLS (no wolfSSL), so every
  https URL failed — "https or dtls protocol not found" in libmdk's log,
  "That stream could not be opened" in the app, for YouTube and Kick alike.
  `linux/CMakeLists.txt` sets `FVP_DEPS_URL`/`FVP_DEPS_SHA256` to a GitHub
  release. When bumping it, check `strings libffmpeg.so.* | grep
  wolfSSL_CTX` on the new SDK first. Windows is not pinned.
- **libmdk's log only reaches the console through `mdk.setLogHandler`.**
  fvp's native plugin captures it and drops it in Dart without a handler, so
  `MDK_LOG=debug` printed nothing until `_configureGlobals` installed one.
  When a stream will not open, run with `--dart-define=MDK_LOG=debug` and read
  the `mdk` lines — the reason is never anywhere else.
- **Linux was first compiled on 2026-10-09** (Ubuntu 26.04). The scaffolding
  was generated on Windows; the two items above are what that first build
  turned up. One Linux trap is already known from
  the kick_player prototype: under Impeller (Linux's default since Flutter
  3.47) fvp before 0.39.0 left `GL_SCISSOR_TEST` on while rendering the video,
  so a video larger than the window drew only its top-left corner. 0.39.0
  fixed it upstream ("linux: disable scissor test"), which is why `fvp` is
  pinned at `^0.39.0`. Do not go back below it. `flutter_secure_storage` adds a real
  requirement there: it needs `libsecret-1-dev` to build (no longer jsoncpp: 3.x vendors nlohmann `json.hpp`),
  and a Secret Service provider (gnome-keyring, KWallet) running to work.
- **fjs is built from Rust source on Linux and Windows; there are no
  prebuilt binaries for either.** Its signed precompiled recipe lists Apple
  targets only. cargokit builds locally whenever `rustup` is on the PATH
  (Rust 1.95+, the crate's minimum; the first build here took about two
  minutes). On Windows without rustup it tries the precompiled path and fails
  with "Requested Rust target is not included in the signed build recipe" —
  install rustup with the MSVC toolchain, nothing else: rquickjs ships
  bindings for `x86_64-pc-windows-msvc`, so no libclang is needed. The output
  is `libfjs.so`/`fjs.dll`, about 10 MB, every LLRT module compiled in
  whether enabled or not. The Windows build is unverified so far.
- **kicksdk's native library comes from a build hook, precompiled.** Unlike
  fjs it is a Dart build hook (`hook/build.dart`, code assets), not a
  cargokit plugin: on the first build it downloads `kicksdk_ffi` for the
  target (Linux and Windows, x64 and arm64) from the kicksdk GitHub release
  matching the package version, and refuses a file whose SHA-256 does not
  match the checksums shipped in the package (a mismatch fails the build).
  Rust is needed only for its fallback — no precompiled library for the
  target, or the download failing on the network — when it builds from the
  Rust sources vendored in the package. To force that, or to
  point the download at a mirror, set `hooks: user_defines: kicksdk:
  build_from_source: true` / `binary_base_url:` in `pubspec.yaml`. Hooks run
  under `flutter test` too, so tests that touch kicksdk need no
  `FJS_LIBRARY`-style workaround (none of the current ones call it: they
  fake the connector). Adding it moved `code_assets` to 2.x and `hooks` to
  2.2 in the lock.
- **`flutter test` cannot load fjs by itself.** `flutter_tester` does not
  bundle plugin libraries, so `test/support/fjs_library.dart` opens the newest
  `libfjs.so`/`fjs.dll` a `flutter build` left under `build/`, or the path in
  `FJS_LIBRARY`. Without one the chat engine tests skip with that reason
  rather than fail. `flutter_rust_bridge` is a dev dependency only for
  `ExternalLibrary`, pinned to the exact version fjs pins — bump them
  together.
- `prefer_initializing_formals` is disabled in `analysis_options.yaml`: Dart
  forbids named parameters starting with an underscore, so a privately-named
  injected field can never use an initializing formal. The lint is a false
  positive here.
- **The control server is the one sanctioned way to drive the app from outside**
  (`lib/dev/control_host.dart`, added at the user's explicit request; it replaces
  the earlier autoplay/smoke-test dart-defines, which stay removed). Off unless
  `--dart-define=VIEWMUX_CONTROL_PORT=<n>`, never in a release build, loopback only,
  and every request needs the bearer value printed on the `VIEWMUX_CONTROL` line at
  startup (or `VIEWMUX_CONTROL_AUTH`): loopback alone would let any web page the
  user visits call it. It calls the same providers the UI does (`/open`, `/play`,
  `/seek`, `/quality`, tabs) and reports `/state` and `/resources`; do not add
  endpoints that reach past what a user can do in the UI. It does not lift ground
  rules 2 and 3: using it still needs the user's go-ahead, and no screenshots.
- **The playback probe** (`lib/dev/playback_probe.dart`, `flutter run -d macos -t
  lib/dev/playback_probe.dart --dart-define=PROBE_URL=...`) opens one link and
  prints a JSON line per measurement; it needs the user's go-ahead like the
  control server. `PROBE_STEPS=seek:18,rewind:15,wait:10,live,pause,play,quality:480`
  scripts what happens after the steady period (`PROBE_STEADY`, default 10 s);
  `PROBE_SEEKS=18,8` is shorthand for the seeks. `PROBE_PREFS=rewind=true,mbps=0,
  height=1080,startBuffer=2000,cacheSeconds=0,cacheMb=0,lowLatency=false,hw=true`
  overrides preferences **in memory for that run** (0 is unlimited for `mbps`,
  `cacheSeconds`, `cacheMb`, no limit for `height`) — never write the user's saved
  ones to test something. Each line carries the proxy's delivery counters, live
  lag and rewind figures. `afterSeek` also carries `trace`: `[label, ms since the
  request, position, buffer]` marks from `FvpPlayer.seekTrace` (pre-roll armed,
  seek returned, settle, second seek, pre-roll release and why, phase changes,
  plus the 200 ms ticker's position and buffer), which says where a seek's time
  went. A `rewind` step waits for the proxy to hold enough and
  reports how long that took. Rewound `liveLagMs` is measured against the real edge
  (`rewoundLag`: `rewoundMs` + wall time since the reopen - position), not
  libmdk's read frontier, so it should read about `rewoundMs` plus the reopen
  time (it read 4 s while rewound by 15 s before that).

## Style

- Comments explain *why*, not what. Match the density already in the file.
- Prefer the modern language features already in use here: switch expressions,
  patterns, `final class`, null-aware elements, records.
- Don't add dependencies without asking. The tree is deliberately small:
  `fvp`, `flutter_riverpod`, `window_manager`, `shared_preferences`,
  `flutter_secure_storage`, `crypto`, `fjs` (the native Kick chat engine),
  `kicksdk` (Kick's chat feed under it), `flutter_svg` (the SVG badges
  BetterChat draws).
- Report honestly. If something is unverified, say it is unverified rather than
  implying it works.
