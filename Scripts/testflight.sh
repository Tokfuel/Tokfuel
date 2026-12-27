#!/bin/bash
# sandbox 版の Tokfuel.app を作り、TestFlight へ上げる。
# 使い方: bash Scripts/testflight.sh [export|upload]
#   export（既定） … dist-mas/export/ に .pkg を作るだけで、何も送らない
#   upload         … 署名して App Store Connect へ送る
# 署名は Apple のクラウド管理証明書で行うので、証明書の用意は要らない。次の環境変数で API キー（Admin）を渡す:
#   APP_STORE_CONNECT_KEY_ID / APP_STORE_CONNECT_ISSUER_ID / APP_STORE_CONNECT_KEY_PATH
set -euo pipefail

MODE="${1:-export}"
case "$MODE" in export|upload) ;; *) echo "usage: testflight.sh [export|upload]" >&2; exit 1 ;; esac
: "${APP_STORE_CONNECT_KEY_ID:?}" "${APP_STORE_CONNECT_ISSUER_ID:?}" "${APP_STORE_CONNECT_KEY_PATH:?}"

TEAM_ID="XSC9AJPSP3"
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# release.sh の dist/ と混ざると、公証前の DMG と取り違える。
DIST_DIR="$PROJECT_DIR/dist-mas"
ARCHIVE="$DIST_DIR/Tokfuel.xcarchive"
APP_DIR="$ARCHIVE/Products/Applications/Tokfuel.app"
PLIST="$APP_DIR/Contents/Info.plist"
source "$PROJECT_DIR/Scripts/package-app.sh"

plist_set() { plutil -replace "$1" "-$2" "$3" "$PLIST"; }

cd "$PROJECT_DIR"
BUILD_FLAGS=(-c release --arch arm64 --arch x86_64 -Xswiftc -DTOKFUEL_DISTRIBUTION)
swift build "${BUILD_FLAGS[@]}"
BUILD_DIR="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)"

rm -rf "$DIST_DIR"
mkdir -p "$ARCHIVE/Products/Applications" "$ARCHIVE/dSYMs"
package_tokfuel_app "$BUILD_DIR" "$APP_DIR" "$PROJECT_DIR"

# 同じ版のまま何度も上げるので、ビルド番号は必ず増える時刻にする。
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d.%H%M%S | sed -E 's/\.0+([0-9])/.\1/')}"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$PLIST")"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
SDK_BUILD="$(xcrun --sdk macosx --show-sdk-build-version)"
XCODE_PLIST="$(xcode-select -p)/../Info.plist"
plist_set CFBundleVersion string "$BUILD_NUMBER"
plist_set LSApplicationCategoryType string public.app-category.developer-tools
# 使う暗号は OS の HTTPS だけなので、輸出コンプライアンスの申告を毎回求められないようにする。
plist_set ITSAppUsesNonExemptEncryption bool NO
# Xcode を通さずに組むと入らないが、App Store Connect はどの SDK で作ったかをここで見る。
plutil -replace CFBundleSupportedPlatforms -json '["MacOSX"]' "$PLIST"
plist_set BuildMachineOSBuild string "$(sw_vers -buildVersion)"
plist_set DTCompiler string com.apple.compilers.llvm.clang.1_0
plist_set DTPlatformName string macosx
plist_set DTPlatformVersion string "$SDK_VERSION"
plist_set DTPlatformBuild string "$SDK_BUILD"
plist_set DTSDKName string "macosx$SDK_VERSION"
plist_set DTSDKBuild string "$SDK_BUILD"
plist_set DTXcode string "$(plutil -extract DTXcode raw "$XCODE_PLIST")"
plist_set DTXcodeBuild string "$(xcodebuild -version | awk '/Build version/ { print $3 }')"

# ここでの署名は仮。書き出すときに配布用へ付け替わるが、entitlements はこの署名から引き継がれる。
codesign --force --sign - --options runtime --entitlements "$PROJECT_DIR/Tokfuel.entitlements" "$APP_DIR"
dsymutil "$APP_DIR/Contents/MacOS/Tokfuel" -o "$ARCHIVE/dSYMs/Tokfuel.app.dSYM"

cat > "$ARCHIVE/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>ApplicationProperties</key>
	<dict>
		<key>ApplicationPath</key><string>Applications/Tokfuel.app</string>
		<key>Architectures</key><array><string>arm64</string><string>x86_64</string></array>
		<key>CFBundleIdentifier</key><string>com.akidon0000.tokfuel</string>
		<key>CFBundleShortVersionString</key><string>$VERSION</string>
		<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
		<key>SigningIdentity</key><string>-</string>
		<key>Team</key><string>$TEAM_ID</string>
	</dict>
	<key>ArchiveVersion</key><integer>2</integer>
	<key>CreationDate</key><date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
	<key>Name</key><string>Tokfuel</string>
	<key>SchemeName</key><string>Tokfuel</string>
</dict>
</plist>
PLIST

cat > "$DIST_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>app-store-connect</string>
	<key>destination</key><string>$MODE</string>
	<key>teamID</key><string>$TEAM_ID</string>
	<key>signingStyle</key><string>automatic</string>
	<key>manageAppVersionAndBuildNumber</key><false/>
	<key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$DIST_DIR/export" \
  -exportOptionsPlist "$DIST_DIR/ExportOptions.plist" -allowProvisioningUpdates \
  -authenticationKeyPath "$APP_STORE_CONNECT_KEY_PATH" \
  -authenticationKeyID "$APP_STORE_CONNECT_KEY_ID" \
  -authenticationKeyIssuerID "$APP_STORE_CONNECT_ISSUER_ID"

if [ "$MODE" = upload ]; then
  upload_crashlytics_dsym "$APP_DIR" "$PROJECT_DIR" || \
    echo "warning: Crashlytics dSYM upload skipped or failed" >&2
fi
echo "Done: Tokfuel $VERSION ($BUILD_NUMBER) — $MODE"
