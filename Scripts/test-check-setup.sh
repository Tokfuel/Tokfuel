#!/bin/bash
# Scripts/check-setup.sh が、知らせるべきときだけ知らせることを、リポジトリの写しで確かめる。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAILURES=0
mkdir "$WORK/bin"
ln -s "$(command -v git)" "$WORK/bin/git"

prepare() {
  rm -rf "$WORK/repo"; mkdir "$WORK/repo"; cd "$WORK/repo"
  cp -R "$ROOT/.apm" "$ROOT/.agents" "$ROOT/.claude" "$ROOT/AGENTS.md" "$ROOT/Scripts" .
  git init -q . && git add -A && git config core.hooksPath .githooks
}

check() { # 説明 引数 期待する終了コード 期待する文（空なら何も出ない）
  local out status=0
  # apm が無い Mac と同じ条件にする。
  out="$(PATH="$WORK/bin:/usr/bin:/bin" bash Scripts/check-setup.sh $2 2>&1)" || status=$?
  if [ "$status" -eq "$3" ] && { { [ -z "$4" ] && [ -z "$out" ]; } || { [ -n "$4" ] && [[ "$out" == *"$4"* ]]; }; }; then
    echo "ok   $1"
  else
    echo "FAIL $1 (status $status)"; echo "$out"; FAILURES=1
  fi
}

prepare
check "済んでいれば何も出さない" "" 0 ""
check "済んでいれば CI も通る" --strict 0 ""
git config --unset core.hooksPath
check "hooks がまだ" "" 0 "bash Scripts/setup.sh"
check "CI では hooks を見ない" --strict 0 ""

prepare; echo "追記" >> .apm/skills/ideation/SKILL.md
check "スキルの展開がまだ。apm の入れ方も出す" "" 0 "brew install apm && bash Scripts/apm.sh"
check "展開がまだなら CI は失敗する" --strict 1 "bash Scripts/apm.sh"
if PATH="$WORK/bin:/usr/bin:/bin" bash Scripts/check-setup.sh --hook | python3 -c 'import json,sys
d = json.load(sys.stdin)
assert "Scripts/apm.sh" in d["systemMessage"] and d["hookSpecificOutput"]["hookEventName"] == "SessionStart"'; then
  echo "ok   フック用の出力が JSON として読める"
else
  echo "FAIL フック用の出力"; FAILURES=1
fi

prepare; echo "追記" >> .apm/instructions/tokfuel.instructions.md
check "作業合意の展開がまだ" "" 0 "Scripts/apm.sh"
prepare; echo "手で直した" >> AGENTS.md
check "展開先を直接直した" "" 0 "Scripts/apm.sh"
prepare; rm -r .apm/skills/ideation
check "消したスキルが展開先に残っている" "" 0 "Scripts/apm.sh"
prepare; mkdir .claude/skills/mine && echo x > .claude/skills/mine/SKILL.md
check "自分用のスキルは数えない" "" 0 ""

prepare; git config --unset core.hooksPath
rm "$WORK/bin/git"; printf '#!/bin/bash\nexit 1\n' > "$WORK/bin/git"; chmod +x "$WORK/bin/git"
check "git が使えないときは、hooks がまだとは言わない" "" 0 ""

exit "$FAILURES"
