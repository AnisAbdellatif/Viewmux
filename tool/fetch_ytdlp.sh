#!/usr/bin/env bash
# Fetches the standalone yt-dlp for macOS into tool/yt-dlp_macos (git-ignored),
# verified against the release's SHA2-256SUMS. The Xcode "Bundle yt-dlp" phase
# copies it into the app as Contents/MacOS/yt-dlp. YTDLP_VERSION=<tag> pins one.
set -euo pipefail

dir="$(cd "$(dirname "$0")" && pwd)"
out="$dir/yt-dlp_macos"
base="https://github.com/yt-dlp/yt-dlp/releases"
version="${YTDLP_VERSION:-$(curl -fsSI -o /dev/null -w '%{redirect_url}' "$base/latest" | sed 's#.*/##' | tr -d '\r')}"
[ -n "$version" ] || { echo "could not resolve the latest yt-dlp" >&2; exit 1; }

if [ -x "$out" ] && [ "$("$out" --version 2>/dev/null || true)" = "$version" ]; then
  echo "have yt-dlp $version"; exit 0
fi
echo "fetching yt-dlp $version"
curl -fSL "$base/download/$version/yt-dlp_macos" -o "$out.part"
want=$(curl -fsSL "$base/download/$version/SHA2-256SUMS" | awk '$2 ~ /^\*?yt-dlp_macos$/ {print $1}')
got=$(shasum -a 256 "$out.part" | awk '{print $1}')
[ -n "$want" ] && [ "$want" = "$got" ] || { rm -f "$out.part"; echo "yt-dlp checksum mismatch" >&2; exit 1; }
chmod +x "$out.part"; mv "$out.part" "$out"
