#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="MeetingTranscriber"
BUILD_DIR="$ROOT_DIR/.build"
PRODUCT_DIR="$BUILD_DIR/arm64-apple-macosx/debug"
APP_BUNDLE="$ROOT_DIR/$APP_NAME.app"

echo "==> Building Swift package"
swift build -c debug

echo "==> Creating app bundle"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# Copy executable
cp "$PRODUCT_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Info.plist
cp "$ROOT_DIR/AppBundle/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
  echo "==> Codesigning with identity: $CODESIGN_IDENTITY"
  codesign --force --sign "$CODESIGN_IDENTITY" --timestamp=none "$APP_BUNDLE"
else
  echo "==> Codesigning ad-hoc (set CODESIGN_IDENTITY to persist TCC permissions across rebuilds)"
  codesign --force --sign - --timestamp=none "$APP_BUNDLE"
fi

echo "Built: $APP_BUNDLE"


