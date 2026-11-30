/// Build-time settings for the web build (`--dart-define=NAME=value`).
library;

/// Where the Amazon IVS Player files are served from (fetched by
/// tool/fetch_ivs.sh into `web/ivs/<version>/`, never committed).
const ivsBase = String.fromEnvironment('IVS_BASE', defaultValue: '/ivs/1.56.2');

/// Origin of server/, which serves Kick's master playlist with CORS. Empty
/// means same origin (server/ also hosts the build in production).
const hlsBase = String.fromEnvironment(
  'HLS_BASE',
  defaultValue: 'http://localhost:8787',
);
