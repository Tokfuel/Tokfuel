# AGENTS.md（AI セッションの作業合意）

> 人間かエージェントかを問わず、すべてのセッションが最初に読む共有前提。
> 人間のコントリビューター向けの入口は [`CONTRIBUTING.md`](CONTRIBUTING.md)。機能計画は
> [GitHub Issues](https://github.com/Tokfuel/Tokfuel/issues)（TF-NNNN 項目）で管理している。

## これは何か

**Tokfuel** は、Claude Code、Codex CLI、Cursor のコスト、プロンプト数、予算アラート、
設定可能なメニューバーゲージを可視化する SwiftUI ネイティブの macOS メニューバーアプリ。
フックも手動のトークン登録も要らず、これらのアプリがローカルに残しているデータを読むだけでよい。
Codex、Cursor、OpenCode、GitHub Copilot、Grok Build、Pi も、ユーザーが登録したものだけを読んで
足す（[ADR-0003](Docs/adr/0003-provider-registration/0003-provider-registration.ja.md)）。
各ソースは独立に扱い、合計には必ずプロバイダ別の内訳を添える。アプリ関連は
[`App/`](App/) 配下に置く（実行ファイル [`App/Tokfuel/`](App/Tokfuel/)、SPM レイヤー
[`App/TokfuelCore/`](App/TokfuelCore/) など、検証は [`App/Tests/`](App/Tests/) —
UT [`UnitTests/`](App/Tests/UnitTests/)、IT [`IntegrationTests/`](App/Tests/IntegrationTests/)、
シナリオ [`TestDocs/`](App/Tests/TestDocs/)、通し [`E2E/`](App/Tests/E2E/)）。

## Project Structure

```
.
├── .agents/skills/                # Agent skills 正本
├── .claude/skills -> ../.agents/skills
├── .cursor/skills -> ../.agents/skills
├── .codex/skills -> ../.agents/skills
├── App/                           # macOS アプリ・SPM・テスト
├── Site/                          # Ignite サイト
├── Scripts/                       # build / release / screenshot 等
├── Docs/                          # ナレッジ索引・法務・ADR
│   ├── handbook/                  # 運用・検証の正本
│   ├── adr/                       # アーキテクチャ意思決定（日英ディレクトリ）
│   ├── legal/                     # プライバシー・利用規約（ユーザー向け法務）
├── ADR/                           # 移設リダイレクト（正本は Docs/adr/）
├── .github/workflows/             # CI・プレビュー・リリース
├── AGENTS.md / CLAUDE.md
├── CONTRIBUTING.md
└── README.md / README.ja.md
```

## グラウンドルール（違反禁止）

1. **ローカルオンリー**：Claude / Cursor / Codex 由来の利用データ（プロンプト、transcript、
   コスト、パスなど）を Mac の外に出さない。例外はオーナー承認済みの次だけ。
   1. ユーザーが JPY 表示を有効にしたときは、`ExchangeRateService` が Frankfurter API から
      USD→JPY レートを 1 日 1 回取得する（リクエストに使用状況データは載らない）。
   2. Mac に Cursor を検出したときは、`CursorPricingService` が Cursor 自身が公開している
      価格表（`cursor.com/docs/models-and-pricing`）を 1 日 1 回取得して Cursor のコスト推定を
      補正する。使用状況データは送らず、単なるページ取得にとどまる。`CursorPricing` は
      ハードコードした価格を持たず、価格を引けないモデル（未取得か、表に見つからない場合）は
      当て推量のレートではなく $0 として計上する。
   3. Cursor がインストール済みでサインインもされているときは、`CursorDashboardService` が
      Cursor のダッシュボード使用量 API（`api2.cursor.sh`）を呼ぶ。認証には Cursor がローカルの
      `state.vscdb` に保存済みのセッショントークンをそのまま使う。リクエストに載るのはこの
      認証ヘッダと日付範囲だけで、プロンプトやローカルのトランスクリプトは送らない。失敗した
      場合はローカル SQLite のトークンスナップショットへフォールバックする（Cursor 3.x では
      空のことが多い）。
   4. `UpdateChecker` が公開の GitHub Releases API
      （`api.github.com/repos/Tokfuel/Tokfuel/releases/latest`）を起動時に 1 回、以後 24 時間
      ごとにポーリングして新しいバージョンを検知する。リリースアセットのダウンロードは、
      ユーザーがポップオーバーのフッターで「アップデート」ボタンを押したときだけ GitHub から
      行う。これらのリクエストに使用状況データ、トランスクリプト、識別子は載らない。
   5. **配布ビルドのみ**（`Scripts/release.sh` の `-DTOKFUEL_DISTRIBUTION`）、
      Firebase Crashlytics へクラッシュレポートを送る（同意プロンプトなし。プロンプトや
      コストは載せない）。開発用ビルドでは `FirebaseApp.configure()` を呼ばない。
   6. **配布ビルドかつ**ユーザーが Analytics に同意したときだけ、Firebase Analytics へ
      匿名のアプリ UI イベントを送る（デフォルト OFF。送信面は `AnalyticsService` に集約）。
2. **ゼロセットアップの維持**：アプリは Claude Code のトランスクリプトを直接読む。機能を
   動かすために、フック、外部ツールのインストール、Claude Code 側の設定を要求しない。初回に
   求めるのは見たいプロバイダの選択だけで、答えるまではどのソースも読まない。
3. **retok は無改変で同梱**：`App/TokfuelClaude/Resources/retok.py` と `locales/` は
 © Daiki Matsudate（MIT）。この場で編集せず、変更したい場合は上流へ PR を送る。
 `LICENSE-retok` とアプリ内のクレジット表記は維持する。出所と更新手順は
 [`README-retok.md`](App/TokfuelClaude/Resources/README-retok.md) にある。
4. **python3 は任意の依存**：無い環境では Claude のコスト分析がエラーを表示する。設定、
   プロンプト数、Cursor のフォールバックデータ、メニューバーアプリ本体は動き続けること。
5. **新規パッケージ依存の禁止**：Swift 6 / SwiftUI / macOS 14+、標準 SDK のみ。例外は
   オーナー承認済みの `firebase-ios-sdk`（Analytics と Crashlytics 製品のみ、#22）。

## 検証ゲート

```bash
swift test               # ユニットテスト（App/Tests/UnitTests、Swift Testing）
swift build -c release   # Scripts/build.sh がパッケージする構成
```

CI（[`.github/workflows/ci.yml`](.github/workflows/ci.yml)）が、`App/Tokfuel`・
`App/Tests`・`Package.swift` などを触った PR でユニットテストを実行する（docs / Site
のみの変更では走らない）。リリース構成のビルドは `Scripts/build.sh` / 配布フロー側で確認する。
実行時に見える変更は、実アプリをインストールして観察する。
`bash Scripts/build.sh` が `Tokfuel.app` を `/Applications` に配置して起動する（未検証の動作を
動くと主張せず、組み込みの `verify` スキルで確かめる）。ヘッドレスで検証できるロジック
（`BudgetMonitor` や `RetokReport` のデコードなど）は `App/Tests/UnitTests` にあり、新しい
ロジックにはそこへテストを足す。実ユーザーの状態（`~/Library/Application Support/Tokfuel`）に
触れるテストは書かない。

`PopoverView`、`SettingsView`、`AboutView`、および単独で見せる新規 View（同意ダイアログや
アラートなど）を追加または変更するときは、同じ PR で
`ScreenshotRenderer.allScreens()` のフィクスチャ画面（と
[`ui-preview.yml`](.github/workflows/ui-preview.yml) の `ORDER` / `screen_title` リスト）も
追加または更新して、`ui-preview 📸` ラベルが新しい状態を実際に描画できるようにする。ライブな
シングルトン経由でしか到達できないビュー（ネットワーク応答や実際のインストールパスに依存する
もの）には、`AppSettings.shared` が `prepareDefaults()` からフィクスチャ値を受け取るのと
同じ形で、注入可能なフィクスチャを用意する（`UpdateChecker.preview` を参照）。ダイアログや
パネルの文面は SwiftUI の表示 View に置き、ランタイムとプレビューで同じ View を使う
（`AnalyticsConsentView` を参照）。これを怠ると新しい UI はレビュアーに見えないままになる
（ポップオーバーのアップデートボタンが、TF-0029 のフォローアップまで実際にそうだった）。
実装手順のチェックリストは [`implementation`](.agents/skills/implementation/SKILL.md) スキルに
ある。

## ロードマップの回し方

機能は [Tokfuel/Tokfuel](https://github.com/Tokfuel/Tokfuel/issues) の GitHub Issue として
管理する。新機能は **Proposal**、バグは **Bug report** のテンプレートを使う。ロードマップは
[GitHub Project #1](https://github.com/orgs/Tokfuel/projects/1) からも見える。

このサイクルは [`.agents/skills/`](.agents/skills/) 配下のスキルが回す
（`.claude/skills` `.cursor/skills` `.codex/skills` は正本への symlink。詳細は
[`Docs/handbook/skills.md`](Docs/handbook/skills.md)）。

- **`ideation`**：アイデアを GitHub Issue に仕立てる（起案のみ）。
- **`implementation`**：Issue 番号を起点に実装して出荷する（Issue 本文が仕様）。
- **`task-select`**：オープンな Issue を見渡し、次に実装する項目を選ぶ。
- **`write-adr`**：技術的意思決定を [`Docs/adr/`](Docs/adr/) に起草する（1 決定 = 1 ディレクトリ、
  本文は `NNNN-slug(.ja).md`。型は [`Docs/adr/TEMPLATE/`](Docs/adr/TEMPLATE/)、一覧は
  [`Docs/adr/README.ja.md`](Docs/adr/README.ja.md)）。
- **`create-pr`**：コミット、push、Pull Request 作成（[git-workflow](Docs/handbook/git-workflow.md)）。
- **`auto-create-documentation`**：構成・運用変更を ADR / handbook に記録する。

アーキテクチャ上の決定は [`Docs/adr/NNNN-slug/`](Docs/adr/) に置く（`NNNN-slug.ja.md` と
`NNNN-slug.md`）。ずれたときは日本語を正本とする。大きな方針は Issue（ラベル `ADR 🏯`）
で議論し、合意を ADR に落とす。

## 作業言語

このリポジトリの基本言語は日本語。

- セッションでのやり取り、レビューコメント、AGENTS.md やスキルといった作業文書は日本語で書く。
  文章は [`japanese-tech-writing`](.agents/skills/japanese-tech-writing/SKILL.md) スキルの規範に従う
  （Issue と PR の本文の日本語は敬体、作業規範の文書は常体）。
- **GitHub Issue（新規）**：タイトルは `日本語 / English`。本文は日本語ブロック
  （背景 / 要件 / タスク / 実現可否）のあとに英語ブロック（Background / Requirements /
  Tasks / Feasibility）を置く。正本は日本語。実装方針や関連ファイル一覧は書かない。
  ラベルは**種別**と、当てはまるなら**領域**を必ず自動付与する。
  種別は機能 `enhancement 🚀`、バグ `bugs 🐞`、文書 `docs ✍️`、雑務 `chore 🏠`。
  領域はアプリ `product 🍎`、サイト `web 🌐`、CI / Actions / 配布 `ci ⚙️`
  （領域に当てはまらなければ種別のみ）。急ぐものだけ `high priority 🔥` を付ける
  （低優先度ラベルは使わない）。詳細は [`ideation`](.agents/skills/ideation/SKILL.md) と
  [`.github/ISSUE_TEMPLATE/proposal.md`](.github/ISSUE_TEMPLATE/proposal.md) を参照。
- **GitHub PR（新規）**：タイトルは `日本語 / English`（Issue 実装 PR は先頭に `[TF-NNNN]`）。
  本文は背景 / 変化 / 判断 / 懸念（あれば）＋ Background / Changes / Decisions / Concerns。
  ファイルパスの列挙は diff に任せ、書かない。懸念が無ければその節は削除する。
  ラベルは Issue と同じく種別＋領域を付ける。詳細は
  [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md) を参照。
- コミットメッセージも日本語で書く（形式は「規約」のとおり）。
- README と SECURITY は例外として日英併記を続ける。ユーザーに見える変更では `README.md` と
  `README.ja.md` の両方を更新する。
- コード内のコメントは [コードコメント（`App/`）](#コードコメントapp) に従う。言語は周囲の
  既存コメントに合わせる。
- 英語のみ・旧形式のまま残っている古い Issue / PR は、内容に手を入れる機会に新形式へ寄せれば足りる。
  翻訳だけを目的にした一括の書き換えはしない。

## Git / Pull Request

ブランチ・コミット・PR の手順は [`create-pr`](.agents/skills/create-pr/SKILL.md) と
[Git / PR 運用](Docs/handbook/git-workflow.md) を正本とする。GitHub 上のテンプレートは
[`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md)。

## 変更の記録

構成、CI、運用手順、エージェント規約を変更するときは `auto-create-documentation` スキルを使う。

- 長期的な選択は [`Docs/adr/`](Docs/adr/) に記録する（[`write-adr`](.agents/skills/write-adr/SKILL.md)）。
- 現在の正本・コマンド・手順は [`Docs/handbook/`](Docs/handbook/) に記録する。
- 記録不要な局所修正では、その理由を完了報告に一文で述べる。

詳細は [repository-maintenance.md](Docs/handbook/repository-maintenance.md)。

## 規約

- ブランチは 1 トピックにつき 1 本（`claude/<short-topic>`）。PR は小さく焦点を絞る。
- コミットの subject は 72 文字未満で変更を言い切り、body には理由（why）を書く。
  `feat(<scope>):` のような type プレフィックスは従来どおり使う。ロードマップの Issue を
  実装する PR は、タイトル先頭に `[TF-NNNN]` を付け、続けて `日本語 / English` とする。
- UI の状態は `@MainActor` に置く。`UsageStore` を唯一の情報源に保ち、`PopoverView` は
  純粋な表示層のまま。設定は `AppSettings`（UserDefaults ベース）に置く。
- Git hooks は [`.githooks/`](.githooks/) で管理する。セッション開始時、クローン直後、または
  `.githooks/` に更新があったときは、次で取り込む。

  ```bash
  bash Scripts/setup.sh
  ```

### コードコメント（`App/`）

`App/` 配下の Swift コメントはデフォルトで書かない。書くのは設計判断の根拠（Why / why not）だけに
限る。長期的な方針は [`Docs/adr/`](Docs/adr/) に置き、コメントに溜めない。

してはいけないこと:

- 型・プロパティ・メソッド名から読み取れる説明を書く
- `///` で API ドキュメントのように「何をするか」を列挙する
- 処理の what / how をステップで書く
- `// MARK:` でセクションを区切る（構造がコードから読み取れるとき）
- TF-NNNN や Issue # 番号だけをラベルとして残す
- 変更履歴・実装メモ・「ここを直した」旨を残す
- コードと重複する説明文を増やす
- 根拠のないコメントを「念のため」追加する
- 文の途中で終わる未完のコメントを残す
- テスト名や型名で足りることを `///` で繰り返す

根拠コメントを書いてよいのは、次のような非自明な判断に限る:

- なぜその実装か（代替を選ばなかった理由、制約、互換性）
- なぜ別のやり方をしないか（誤読・デッドロック・データ汚染・表示の壊れ方の防止）
