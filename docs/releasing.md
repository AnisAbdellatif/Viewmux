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
creates a GitHub release with the archives attached.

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
- **Builds:** `flutter build --build-name` gets only `1.2.0`, because Windows splits
  it into numeric version-resource fields; the full version is in the archive names.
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
