#!/bin/bash
# 届いたフィードバックのうち、次に何を扱ってよいかを決める。
# 誰でも投稿できる公開 Issue を起点に実装とマージまで進むので、通してよいかの判定を
# エージェントの読解に任せず、ここで機械的に行う。
#
#   bash Scripts/feedback.sh inbox          まだ精査していないもの
#   bash Scripts/feedback.sh approved       オーナーが実装を認めたもの
#   bash Scripts/feedback.sh can-merge <PR> そのまま出してよければ SHA を出して成功、だめなら理由を出して失敗
set -euo pipefail

REPO="${TOKFUEL_REPO:-Tokfuel/Tokfuel}"
FEEDBACK="feedback 💬"
GO="0-feedback-go 🚦"
NEEDS_INFO="needs info ❓"
MAX_LINES=400
REQUIRED_CHECKS=("Unit Test" "Package & launch")
# 配布、通信、権限、規約に触れる変更は、テストが通っていても人が見る。
PROTECTED='^(\.github/|\.githooks/|\.agents/|\.apm/|\.claude/|\.codex/|\.cursor/|apm\.(yml|lock\.yaml)$|\.gitattributes$|Scripts/|Package\.(swift|resolved)$|Info\.plist$|.*\.entitlements$|AGENTS\.md$|CLAUDE\.md$|Docs/(legal|adr)/|App/TokfuelAnalytics/|App/TokfuelCursor/|App/TokfuelUI/UpdateChecker\.swift$|App/TokfuelCore/HTTPClient\.swift$)'
NETWORK='URLSession|URLRequest|NWConnection|https?://|Process\(\)|NSAppleScript|dlopen'

is_admin() {
  [ "$(gh api "repos/$REPO/collaborators/$1/permission" --jq .permission 2>/dev/null)" = "admin" ]
}

