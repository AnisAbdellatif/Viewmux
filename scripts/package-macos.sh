#!/usr/bin/env bash
# Usage: scripts/package-macos.sh <version> <app-bundle> <out-dir>
# Builds the .dmg (drag to Applications) and a .zip of the .app.
set -euo pipefail

version=${1:?version}; app=${2:?app}; out=${3:?out}
stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -volname BetterYT -srcfolder "$stage" -ov -format UDZO -fs HFS+ "$out/viewmux-$version-macos-universal.dmg"
ditto -c -k --sequesterRsrc --keepParent "$app" "$out/viewmux-$version-macos.zip"
