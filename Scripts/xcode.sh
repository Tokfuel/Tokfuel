#!/bin/bash
# ビルドに使う Xcode を決める。source すると、必要なときだけ DEVELOPER_DIR を設定する。
#
# xcode-select が指す Xcode は、更新や削除で中身が欠けることがある。特定の版を求めると
# そのたびに全員のビルドが止まるので、条件を満たすものがあれば何でも使う。
# システムの設定（xcode-select）は変えない。

# Package.swift の swift-tools-version 6.0 を読める最初の版。
TOKFUEL_MIN_XCODE=16

xcode_works() {
  DEVELOPER_DIR="$1" xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1 \
    && DEVELOPER_DIR="$1" xcrun swift --version >/dev/null 2>&1
}

xcode_plist() {
  # PlistBuddy はファイルが無いと、エラーの文を値と同じ出力先に書く。
  if [ -f "$1/../version.plist" ]; then
    /usr/libexec/PlistBuddy -c "Print :$2" "$1/../version.plist" 2>/dev/null || true
  fi
}

xcode_is_new_enough() {
  local version
  version="$(xcode_plist "$1" CFBundleShortVersionString)"
  # Command Line Tools には版のファイルが無い。古ければ SwiftPM が理由を出して止まる。
  [ -z "$version" ] || [ "${version%%.*}" -ge "$TOKFUEL_MIN_XCODE" ]
}

select_xcode() {
  local current app dir version build stable candidates
  current="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
  if [ -n "$current" ] && xcode_is_new_enough "$current" && xcode_works "$current"; then return 0; fi

  candidates="$(
    for app in "${TOKFUEL_XCODE_ROOT:-/Applications}"/Xcode*.app; do
      dir="$app/Contents/Developer"
      version="$(xcode_plist "$dir" CFBundleShortVersionString)"
      if [ -z "$version" ] || ! xcode_is_new_enough "$dir"; then continue; fi
      # beta のビルド番号は小文字で終わる。
      build="$(xcode_plist "$dir" ProductBuildVersion)"
      if [[ "$build" == *[[:lower:]] ]]; then stable=0; else stable=1; fi
      printf '%s\t%s\t%s\n' "$stable" "$version" "$dir"
    done | sort -t "$(printf '\t')" -k1,1nr -k2,2Vr
  )"
  while IFS="$(printf '\t')" read -r stable version dir; do
    [ -n "$dir" ] || continue
    if xcode_works "$dir"; then
      export DEVELOPER_DIR="$dir"
      echo "選択中の Xcode が使えないため、Xcode $version を使います: ${dir%/Contents/Developer}" >&2
      return 0
    fi
  done <<<"$candidates"

  echo "error: 使える Xcode が見つかりません。Xcode $TOKFUEL_MIN_XCODE 以上を入れてください。" >&2
  echo "       入っているのに出る場合は、中身が欠けています。入れ直してください。" >&2
  return 1
}

select_xcode
