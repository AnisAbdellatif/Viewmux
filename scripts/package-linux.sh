#!/usr/bin/env bash
# Usage: scripts/package-linux.sh <version> <bundle-dir> <out-dir>
# Builds the .deb and the AppImage from a `flutter build linux` bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

version=${1:?version}; bundle=$(realpath "${2:?bundle}"); out=$(realpath "${3:?out}")
app_id=io.github.anisabdellatif.Viewmux binary=viewmux name=viewmux
pk=linux/packaging
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

icons() { # icons <dest usr/share root>
  for d in "$pk"/icons/hicolor/*/; do
    s=$(basename "$d"); mkdir -p "$1/icons/hicolor/$s/apps"
    cp "$d/apps/$app_id.png" "$1/icons/hicolor/$s/apps/"
  done
}

# .deb: "~" sorts a pre-release before the stable (1.2.0~beta.1 < 1.2.0); "-" would sort after.
deb=$work/deb
mkdir -p "$deb/DEBIAN" "$deb/opt/$name" "$deb/usr/bin" "$deb/usr/share/applications" "$deb/usr/share/metainfo"
cp -R "$bundle/." "$deb/opt/$name/"
ln -s "/opt/$name/$binary" "$deb/usr/bin/$name"
sed "s|^Exec=.*|Exec=/opt/$name/$binary %U|" "$pk/$app_id.desktop" > "$deb/usr/share/applications/$app_id.desktop"
icons "$deb/usr/share"
cp "$pk/$app_id.metainfo.xml" "$deb/usr/share/metainfo/"
cat > "$deb/DEBIAN/control" <<CTL
Package: $name
Version: ${version/-/\~}
Architecture: amd64
Maintainer: Anis Abdellatif <noreply@users.noreply.github.com>
Depends: libgtk-3-0, libsecret-1-0
Recommends: yt-dlp
Section: video
Priority: optional
Description: Desktop YouTube and Kick player
 Paste a link, and it plays. YouTube needs yt-dlp at runtime.
CTL
dpkg-deb --root-owner-group --build "$deb" "$out/$name-$version-linux-amd64.deb"

# AppImage: the bundle finds its lib/ and data/ relative to the binary, so it stays intact in usr/bin.
dir=$work/AppDir
mkdir -p "$dir/usr/bin"
cp -R "$bundle/." "$dir/usr/bin/"
sed "s|^Exec=.*|Exec=$binary %U|" "$pk/$app_id.desktop" > "$dir/$app_id.desktop"
cp "$pk/icons/hicolor/256x256/apps/$app_id.png" "$dir/$app_id.png"
cp "$dir/$app_id.png" "$dir/.DirIcon"
# appimagetool looks for the .appdata.xml name and warns about missing upstream metadata otherwise.
mkdir -p "$dir/usr/share/metainfo" "$dir/usr/share/applications"
cp "$dir/$app_id.desktop" "$dir/usr/share/applications/"  # appstreamcli looks for the launchable here
cp "$pk/$app_id.metainfo.xml" "$dir/usr/share/metainfo/$app_id.appdata.xml"
# shellcheck disable=SC2016 # $0 and $@ must expand when AppRun runs, not now
printf '#!/bin/sh\nexec "$(dirname "$(readlink -f "$0")")/usr/bin/%s" "$@"\n' "$binary" > "$dir/AppRun"
chmod +x "$dir/AppRun"

# appimagetool only has a rolling "continuous" release, so pin the bytes.
tool=$work/appimagetool
curl -fsSL -o "$tool" https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage
echo "e8c1169c4af66c3184d7ee110713d4be04befe671fa358e2c1591ee840553b03  $tool" | sha256sum -c -
chmod +x "$tool"
# zsync channel: a beta build follows betas and stables, a stable follows stables only.
if [[ $version == *-* ]]; then channel=latest-all; else channel=latest; fi
# shortcut: --no-appstream skips appstreamcli because the private repo makes the required homepage 404; drop it once the repo is public.
(cd "$out" && ARCH=x86_64 "$tool" --appimage-extract-and-run --no-appstream "$dir" \
  -u "gh-releases-zsync|AnisAbdellatif|Viewmux|$channel|$name-*-linux-x86_64.AppImage.zsync" \
  "$name-$version-linux-x86_64.AppImage")
