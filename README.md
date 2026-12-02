# Viewmux

Paste a YouTube or Kick link, watch it. A desktop player built on **fvp**
(libmdk), targeting Windows, Linux and macOS. On a Mac with Xcode and Flutter installed, build with `flutter build macos`.

Formerly **BetterYT**. A Viewmux build carries over what an older one left
behind on first launch — settings on Windows and the managed browser with its
signed-in profile — but not a Google sign-in, which needs doing again.

## Why the low-level fvp API

fvp also ships a `video_player` implementation, which is the easier path — but
its extension API (`snapshot`, `record`, `setVideoDecoders`, `fastSeekTo`, …)
has no way to attach a separate audio track. Above 720p YouTube serves video
and audio as distinct DASH streams, so going through `video_player` would cap
playback at the muxed 720p format.

`FvpPlayer` drives libmdk's `Player` directly instead: the video stream is the
main media and the audio stream is attached with
`setMedia(url, MediaType.audio)`. libmdk requires that order — external source
after main media.

One gotcha worth knowing: the external audio track does **not** show up in
`mediaInfo.audio`, which only describes the main media's container. An empty
audio list there is normal and says nothing about whether sound is playing.

## Decoder selection

`FvpPlayer` sets libmdk's shipped priority list per platform:

| Platform | Priority |
| --- | --- |
| Windows | `MFT:d3d=11`, `D3D11`, `DXVA`, `CUDA`, `FFmpeg`, `dav1d` |
| Linux | `VAAPI`, `CUDA`, `VDPAU`, `FFmpeg`, `dav1d` |

Naming a decoder the host doesn't have costs nothing; omitting the right one
silently drops playback onto the CPU. The decoder libmdk actually opened is
reported in the status line under the player — if it says `FFmpeg` rather than
`MFT`/`VAAPI`, you're decoding in software.

## Icons

Windows takes its icon from `windows/runner/resources/app_icon.ico`, which the
resource compiler bakes into the `.exe` — nothing to install and no code
involved. It holds nine entries (16 through 256), all PNG-compressed, so
Windows picks a real size for each slot instead of downscaling from 256.

Linux has no equivalent: GTK looks its icon up in the icon theme by
application id, so it has to be installed rather than compiled in. Build the
bundle, then run the installer once:

```sh
flutter build linux --release
sh linux/packaging/install.sh
```

That copies `linux/packaging/icons/hicolor/**` into `~/.local/share/icons` and
writes a desktop entry into `~/.local/share/applications`, with `Exec` pointed
at the bundle you just built. Pass a path as the first argument if the bundle
lives somewhere else. `uninstall.sh` reverses it. Neither needs root.

Until that runs, a Linux build shows the stock GTK icon — the window icon and
the launcher icon are the same lookup, and both come from the installed theme.

Both platforms are generated from `assets/icon/app_icon.png` (1024x1024), kept
in the repo so the icon can be regenerated without hunting for the original.

## Requirements

**yt-dlp** must be available on both platforms, and it must be **current**.
`YtDlpService` looks in this order: an explicit `--dart-define=YTDLP_PATH`,
`tool/yt-dlp.exe`, next to the app executable, then `PATH`. A Windows binary is
checked in at `tool/yt-dlp.exe`. If none is found the app says so in a banner
rather than failing silently.

Both platforms have a copy checked in and pinned to the same version:
`tool/yt-dlp.exe` and `tool/yt-dlp`. Nothing needs installing to run from
source.

**Do not substitute a distro package.** Ubuntu 26.04 ships 2026.03.17 — five
months stale at the time of writing — and that version returns **no HLS formats
at all**, silently costing every high-bitrate tier including 4K, because
YouTube keeps those behind HLS. yt-dlp moves fast because YouTube does; a
package that lags by months is a different program. That is why `PATH` is the
*last* thing searched rather than the first.

A quick way to tell which you have: ask for the format list and count the
protocols. A current yt-dlp reports `m3u8_native` formats; a stale one reports
only `https`.

