#!/bin/bash
# iPhone 版（アプリとウィジェット）を TestFlight へ送る。
# 使い方: bash Scripts/testflight-ios.sh [export|upload]
#   export（既定） … dist-mas/ios/ に .ipa を作る
#   upload        … App Store Connect へ送る
# Xcode にチームのアカウントでサインインした Mac で動かす（プロファイルは Xcode が用意する）。
set -euo pipefail

MODE="${1:-export}"
case "$MODE" in
  export|upload) ;;
  *) echo "usage: testflight-ios.sh [export|upload]" >&2; exit 1 ;;
esac

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$PROJECT_DIR/dist-mas/ios"
ARCHIVE="$OUT/TokfuelMobile.xcarchive"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$PROJECT_DIR/Info.plist")"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d.%H%M%S | sed -E 's/\.0+([0-9])/.\1/')}"

rm -rf "$OUT"
mkdir -p "$OUT"
xcodebuild -project "$PROJECT_DIR/App/TokfuelMobile/TokfuelMobile.xcodeproj" -scheme TokfuelMobile \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" -allowProvisioningUpdates \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" archive -quiet

DESTINATION=export
if [ "$MODE" = upload ]; then DESTINATION=upload; fi
cat > "$OUT/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DESTINATION</string>
  <key>teamID</key><string>XSC9AJPSP3</string>
  <key>iCloudContainerEnvironment</key><string>Production</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT" \
  -exportOptionsPlist "$OUT/export.plist" -allowProvisioningUpdates
echo "Done: Tokfuel $VERSION ($BUILD_NUMBER) $MODE"
