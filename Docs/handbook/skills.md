# Agent Skills

- 読み手: エージェントセッション、skills を編集する開発者
- 目的: Skills の正本・配置・編集フローを定める

## 正本と展開先

| パス | 役割 |
|---|---|
| `.apm/skills/` | スキルの正本。編集はここだけ |
| `.apm/instructions/tokfuel.instructions.md` | 作業合意の正本。編集はここだけ |
| `.claude/skills/`、`.claude/rules/` | Claude Code が読む。自動生成 |
| `.agents/skills/`、`AGENTS.md` | Codex と Cursor が読む。自動生成 |

展開先も git に入れる。clone しただけの人にも規約が届き、スキルを編集しない人は apm を入れなくてよい。決めた理由は [ADR-0004](../adr/0004-manage-agent-docs-with-apm/0004-manage-agent-docs-with-apm.ja.md)。

## 収録スキル

| スキル | 用途 |
|---|---|
| `ideation` | GitHub Issue 起票 |
| `implementation` | Issue 実装から出荷まで |
| `feedback` | 届いたフィードバックの精査から出荷まで |
| `task-select` | 次タスクの選定（読み取り専用） |
| `write-adr` | ADR 起草 |
| `japanese-tech-writing` | 日本語技術文書の規範 |
| `create-pr` | コミット・push・PR 作成 |
| `auto-create-documentation` | ADR / handbook の更新判断 |

Tokfuel 固有のワークフローは `tokfuel-{name}` プレフィックスで追加する（将来）。

## 編集フロー

1. `.apm/` を編集する
2. `bash Scripts/apm.sh` で展開する（初回だけ `brew install apm`）
3. 正本と展開先を同じコミットに入れ、feature ブランチ → PR → merge

他リポジトリから取り込むときは diff を確認して手動でマージする（自動同期はしない）。

## セットアップのお知らせ

`Scripts/check-setup.sh` は、次のどちらかのときだけ直し方を表示する。apm が入っていなくても動く。

- git hooks を取り込んでいない（`Scripts/setup.sh` がまだ）
- `.apm/` と展開先がずれている（`Scripts/apm.sh` がまだ）

| 出る場所 | 仕組み |
|---|---|
| Claude Code のセッション開始時 | `.claude/settings.json` の SessionStart フック |
| Codex、Cursor のセッション開始時 | 作業合意の冒頭で、エージェントに実行を求めている |
| コミット時 | `.githooks/pre-commit`（表示だけで、コミットは止めない） |
| PR | `agent-docs.yml`。ずれていたら失敗する |
