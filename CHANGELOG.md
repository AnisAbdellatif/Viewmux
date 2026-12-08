# Changelog
## 0.1.0-beta.4
- Kick: the stage is capped to the window height so player and channel header fit on wide monitors without scrolling; followed channels are hidden from Recommended on Home.
- App: shipped as `Viewmux.app` and About shows the version and build time.

## 0.1.0-beta.3
- YouTube: homepage with recommendations and subscriptions sidebar on a keychain-held cookie session (replacing Google OAuth), cookie jar summary and `cookies.txt` export in Settings, Return YouTube Dislike vote badges, watch-progress bars and resume, chapter markers on the scrubber, and upload age in the player title bar.
- Kick: channel search, responsive channel header, selectable chat/header/About text, auto-growing chat composer, sidebar polling with manual refresh and hide-offline by default, sub-only/private past broadcast badges, buffer-aware live catch-up with manual Go live, and preserved local follows on import.
- Playback: theater mode, shared video cache size limits across tabs, confirmed buffered regions on VOD seekbars, in-buffer forward seeks across split streams, bandwidth cap for YouTube and Kick recordings, wakelock during playback, lazy tab players, and faster/more reliable proxy and HLS seeks.
- Tools & diagnostics: yt-dlp downloaded on first run with in-app updates (plus LibreWolf updates and protected browser dirs), persistent desktop diagnostics, playback probes/benchmarks, and macOS Developer ID signing, notarization and stapling (Homebrew cask no longer strips quarantine; app named "Viewmux").

## 0.1.0-beta.2
- Kick: offline channel pages, past broadcasts with their own thumbnails, and a VOD watch page (desktop and web).
- Kick: channel points, Daily Rewards (Drops & rewards), account menu with level and streak, session moderation log, KickTracker stat cards and a live viewers/chatters chart.
- Kick: sidebar with foldable lists and a hide-offline switch, a lower-latency live player with a selectable target, chat resize fixes.
- Resource monitor: floating panel with CPU, memory, network, GPU and video decode load; stall count in stats.
- Playback: finite cache window keeps nothing behind the playhead, lighter background tabs, live streams reopen at the edge after a pause.
- Dependencies: window_manager 0.7, fvp 0.40, material_ui replaces the deprecated material.dart import.
- CI checks formatting and fails on any analyzer info.


## 0.1.0-beta.1

- Release builds ship a Windows setup `.exe`, Linux AppImage and `.deb`, and a macOS `.dmg`, with `SHA256SUMS` and attestations.
- Add the macOS platform.
- Beta builds are named "Viewmux (Beta)" and are published to the Homebrew tap as `viewmux@beta`.

## 1.1.0-beta.1

- Add the `dev` branch, CI, and beta releases.
