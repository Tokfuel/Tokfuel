#!/bin/bash
# .apm/ の正本から、各エージェントが読むファイルを作り直す。
set -euo pipefail

cd "$(dirname "$0")/.."
if ! command -v apm >/dev/null; then
  echo "error: apm が入っていません。brew install apm を実行してから、もう一度試してください。" >&2
  exit 1
fi
# AGENTS.md は Codex と Cursor 用。Claude Code には .claude/rules/ で届くので、CLAUDE.md は作らない。
# 両方あると、同じ内容を 2 回読ませることになる。
# リンクは展開先で正しくなるように書くので、正本の場所から調べた「見つからない」は出さない。
{
  apm install
  apm compile -t codex
} 2>&1 | { grep -v 'Referenced file not found' || true; }
bash Scripts/check-setup.sh --strict
