#!/usr/bin/env bash
# Default: `flutter build web --wasm` (wasm + dart2js fallback, so any browser
# boots), then the relay serves build/web and the API on one origin,
# http://localhost:8080. Ctrl-C stops it. Every change needs a rebuild: re-run.
#
# HOT=1  hot-reload dev instead: relay on :8787 + `flutter run` web-server.
#        `flutter run` compiles one target, so WASM=1 (default) is wasm-only
#        (Chromium); WASM=0 is dart2js (Safari).
# WEB_PORT=9000 changes the web port.
# KICKTRACKER_KEY: taken from the env, else .dev-state/kicktracker.key
#        (git-ignored; put KickPlus's key there once). Unset: the stats
#        section says KickTracker is not configured.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
port="${WEB_PORT:-8080}"

# Sessions survive relay restarts: the cookie holds the sealed account, and this
# key (git-ignored, made once) is what seals it.
state="$root/.dev-state"
mkdir -p "$state" && chmod 700 "$state"
[ -s "$state/session.key" ] || openssl rand -base64 32 > "$state/session.key"
SESSION_KEY="$(cat "$state/session.key")"
export SESSION_KEY
if [ -z "${KICKTRACKER_KEY:-}" ] && [ -s "$state/kicktracker.key" ]; then
  KICKTRACKER_KEY="$(tr -d '[:space:]' < "$state/kicktracker.key")"
fi
if [ -n "${KICKTRACKER_KEY:-}" ]; then
  export KICKTRACKER_KEY
else
  echo "dev_web: no KICKTRACKER_KEY (env or .dev-state/kicktracker.key); stats will say not configured" >&2
fi

[ -d "$root/web/ivs" ] || "$root/tool/fetch_ivs.sh"
(cd "$root/server" && dart pub get >/dev/null)

if [ "${HOT:-0}" != 1 ]; then
  cd "$root"
  # HLS_BASE empty = same origin; the default points at :8787, where nothing listens here.
  flutter build web -t lib/web/main.dart --release --wasm --dart-define=HLS_BASE=
  cd server
  PORT="$port" STATIC_DIR="$root/build/web" exec dart run bin/relay.dart
fi

(cd "$root/server" && ALLOWED_ORIGINS="http://localhost:$port" exec dart run bin/relay.dart) &
relay=$!
trap 'kill "$relay" 2>/dev/null || true' EXIT INT TERM

cd "$root"
args=(-d web-server -t lib/web/main.dart --web-port "$port")
if [ "${WASM:-1}" = 1 ]; then
  # COOP/COEP let skwasm use threads; the relay sends the same in prod.
  args+=(--wasm
    --web-header=Cross-Origin-Opener-Policy=same-origin
    --web-header=Cross-Origin-Embedder-Policy=credentialless)
fi
flutter run "${args[@]}"
