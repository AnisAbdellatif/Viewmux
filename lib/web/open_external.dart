import 'package:web/web.dart' as web;

/// Opens [url] in a new tab. `noopener` so a streamer's link cannot reach back
/// into this page through `window.opener`.
void openExternal(Uri url) => web.window.open('$url', '_blank', 'noopener');
