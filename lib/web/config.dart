/// Build-time settings for the web build (`--dart-define=NAME=value`).
library;

/// Where the Amazon IVS Player files are served from (fetched by
/// tool/fetch_ivs.sh into `web/ivs/<version>/`, never committed).
const ivsBase = String.fromEnvironment('IVS_BASE', defaultValue: '/ivs/1.56.2');

/// Relay origin. Defaults to same origin because the relay hosts the web build.
const hlsBase = String.fromEnvironment('HLS_BASE');

/// Path to the kicksdk WebAssembly files (fetched by tool/fetch_kicksdk.sh
/// into `web/kicksdk/`, never committed).
const kicksdkBase = String.fromEnvironment(
  'KICKSDK_BASE',
  defaultValue: 'kicksdk',
);
