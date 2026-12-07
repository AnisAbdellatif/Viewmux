# Releasing

`main` is stable. `dev` is the integration branch: feature branches merge into
`dev`, and `dev` merges into `main` for a release. CI runs on pushes and pull
requests to both.

A release is a tag `v<semver>`. A version with a pre-release part
(`1.2.0-beta.1`) is a beta; anything else is stable. The tag's commit must be an
ancestor of `main` (stable) or `dev` (beta), and the tag must match `version:` in
`pubspec.yaml` (the `+N` build number is ignored).

The `plan` job of `.github/workflows/release.yml` checks all of that first and
outputs `prerelease`. Then it builds Linux, Windows and macOS (a platform whose
runner directory is missing on the branch is skipped) and, for a pushed tag only,
creates a GitHub release with the files attached, plus `SHA256SUMS` and build
attestations. A file already on the release is never replaced; a differing one
fails the run (`scripts/upload-release-assets.sh`).

## What ships
| OS | Files | Built by |
| --- | --- | --- |
| Windows | `-windows-x64-setup.exe` (per-user Inno Setup, no UAC), `-windows-x64.zip` | `packaging/windows/installer.iss` |
| Linux | `-linux-x64.tar.gz`, `-linux-x86_64.AppImage` (+ `.zsync`), `-linux-amd64.deb` | `scripts/package-linux.sh` |
| macOS | `-macos-universal.dmg`, `-macos.zip` | `scripts/package-macos.sh` |

Build attestations are skipped while the repository is private (GitHub refuses them).

## macOS signing secrets
Repository secrets, kept in Proton Pass (vault Personal: "Developer ID Application
certificate (.p12, CI signing)" and "App Store Connect API key (NetWarden CI)", shared
with NetWarden): `MACOS_CERT_P12` (base64 .p12), `MACOS_CERT_PASSWORD`, `ASC_KEY_P8`,
`ASC_KEY_ID`, `ASC_ISSUER_ID`. Never print them; pipe from `pass-cli item view ... --output json`
into `gh secret set`. The certificate expires 2027-12-28: renew it in the Apple developer
portal and replace the Proton Pass item and `MACOS_CERT_*`. Notarization output (and the
rejection log) is in the macOS build job. Local run: `NOTARY_PROFILE=<profile from
xcrun notarytool store-credentials> scripts/sign-macos.sh app <Viewmux.app>`.

macOS is signed with the Developer ID Application certificate (team `N93HJMG7W4`),
with the hardened runtime, notarized by Apple and stapled, so Gatekeeper opens it
without a prompt (`scripts/sign-macos.sh`: the app is signed inside out, notarized and
stapled before it goes into the dmg and zip, then the dmg gets the same). A tag run fails
if the signing secrets are missing; a dry run without them builds an unsigned app and
warns. Windows is not signed and shows SmartScreen; Linux has no OS-level signing (use
`SHA256SUMS`). `AppId` in `installer.iss` is a GUID that must
never change. The `.deb` version uses `~` for betas (`1.2.0~beta.1`) so a stable
replaces it. Linux builds on `ubuntu-latest`, so the glibc floor is that image's.

## Stable

Merge `dev` into `main`, then follow the steps below with a plain version
(`scripts/set-version.sh 1.2.0`) on `main`.

## Betas

1. Put a `## Unreleased` heading in `CHANGELOG.md` if it is not there.
2. `scripts/set-version.sh 1.2.0-beta.1` (validates, rewrites `pubspec.yaml`,
   renames `## Unreleased`, runs `scripts/check-version.sh`).
3. Commit `pubspec.yaml` and `CHANGELOG.md` (and `pubspec.lock` if it changed).
4. Push `dev`; wait for green CI.
5. Dry run: `gh workflow run release.yml --ref dev`, wait for green.
6. Tag that exact commit and push the tag: `git tag v1.2.0-beta.1 && git push origin v1.2.0-beta.1`.

What each destination does with a beta:

- **GitHub release:** created with `--prerelease`, so it is not the "latest" release.
- **Installers/packages:** the Windows file version is `X.Y.Z.<beta number>` (99 for a
  stable), the `.deb` uses `~`, and the AppImage's update channel is `latest-all`
  for a beta, `latest` for a stable.
- **Name:** beta builds show "Viewmux (Beta)" (window title, installer, menu bar,
  desktop entry), set by `scripts/brand-beta.sh` before the build. File, bundle and
  app ids are unchanged.
- **Homebrew:** the `tap` job writes `Casks/viewmux@beta.rb` in
  `AnisAbdellatif/homebrew-tap` (secret `TAP_TOKEN`); `brew install --cask AnisAbdellatif/tap/viewmux@beta`.
  Stables do not touch the tap yet.
- **Builds:** `flutter build --build-name` gets only `1.2.0`, because Windows splits
  it into numeric version-resource fields; the full version is in the archive names.
- **KickTracker key:** desktop builds get `--dart-define=KICKTRACKER_KEY` from the repository secret
  `KICKTRACKER_KEY` (Settings → Secrets and variables → Actions). Without it the build still succeeds
  and the stats section says KickTracker is not configured. Forks and PRs from forks never see it.
- **pub.dev, npm, PyPI, crates.io, hex:** not used. `publish_to: none` is set, and
  nothing here publishes. If that ever changes: pre-release semver is native on
  pub.dev (tag pattern `v{{version}}` matches `v1.2.0-beta.1`, and it accepts
  automated publishes from tag pushes only, not `workflow_dispatch`); npm needs
  `--tag beta` on every `publish`, dry runs included; PyPI normalizes to `1.2.0b1`,
  so compare normalized forms.

## When a tag fails

A release runs the tag's own workflow, so a failed tag cannot be fixed in place.
Never move or replace a published version. Fix forward with the next beta
(`-beta.2`). If nothing was published anywhere, the tag and its GitHub release may
be deleted. Log the failure in `docs/preflight.md`.
