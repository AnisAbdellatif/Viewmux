# Changelog
## Unreleased
- macOS builds are signed with Developer ID, notarized and stapled; the Homebrew cask no longer strips the quarantine flag.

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
