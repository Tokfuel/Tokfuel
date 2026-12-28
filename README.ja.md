<p align="center">
  <img src="Assets/banner.svg" alt="Tokfuel" width="100%"/>
</p>

<h1 align="center">Tokfuel</h1>

<p align="center">
  <strong>AI コーディングの残りとコストを、メニューバーからひと目で。</strong>
</p>

<p align="center">
  Claude Code や Codex などの上限の残り、コスト、トークン数を見せる macOS アプリ（⛽️）です。<br/>
  セットアップは不要です。集計はすべて Mac の中で行います。
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2014%2B-1B1B1F?style=flat-square&logo=apple"/>
  <a href="https://github.com/akidon0000/Tokfuel/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/akidon0000/Tokfuel/actions/workflows/ci.yml/badge.svg"/></a>
  <a href="https://github.com/akidon0000/Tokfuel/releases"><img alt="Release" src="https://img.shields.io/github/v/release/akidon0000/Tokfuel?style=flat-square"/></a>
</p>

<p align="center">
  <a href="https://tokfuel.github.io/Tokfuel/"><strong>ダウンロード（macOS）</strong></a> ·
  <a href="README.md">English</a> ·
  <a href="README.ja.md">日本語</a>
</p>

---

<p align="center">
  <img src="Assets/screenshot.png" alt="メニューバーから開く使用状況の画面" width="440"/>
</p>

## できること

- ⛽️ **各サービスの残りを、メニューバーでひと目で**

  Claude、Codex、Cursor などの上限の残りを、アカウントごとに並べます。残り 20% でオレンジ、5% で赤になります。
  今日のコストやトークン数に切り替えることもできます。

- 📊 **開けば、上限、コスト、トークンを切り替えて見られる**

  まず上限の画面が開き、5 時間枠や週の枠の残り、回復までの時間、今日の利用がアカウントごとに並びます。
  棒の縦の目印は、均等に使った場合の位置です。目印より短ければ、ペースが速すぎます。
  コストとトークンでは、24 時間、7 日、30 日、90 日の棒グラフと、アカウント、モデル、プロジェクトごとの内訳を見られます。

- 🔎 **会社の分だけ、のように 1 クリックで絞り込む**

  上部に並ぶアカウントのボタンで、見たいアカウントだけをすぐに選べます。3 つの画面すべてに効き、次に開いたときも続きます。

- 💴 **定額と従量を混ぜない**

  コストに出すのは、従量課金のアカウントだけです。定額プランの利用を金額に換算して足すことはしません。

- 👥 **個人用と会社用を分けて数える**

  `CLAUDE_CONFIG_DIR` や `CODEX_HOME` で分けた `~/.claude-enterprise` のようなフォルダを、別のアカウントとして
  自動で見つけます。名前、色、並び順、メニューバーに出すかどうかを変えられます。

- 🔔 **対象を絞ったキャップ**

  「会社の Enterprise だけで月 $250」「Opus だけで 1 日 $20」のように、アカウントとモデルを選んで上限を決められます。
  コストのほかトークン数でも決められ、近づいたときと超えたときに 1 回ずつ知らせます。利用は止めません。

- 🗂 **消えた履歴も数え続ける**

  Claude Code は 30 日を過ぎた履歴を消します。Tokfuel は集計に必要な項目だけを最長 2 年残すので、
  過去の合計が減りません。会話の内容は残しません。

