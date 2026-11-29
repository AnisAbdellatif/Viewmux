# viewmux_relay

Browsers cannot open Kick's realtime chat feed: Kick only accepts
`Origin: https://kick.com` there. This relay holds that connection for them
(through the `kicksdk` package, which uses a native library over `dart:ffi`) and
hands the browser BetterChat's `FeedRelay` protocol over WebSocket: JSON text
frames `relay:connected`, `relay:subscribed`, `relay:unsubscribed`,
`relay:ping` / `relay:pong`, and `{event, channel, data}` per Kick event.

One Kick connection per `(chatroom, channel)` is shared by every browser on that
chat; it closes 30 s after the last browser leaves. Message contents are never
logged.

## Run

    dart pub get
    PORT=8787 dart run bin/relay.dart

Endpoints: `GET /feed?chatroom=<int>&channel=<int>` (WebSocket; `channel` is
optional), `GET /healthz`.

## Configuration (environment)

| Variable | Default | Meaning |
|---|---|---|
| `PORT` | `8787` | Listen port |
| `HOST` | `0.0.0.0` | Listen address |
| `ALLOWED_ORIGINS` | unset | Comma list of exact origins allowed to open `/feed`. Unset: only `http://localhost:*` and `http://127.0.0.1:*` (logged at startup). A request with no Origin is refused. |
| `MAX_CLIENTS_PER_IP` | `10` | WebSocket cap per client address (429 over) |
| `MAX_CLIENTS` | `2000` | Global WebSocket cap (503 over) |
| `STATIC_DIR` | unset | Directory of the built Flutter web app to serve |
| `TRUST_PROXY` | unset | `1`: take the client address from the last `X-Forwarded-For` hop |

Incoming frames over 4 KB, binary frames, and clients that keep sending
non-protocol frames are dropped.

## Browser side

Build the web app with the relay's address:

    flutter build web --dart-define=RELAY_URL=wss://chat.example.com/feed

## Single-host mode

Set `STATIC_DIR` to the `build/web` output. The same process serves the app and
`/feed`. Paths with no file extension that are not files fall back to
`index.html`, so `https://host/<slug>` works. `index.html`,
`flutter_bootstrap.js`, `flutter_service_worker.js` and `version.json` are
`no-cache`; everything else is `public, max-age=3600`.

## Behind Caddy (TLS, wss)

    chat.example.com {
        reverse_proxy 127.0.0.1:8787
    }

Run the relay with `TRUST_PROXY=1 ALLOWED_ORIGINS=https://chat.example.com`.
Caddy upgrades WebSockets automatically. For nginx set
`proxy_http_version 1.1; proxy_set_header Upgrade $http_upgrade;
proxy_set_header Connection "upgrade"; proxy_set_header X-Forwarded-For
$remote_addr;` and a long `proxy_read_timeout`. Only set `TRUST_PROXY=1` when
the relay is reachable solely through the proxy, or clients can spoof their
address.

## Docker

    docker build -t viewmux-relay server
    docker run -p 8787:8787 -e ALLOWED_ORIGINS=https://chat.example.com viewmux-relay

The image uses `dart build cli` (not `dart compile exe`, which cannot bundle
native assets). **It has not been built or run**: whether the bundle finds
`libkicksdk_ffi.so` at runtime is unverified.

## Tests

    dart test

Fakes only; nothing connects to Kick. On macOS with Dart 3.14, the build hook's
precompiled `libkicksdk_ffi.dylib` fails dartdev's install-name rewrite
(`larger updated load commands do not fit`), so `dart test` there needs, in
`pubspec.yaml`:

    hooks:
      user_defines:
        kicksdk:
          build_from_source: true

(requires Rust). Linux was not tried.

## Caveats

- Kick's realtime endpoints are unofficial and may change without notice.
- Kick's guest-token rate limits apply per server IP; many distinct chats from
  one relay can hit them. Sharing one connection per chat is the mitigation.
- kicksdk reconnects forever; after terminal refusals it waits minutes, during
  which clients only see `relay:unsubscribed`.
- Real Kick connectivity was not exercised here.
