# viewmux_relay

Server side of the Kick-only web app. Its one job: serve Kick's HLS **master**
playlist. Kick's master answers CORS only for origins in the stream token's
list (kick.com and friends), so a browser on another origin gets "Failed to
fetch". The variant playlists and media segments send
`access-control-allow-origin: *` and the token has no IP claim, so only the
master passes through here (a few KB per channel open); all video bytes go
browser to Kick directly.

It also serves `GET /healthz` and, optionally, the built Flutter web app from
`STATIC_DIR` (SPA fallback, so `https://host/<slug>` works).

## Run

    dart pub get
    PORT=8787 dart run bin/relay.dart

## Endpoint

`GET /hls/<slug>.m3u8` — slug `[A-Za-z0-9_-]{1,40}`, lower-cased. The slug is
the only input that reaches Kick; the server fetches
`https://kick.com/api/v2/channels/<slug>` (User-Agent `Viewmux/1.0`; Kick's
Cloudflare rejects a faked browser UA), then the `playback_url` it names, which
must be https on `*.live-video.net`. Responses:

| Status | Meaning |
| --- | --- |
| 200 | Playlist verbatim, `application/vnd.apple.mpegurl`, `no-store` |
| 404 | `offline`, `unknown channel`, or a bad slug |
| 403 | `Origin` present but not allowed |
| 429 | Per-address rate limit |
| 502 | Kick or its CDN failed, or answered something unexpected |

A request with an `Origin` header must be on the allow-list; the response then
carries `Access-Control-Allow-Origin: <origin>` and `Vary: Origin`, and
`OPTIONS` is answered 204 with `Access-Control-Allow-Methods: GET`. No `Origin`
(same-origin fetch) is allowed and gets no CORS headers. Results, including
refusals, are cached 5 s per slug and concurrent requests share one upstream
fetch. Logs carry slug and status only, never the token.

`GET /tracker/<path>` — KickTracker's read API for the stats section,
with the key added here (KickTracker sends no CORS headers, and the key must
not reach the page). Only `channels/<slug>` and its `/streams`, `/viewers`,
`/heatmap`, `/now`, plus `streams/<id>` and `streams/<id>/chatters` are
forwarded, with the query rebuilt from `period` (`24h`/`7d`/`30d`/`90d`) and
`limit` (1–100) (channels) and `from` (unix seconds) and `window` (1, 5, 10, 15
or 30) (streams); anything else is 404. Same origin and rate rules as `/hls`.
KickTracker's 200/403/404/429 pass through with its JSON; other answers are
502; no key is 503. Cached 60 s per path (429 is not cached).

## Configuration (environment)

| Variable | Default | Meaning |
| --- | --- | --- |
| `PORT` | `8787` | Listen port |
| `HOST` | `0.0.0.0` | Listen address |
| `ALLOWED_ORIGINS` | unset | Comma list of exact origins allowed cross-origin. Unset: only `http://localhost:*` and `http://127.0.0.1:*`. |
| `HLS_RATE_PER_MIN` | `60` | Requests per minute per client address (429 over) |
| `STATIC_DIR` | unset | Directory of the built web app to serve |
| `KICKTRACKER_KEY` | unset | KickTracker read-API key for `/tracker/`. Unset: `/tracker/` answers 503 and the stats section says KickTracker is not configured. Keep it out of the repo. |
| `SESSION_KEY` | unset | Seals the sign-in cookie (AES-256-GCM): the browser holds the account, encrypted, and the server stores nothing, so restarts, deploys and several instances keep viewers signed in as long as the key is the same. At least 16 characters, e.g. `openssl rand -base64 32`; keep it out of the repo. Unset: a random key per start, so a restart signs everyone out. Changing it signs everyone out, nothing more. A sign-in lasts 30 days and renews itself when used in its last 7, so regular visitors stay signed in. Signing out clears the browser's cookie but cannot recall a copy of it. |
| `TRUST_PROXY` | unset | `N`: client address is the Nth `X-Forwarded-For` entry from the right (`1` behind one proxy; `2` behind Caddy and kamal-proxy). Set only when the server is reachable solely through the proxy, or clients can spoof their address. |

## Behind Caddy

    example.com {
        reverse_proxy 127.0.0.1:8787
    }

Run with `TRUST_PROXY=1`. If the app is served from the same host, requests are
same-origin and `ALLOWED_ORIGINS` is not needed.

## Docker

    docker build -t viewmux-relay server
    docker run -p 8787:8787 -e STATIC_DIR=/web -v ./build/web:/web viewmux-relay

The image is a plain `dart compile exe` (no native assets). **It has not been
built or run here.**

## Tests

    dart test

Fakes only; nothing connects to Kick.

## Caveats

- `kick.com/api/v2/channels/<slug>` is unofficial and may change or break
  without notice.
- Kick's Cloudflare may challenge or block datacenter IPs; it accepts the
  honest `Viewmux/1.0` agent from residential addresses, but that is not
  verified from a hosting provider.
- The 5 s cache is per process; several instances multiply upstream requests.
- Real Kick connectivity was not exercised by the tests.