- 💱 **5 つの通貨**

  米ドル、日本円、ユーロ、英ポンド、人民元で表示できます。米ドル以外は
  [Frankfurter](https://frankfurter.dev) のレート（1 日 1 回取得）で換算します。

### 対応するエージェント

見つかったものは自動で集計に入ります。設定の「アカウント」で外すと、そのデータは読みません。

| エージェント | 読むもの | 金額 | 上限の残り |
|---|---|---|---|
| Claude Code | `~/.claude/projects` と `~/.claude.json` | 公式の API 単価で計算 | ○ |
| Codex | `~/.codex/sessions` | 公式の API 単価で計算 | ○ |
| GitHub Copilot | `~/.copilot/session-state` | 公式の API 単価で計算 | — |
| Cursor | Cursor の使用量 API | Cursor の記録と公式価格表 | ○ |
| OpenCode | `~/.local/share/opencode` の DB | OpenCode の記録。無ければ API 単価で計算 | — |
| Grok Build | `~/.grok/sessions` | Grok Build の記録 | — |
| Pi | `~/.pi/agent/sessions` | Pi の記録。無ければ API 単価で計算 | — |

上限の残りは、各エージェントが最後に受け取った値です。Claude Code と Codex は使っている間だけ更新されるので、
30 分より古いときはいつの値かを添えます。

金額は従量課金の分だけを出します。Claude の Pro や Max、Codex の Plus のような定額プランには使ったぶんの額が無いので、
コストに含めず、トークン数と上限で見せます。定額か従量かは契約の種類から自動で見分け、設定で直せます。

従量課金の額は、公式の API 単価で計算するか、エージェント自身の記録を使います。契約ごとの割引は反映しません。
単価が分からないモデルは「—」と表示し、合計に含めません。Cursor でプランの枠内に収まった利用は、請求が
発生しないので数えません。

### 通信

プロンプトや使用履歴を Mac の外へ送ることはありません。iPhone への表示をオンにしたときだけ、要約（上限の残りと今日の使用量）を自分の iCloud に保存します。通信するのは次のときだけです。

| 通信先 | いつ | 送るもの |
|---|---|---|
| GitHub Releases | 起動時と 1 時間ごと | なし（更新の確認だけ） |
| Cursor の使用量 API | Cursor にサインインしているとき | Cursor の認証情報と日付の範囲（利用枠の問い合わせでは認証情報だけ） |
| Cursor の価格表 | Cursor があるとき、1 日 1 回 | なし |
| 自分の iCloud | iPhone への表示をオンにしたときだけ（TestFlight 版） | アカウント名、上限の残り、今日のコストとトークン数 |
| Frankfurter | 米ドル以外の表示のとき、1 日 1 回 | なし |
| Firebase Crashlytics | 配布版がクラッシュしたとき | クラッシュの診断情報 |
| Firebase Analytics | 配布版。はじめから送り、設定でオフにできる | アプリの操作（匿名） |

詳しくは[プライバシーポリシー](Docs/legal/PRIVACY.ja.md)と[利用規約](Docs/legal/TERMS.ja.md)をご覧ください。

## インストール

1. [ダウンロードページ](https://tokfuel.github.io/Tokfuel/)または
   [Releases](https://github.com/akidon0000/Tokfuel/releases) から `Tokfuel-x.y.z.dmg` をダウンロード。
2. 開いて `Tokfuel.app` を `Applications` へドラッグ。
3. そのまま起動できます — リリースは Developer ID 署名済み・Apple による公証済みのため、
   Gatekeeper の警告は出ません。

**動作環境**

- macOS 14 以降

**ソースからビルド**

```bash
git clone https://github.com/akidon0000/Tokfuel.git
cd Tokfuel
bash Scripts/build.sh
```

## アーキテクチャ

アプリ関連は [`App/`](App/) 配下。SPM は **UI → Store → sources** のレイヤーで割り、executable が組み立てる（[ADR-0002](Docs/adr/0002-layer-spm-modules/0002-layer-spm-modules.ja.md)）。矢印は import 方向。

```mermaid
flowchart TB
  App["Tokfuel<br/>executable・DI"]
  UI["TokfuelUI"]
  Store["TokfuelStore"]
  Settings["TokfuelSettings"]
  Cursor["TokfuelCursor"]
  Agents["TokfuelAgents<br/>履歴ファイルの読み取り"]
  Budget["TokfuelBudget"]
  Analytics["TokfuelAnalytics"]
  Core["TokfuelCore"]

  App --> UI
  App --> Store
  App --> Settings
  App --> Cursor
  App --> Agents
  App --> Budget
  App --> Analytics
  App --> Core

  UI --> Store
  UI --> Settings
  UI --> Budget
  UI --> Core

  Store --> Settings
  Store --> Core

  Cursor --> Core
  Agents --> Core
  Budget --> Store
  Budget --> Settings
  Budget --> Core
  Settings --> Core
  Analytics --> Core
```

データの流れは **取得（sources）→ 整形・合算（Store）→ 表示（UI）**。検証物は [`App/Tests/`](App/Tests/)（`UnitTests` が `swift test` の対象。TestDocs / E2E は実行しない／別ランナー）。決定の正本は [`Docs/adr/`](Docs/adr/README.ja.md)。

## コントリビュート

PR 歓迎です — [CONTRIBUTING.md](CONTRIBUTING.md) を参照してください。

- 困ったことや欲しいもの: [フィードバックを送る](https://github.com/Tokfuel/Tokfuel/issues/new?template=feedback.yml)。一言でも歓迎です。
- テスト: `swift test`
- ロードマップ: [GitHub Issues](https://github.com/Tokfuel/Tokfuel/issues)
- アーキテクチャ決定: [Docs/adr/README.ja.md](Docs/adr/README.ja.md)（[English](Docs/adr/README.md)）
- 脆弱性を見つけたときは非公開で報告してください。[SECURITY.ja.md](SECURITY.ja.md) を参照。

### コントリビューター

<div id="contributors">
<!-- readme: contributors -start -->
<table>
	<tbody>
		<tr>
            <td align="center">
                <a href="https://github.com/akidon0000">
                    <img src="https://avatars.githubusercontent.com/u/53287375?v=4&s=100" width="100;" alt="akidon0000"/>
                    <br />
                    <sub><b>akidon0000</b></sub>
                </a>
            </td>
            <td align="center">
                <a href="https://github.com/ParkJong-Hun">
                    <img src="https://avatars.githubusercontent.com/u/81838716?v=4&s=100" width="100;" alt="ParkJong-Hun"/>
                    <br />
                    <sub><b>ParkJong-Hun</b></sub>
                </a>
            </td>
            <td align="center">
                <a href="https://github.com/ken-ty">
                    <img src="https://avatars.githubusercontent.com/u/38717219?v=4&s=100" width="100;" alt="ken-ty"/>
                    <br />
                    <sub><b>ken-ty</b></sub>
                </a>
            </td>
		</tr>
	</tbody>
</table>
<!-- readme: contributors -end -->
</div>

## 謝辞

- **コスト分析** — 初期の Tokfuel は [retok](https://github.com/d-date/retok)（© [Daiki Matsudate](https://github.com/d-date)）に支えられていました。
- **履歴の形式** — [T3 Code](https://github.com/pingdotgg/t3code)（MIT License、© T3 Tools Inc.）の実装を参考にしました。
- **画面の設計** — [usagimaru さんの macOS に関する記事と講演資料](https://zenn.dev/usagimaru)を参考にしました。
- **アプリアイコン** — [Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer) でデザイン。
  ソースドキュメントは [Tokfuel/icon](https://github.com/Tokfuel/icon) にあります。
- **為替レート** — [Frankfurter](https://frankfurter.dev)。
- **ロードマップ規約** — [bajutsu](https://github.com/bajutsu-e2e/bajutsu) の Issue 駆動開発ワークフローを参考に設計。

## ライセンス

[MIT](LICENSE) © [Tokfuel](https://github.com/Tokfuel)
