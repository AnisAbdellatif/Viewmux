# Web build (Kick only)

The browser build is a separate entry point, `lib/web/main.dart`. `lib/main.dart`
is the desktop app and does not compile for the web (dart:io, dart:ffi, fvp).
Nothing under `lib/web/` may import, even transitively, `dart:io`, `dart:ffi`,
kicksdk, fjs, fvp, window_manager, flutter_secure_storage, `config/providers.dart`
or `data/services/*`.

The URL is the navigation: `/` is the home (featured live channels),
`/<channel>` is a channel.

Player, chat and relay sections are filled in by their own tasks.

## Build and run

```
flutter build web -t lib/web/main.dart --release
flutter run -d chrome -t lib/web/main.dart --dart-define=RELAY_URL=ws://localhost:8787/feed
```

Defines (`--dart-define=NAME=value`): `RELAY_URL` (chat relay WebSocket, default
`ws://localhost:8787/feed`), `IVS_BASE` (where the Amazon IVS Player files are
served from, default `/ivs/1.56.2`).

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

(to be written)

## Chat relay

(to be written)
