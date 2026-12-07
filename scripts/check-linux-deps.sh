#!/usr/bin/env bash
# Linux build headers: CI's `flutter test` builds native assets, so ci.yml must install
# what release.yml installs, and every pkg-config module a dependency asks for must map
# to an apt package we install. Run after `flutter pub get`.
set -euo pipefail
cd "$(dirname "$0")/.."

apt_of() { grep -h 'apt-get install' "$1" | sed -E 's/.*install -y //' | tr ' ' '\n' | sort -u; }
missing=$(comm -13 <(apt_of .github/workflows/ci.yml) <(apt_of .github/workflows/release.yml) | grep -v '^ninja-build$' || true)
if [ -n "$missing" ]; then
  echo "ci.yml does not install what release.yml does: $missing" >&2
  exit 1
fi

echo "pkg-config modules asked for by dependencies:"
unknown=''
while read -r m; do
  [ -z "$m" ] && continue
  echo "  $m"
  case "$m" in
    gtk+-3.0|gio-2.0|glib-2.0) pkg=libgtk-3-dev ;;
    x11) pkg=libx11-dev ;;
    xi) pkg=libxi-dev ;;
    libsecret-1) pkg=libsecret-1-dev ;;
    jsoncpp) pkg=libjsoncpp-dev ;;
    *) unknown="$unknown $m"; continue ;;
  esac
  grep -qx "$pkg" < <(apt_of .github/workflows/ci.yml) || unknown="$unknown $m($pkg)"
done < <(python3 -I scripts/linux_pkgconfig_modules.py)
if [ -n "$unknown" ]; then
  echo "no apt package installed in ci.yml for:$unknown" >&2
  echo "add it to ci.yml and release.yml, and to the case in this script" >&2
  exit 1
fi
