# Pre-flight checklist

Run the items for what you touched before every push. They are the commands
`.github/workflows/ci.yml` runs, with the same flags. If CI changes, change this
file in the same commit.

## Always

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test server tool
flutter analyze
flutter test
scripts/check-version.sh           # manifests agree
scripts/check-linux-deps.sh        # CI installs the Linux headers the dependencies need
```

`check-linux-deps.sh` lists the pkg-config modules the locked packages ask for (plugin CMake
files) and fails when ci.yml lacks the apt package, or installs less than release.yml. It
cannot see modules a native-assets hook names in Dart (cnativeapi's `x11`/`xi`), so after a
dependency bump that adds native code, also read the Linux CI run before tagging.

Fix a format failure with `dart format lib test server tool`. Don't run `dart format .`:
it also walks `build/` and prints package-resolution warnings.

## Scripts and workflows

Anything under `scripts/`, `linux/packaging/`, `packaging/`, any `*.sh`, or `.github/`:

```sh
for f in $(git ls-files '*.sh'); do bash -n "$f"; done
shellcheck $(git ls-files '*.sh')   # CI fails on info-level findings too
actionlint
```

If you use `sed`/`perl` with a `$` inside single quotes, add
`# shellcheck disable=SC2016` with a one-line reason.

## Image changed

Touched `Dockerfile`, `.dockerignore`, `server/`, `lib/web/`, `tool/fetch_ivs.sh` or `config/deploy*.yml`:

```sh
docker build -t viewmux-web .
```

The `image` job in `ci.yml` runs the same build and `kit deploy` pulls its result.

## Release path changed

Touched `release.yml`, `scripts/set-version.sh`, `scripts/check-version.sh`, or
the version in `pubspec.yaml`: dry-run on your branch (the branch must be on
GitHub). Set a pre-release version first if a beta is coming.

```sh
gh workflow run release.yml --ref <branch>
gh run watch
```

The dry run plans and builds; it publishes nothing. `workflow_dispatch` only works
once `release.yml` exists on `main` (the default branch); before that, `gh` gets a 404.

## Packaging changed
`packaging/windows/installer.iss`, `scripts/package-*.sh`, or the macOS entitlements
cannot be built on every dev machine: the release dry run is the check (Inno Setup,
dpkg-deb, appimagetool and hdiutil all run there). Read its log for the three
installers, not just the green tick.

## Before tagging

- CI on the exact commit to be tagged is green.
- The release dry run passed on that same commit.
- `docs/releasing.md` has the rest.

## Missing toolchain

If a check cannot run locally (no Linux/Windows toolchain, no `actionlint`), say
so in the commit or PR message and watch that CI job. For the shell checks the
fallback is `bash -n` alone; CI's `scripts` job covers the rest.

## Failure log

Every red CI or release run gets a row. If no item above would have caught it,
add one.

| Date | Run | Failed | Missed check / fix |
|------|-----|--------|--------------------|
| 2026-11-29 | (local, pre-push) | `shellcheck` SC1007 on `CDPATH= cd` in `linux/packaging/*.sh`; `tool/*.sh` glob matched nothing | Item added: shellcheck over `git ls-files '*.sh'`. Fixed `CDPATH=''`. |
| 2026-11-30 | 46400747253 | `flutter analyze`: `uri_does_not_exist` in `server/bin/relay.dart`; shellcheck SC2155 in `tool/dev_web.sh` | Local analyze passed only because `server/` had a pub get; `server/**` now excluded in `analysis_options.yaml`. Run `scripts/preflight` checks on a fresh clone state: never trust a local analyze when a nested package exists. Fixed SC2155. |
| 2026-11-30 | 46403359972 | Release dry run, Windows installer: Inno `No files found matching ...packaging\windows\build\...` | `SourceDir`/`OutputDir` are resolved against the .iss folder, not the cwd; the installer step had never run before. Now absolute (`$PWD`). Packaging item above already says to read the dry-run log. |
| 2026-11-30 | 46408108474 | Release `publish`: `actions/attest` "Feature not available for user-owned private repositories" (tag run; a dry run never reaches it) | Step now gated on `!github.event.repository.private`. Also added AppStream metainfo after the AppImage warning. |
| 2026-11-30 | 46410573210 | Release dry run, Linux: appstreamcli `url-not-reachable` (private repo) and `desktop-file-not-found` | Dropped the homepage url until the repo is public; desktop file also in `AppDir/usr/share/applications`. AppStream is only validated inside the packaging step, so the dry run is the check. |
| 2026-11-30 | 46414985768 | Release dry run, Linux: appstreamcli `url-homepage-missing` after dropping the url | A private repo cannot satisfy appstreamcli (homepage required, 404 fails). AppImage now built with `--no-appstream` until the repo is public. |
| 2026-11-30 | 46419185206 | Release `tap` job: `fatal: Authentication failed for .../homebrew-tap.git` | Secret `TAP_TOKEN` is missing, expired or lacks write access to `AnisAbdellatif/homebrew-tap`. Needs a fine-grained PAT with Contents: read/write on that repo; re-run the failed job. No local check can catch it. |
| 2026-12-02 | 46783555136 | CI `flutter test`: `pkg-config gtk+-3.0 x11 xi` not found (cnativeapi native assets, pulled in by the window_manager 0.7 bump) | A macOS machine cannot see missing Linux headers. `ci.yml` now installs `libgtk-3-dev libx11-dev libxi-dev`, as `release.yml` does. After a dependency bump that adds native code, check the CI run before tagging. |