# 認めたあとに本文を書き換えられると、別のものを実装してしまう。
approval_problem() {
  local data actor
  data="$(gh api graphql -F owner="${REPO%/*}" -F name="${REPO#*/}" -F number="$1" -f query='
    query($owner:String!,$name:String!,$number:Int!){repository(owner:$owner,name:$name){issue(number:$number){
      state lastEditedAt labels(first:50){nodes{name}}
      timelineItems(last:100,itemTypes:[LABELED_EVENT,RENAMED_TITLE_EVENT]){nodes{
        __typename
        ... on LabeledEvent{createdAt actor{login} label{name}}
        ... on RenamedTitleEvent{createdAt}}}}}}' \
    | jq --arg go "$GO" '.data.repository.issue
      | . as $issue
      | [.timelineItems.nodes[] | select(.__typename=="LabeledEvent" and .label.name==$go)] | last as $label
      | {state: $issue.state, labeled: ([$issue.labels.nodes[].name] | index($go) != null),
         actor: ($label.actor.login // ""),
         edited: (([$issue.lastEditedAt // "", ($issue.timelineItems.nodes[]
                  | select(.__typename=="RenamedTitleEvent") | .createdAt)] | max) > ($label.createdAt // ""))}')"
  if [ "$(jq -r .state <<<"$data")" != "OPEN" ]; then echo "閉じている"; return; fi
  if [ "$(jq -r .labeled <<<"$data")" != "true" ]; then echo "「${GO}」が付いていない"; return; fi
  actor="$(jq -r .actor <<<"$data")"
  if [ -z "$actor" ] || ! is_admin "$actor"; then echo "「${GO}」を付けたのがオーナーではない（${actor:-不明}）"; return; fi
  if [ "$(jq -r .edited <<<"$data")" = "true" ]; then echo "認めたあとに題名か本文が変わった"; fi
}

inbox() {
  gh issue list -R "$REPO" --state open --label "$FEEDBACK" --limit 100 \
    --json number,title,author,labels,createdAt,comments \
    | jq --arg info "$NEEDS_INFO" '
      map(. as $issue | ([.labels[].name]) as $labels
        | select(if ($labels | index($info)) then (.comments | last | .author.login) == $issue.author.login
                 else ($labels | any(test("^(bugs|enhancement|docs|design|chore) "))) | not end)
        | {number, title, author: .author.login, createdAt, reply: ($labels | index($info) != null)})
      | sort_by(.createdAt)'
}

approved() {
  local number title problem
  gh issue list -R "$REPO" --state open --label "$GO" --limit 100 --json number,title,createdAt \
    --jq 'sort_by(.createdAt)[] | [.number, .title] | @tsv' \
    | while IFS=$'\t' read -r number title; do
        problem="$(approval_problem "$number" </dev/null)"
        if [ -n "$problem" ]; then echo "除外 #$number: $problem" >&2; else printf '%s\t%s\n' "$number" "$title"; fi
      done
}

can_merge() {
  local pr="$1" data issue problem files lines diff added failed=0
  reject() { echo "✗ $1"; failed=1; }
  data="$(gh pr view "$pr" -R "$REPO" --json headRefOid,state,isDraft,isCrossRepository,headRefName,author,mergeable,additions,deletions,files,changedFiles,statusCheckRollup,reviews,closingIssuesReferences)"

  if [ "$(jq -r .state <<<"$data")" != "OPEN" ]; then reject "PR が開いていない"; fi
  if [ "$(jq -r .isDraft <<<"$data")" = "true" ]; then reject "下書きのまま"; fi
  if [ "$(jq -r .isCrossRepository <<<"$data")" = "true" ]; then reject "fork からの PR"; fi
  if ! is_admin "$(jq -r .author.login <<<"$data")"; then reject "PR の作成者がオーナーではない"; fi
  if [ "$(jq -r .mergeable <<<"$data")" != "MERGEABLE" ]; then reject "main と衝突しているか、まだ判定中"; fi
  if jq -e '.reviews | any(.state == "CHANGES_REQUESTED")' <<<"$data" >/dev/null; then reject "修正を求めるレビューがある"; fi

  issue="$(jq -r .headRefName <<<"$data" | sed -nE 's|^claude/feedback-([0-9]+)(-.*)?$|\1|p')"
  if [ -z "$issue" ]; then
    reject "ブランチ名が claude/feedback-<Issue 番号> ではない"
  else
    if ! jq -e --argjson n "$issue" '.closingIssuesReferences | any(.number == $n)' <<<"$data" >/dev/null; then
      reject "本文に Closes #$issue が無い"
    fi
    problem="$(approval_problem "$issue")"
    if [ -n "$problem" ]; then reject "#$issue: $problem"; fi
  fi

  for check in "${REQUIRED_CHECKS[@]}"; do
    if ! jq -e --arg name "$check" '[.statusCheckRollup[] | select(.name == $name)] | length > 0 and all(.conclusion == "SUCCESS")' \
      <<<"$data" >/dev/null; then reject "「${check}」が通っていない"; fi
  done
  if ! jq -e '.statusCheckRollup | all((.conclusion // .state) as $c | ["SUCCESS", "SKIPPED", "NEUTRAL"] | index($c))' \
    <<<"$data" >/dev/null; then reject "終わっていないか、失敗したチェックがある"; fi

  lines="$(jq '.additions + .deletions' <<<"$data")"
  if [ "$lines" -gt "$MAX_LINES" ]; then reject "変更が ${lines} 行ある（上限 ${MAX_LINES} 行）"; fi
  # 一覧は 100 件で切れるので、切れていたら中身を確かめたことにならない。
  if ! jq -e '(.files | length) == .changedFiles' <<<"$data" >/dev/null; then reject "変更ファイルが多すぎて確かめきれない"; fi
  files="$(jq -r '.files[].path' <<<"$data" | grep -E "$PROTECTED" || true)"
  if [ -n "$files" ]; then reject "人の確認が要る場所を変えている: $(tr '\n' ' ' <<<"$files")"; fi
  # 途中で読むのをやめる grep -q をつなぐと、大きな差分で「見つからない」に化ける。先に全部受け取る。
  if ! diff="$(gh pr diff "$pr" -R "$REPO")" || [ -z "$diff" ]; then
    reject "差分を取得できない"
  else
    added="$(awk '/^diff --git/ { swift = /\.swift$/ && !/ b\/(App\/Tests|Site)\//; next } swift && /^\+/ && !/^\+\+\+ /' <<<"$diff")"
    if grep -E "$NETWORK" <<<"$added" >/dev/null; then reject "通信か外部プログラムの起動に関わる行を足している"; fi
  fi

  if [ "$failed" -ne 0 ]; then return 1; fi
  # 判定のあとに push された変更まで通さないよう、マージする側はこの SHA を指定する。
  echo "✓ PR #$pr は、このままマージしてよい"
  echo "sha: $(jq -r .headRefOid <<<"$data")"
}

case "${1:-}" in
  inbox) inbox ;;
  approved) approved ;;
  can-merge) can_merge "${2:?usage: feedback.sh can-merge <PR番号>}" ;;
  *) echo "usage: feedback.sh inbox | approved | can-merge <PR番号>" >&2; exit 2 ;;
esac
