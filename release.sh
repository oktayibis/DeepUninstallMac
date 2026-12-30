#!/bin/bash
# Releases a version from this Mac: tests, builds, signs, notarizes, tags and uploads. Needs no GitHub Actions.
#   ./release.sh 0.2.0            leaves a draft on GitHub; the tag is made when you publish it
#   ./release.sh 0.2.0 --publish  publishes at once
# Notes come from docs/releases/<version>.md. Once: see docs/release.md for the certificate and the notary login.
set -euo pipefail
cd "$(dirname "$0")"
stop() { echo "✗ $1" >&2; exit 1; }

VERSION="${1:-}"
TAG="v$VERSION"
NOTES="docs/releases/$VERSION.md"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || stop "Usage: ./release.sh 0.2.0 [--publish]"
[[ -z "${2:-}" || "$2" == "--publish" ]] || stop "Unknown option $2"

# The notary login can't be read while the screen is locked, so keep the display on.
if [ -z "${KEPT_AWAKE:-}" ]; then KEPT_AWAKE=1 exec caffeinate -dis "$0" "$@"; fi

[ -f "$NOTES" ] || stop "Write $NOTES first"
[ "$(plutil -extract CFBundleShortVersionString raw Bundle/Info.plist)" = "$VERSION" ] || stop "Bundle/Info.plist has another version"
[ -n "$(plutil -extract AppManagementKey raw Bundle/Info.plist)" ] || stop "AppManagementKey is empty in Bundle/Info.plist"
[ "$(git branch --show-current)" = main ] || stop "Switch to main first"
[ -z "$(git status --porcelain)" ] || stop "There are uncommitted changes"
git fetch -q --tags origin
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || stop "main differs from GitHub"
[ -z "$(git tag -l "$TAG")" ] || stop "$TAG exists already"
if gh release view "$TAG" >/dev/null 2>&1; then stop "GitHub already has a release $TAG"; fi

export VERSION
export NOTARY_ARGS="${NOTARY_ARGS:---keychain-profile deepuninstall}"
SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
export SIGN_IDENTITY
[ -n "$SIGN_IDENTITY" ] || stop "No Developer ID Application certificate"
# shellcheck disable=SC2086
xcrun notarytool history $NOTARY_ARGS >/dev/null || stop "The notary login doesn't work"

swift test
./package.sh
(cd dist && shasum -a 256 DeepUninstall.dmg DeepUninstall.zip > checksums.txt)

DRAFT=(--draft)
if [ "${2:-}" = "--publish" ]; then DRAFT=(); fi
gh release create "$TAG" dist/DeepUninstall.dmg dist/DeepUninstall.zip dist/checksums.txt \
  ${DRAFT[@]+"${DRAFT[@]}"} --target "$(git rev-parse HEAD)" --title "DeepUninstall $TAG" --notes-file "$NOTES"
