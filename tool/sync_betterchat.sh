#!/usr/bin/env bash
# Vendors BetterChat's chat core into Viewmux.
#
#   tool/sync_betterchat.sh [path/to/BetterChat]
#
# The native Kick chat runs BetterChat's own scripts in QuickJS
# (lib/data/services/chat_engine/), so they ship as assets rather than being
# fetched: config.js, settings.js, kick.js, core.js and defaults.json go to
# assets/betterchat/. assets/betterchat/VERSION records where they came from -
# the BetterChat commit, whether the checkout had uncommitted changes, a hash of
# the five files, and the core's CORE_PROTOCOL_VERSION. The app refuses to
# start a chat whose core speaks a protocol it was not written against, and
# test/kick_chat_assets_test.dart fails on the same mismatch, so a sync that
# brings in a new protocol is caught before it misrenders anything.
#
# BetterChat's golden scenarios (expected op streams) and the Kick fixtures
# they were recorded against go to test/fixtures/betterchat/, so the reducer
# tests do not depend on a sibling checkout.
#
# The source defaults to ../BetterChat beside this repository, or
# $BETTERCHAT_DIR. Nothing in BetterChat is modified.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="${1:-${BETTERCHAT_DIR:-$root/../BetterChat}}"
src="$(cd "$src" && pwd)"

site="$src/site"
fixtures="$src/tests/fixtures"
assets="$root/assets/betterchat"
test_fixtures="$root/test/fixtures/betterchat"
files=(config.js settings.js kick.js core.js defaults.json)

for f in "${files[@]}"; do
  [[ -f "$site/$f" ]] || { echo "error: $site/$f not found" >&2; exit 1; }
done

protocol="$(sed -n 's/^[[:space:]]*const CORE_PROTOCOL_VERSION = \([0-9][0-9]*\);.*/\1/p' "$site/core.js" | head -n 1)"
[[ -n "$protocol" ]] || { echo "error: no CORE_PROTOCOL_VERSION in $site/core.js" >&2; exit 1; }

commit="$(git -C "$src" rev-parse HEAD)"
# A commit hash alone would name the wrong files when the checkout has
# uncommitted work in what is copied, so say so, and hash what was copied.
modified=false
if [[ -n "$(git -C "$src" status --porcelain -- site tests/fixtures)" ]]; then
  modified=true
fi

mkdir -p "$assets"
for f in "${files[@]}"; do
  cp "$site/$f" "$assets/$f"
done
content="$(cd "$assets" && cat "${files[@]}" | sha256sum | cut -d' ' -f1)"

cat > "$assets/VERSION" <<EOF
commit=$commit
modified=$modified
sha256=$content
protocol=$protocol
EOF

rm -rf "$test_fixtures"
mkdir -p "$test_fixtures/scenarios" "$test_fixtures/kick"
cp "$fixtures"/scenarios/*.json "$test_fixtures/scenarios/"
cp "$fixtures"/kick/*.json "$test_fixtures/kick/"
cp "$assets/VERSION" "$test_fixtures/VERSION"

echo "BetterChat ${commit:0:12}$([[ $modified == true ]] && echo ' (with uncommitted changes)'), protocol $protocol"
echo "  -> ${assets#"$root"/}/"
expected=("$test_fixtures"/scenarios/*.expected.json)
echo "  -> ${test_fixtures#"$root"/}/ (${#expected[@]} scenarios)"
