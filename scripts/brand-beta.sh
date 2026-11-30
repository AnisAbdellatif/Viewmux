#!/usr/bin/env bash
# Usage: scripts/brand-beta.sh
# Adds "(Beta)" to the user-visible app name in the working tree, before a beta build.
# The binary, bundle and app ids stay as they are so updates and data carry over.
set -euo pipefail
cd "$(dirname "$0")/.."

name='Viewmux (Beta)'
sub() { sed -i.bak "$1" "$2" && rm -f "$2.bak"; }

sub "s/\"Viewmux\"/\"$name\"/" windows/runner/Runner.rc
sub "s/L\"Viewmux\"/L\"$name\"/" windows/runner/main.cpp
sub "s/\"Viewmux\"/\"$name\"/" linux/runner/my_application.cc
sub "s/^Name=Viewmux\$/Name=$name/" linux/packaging/io.github.anisabdellatif.Viewmux.desktop
sub "s/#define AppName \"Viewmux\"/#define AppName \"$name\"/" packaging/windows/installer.iss
sub "s/'Viewmux'/'$name'/" lib/main.dart

# CFBundleName is what the menu bar and Dock show; PRODUCT_NAME must stay (file names).
if [ -x /usr/libexec/PlistBuddy ]; then
  plist=macos/Runner/Info.plist
  /usr/libexec/PlistBuddy -c "Set :CFBundleName $name" "$plist"
  /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string $name" "$plist"
fi
git diff --stat