To update, replace both files from the
[releases page](https://github.com/yt-dlp/yt-dlp/releases) — `yt-dlp.exe` and
`yt-dlp_linux` — keeping the two on the same version so the platforms cannot
drift apart.

### Building on Linux

Both platforms need **rustup** (Rust 1.95 or newer) on the `PATH`. The Kick
chat runs in QuickJS through `fjs`, which is compiled from Rust source as part
of the build — there are no prebuilt binaries for Linux or Windows. On Windows
install it with the MSVC toolchain.

The chat's connection to Kick comes from
[kicksdk](https://pub.dev/packages/kicksdk), whose native library is
downloaded precompiled by its build hook on the first build (Linux and
Windows, x64 and arm64, checked against the SHA-256 published with the
package). Rust is only its fallback, when there is no precompiled library for
the target or the download fails.

Beyond that, Windows needs nothing but Visual Studio and the Flutter SDK.
Linux needs four things, and the first two will stop the build outright:

- **`libsecret-1-dev`** and a running secret service (gnome-keyring or
  KWallet). `flutter_secure_storage` is compiled into the Linux bundle and
  links against libsecret; the OAuth refresh token lives there.
- **GTK 3 development packages** — `libgtk-3-dev`, plus the usual
  `clang cmake ninja-build pkg-config` that any Flutter Linux build wants.
- **Network access on the first build.** fvp does not vendor libmdk: its
  `cmake/deps.cmake` calls `file(DOWNLOAD ...)` at configure time to fetch the
  mdk SDK. An offline or proxied machine fails here. Which SDK is fixed in
  `linux/CMakeLists.txt` (`FVP_DEPS_URL` + `FVP_DEPS_SHA256`, a GitHub
  release) rather than left to fvp's default of that day's nightly; edit those
  two lines to use a mirror.
- **A hardware-decode stack** for the decoders `FvpPlayer` asks for on Linux —
  VAAPI, CUDA or VDPAU. Without one it falls back to `FFmpeg`, which means
  software decoding; stats for nerds will say so.

#### Everything in one command (Debian/Ubuntu)

Install the [Flutter SDK](https://docs.flutter.dev/install) first, then:

```bash
sudo apt update && sudo apt install -y curl git unzip xz-utils zip libglu1-mesa clang cmake ninja-build pkg-config libgtk-3-dev libx11-dev libxi-dev libstdc++-12-dev libsecret-1-dev gnome-keyring libpulse0 liblz4-1 libgbm1 libgl1
```

What each group is for:

| Packages | Why |
| --- | --- |
| `curl git unzip xz-utils zip libglu1-mesa` | What the Flutter SDK itself needs on Linux. |
| `clang cmake ninja-build pkg-config libgtk-3-dev libstdc++-12-dev` | Flutter's Linux desktop toolchain, exactly as [Flutter's Linux setup](https://docs.flutter.dev/platform-integration/linux/setup) lists it. |
| `libx11-dev libxi-dev` | Build-time: `window_manager` 0.7 builds nativeapi's C++ core, which needs the X11 and XInput headers. |
| `libsecret-1-dev` | Build-time: `flutter_secure_storage` links against libsecret. Without it CMake stops with `libsecret-1>=0.18.4` not found. |
| `gnome-keyring` | Run-time: the secret service libsecret talks to. KWallet works too on KDE. |
| `libpulse0 liblz4-1 libgbm1 libgl1` | Run-time libraries libmdk links against. Any desktop install already has them; they are listed so a minimal one does too. libmdk's own FFmpeg and `libc++` ship inside the bundle. |

Deliberately **not** in that list:

- **`yt-dlp`.** The distro package is months stale and silently loses every
  HLS format, 4K included (see Requirements above). Use the copy checked in
  at `tool/yt-dlp`.
- **GPU video drivers**, which depend on your hardware. They are what turns
  the decoder line in stats for nerds from `FFmpeg` into `VAAPI` or `CUDA`:
  - Intel: `sudo apt install -y intel-media-va-driver`
  - AMD: nothing extra on Ubuntu 26.04, where Mesa ships VA-API. On older
    releases, `sudo apt install -y mesa-va-drivers`.
  - NVIDIA: the proprietary driver (`ubuntu-drivers install`) provides CUDA.

  `vainfo` (`sudo apt install -y vainfo`) shows whether VA-API works.

Two Linux differences at runtime. The app icon is **not** compiled in the way
it is on Windows — run `sh linux/packaging/install.sh` once after building, or
you get the stock GTK icon. And **Settings → Browser cookies** cannot set up a
LibreWolf for you: the portable build LibreWolf publishes is Windows-only, so
install LibreWolf or Firefox from your package manager and Viewmux will find
it.

### Signing in (optional)

Nothing needs an account any more. Playback, search, quality, caching and live
streams all work signed out — search moved off the Data API onto yt-dlp, so the
only things left that need Google are **comments** and **channel avatars**.

If you want those, the app reads a Google Cloud OAuth *Desktop app* client from
`oauth_client.json` beside the executable, or from `--dart-define`s. That file
is **not in the repo and must never be** — it carries a `client_secret` — so
create your own in the Google Cloud console, enable the YouTube Data API v3,
and add both scopes: `youtube.readonly` and `youtube.force-ssl`. The second is
not optional; Google rejects a read-only token for `commentThreads.list`.

## Layout

Follows the Flutter architecture guide's MVVM split.

```
lib/
  playback/fvp_player.dart      libmdk wrapped as a ChangeNotifier
  domain/models/                ResolvedVideo, VideoTrack, AudioTrack
  data/services/                yt_dlp_service.dart, window_service.dart
  data/repositories/            video_repository.dart (session cache)
  ui/player/controllers/        Riverpod notifiers — the view-model layer
  ui/player/widgets/            views
  config/providers.dart         composition root
```

State is **Riverpod 3** with hand-written providers. Riverpod's own docs treat
`@riverpod` code generation as optional and worth adopting only where a project
already runs a builder, so there is no build_runner step here.

## Running

```bash
flutter run -d windows
```

Paste a link into the field at the top, or type anything else to search.

The channel avatar, its name and the video title sit over the top-left of the
picture. Right-click the video for **stats for nerds**, which is where the
chosen quality, the decoder libmdk actually opened, the measured bitrate and
the cache state all live.

### Quality

Every format is resolved in the one yt-dlp call, so the quality menu switches
streams locally without shelling out again. Playback reopens at the new track
holding your position and whether you were playing. The menu shows the codec
next to each resolution deliberately: above 1080p YouTube only offers VP9 and
AV1, and which of them decodes in hardware differs by machine.

### Tabs

Browser-style tabs, one player each. Tabs **stream in parallel** — a background
tab keeps playing, it just stops being painted — so the strip shows a speaker
on any tab that is audible, and clicking it mutes that tab without switching to
it. There is always one tab open; closing the last one opens a fresh one.

Only the active tab is mounted. Everything a background tab remembers lives in
providers keyed by its id, so nothing is lost while it is off screen.

The gear at the far right opens a settings tab — one at most; pressing it again
switches to the one already open. It holds a **maximum quality** cap and the
**default volume** for new tabs, and reports whether yt-dlp was found and which
decoders this platform will be asked for.

Both preferences apply to the next video you open rather than to tabs already
playing, and both persist across restarts.

Secrets do not belong in those preferences — they are plain text on disk — so
`SecureStorageService` wraps the OS keychain (Credential Manager on Windows,
libsecret on Linux) for credentials later. It is wired up but unused so far.
On Linux it needs `libsecret-1-dev` to build; see Building on Linux.

### Search

The bar at the top takes a query or a link and works out which it got. Results
open in the same tab, and clicking one plays it there. Each tab keeps its own
history — back, forward and home, plus Alt+Left and Alt+Right.

Search goes through **yt-dlp, not the Data API**, so it needs no account and
costs no quota. `search.list` used to cost 100 of the 10,000 daily units — about
a hundred searches for everything an account does — and required signing in.
yt-dlp reads the results page instead, and returns the duration and view count
that `search.list` omits, which used to need a second call.

It still runs on submit only, never on a keystroke: it launches a process and
takes a second or two. Results are cached per query for the session, so going
back through history does not run it again.

One thing the API had that this does not: **upload dates**. yt-dlp returns none
for search results, so cards show views but no age rather than an invented one.

There is no subscription feed. A tab opens on a page telling you to paste a
link or type a search, which is the whole of what it has to say.

### Comments

Reading comments requires the `youtube.force-ssl` scope — Google rejects a
read-only token for `commentThreads.list`. That scope also permits posting and
deleting, which this app never does; there is no narrower one that can read
comments. Add it to your OAuth consent screen, then sign out and back in, since
an existing token keeps its original scopes.

The channel's avatar, its name and the video title sit over the top-left of
the picture, fading in and out with the rest of the overlay. The quality,
decoder and audio codec that used to sit on a line under the player have moved
to stats for nerds, and that line's space went to the video.

The video takes the whole height of the window. Comments live in a column
beside it, opened by the **Comments** pill at the top right of the picture —
part of the overlay, so it fades in with the transport bar and out with it.
The column takes up to 380 px, or 40% of a narrow window, and the video keeps
the rest.

Nothing is fetched until the column is opened, since most videos get watched
without anyone reading them — and opening it *is* the request, so it loads on
arrival rather than making you press a second button inside it. Top-level
comments only, next page appended by "Show more". Each page costs a single
quota unit, so paging is free in practice. Replies are counted but not
fetched. A video with comments turned off says so plainly.

Live streams have no Comments pill at all: their conversation is live chat,
which the Data API does not serve here, and a button that only ever explains
itself is worse than no button.

### Controls

The transport bar floats over the video: it appears on pointer movement, fades
out three seconds after the pointer stops, and stays put whenever playback is
paused or idle. The pointer hides with it, and the quality menu keeps the bar
open while it is showing.

### Stream quality

Both HLS and plain-file formats are offered. That matters: YouTube keeps its
highest bitrates on HLS — 1080p60 H.264 at 7.4 Mbps where the plain file is
3.2, and 4K VP9 at 28 against 17 — so restricting to plain files was quietly
costing more than half the bitrate. The quality menu marks HLS entries.

At 1080p and above the same resolution and codec may appear twice, once marked
HLS and once not. That is not a duplicate: the HLS variant carries the higher
bitrate but arrives at whatever the connection gives, while the plain file is
capped by YouTube at roughly twice its own bitrate and so has headroom built
in. On a 35 Mbps line the 28 Mbps 4K playlist has almost none and will stutter,
while the 17.2 Mbps file of the very same picture plays cleanly. If 2160p60
stutters, take the lower-bitrate row before dropping a resolution.

Settings can point yt-dlp at a browser's YouTube cookies, which is what unlocks
member-only formats such as 1080p Premium. Off by default: it reads that
browser's cookie store and sends your session with every stream request.
The recommended option is **Viewmux's browser**: Settings downloads
LibreWolf's portable build (~160 MB) into your app data, unpacks it without
installing anything system-wide, and opens YouTube in a profile that belongs to
this app. Sign in there once and yt-dlp reads cookies from that profile only —
your own browsers are untouched, and "Remove" signs out by deleting the profile.

LibreWolf because it is Gecko (so the cookie database is readable, unlike
Chromium's), it ships an actual portable zip (Mozilla publishes none), and it
keeps cookies between sessions by default.

Or **bring your own cookies**: export a Netscape-format `cookies.txt` from a
browser you are signed into YouTube with, and point Settings at it. That jar
goes stale when the session does.

Pointing at your own installed browsers was removed: Chromium encrypts its
cookie store so nothing else can read it, and the only workaround force-closed
the browser to get at it.

### Stats for nerds

Right-click the video and pick **Stats for nerds**, the same place YouTube puts
it. The panel sits in the top-left of the picture, refreshes once a second, and
is selectable so a video id or codec string can be copied into a bug report.

It shows the video id, the quality and itags of both chosen formats, what
libmdk is actually decoding (frame size, rate and pixel format), which decoder
opened it and whether that is hardware or software, the delivery path and
container, nominal against measured bitrate, buffer health, the cache setting,
position and volume. **Cached regions** counts what libmdk is holding and how
much of the video that adds up to, which is the quickest way to tell whether
the cache is working at all — `none` means it is not. On a live stream the
buffer, cache and position lines are replaced by how far behind the live edge
playback is.

Two differences from YouTube's panel. There is no dropped-frame count: libmdk's
Dart API exposes no such counter, and a line that always read `0` would be
worse than no line. And the decoder line has no equivalent on YouTube — it is
the single most useful number here when playback misbehaves, since `FFmpeg` or
`dav1d` means the GPU is not doing the work.

### Caching

**Settings → Cache** sets how much of a video to keep, centred on where you
are: half read ahead of the picture, half kept behind. Seeking either way lands
in data already downloaded rather than fetching it again. 30 seconds to 10
minutes, or **Unlimited**; the default is 30 seconds, which is fifteen each
way. It applies to what is already playing, since it is the setting you reach
for while watching something stutter.

The scrubber marks every region that is held, not just the one ahead of the
playhead — so if you seek forward, let it buffer, and come back, that stretch
of future video still shows as cached rather than looking like it has to be
fetched again. Regions behind the playhead are not marked separately, since the
played portion of the bar already covers them.

**Settings → Buffer before playing** is the other half of this: how much to
hold before the picture starts, so a video opens with something in hand rather
than decoding the first frame that arrives. None up to 5 seconds, defaulting to
2. Live streams ignore it, for the same reason they ignore the cache.

It applies in three places. Opening a video. Recovering if playback runs dry
mid-video, so a stall comes back with something in reserve. And **seeking into
a region that is not cached** — landing there is the same standing start a
fresh video gets, so it waits the same moment before resuming. Seeking *back
into* a region already held does not wait: the data is there, and making you
watch a spinner for it would be theatre.

Only the forward half is an exact bound. Behind it, libmdk retains the ranges
it has already fetched and drops the least recently used ones, so the backward
half is a target rather than a promise — you will usually get it, and on a
high-bitrate stream you may get less.

It is held **in memory**, not cached to disk, so it costs the bitrate of the
stream times the window: a minute of 4K VP9 at 28 Mbps is around 210 MB, and
tabs cache in parallel. **Unlimited** has no ceiling at all — a whole two-hour
4K stream is tens of gigabytes and will run the machine out of memory. It earns
its keep on a short video, or a long one at 720p over a connection that keeps
dropping. It is not a setting to leave on.

How fast it fills is YouTube's decision, not the connection's. A plain
progressive URL is served at roughly twice the stream's own bitrate, while the
same content requested as HLS segments arrives unthrottled — fifteen times
faster for one audio track on the same line. Both video and audio therefore
prefer HLS, which is what makes the cache fill at the speed of the link
instead of at the speed YouTube would rather serve it.

Live streams are never cached; see below.

### Live streams

Broadcasts play like anything else — paste the link, or open one from the feed
or from search. They are marked **LIVE** on their card and in the transport
bar, which drops the scrubber and the clock: a live stream has no length, so
there is nothing to show or to drag.

YouTube publishes a broadcast only as HLS, video and audio in separate
renditions, and it names no audio codec until a segment is read — so the format
list looks nothing like a normal video's and is handled as its own case. The
quality menu works as usual; live tops out at 1080p60 H.264 because that is
what YouTube encodes live.

Broadcasts get the opposite of caching. libmdk is told to decode as soon as
data arrives, keep at most a single key frame, and never let delay build up, so
playback sits as close to the live edge as the stream allows. If it loses
ground anyway — a long stall, or a spell where the machine could not keep up —
the player jumps back to the edge once it is more than **5 seconds** behind the
newest data it has read.

What is *not* here yet: seeking inside the DVR window. YouTube keeps roughly
the last hour of a broadcast and its own player lets you scrub back through it.
Arrow keys and the scrubber are inert on a live stream rather than half-working
against a window that shifts under them.

### Kick

Paste a channel link — `https://kick.com/<channel>` — and its live stream
plays in the tab like any other broadcast. A bare channel name is searched on
YouTube instead, since a name on its own could be either. Only live channels
for now; Kick VOD and clip links are not recognised.

**Chat.** A Kick channel shows a **Chat** pill where a YouTube video shows
Comments, and it opens the channel's live chat in the same column beside the
video. It is read-only, and it is [BetterChat](https://betterchat.tech)'s own
chat logic — repeat counting, emote combos, badges, deletions and bans, subs,
gifts, Kicks, rewards and hosts, the pinned message — running headless inside
the app and drawn natively. The engine measures about 10 MB once and a
megabyte or so per chat, against 200–300 MB for the web page this used to
embed; emote images come on top. Scroll up to read and the chat holds
still, with a pill counting what has arrived below; click a name for a user
card. The chat keeps running while you switch tabs or close the column, and
stops when the tab moves to something else or closes.

BetterChat's scripts are vendored under `assets/betterchat/` by
`tool/sync_betterchat.sh`, which records the commit they came from in
`assets/betterchat/VERSION`. A core that speaks a different protocol version
than this build draws is refused with an error in the chat column.

Kick moved its live chat from Pusher to Centrifugo on 2026-10-13, and its new
server only accepts connections that say they come from kick.com. Viewmux
holds that connection itself, through
[kicksdk](https://github.com/AnisAbdellatif/kicksdk)'s `connectChat` over
dart:io — guest token, `Origin: https://kick.com`, reconnecting with backoff
and never giving up on its own (when Kick refuses the client it waits five
minutes or more and comes back as a new guest) — and hands BetterChat's core
the feed in the frames of BetterChat's own relay. Nothing goes through betterchat.tech.

Kick does not go through yt-dlp: Viewmux asks Kick's channel API for the
stream and reads the quality ladder (source 1080p60 down to 160p) from its
playlist, so Kick plays even when yt-dlp is missing. Every Kick rendition
carries its own audio, so there is no audio menu. An offline channel says so.

Kick broadcasts are buffered differently from YouTube ones: Kick's segments
starve a player that holds less than a few seconds, so libmdk keeps a few in
hand rather than dropping everything but the newest frame.

**Low latency** (Settings → Low latency (Kick), on by default) plays a
broadcast a few seconds behind the streamer, as Kick's own player does. Kick
lists the segments it is still encoding at the end of each playlist as
`#EXT-X-PREFETCH`, and FFmpeg ignores that tag — on its own it starts three
finished segments back and never reads ahead of the last finished one, which
is ten seconds or more behind. Viewmux runs a tiny playlist proxy on
127.0.0.1 that rewrites those lines into ordinary segments, then starts on
the one being encoded right now. Only the playlist passes through the proxy;
video still comes straight from Kick's CDN. Stats for nerds shows
`HLS · live · low latency` when it is in effect. Turn it off if a stream
stutters on a weak connection: the plain path keeps more in hand.

### Playback speed

0.25x up to 2x from the transport bar, or `<` and `>` to step through them.
The speed survives a quality or audio change, since those reopen the same
video, and returns to normal when a different video is opened — the same
behaviour as a browser.

Live streams have no speed control at all. Playing a broadcast fast runs into
the live edge and playing it slow falls steadily behind it until the
jump-to-live fires, so the button is hidden rather than disabled.

### Audio language

YouTube ships dubs as extra audio tracks on the same video and does not always
serve the original. Settings has a preferred audio language — **Original audio**
by default — and the player's own menu switches language per video, appearing
only on videos that actually carry dubs. Switching holds your position and
quality. A video that lacks the preferred language falls back to its original.

### Fullscreen

Real OS fullscreen via `window_manager`, plus the app hiding its own chrome.
`WindowService` treats the window as the source of truth, so leaving fullscreen
from the title bar keeps the UI in step.

| Key | Action |
| --- | --- |
| `F` / `F11` / double-click | Toggle fullscreen |
| `Esc` | Leave fullscreen |
| `Space` | Play / pause |
| `←` / `→` | Skip 10 s |
| `<` / `>` | Slower / faster |

Hovering the scrubber shows the timestamp under the pointer, so clicking is
not a guess.

Shortcuts are scoped to the player, so they don't fire while you're typing a
link. Click the video to arm them.

## Notes

- googlevideo URLs are signed and expire after a few hours. `VideoRepository`
  caches a resolution for two hours, comfortably inside that window, and
  re-resolves after.
- Keep the project on a short path on Windows. MSBuild's FileTracker gives up
  well before Windows' own long-path limit and misreports it as
  `No CMAKE_CXX_COMPILER could be found`.
- Linux is built and verified: Ubuntu 26.04 under WSL2, release and debug,
  tests passing, `ldd` clean and the packaging scripts exercised end to end.
  The one thing WSL cannot tell you is hardware decoding — it has no
  `/dev/dri`, so stats for nerds reports the software `FFmpeg` decoder there.
  On a real Linux machine expect `VAAPI`.
- A distributed build does not carry yt-dlp: neither CMake copies `tool/` into
  the bundle, so running the built binary outside the project root falls back
  to whatever is on `PATH`.

## License

MIT — see [LICENSE](LICENSE).

The two yt-dlp binaries under `tool/` are redistributed, not written here;
yt-dlp is released into the public domain under the Unlicense.
