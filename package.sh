#!/bin/bash
# Builds, signs, notarizes and packages DeepUninstall into ./dist (.dmg and .zip)
# Environment (see also build.sh):
#   SIGN_IDENTITY   "Developer ID Application: …"
#   NOTARY_ARGS     login for notarytool, e.g. "--keychain-profile deepuninstall"
# Without these the result is unsigned and macOS blocks it on other Macs.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="DeepUninstall"
APP="dist/$APP_NAME.app"
DMG="dist/$APP_NAME.dmg"
ZIP="dist/$APP_NAME.zip"
STAGING="dist/dmg_staging"

if [ -n "${NOTARY_ARGS:-}" ] && [ -z "${SIGN_IDENTITY:-}" ]; then
  echo "NOTARY_ARGS needs SIGN_IDENTITY" >&2; exit 1
fi

notarize() {
  echo "▸ Notarizing $1 (takes a few minutes)…"
  # shellcheck disable=SC2086
  xcrun notarytool submit "$1" $NOTARY_ARGS --wait --timeout 30m
}

./build.sh
rm -rf "$STAGING" "$DMG" "$ZIP"

if [ -n "${NOTARY_ARGS:-}" ]; then
  ditto -c -k --keepParent "$APP" "$ZIP"
  notarize "$ZIP"
  xcrun stapler staple "$APP"
  rm "$ZIP"
fi

echo "▸ Creating $ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "▸ Creating $DMG"
mkdir -p "$STAGING"
ditto "$APP" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"
hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG"
rm -rf "$STAGING"

if [ -n "${SIGN_IDENTITY:-}" ]; then codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"; fi
if [ -n "${NOTARY_ARGS:-}" ]; then
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  spctl --assess --type execute --verbose=2 "$APP"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi

ls -lh "$DMG" "$ZIP"
