## Player

The web player drives the Amazon IVS Player Web SDK (what kick.com itself uses) on a `<video>` element, with Flutter controls drawn over it (`lib/web/player/`).

- Run `tool/fetch_ivs.sh` before `flutter build web`. It downloads the SDK into `web/ivs/<version>/` (`IVS_VERSION` overrides the default 1.56.2).
- `--dart-define=IVS_BASE=/ivs/1.56.2` is where the page serves those files from; keep it in step with `IVS_VERSION`.
- Licence: the SDK is AWS Content under the AWS Customer Agreement, so it is fetched at build time and never committed (`/web/ivs/` is git-ignored).
- Fullscreen fullscreens the document and moves the player into a full-window route, because a platform view cannot be overlaid on another element.
- Tokens last about ten minutes: on a fatal player error the controller re-resolves the channel with backoff (1 s doubling to 30 s) and reloads; an offline channel shows "Stream ended" with Retry.
