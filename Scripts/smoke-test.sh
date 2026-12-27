#!/bin/bash
# 組み立てた .app を実際に起動し、落ちずに動き続け、履歴を読めることを確かめる。CI 専用。
# リソースの入れ忘れや署名の不整合は、起動するまで表に出ない。
# 使い方: bash Scripts/smoke-test.sh <Tokfuel.app> <ログと画面の出力先>
set -euo pipefail

APP="${1:?usage: smoke-test.sh <Tokfuel.app> <output-dir>}"
OUT="${2:?usage: smoke-test.sh <Tokfuel.app> <output-dir>}"
SECONDS_TO_LIVE=20

# 見本の履歴を ~/.claude に書くので、使っている人の Mac では動かさない。
if [ "${CI:-}" != "true" ]; then
  echo "smoke-test.sh is for CI only" >&2
  exit 1
fi

mkdir -p "$OUT" "$HOME/.claude/projects/smoke"
NOW="$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"
cat > "$HOME/.claude/projects/smoke/session.jsonl" <<JSON
{"type":"user","timestamp":"$NOW","cwd":"$HOME/smoke","sessionId":"smoke","message":{"role":"user","content":"hello"}}
{"type":"assistant","timestamp":"$NOW","cwd":"$HOME/smoke","sessionId":"smoke","message":{"id":"msg_smoke","role":"assistant","model":"claude-sonnet-4-5","content":[],"usage":{"input_tokens":120000,"cache_read_input_tokens":900000,"cache_creation_input_tokens":40000,"output_tokens":9000}}}
JSON

codesign --verify --deep --strict "$APP"

"$APP/Contents/MacOS/Tokfuel" >"$OUT/app.log" 2>&1 &
PID=$!
for _ in $(seq "$SECONDS_TO_LIVE"); do
  sleep 1
  if ! kill -0 "$PID" 2>/dev/null; then
    echo "Tokfuel exited within ${SECONDS_TO_LIVE}s" >&2
    cat "$OUT/app.log" >&2
    cp "$HOME"/Library/Logs/DiagnosticReports/Tokfuel* "$OUT/" 2>/dev/null || true
    exit 1
  fi
done
# 起動しているだけでなく、履歴を読み終えたことを保存された台帳で確かめる。
if ! grep -q msg_smoke "$HOME/Library/Application Support/Tokfuel/history/claude.json"; then
  echo "Tokfuel did not record the sample history" >&2
  exit 1
fi
screencapture -x "$OUT/screen.png" || echo "warning: could not capture the screen" >&2
ps -o time=,rss= -p "$PID" | tee "$OUT/usage.txt"
kill "$PID"
echo "Tokfuel stayed up for ${SECONDS_TO_LIVE}s"
