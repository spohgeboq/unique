#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Refract.app"
STAGING="$BUILD_DIR/dmg-staging"
DMG_PATH="$BUILD_DIR/Refract.dmg"

if [[ "${1:-}" == "--skip-build" ]]; then
  shift
else
  "$ROOT_DIR/scripts/build-app.sh" "$@"
fi

echo "==> Packaging $DMG_PATH..."
rm -rf "$STAGING" "$DMG_PATH"
mkdir -p "$STAGING"
cp -R "$APP_BUNDLE" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

hdiutil create \
  -volname "Refract" \
  -srcfolder "$STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$STAGING"
echo "✓ Packaged $DMG_PATH"
