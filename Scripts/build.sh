#!/bin/bash
set -euo pipefail

APP_NAME="Tokfuel"
BUNDLE_NAME="Tokfuel"
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="/Applications/${APP_NAME}.app"
source "$PROJECT_DIR/Scripts/package-app.sh"
source "$PROJECT_DIR/Scripts/xcode.sh"

# 既定は配布と同じ release 構成。--debug は開発者向けのデバッグセクション
# （設定の一番下）を含む debug 構成を入れる。配布物には使わない。
CONFIG="release"
if [[ "${1:-}" == "--debug" ]]; then
  CONFIG="debug"
fi
BUILD_DIR="$PROJECT_DIR/.build/$CONFIG"

echo "Building $APP_NAME ($CONFIG)..."
cd "$PROJECT_DIR"
xcrun swift build -c "$CONFIG" 2>&1

echo "Packaging .app bundle..."
# 組み立てに失敗したとき、使えていたアプリまで失わないよう、完成してから差し替える。
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
package_tokfuel_app "$BUILD_DIR" "$STAGE_DIR/${APP_NAME}.app" "$PROJECT_DIR"
codesign --force --sign - "$STAGE_DIR/${APP_NAME}.app" 2>/dev/null || true
rm -rf "$APP_DIR"
ditto "$STAGE_DIR/${APP_NAME}.app" "$APP_DIR"

echo "Installed to $APP_DIR"
echo ""

if pgrep -f "$BUNDLE_NAME" > /dev/null 2>&1; then
  echo "Restarting..."
  pkill -f "$BUNDLE_NAME" 2>/dev/null || true
  sleep 1
fi

echo "Launching..."
open "$APP_DIR"
echo "Done."
