#!/bin/bash
# feedback.sh の判定を、偽の gh で確かめる。通信しない。
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")" && pwd)/feedback.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/bin"
cat > "$WORK/bin/gh" <<'GH'
#!/bin/bash
case "$*" in
  *collaborators/owner/permission*) echo admin ;;
  *collaborators/*) echo write ;;
  "api graphql"*) cat "$WORK/issue.json" ;;
  "pr view"*) cat "$WORK/pr.json" ;;
  "pr diff"*) [ ! -e "$WORK/diff-fails" ] || exit 1; cat "$WORK/diff.txt" ;;
  *) echo "unexpected: gh $*" >&2; exit 1 ;;
esac
GH
chmod +x "$WORK/bin/gh"
export WORK PATH="$WORK/bin:$PATH"

FAILURES=0
# 使い方: check <名前> <issue への jq> <pr への jq> <diff> <期待する理由。空なら通る>
check() {
  local out status=0
  jq -n '{data:{repository:{issue:{state:"OPEN",lastEditedAt:null,labels:{nodes:[{name:"0-feedback-go 🚦"}]},
    timelineItems:{nodes:[{__typename:"LabeledEvent",createdAt:"2026-01-02T00:00:00Z",actor:{login:"owner"},
    label:{name:"0-feedback-go 🚦"}}]}}}}}' | jq "$2" > "$WORK/issue.json"
  jq -n '{headRefOid:"abc",state:"OPEN",isDraft:false,isCrossRepository:false,headRefName:"claude/feedback-7",
    author:{login:"owner"},mergeable:"MERGEABLE",additions:10,deletions:2,changedFiles:1,reviews:[],
    files:[{path:"App/TokfuelUI/UsagePanel.swift"}],closingIssuesReferences:[{number:7}],
    statusCheckRollup:[{name:"Unit Test",conclusion:"SUCCESS"},{name:"Package & launch",conclusion:"SUCCESS"},
    {name:"preview",conclusion:"SKIPPED"}]}' | jq "$3" > "$WORK/pr.json"
  printf 'diff --git a/App/TokfuelUI/UsagePanel.swift b/App/TokfuelUI/UsagePanel.swift\n+++ b/x\n%s\n' "$4" > "$WORK/diff.txt"
  out="$(bash "$SCRIPT" can-merge 1 2>&1)" || status=$?
  if { [ -z "$5" ] && [ "$status" -eq 0 ]; } || { [ -n "$5" ] && [ "$status" -ne 0 ] && grep -q "$5" <<<"$out"; }; then
    echo "ok   $1"
  else
    echo "FAIL $1 (status $status)"; echo "$out"; FAILURES=$((FAILURES + 1))
  fi
}

ISSUE='.data.repository.issue'
check "条件を満たせば通る" . . '+let a = 1' ""
check "ラベルが無い" "$ISSUE.labels.nodes = []" . '+a' "付いていない"
check "オーナー以外が付けた" "$ISSUE.timelineItems.nodes[0].actor.login = \"someone\"" . '+a' "オーナーではない"
check "認めたあとに本文が変わった" "$ISSUE.lastEditedAt = \"2026-01-03T00:00:00Z\"" . '+a' "本文が変わった"
check "認める前の編集はよい" "$ISSUE.lastEditedAt = \"2026-01-01T00:00:00Z\"" . '+a' ""
check "認めたあとに題名が変わった" \
  "$ISSUE.timelineItems.nodes += [{__typename:\"RenamedTitleEvent\",createdAt:\"2026-01-03T00:00:00Z\"}]" . '+a' "本文が変わった"
check "閉じた Issue" "$ISSUE.state = \"CLOSED\"" . '+a' "閉じている"
check "別の Issue を閉じる PR" . '.closingIssuesReferences = [{number:8}]' '+a' "Closes #7"
check "ブランチ名が違う" . '.headRefName = "claude/other"' '+a' "ブランチ名"
check "fork" . '.isCrossRepository = true' '+a' "fork"
check "他人の PR" . '.author.login = "someone"' '+a' "作成者"
check "起動確認が無い" . 'del(.statusCheckRollup[1])' '+a' "Package & launch"
check "テストが失敗" . '.statusCheckRollup[0].conclusion = "FAILURE"' '+a' "Unit Test"
check "ほかのチェックが実行中" . '.statusCheckRollup[2].conclusion = ""' '+a' "終わっていない"
check "エージェントの規約の正本を変えている" . '.files = [{path:".apm/skills/feedback/SKILL.md"}]' '+a' "人の確認が要る"
check "修正を求めるレビュー" . '.reviews = [{state:"CHANGES_REQUESTED"}]' '+a' "レビュー"
check "大きすぎる" . '.additions = 500' '+a' "502 行"
check "一覧が切れている" . '.changedFiles = 101' '+a' "確かめきれない"
check "CI を変えている" . '.files += [{path:".github/workflows/ci.yml"}] | .changedFiles = 2' '+a' "人の確認"
check "依存関係を変えている" . '.files += [{path:"Package.swift"}] | .changedFiles = 2' '+a' "人の確認"
check "通信を足している" . . '+    let url = URL(string: "https://example.com")' "通信"
check "消しただけの通信はよい" . . '-    let url = URL(string: "https://example.com")' ""
check "大きな差分の先頭で通信を足している" . . "+    URLSession.shared
$(yes '+    let filler = "0123456789"' | head -20000)" "通信"
check "+ で始まる行でも通信に気づく" . . '++ URLSession.shared' "通信"
touch "$WORK/diff-fails"
check "差分を取得できない" . . '+a' "差分を取得できない"

[ "$FAILURES" -eq 0 ] || exit 1
