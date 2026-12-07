#!/usr/bin/env bash
# Usage: scripts/sign-macos.sh app <viewmux.app>   sign with Developer ID, notarize, staple
#        scripts/sign-macos.sh dmg <file.dmg>      same for the disk image
# Needs the "Developer ID Application" certificate in the keychain and an App Store Connect API
# key for notarytool: ASC_KEY_PATH (.p8), ASC_KEY_ID, ASC_ISSUER_ID. Locally, NOTARY_PROFILE
# (a `xcrun notarytool store-credentials` profile) replaces the three. See docs/releasing.md.
set -euo pipefail

kind=${1:?app|dmg}; target=${2:?path}
identity=${IDENTITY:-Developer ID Application}
here=$(cd "$(dirname "$0")/.." && pwd)

notary=(--keychain-profile "${NOTARY_PROFILE:-viewmux}")
if [ -n "${ASC_KEY_PATH:-}" ]; then
  notary=(--key "$ASC_KEY_PATH" --key-id "${ASC_KEY_ID:?}" --issuer "${ASC_ISSUER_ID:?}")
fi

# Hardened runtime and a secure timestamp are what notarization requires of every binary.
sign() { codesign --force --timestamp --options runtime --sign "$identity" "$@"; }

notarize() {
  local out; out=$(xcrun notarytool submit "$1" "${notary[@]}" --wait --output-format json)
  echo "$out"
  [ "$(echo "$out" | plutil -extract status raw -o - -)" = Accepted ] || {
    xcrun notarytool log "$(echo "$out" | plutil -extract id raw -o - -)" "${notary[@]}" || true
    echo "notarization was not accepted" >&2; exit 1
  }
}

case "$kind" in
  app)
    # Inside out: -depth lists a bundle's contents before the bundle, so every nested binary is
    # signed before the framework or app that seals it. --deep is not used: it signs in no
    # reliable order and applies one set of options to everything.
    find "$target/Contents" -depth \( -type d \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' \) -o -type f \) -print0 |
      while IFS= read -r -d '' f; do
        if [ -d "$f" ] || grep -q 'Mach-O' < <(file -b "$f"); then sign "$f"; fi
      done
    sign --entitlements "$here/macos/Runner/Release.entitlements" "$target"
    codesign --verify --deep --strict --verbose=2 "$target"
    zip=$(mktemp -d)/app.zip
    ditto -c -k --keepParent "$target" "$zip"
    notarize "$zip"
    xcrun stapler staple "$target"
    xcrun stapler validate "$target"
    spctl -a -vv "$target"
    ;;
  dmg)
    sign "$target"
    notarize "$target"
    xcrun stapler staple "$target"
    xcrun stapler validate "$target"
    spctl -a -t open --context context:primary-signature -vv "$target"
    ;;
  *) echo "app|dmg" >&2; exit 2 ;;
esac
