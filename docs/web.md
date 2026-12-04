# Web build (Kick only)

The browser build is a separate entry point, `lib/web/main.dart`. `lib/main.dart`
is the desktop app and does not compile for the web (dart:io, dart:ffi, fvp).
Nothing under `lib/web/` may import, even transitively, `dart:io`, `dart:ffi`,
kicksdk, fjs, fvp, window_manager, flutter_secure_storage, `config/providers.dart`
or `data/services/*`.

Anything both builds draw lives in `lib/ui/kick/` (palette, About, channel
header, channel page body, live card, find-channel dialog) and must stay
web-safe. It reaches data through `KickChannelSource` (`kick_data.dart`): each
entry point overrides `kickChannelSourceProvider` with its own client, and
platform actions (opening a link) come in as callbacks. Add shared Kick UI
there, not in a second copy under `lib/web/`.

The URL is the navigation: `/` is the home (featured live channels),
`/<channel>` is a channel, `/<channel>/videos/<uuid>` is a past broadcast.

## Build and run

```
tool/fetch_ivs.sh
flutter build web -t lib/web/main.dart --release --wasm
flutter run -d chrome -t lib/web/main.dart --web-port=8080 \
  --dart-define=HLS_BASE=http://localhost:8787
```

Define (`--dart-define=NAME=value`): `IVS_BASE` (where the Amazon IVS Player
files are served from, default `/ivs/1.56.2`).

`--wasm` builds with skwasm (renders on worker threads) and falls back to
dart2js/CanvasKit on browsers without WasmGC. The threads need cross-origin
isolation: `server/` sends `COOP: same-origin` and `COEP: credentialless` with
the static files; if you host elsewhere, send the same two headers. Every
framed page must answer `Cross-Origin-Resource-Policy: cross-origin` and send
its own `Cross-Origin-Embedder-Policy: credentialless`, or Chromium blocks the
frame (BetterChat does both whenever `FRAME_ANCESTORS` is set).
`server/` serves everything except the IVS SDK with `no-cache` and an ETag, so a
rebuild is picked up by a plain reload (`main.dart.wasm` keeps its name). Without the headers it
still runs, single-threaded.

## Hosting: SPA fallback

Path URLs (`/<channel>`) mean every unknown path must serve `index.html`.

nginx:

```
location / {
  root /var/www/viewmux;
  try_files $uri $uri/ /index.html;
}
```

Caddy:

```
viewmux.example {
  root * /var/www/viewmux
  try_files {path} /index.html
  file_server
}
```

## Player

The web player drives the Amazon IVS Player Web SDK (what kick.com itself uses) on a `<video>` element, with Flutter controls drawn over it (`lib/web/player/`).

- Run `tool/fetch_ivs.sh` before `flutter build web`. It downloads the SDK into `web/ivs/<version>/` (`IVS_VERSION` overrides the default 1.56.2).
- `--dart-define=IVS_BASE=/ivs/1.56.2` is where the page serves those files from; keep it in step with `IVS_VERSION`.
- Licence: the SDK is AWS Content under the AWS Customer Agreement, so it is fetched at build time and never committed (`/web/ivs/` is git-ignored).
- Fullscreen fullscreens the document and moves the player into a full-window route, because a platform view cannot be overlaid on another element.
- Tokens last about ten minutes: on a fatal player error the controller re-resolves the channel with backoff (1 s doubling to 30 s) and reloads; an offline channel shows "Stream ended" with Retry.
- A past broadcast (VOD) plays Kick's own unsigned master playlist straight from `stream.kick.com` (it answers `Access-Control-Allow-Origin: *`), so it does not go through `server/`. It gets a scrubber, no catch-up and no Go live; reaching the end shows Replay instead of reconnecting.
- An offline channel shows its page (header, About, past broadcasts, chat) with an offline card in place of the player; the card offers Watch live when the status poll sees the channel start.

## Chat

