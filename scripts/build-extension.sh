#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_DIR="$ROOT_DIR/ChromeExtension"
BUILD_DIR="$ROOT_DIR/build"
ZIP_PATH="$BUILD_DIR/Refract-Chrome-Extension.zip"

mkdir -p "$BUILD_DIR"
(cd "$EXT_DIR" && npm install && npm run typecheck && npm run build)

rm -f "$ZIP_PATH"
(cd "$EXT_DIR/dist" && zip -qr "$ZIP_PATH" .)
echo "✓ Built $EXT_DIR/dist and $ZIP_PATH"
