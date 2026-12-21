#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_NAME="Refract"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
BUNDLE_FFMPEG_DIR=""
UNIVERSAL=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --universal)
      UNIVERSAL=1
      shift
      ;;
    --bundle-ffmpeg)
      BUNDLE_FFMPEG_DIR="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

# Auto-select macOS 26 SDK if running CLT-only on macOS 27 beta where SwiftUIMacros plugin is absent
if [[ -z "${SDKROOT:-}" && ! -d "/Applications/Xcode.app" ]]; then
  if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
  fi
fi

echo "==> Generating Liquid Glass app icons..."
mkdir -p "$BUILD_DIR"
(cd "$ROOT_DIR" && swift scripts/generate-icons.swift)
iconutil -c icns "$BUILD_DIR/Refract.iconset" -o "$BUILD_DIR/Refract.icns"

echo "==> Building $APP_NAME & refract-helper (Release)..."
if [[ "$UNIVERSAL" -eq 1 ]]; then
  (cd "$ROOT_DIR" && swift build -c release --arch arm64 --arch x86_64 --product Refract)
  (cd "$ROOT_DIR" && swift build -c release --arch arm64 --arch x86_64 --product refract-helper)
  BIN_PATH="$ROOT_DIR/.build/apple/Products/Release/Refract"
  HELPER_BIN_PATH="$ROOT_DIR/.build/apple/Products/Release/refract-helper"
else
  (cd "$ROOT_DIR" && swift build -c release --product Refract)
  (cd "$ROOT_DIR" && swift build -c release --product refract-helper)
  BIN_DIR="$(cd "$ROOT_DIR" && swift build -c release --show-bin-path)"
  BIN_PATH="$BIN_DIR/Refract"
  HELPER_BIN_PATH="$BIN_DIR/refract-helper"
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$HELPER_BIN_PATH" "$APP_BUNDLE/Contents/MacOS/refract-helper"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/refract-helper"
cp "$BUILD_DIR/Refract.icns" "$APP_BUNDLE/Contents/Resources/Refract.icns"

if [[ -n "$BUNDLE_FFMPEG_DIR" ]]; then
  echo "==> Bundling FFmpeg binaries from $BUNDLE_FFMPEG_DIR..."
  mkdir -p "$APP_BUNDLE/Contents/Resources/bin"
  cp "$BUNDLE_FFMPEG_DIR/ffmpeg" "$APP_BUNDLE/Contents/Resources/bin/ffmpeg"
  cp "$BUNDLE_FFMPEG_DIR/ffprobe" "$APP_BUNDLE/Contents/Resources/bin/ffprobe"
  chmod +x "$APP_BUNDLE/Contents/Resources/bin/ffmpeg" "$APP_BUNDLE/Contents/Resources/bin/ffprobe"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Refract</string>
    <key>CFBundleExecutable</key>
    <string>Refract</string>
    <key>CFBundleIconFile</key>
    <string>Refract</string>
    <key>CFBundleIdentifier</key>
    <string>dev.refract.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Refract</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.video</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>dev.refract.app.url</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>refract</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

echo "==> Ad-hoc code signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "✓ Built $APP_BUNDLE"
