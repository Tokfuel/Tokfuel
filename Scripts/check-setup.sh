#!/bin/bash
# 済んでいない準備があれば、直し方を知らせる。何も無ければ何も出さない。
#   bash Scripts/check-setup.sh           人とエージェント向け。いつも成功で終わる
#   bash Scripts/check-setup.sh --hook    Claude Code の SessionStart 用の JSON で出す
#   bash Scripts/check-setup.sh --strict  CI 用。展開のずれだけを見て、あれば失敗する
# apm を入れていない人に知らせるためのものなので、apm は使わない。
set -euo pipefail

cd "$(dirname "$0")/.."
MODE="${1:-}"
SOURCE=.apm/instructions/tokfuel.instructions.md

# macOS の git は Xcode 経由で動き、Xcode が壊れていると使えない。そのときに「まだ」と誤って知らせない。
HAS_GIT=1
git rev-parse --git-dir >/dev/null 2>&1 || HAS_GIT=0

body() { awk 'fences >= 2 { print } /^---$/ && fences < 2 { fences++ }' "$SOURCE" | sed '/./,$!d'; }

is_deployed() {
  local file dir
  [ "$(body)" = "$(cat .claude/rules/tokfuel.md 2>/dev/null)" ] || return 1
  # AGENTS.md の先頭には apm が見出しを足す。
  [ "$(body)" = "$(sed '1,/^## Global Instructions$/d' AGENTS.md 2>/dev/null | sed '/./,$!d')" ] || return 1
  for dir in .agents/skills .claude/skills; do
    while IFS= read -r file; do
      cmp -s ".apm/skills/$file" "$dir/$file" || return 1
    done < <(cd .apm/skills && find . -type f ! -name .DS_Store)
    # 正本から消したのに残っているもの。自分用に置いた git 管理外のスキルは数えない。
    while IFS= read -r file; do
      [ ! -e "$file" ] || [ -e ".apm/skills/${file#"$dir/"}" ] || return 1
    done < <([ "$HAS_GIT" -eq 0 ] || git -c core.quotePath=false ls-files "$dir")
  done
}

notices=""
if [ "$MODE" != "--strict" ] && [ "$HAS_GIT" -eq 1 ] && [ "$(git config --get core.hooksPath || true)" != ".githooks" ]; then
  notices+="- git hooks がまだ入っていません。次を実行しましょう: bash Scripts/setup.sh"$'\n'
fi
if ! is_deployed; then
  command="bash Scripts/apm.sh"
  if [ "$MODE" != "--strict" ] && ! command -v apm >/dev/null; then command="brew install apm && $command"; fi
  notices+="- .apm/ の変更が、エージェントの読むファイルに反映されていません。次を実行しましょう: $command"$'\n'
fi
[ -n "$notices" ] || exit 0

message="Tokfuel の準備がまだ終わっていません。"$'\n'"${notices%$'\n'}"
if [ "$MODE" = "--hook" ]; then
  # 文面に " と \ は使わないので、改行だけを置き換えれば JSON になる。
  json="${message//$'\n'/\\n}"
  printf '{"systemMessage":"%s","hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"%s"}}\n' "$json" "$json"
else
  echo "$message"
fi
[ "$MODE" != "--strict" ] || exit 1
