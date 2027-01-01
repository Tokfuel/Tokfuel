#!/bin/bash
# Scripts/xcode.sh の選び方を、偽の Xcode を並べて確かめる。
set -euo pipefail

SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAILURES=0
mkdir -p "$WORK/bin"
# 本物の xcrun と同じく、中身の欠けた Xcode では失敗する。
printf '#!/bin/bash\n[ -e "$DEVELOPER_DIR/complete" ]\n' > "$WORK/bin/xcrun"
printf '#!/bin/bash\necho "$SELECTED"\n' > "$WORK/bin/xcode-select"
chmod +x "$WORK/bin/"*

xcode() { # 名前 版 ビルド番号 complete|broken
  local dir="$WORK/$ROOT/Xcode$1.app/Contents"
  mkdir -p "$dir/Developer"
  plutil -create xml1 "$dir/version.plist"
  plutil -insert CFBundleShortVersionString -string "$2" "$dir/version.plist"
  plutil -insert ProductBuildVersion -string "$3" "$dir/version.plist"
  if [ "$4" = complete ]; then touch "$dir/Developer/complete"; fi
}

check() { # 説明 選択中 期待（名前、current、none）
  local got
  got="$(env -u DEVELOPER_DIR PATH="$WORK/bin:$PATH" SELECTED="$WORK/$ROOT/Xcode$2.app/Contents/Developer" \
    TOKFUEL_XCODE_ROOT="$WORK/$ROOT" bash -c 'source "$1" 2>/dev/null || { echo none; exit; }
    echo "${DEVELOPER_DIR:-current}"' _ "$SCRIPTS/xcode.sh")"
  got="${got#"$WORK/$ROOT/Xcode"}"; got="${got%.app/Contents/Developer}"
  if [ "$got" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (期待 $3、実際 $got)"; FAILURES=1; fi
}

ROOT=mixed
xcode -old 15.4 15F31d complete; xcode -16 16.2 16C5032 complete
xcode -26.3 26.3 17C529 complete; xcode -26.10 26.10 17K10 complete
xcode -27 27.1 18B90 broken; xcode -beta 27.3 27C5020n complete
check "選択中が使えれば、新しい版があっても変えない" -16 current
check "選択中が壊れていれば、使える正式版で最も新しいもの" -27 -26.10
check "選択中が古すぎれば選び直す" -old -26.10
check "選択中の場所が無くなっていても選び直す" -gone -26.10

ROOT=beta
xcode -27 27.1 18B90 broken; xcode -beta 27.3 27C5020n complete
check "正式版が使えなければ beta を使う" -27 -beta

ROOT=none
xcode -old 15.4 15F31 complete; xcode -27 27.1 18B90 broken
check "使えるものが無ければ失敗する" -27 none

ROOT=manager
xcode -27 27.1 18B90 broken; xcode -16 16.0 16A242 complete
mkdir -p "$WORK/$ROOT/Xcodes.app/Contents"
check "Xcode の管理アプリは候補に入れない" -27 -16
if env -u DEVELOPER_DIR PATH="$WORK/bin:$PATH" SELECTED=/nowhere TOKFUEL_XCODE_ROOT="$WORK/$ROOT" \
  bash "$SCRIPTS/xcode.sh" 2>&1 | grep -v '^選択中の Xcode が使えないため'; then
  echo "FAIL 余計な出力がある"; FAILURES=1
else
  echo "ok   選んだものだけを知らせる"
fi

exit "$FAILURES"
