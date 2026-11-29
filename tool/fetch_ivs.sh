#!/usr/bin/env bash
# Fetches the Amazon IVS Player Web SDK into web/ivs/<version>/.
#
# These files are AWS Content under the AWS Customer Agreement, so they are
# fetched at build time and never committed (web/ivs/ is git-ignored). Run this
# before `flutter build web`. Override the version with IVS_VERSION=x.y.z, and
# pass --dart-define=IVS_BASE=/ivs/x.y.z to the build to match.
set -euo pipefail

version="${IVS_VERSION:-1.56.2}"
root="$(cd "$(dirname "$0")/.." && pwd)"
dir="$root/web/ivs/$version"
mkdir -p "$dir"

for f in amazon-ivs-player.min.js amazon-ivs-wasmworker.min.js amazon-ivs-wasmworker.min.wasm; do
  if [ -s "$dir/$f" ]; then
    echo "have $f"
    continue
  fi
  echo "fetching $f"
  # --compressed: the CDN serves the .wasm gzip-encoded, and without it curl
  # saves the gzip bytes, which the browser then cannot instantiate (the
  # player just sits in Idle, no error).
  curl -fSL --compressed "https://player.live-video.net/$version/$f" -o "$dir/$f.part"
  mv "$dir/$f.part" "$dir/$f"
done
