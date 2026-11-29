/// Build-time settings for the web build (`--dart-define=NAME=value`).
library;

/// Where BetterChat is served. Its `FRAME_ANCESTORS` must list this app's
/// origin, or the browser refuses to show the framed chat.
const betterChatUrl = String.fromEnvironment(
  'BETTERCHAT_URL',
  defaultValue: 'https://betterchat.tech',
);

/// Where the Amazon IVS Player files are served from (fetched by
/// tool/fetch_ivs.sh into `web/ivs/<version>/`, never committed).
const ivsBase = String.fromEnvironment('IVS_BASE', defaultValue: '/ivs/1.56.2');
