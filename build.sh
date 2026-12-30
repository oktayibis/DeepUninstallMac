#!/bin/bash
# Builds DeepUninstall.app into ./dist
#   ./build.sh            release build
#   ./build.sh --open     build and launch
# Environment:
#   VERSION         version number, e.g. 0.1.0 (default: the one in Info.plist)
#   SIGN_IDENTITY   "Developer ID Application: …" (default: ad-hoc, for local use only)
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="DeepUninstall"
APP="dist/$APP_NAME.app"
IDENTITY="${SIGN_IDENTITY:--}"

echo "▸ Compiling (release)…"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
strip -x "$APP/Contents/MacOS/$APP_NAME"
cp Bundle/Info.plist "$APP/Contents/Info.plist"
cp Bundle/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Bundle/Localization/*.lproj "$APP/Contents/Resources/"
if [ -n "${VERSION:-}" ]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "${BUILD_NUMBER:-$(git rev-list --count HEAD)}" "$APP/Contents/Info.plist"
fi

if [ "$IDENTITY" = "-" ]; then
  echo "▸ Signing (ad-hoc, for this Mac only)"
  codesign --force --options runtime --sign - "$APP"
else
  echo "▸ Signing as $IDENTITY"
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

echo "✓ Built $APP"
if [[ "${1:-}" == "--open" ]]; then open "$APP"; fi
