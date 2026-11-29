#!/usr/bin/env bash
# Fails unless every manifest carries the same version. With an argument
# (a tag such as v1.2.0-beta.1, or a bare version) it must also equal that.
# Prints the version on success.
set -euo pipefail
cd "$(dirname "$0")/.."

# The build number after '+' is Flutter's own counter, not part of the semver.
pubspec=$(sed -nE 's/^version:[[:space:]]*([^+[:space:]]+).*/\1/p' pubspec.yaml)

# One manifest today; add the others here (and to set-version.sh) if more appear.
versions=("pubspec.yaml=$pubspec")

for entry in "${versions[@]}"; do
  if [ "${entry#*=}" != "$pubspec" ]; then
    echo "manifests disagree: ${versions[*]}" >&2
    exit 1
  fi
done

if [ $# -ge 1 ]; then
  want=${1#v}
  if [ "$pubspec" != "$want" ]; then
    echo "version mismatch: wanted $want, manifests say $pubspec" >&2
    exit 1
  fi
fi
echo "$pubspec"
