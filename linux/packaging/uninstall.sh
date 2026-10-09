#!/usr/bin/env sh
# Removes what install.sh added. Leaves the build bundle alone.
set -eu

app_id='io.github.anisabdellatif.Viewmux'
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
icon_root="$data_home/icons/hicolor"
apps_dir="$data_home/applications"

rm -f "$apps_dir/$app_id.desktop"
find "$icon_root" -name "$app_id.png" -delete 2>/dev/null || true

if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t "$icon_root" >/dev/null 2>&1 || true
fi
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$apps_dir" >/dev/null 2>&1 || true
fi

echo "Removed Viewmux's desktop entry and icons."
