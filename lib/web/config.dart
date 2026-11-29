/// Build-time settings for the web build (`--dart-define=NAME=value`).
library;

/// The chat relay (server/): a WebSocket that speaks BetterChat's FeedRelay
/// frames. A browser cannot reach Kick's realtime feed itself because Kick
/// only accepts `Origin: https://kick.com`, so a server does it.
const relayUrl = String.fromEnvironment(
  'RELAY_URL',
  defaultValue: 'ws://localhost:8787/feed',
);

/// Where the Amazon IVS Player files are served from (fetched by
/// tool/fetch_ivs.sh into `web/ivs/<version>/`, never committed).
const ivsBase = String.fromEnvironment('IVS_BASE', defaultValue: '/ivs/1.56.2');
