## Chat

The web chat runs BetterChat's JS core (`assets/betterchat/*.js`) directly in the page: `WebChatSession` injects the four scripts as `<script>` elements once per page, checks `CORE_PROTOCOL_VERSION` against `chatProtocolVersion`, and creates a core session whose host is the browser's own `fetch`/`WebSocket`/`setTimeout`. Ops go through the same `reduceChatOps` and chat widgets as desktop (`WebKickChatController`, `WebKickChatPanel`).

Kick only accepts WebSocket connections with `Origin: https://kick.com`, so the core's feed is pointed at our relay server: `--dart-define=RELAY_URL=wss://host/feed` (default `ws://localhost:8787/feed`). The core appends `?chatroom=&channel=` itself and speaks the FeedRelay frames.

settings.js is evaluated with `fetch` shadowed so it takes the host-supplied-defaults path instead of fetching `/defaults.json`.

The web chat is read-only: no sign-in, no sending; the composer links to the channel on kick.com.