The chat column is BetterChat's own page, framed (`lib/web/chat/web_chat_panel.dart`):
`<server>/<channel>?embed=1`. The server is a viewer setting, the server icon in
the chat header (`lib/web/chat/chat_server.dart`): **Dev**
(`https://dev.betterchat.tech`, the default for now) or **Production**
(`https://betterchat.tech`). It is kept in localStorage. BetterChat's
`FRAME_ANCESTORS` must list this app's origin on whichever server is chosen
(`config/deploy*.yml` in the BetterChat repo), otherwise the browser refuses to
show the frame; only dev lists `http://localhost:*` today. The page runs its own feed relay, so
nothing in this repo serves chat. A past broadcast's page has no chat column.

## Accounts
Optional: playback and read-only chat never need one. The header's **Sign in**
offers two routes (details and env in `server/README.md`): **Kick OAuth**
(chat only; Kick's public API cannot list follows) or a pasted **session
token** (chat plus the home page's *Following* section). The secret lives in
the relay's memory behind an HttpOnly cookie; the browser calls it with
`credentials: include` (`lib/web/data/web_account_api.dart`). The chat input
under the BetterChat frame posts to `POST /chat/<slug>`; the frame itself is
untouched and stays read-only. Beside that input, a session-token sign-in gets the channel-points pill: rewards come straight from kick.com, the balance and redeeming go through `GET /points/<slug>` and `POST /points/<slug>/redeem` (an OAuth sign-in cannot reach points and sees no pill). Unverified against real Kick accounts so far:
the token paste flow, followed paging and OAuth round trip were only exercised
with fakes.

## KickTracker stats
The channel page's stats section reads KickTracker through the relay's
`/tracker/` route, which holds the key (`KICKTRACKER_KEY` in the server's
env, e.g. `/opt/viewmux/app.env`; see `server/README.md`). The browser setting
is the gear menu in the header (localStorage).

## Master-playlist server

Kick's HLS master playlist answers CORS only for kick.com-type origins, so the
browser cannot fetch it from our origin. `server/` serves it:
`GET <HLS_BASE>/hls/<slug>.m3u8` (see `server/README.md`). Only that few-KB file
passes through; variants and segments go browser to Kick. Playback needs it
running. For the standalone Chrome example above, start the relay separately:

```sh
cd server && PORT=8787 ALLOWED_ORIGINS=http://localhost:8080 dart run bin/relay.dart
```

In production the relay serves the web build and API on the same origin, so
leave `HLS_BASE` unset. If the relay runs on a separate origin, set
`--dart-define=HLS_BASE=<relay origin>` and allow the web app's origin in
`ALLOWED_ORIGINS`.

## Deploying
deploy-kit (vendored in `.kamal/`, preset `behind-caddy`) on BetterChat's server, the same shared kamal-proxy and Caddy. The root `Dockerfile` builds the Flutter web app and the relay into one image; CI's `image` job pushes it to ghcr.io tagged with the commit and attests it, and `kit deploy` only pulls it.

```
git switch dev  && .kamal/kit/bin/kit deploy -d dev         # viewmux-dev.anisabdellatif.me
git switch main && .kamal/kit/bin/kit deploy -d production  # viewmux.anisabdellatif.me
```
One-time setup:
- `.kamal/kit.local.env` (git-ignored): `BC_HOST`, `KAMAL_REGISTRY_PASSWORD`, SSH user/port if not `deploy`/22.
- On the server: nothing by hand. `.kamal/hooks.d/pre-deploy/10-app-env` creates `/opt/viewmux/app.env` / `/opt/viewmux-dev/app.env` on the first deploy, with a `SESSION_KEY` generated by `openssl` on the server (needs the deploy user to write `/opt`, or passwordless `sudo`). An existing file is never touched; add Kick OAuth settings to it by hand.
- Caddy site blocks for both hostnames: `reverse_proxy 127.0.0.1:8080` (the relay sets COOP/COEP itself; do not strip them). `.kamal/presets/behind-caddy/Caddyfile.host` has the block.
- BetterChat's `FRAME_ANCESTORS` (dev and production) must list both Viewmux origins, or the chat frame is refused.
- `TRUST_PROXY=2` in `config/deploy.yml`: Caddy plus kamal-proxy are two hops, so the visitor is second from the right in `X-Forwarded-For`. `1` would put every visitor in Caddy's rate-limit bucket.
