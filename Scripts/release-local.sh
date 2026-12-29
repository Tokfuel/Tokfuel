#!/bin/bash
# release.yml と同じ順（テスト、配布ビルド、起動確認、公証）を手元の Mac で行う。
# 使い方: bash Scripts/release-local.sh [--publish | --rebuild]
#   指定なし   公証済みの DMG を dist/ に作る。GitHub には何も作らない
#   --publish  続けてタグと GitHub Release を作る。origin/main と同じ状態でだけ動く
#   --rebuild  出荷済みの版でも DMG を作る（動作確認用。--publish とは併用できない）
# 版は Info.plist の値。同じタグがあれば何もしない。
#
# 必要なもの: Developer ID Application 証明書（秘密鍵つき）と App Store Connect の API キー。
#   APP_STORE_CONNECT_KEY_ID / _ISSUER_ID / _KEY_PATH が未設定なら ~/.asc/config.json から読む。
#   証明書を選び直すときは CODESIGN_IDENTITY を指定する。
# 手順: Docs/handbook/local-release.md
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TEAM_ID="XSC9AJPSP3"
cd "$PROJECT_DIR"

die() { echo "error: $*" >&2; exit 1; }

PUBLISH=""
REBUILD=""
for arg in "$@"; do
  case "$arg" in
    --publish) PUBLISH=1 ;;
    --rebuild) REBUILD=1 ;;
    *) die "usage: release-local.sh [--publish | --rebuild]" ;;
  esac
done
[ -z "$PUBLISH" ] || [ -z "$REBUILD" ] || die "--publish and --rebuild cannot be combined"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
TAG="v$VERSION"

# 手元のタグは古いことがあるので remote に聞く。確認できないときは出荷済みと区別できないので止める。
tag_exists() {
  local found
  found="$(git ls-remote --tags origin "refs/tags/$TAG")" || die "cannot read tags from origin"
  [ -n "$found" ]
}

if [ -z "$REBUILD" ] && tag_exists; then
  echo "tag $TAG already exists; nothing to do"
  exit 0
fi

if [ -n "$PUBLISH" ]; then
  gh auth status >/dev/null 2>&1 || die "gh is not authenticated"
  git fetch --quiet origin main
  [ -z "$(git status --porcelain)" ] || die "--publish requires a clean working tree"
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "--publish requires HEAD == origin/main"
fi
SHA="$(git rev-parse HEAD)"

if [ -z "${CODESIGN_IDENTITY:-}" ]; then
  # 同名の証明書が複数あると名前では選べないので、ハッシュで指定する。
  CODESIGN_IDENTITY="$(security find-identity -v -p codesigning \
    | awk -v team="($TEAM_ID)" '/"Developer ID Application: / && index($0, team) { print $2; exit }')"
  [ -n "$CODESIGN_IDENTITY" ] || die "no Developer ID Application identity for team $TEAM_ID in the keychain"
fi
export CODESIGN_IDENTITY

asc_config() { plutil -extract "$1" raw -o - "$HOME/.asc/config.json" 2>/dev/null || true; }
export APP_STORE_CONNECT_KEY_ID="${APP_STORE_CONNECT_KEY_ID:-$(asc_config key_id)}"
export APP_STORE_CONNECT_ISSUER_ID="${APP_STORE_CONNECT_ISSUER_ID:-$(asc_config issuer_id)}"
export APP_STORE_CONNECT_KEY_PATH="${APP_STORE_CONNECT_KEY_PATH:-$(asc_config private_key_path)}"
[ -n "$APP_STORE_CONNECT_KEY_ID" ] && [ -n "$APP_STORE_CONNECT_ISSUER_ID" ] \
  && [ -f "$APP_STORE_CONNECT_KEY_PATH" ] || die "App Store Connect API key is not configured"

# release.sh は /Volumes/Tokfuel を作って Finder で並べるので、開いたままの DMG があると壊れる。
[ ! -e /Volumes/Tokfuel ] || die "eject /Volumes/Tokfuel first"
# Finder を操作する許可が無いと、ビルドし終えてから DMG の手順で止まる。
osascript -e 'with timeout of 60 seconds' -e 'tell application "Finder" to get name of startup disk' -e 'end timeout' \
  >/dev/null || die "allow this app to control Finder (System Settings > Privacy & Security > Automation)"

SMOKE_DIR="$(mktemp -d)"
# 起動確認のアプリは設定を実ユーザーの領域に書く。元から無ければ消し、次の起動が初回扱いのままになるようにする。
PREFS_DOMAIN="com.akidon0000.tokfuel"
DELETE_PREFS=""
cleanup() {
  [ -z "$DELETE_PREFS" ] || defaults delete "$PREFS_DOMAIN" >/dev/null 2>&1 || true
  [ ! -e /Volumes/Tokfuel ] || hdiutil detach /Volumes/Tokfuel >/dev/null 2>&1 || true
  rm -rf "$SMOKE_DIR"
}
trap cleanup EXIT

swift test

# 出荷しないビルドの dSYM は Crashlytics に送らない。
if [ -n "$PUBLISH" ]; then
  TOKFUEL_DRY_RUN="" bash Scripts/release.sh "$VERSION"
else
  TOKFUEL_DRY_RUN=1 bash Scripts/release.sh "$VERSION"
fi

# smoke-test.sh は見本の履歴を HOME に書くので、一時的な HOME で動かす。
# 拡張子を .app でなくするのは、初回起動の扱いになったアプリがログイン項目に登録されるのを防ぐため。
defaults read "$PREFS_DOMAIN" >/dev/null 2>&1 || DELETE_PREFS=1
mkdir -p "$SMOKE_DIR/home"
cp -R dist/Tokfuel.app "$SMOKE_DIR/Tokfuel.smoke"
CI=true HOME="$SMOKE_DIR/home" CFFIXED_USER_HOME="$SMOKE_DIR/home" \
  bash Scripts/smoke-test.sh "$SMOKE_DIR/Tokfuel.smoke" "$SMOKE_DIR/out"

bash Scripts/notarize.sh "$VERSION"
DMG="dist/Tokfuel-$VERSION.dmg"
xcrun stapler validate "$DMG"

if [ -z "$PUBLISH" ]; then
  echo "Built and notarized: $PROJECT_DIR/$DMG (not published)"
  exit 0
fi

# ビルドと公証の間に CI が同じ版を出していることがある。
if tag_exists; then
  echo "tag $TAG was created while building; nothing to publish"
  exit 0
fi
cp "$DMG" dist/Tokfuel-latest.dmg
gh release create "$TAG" \
  --target "$SHA" \
  --title "Tokfuel $TAG" \
  --generate-notes \
  "$DMG" dist/Tokfuel-latest.dmg
