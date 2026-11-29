#!/usr/bin/env sh
# Installs Viewmux's desktop entry and icons for the current user.
#
# Flutter's Linux build produces a relocatable bundle rather than something
# installed into the system, so the desktop entry has to point at wherever
# that bundle actually lives. Pass its path, or let this default to the
# release bundle in the build directory.
#
#   sh linux/packaging/install.sh [path/to/bundle]
#
# Undo with uninstall.sh. Nothing here needs root: everything goes under
# ~/.local/share, which every desktop environment reads.
set -eu

app_id='io.github.anisabdellatif.Viewmux'
binary='viewmux'

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
project=$(CDPATH='' cd -- "$here/../.." && pwd)
bundle=${1:-"$project/build/linux/x64/release/bundle"}

if [ ! -d "$bundle" ]; then
  echo "No bundle at $bundle" >&2
  echo "Build one first:  flutter build linux --release" >&2
  exit 1
fi
bundle=$(CDPATH='' cd -- "$bundle" && pwd)

if [ ! -x "$bundle/$binary" ]; then
  echo "No executable at $bundle/$binary" >&2
  exit 1
fi

data_home=${XDG_DATA_HOME:-$HOME/.local/share}
icon_root="$data_home/icons/hicolor"
apps_dir="$data_home/applications"

mkdir -p "$apps_dir"
for dir in "$here/icons/hicolor"/*/; do
  size=$(basename "$dir")
  mkdir -p "$icon_root/$size/apps"
  cp "$dir/apps/$app_id.png" "$icon_root/$size/apps/$app_id.png"
done
echo "Icons installed under $icon_root"

# Exec gets the absolute path to the built binary; everything else is copied
# through as written.
sed "s|^Exec=.*|Exec=\"$bundle/$binary\" %U|" \
  "$here/$app_id.desktop" > "$apps_dir/$app_id.desktop"
chmod 644 "$apps_dir/$app_id.desktop"
echo "Desktop entry installed at $apps_dir/$app_id.desktop"

# Both are conveniences; a desktop that lacks them picks the files up anyway,
# just not always immediately.
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t "$icon_root" >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$apps_dir" >/dev/null 2>&1 || true
fi

echo "Done. Viewmux should appear in your launcher."
