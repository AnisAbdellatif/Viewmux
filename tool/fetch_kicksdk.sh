#!/usr/bin/env bash
# Fetches kicksdk's WebAssembly files (kicksdk.js, kicksdk_bg.wasm) into
# web/kicksdk/. Never committed (web/kicksdk/ is git-ignored).
#
# Uses a sibling kicksdk checkout's bindings/js/pkg/ when present (matching
# pubspec_overrides.yaml during local dev), otherwise fetches kicksdk-js from
# npm for KICKSDK_JS_VERSION (matching pubspec.yaml).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
dir="$root/web/kicksdk"
mkdir -p "$dir"

local_pkg="${KICKSDK_WASM_DIR:-$root/../kicksdk/bindings/js/pkg}"
if [ -s "$local_pkg/kicksdk.js" ] && [ -s "$local_pkg/kicksdk_bg.wasm" ]; then
  cp "$local_pkg/kicksdk.js" "$dir/kicksdk.js"
  cp "$local_pkg/kicksdk_bg.wasm" "$dir/kicksdk_bg.wasm"
  exit 0
fi

version="${KICKSDK_JS_VERSION:-$(sed -n 's/^  kicksdk: //p' "$root/pubspec.yaml" | tr -d '[:space:]')}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fSL "https://registry.npmjs.org/kicksdk-js/-/kicksdk-js-$version.tgz" -o "$tmp/kicksdk.tgz"
tar -xzf "$tmp/kicksdk.tgz" -C "$tmp" package/pkg/kicksdk.js package/pkg/kicksdk_bg.wasm
cp "$tmp/package/pkg/kicksdk.js" "$dir/kicksdk.js"
cp "$tmp/package/pkg/kicksdk_bg.wasm" "$dir/kicksdk_bg.wasm"
