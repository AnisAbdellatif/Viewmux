#!/usr/bin/env bash
# Usage: scripts/set-version.sh <semver>   e.g. 1.2.0 or 1.2.0-beta.1
set -euo pipefail
cd "$(dirname "$0")/.."

version=${1:-}
semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$'
if ! [[ $version =~ $semver ]]; then
  echo "usage: $0 <semver>  (got '${version}')" >&2
  exit 2
fi

grep -q '^## Unreleased$' CHANGELOG.md || {
  echo "CHANGELOG.md has no '## Unreleased' heading to rename" >&2
  exit 1
}

# Keep Flutter's build number (+N); only the semver part changes.
build=$(sed -nE 's/^version:[^+]*(\+.*)$/\1/p' pubspec.yaml)
sed -i.bak -E "s/^version:.*/version: ${version}${build}/" pubspec.yaml
sed -i.bak "s/^## Unreleased\$/## ${version}/" CHANGELOG.md
rm -f pubspec.yaml.bak CHANGELOG.md.bak

# pubspec.lock does not embed the app's own version, so it needs no edit.
scripts/check-version.sh "$version" >/dev/null
echo "version set to $version"
