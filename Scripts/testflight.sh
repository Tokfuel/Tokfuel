#!/bin/bash
# TestFlight 用の、sandbox に入れた Tokfuel を作る。
# 使い方: bash Scripts/testflight.sh [build|upload]
#   build（既定） … dist-mas/Tokfuel.app を ad-hoc 署名で作る。手元で sandbox の動きを確かめるため
#   upload        … 配布用に署名した .pkg を App Store Connect へ送る。CI 用で、次が要る:
#     キーチェーンの証明書 2 つ（Scripts/setup-testflight-signing.sh が作る）、PROVISIONING_PROFILE_PATH、
#     APP_STORE_CONNECT_KEY_ID / APP_STORE_CONNECT_ISSUER_ID / APP_STORE_CONNECT_KEY_PATH
set -euo pipefail

MODE="${1:-build}"
case "$MODE" in
  build) ;;
  upload) : "${PROVISIONING_PROFILE_PATH:?}" "${APP_STORE_CONNECT_KEY_ID:?}" \
            "${APP_STORE_CONNECT_ISSUER_ID:?}" "${APP_STORE_CONNECT_KEY_PATH:?}" ;;
  *) echo "usage: testflight.sh [build|upload]" >&2; exit 1 ;;
esac

TEAM_ID="XSC9AJPSP3"
BUNDLE_ID="com.akidon0000.tokfuel"
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# release.sh の dist/ と混ざると、公証前の DMG と取り違える。
DIST_DIR="$PROJECT_DIR/dist-mas"
APP_DIR="$DIST_DIR/Tokfuel.app"
PLIST="$APP_DIR/Contents/Info.plist"
source "$PROJECT_DIR/Scripts/package-app.sh"

plist_set() { plutil -replace "$1" "-$2" "$3" "$PLIST"; }
identity() { security find-identity -v | grep "\"$1: .*($TEAM_ID)\"" | head -1 | awk '{ print $2 }' || true; }

if [ "$MODE" = upload ]; then
  # CI は Mac 専用の証明書、手元の Mac は iOS と共通の Apple Distribution を持つ。
  APP_IDENTITY="$(identity '3rd Party Mac Developer Application')"
  APP_IDENTITY="${APP_IDENTITY:-$(identity 'Apple Distribution')}"
  INSTALLER_IDENTITY="$(identity '3rd Party Mac Developer Installer')"
  if [ -z "$APP_IDENTITY" ] || [ -z "$INSTALLER_IDENTITY" ]; then
    echo "Mac App Store signing certificates not found in the keychain" >&2
    exit 1
  fi
fi

cd "$PROJECT_DIR"
BUILD_FLAGS=(-c release --arch arm64 --arch x86_64)
# 手元で確かめるだけの版からは、Crashlytics にも Analytics にも送らない。
if [ "$MODE" = upload ]; then BUILD_FLAGS+=(-Xswiftc -DTOKFUEL_DISTRIBUTION); fi
swift build "${BUILD_FLAGS[@]}"
BUILD_DIR="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)"

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"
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

if [ "$MODE" = build ]; then
  codesign --force --sign - --entitlements "$PROJECT_DIR/Tokfuel.entitlements" "$APP_DIR"
  echo "Done: $APP_DIR ($VERSION, $BUILD_NUMBER)"
  exit 0
fi

# 所有者しか読めないファイルが入っていると、App Store Connect が受け付けない。
install -m 644 "$PROVISIONING_PROFILE_PATH" "$APP_DIR/Contents/embedded.provisionprofile"
# TestFlight は、プロファイルと同じアプリ ID が署名に入っていないと配れない。
ENTITLEMENTS="$DIST_DIR/signing.entitlements"
cp "$PROJECT_DIR/Tokfuel.entitlements" "$ENTITLEMENTS"
/usr/libexec/PlistBuddy \
  -c "Add :com.apple.application-identifier string $TEAM_ID.$BUNDLE_ID" \
  -c "Add :com.apple.developer.team-identifier string $TEAM_ID" \
  -c "Add :com.apple.developer.icloud-services array" \
  -c "Add :com.apple.developer.icloud-services:0 string CloudKit" \
  -c "Add :com.apple.developer.icloud-container-identifiers array" \
  -c "Add :com.apple.developer.icloud-container-identifiers:0 string iCloud.$BUNDLE_ID" \
  -c "Add :com.apple.developer.icloud-container-environment string Production" "$ENTITLEMENTS"
xattr -cr "$APP_DIR"
codesign --force --timestamp --options runtime --sign "$APP_IDENTITY" \
  --entitlements "$ENTITLEMENTS" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

PKG="$DIST_DIR/Tokfuel.pkg"
productbuild --component "$APP_DIR" /Applications --sign "$INSTALLER_IDENTITY" "$PKG"

# altool は鍵をこの環境変数のフォルダから AuthKey_<ID>.p8 という名前で探す。
API_PRIVATE_KEYS_DIR="$(mktemp -d)"
export API_PRIVATE_KEYS_DIR
trap 'rm -rf "$API_PRIVATE_KEYS_DIR"' EXIT
cp "$APP_STORE_CONNECT_KEY_PATH" "$API_PRIVATE_KEYS_DIR/AuthKey_$APP_STORE_CONNECT_KEY_ID.p8"
LOG="$DIST_DIR/altool.log"
xcrun altool --upload-app --type macos --file "$PKG" \
  --apiKey "$APP_STORE_CONNECT_KEY_ID" --apiIssuer "$APP_STORE_CONNECT_ISSUER_ID" 2>&1 | tee "$LOG"
# altool は失敗しても 0 で終わることがある。
if ! grep -q "No errors uploading\|UPLOAD SUCCEEDED" "$LOG"; then
  echo "upload did not succeed" >&2
  exit 1
fi

upload_crashlytics_dsym "$APP_DIR" "$PROJECT_DIR" || \
  echo "warning: Crashlytics dSYM upload skipped or failed" >&2
echo "Done: uploaded Tokfuel $VERSION ($BUILD_NUMBER)"
