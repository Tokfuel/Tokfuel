<p align="center">
  <img src="Assets/banner.svg" alt="Tokfuel" width="100%"/>
</p>

<h1 align="center">Tokfuel</h1>

<p align="center">
  <strong>AI コーディングのコストをメニューバーから一目で。</strong>
</p>

<p align="center">
  Claude Code や Codex などの使用履歴を読み、かかったコストを教える macOS アプリ（⛽️）です。<br/>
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
  <img src="Assets/screenshot.png" alt="使用状況ウインドウのスクリーンショット" width="720"/>
</p>

## できること

- ⛽️ **今日は使いすぎか、ひと目で**

  メニューバーに今日のコストを出します。予算を決めると給油機のアイコンがタンクになり、残りの予算だけ
  満ちて見えます。目安に近づくとオレンジ、超えると赤になり、通知でも知らせます。

- 📋 **何に使ったかを、メニューで**

  アイコンをクリックすると、今日のコスト、いつもの同じ時刻との差、コストの大きいプロジェクトが出ます。

- 📊 **いつ、何に使ったかを、ウインドウで**

  日、週、月、年の推移と、プロジェクト、モデル、エージェントごとの明細を並べて見られます。
  表の行を選ぶと、グラフの中のそのぶんに色がつきます。棒をクリックすると、その日や月に入ります。
  ⇧⌘E で、表示中の期間を CSV に書き出せます。

- 🗂 **消えた履歴も数え続ける**

  Claude Code は 30 日を過ぎた履歴を消します。Tokfuel は集計に必要な項目だけを最長 2 年残すので、
  先月との比較や今年の合計が減りません。会話の内容は残しません。

- 💱 **5 つの通貨**

  米ドル、日本円、ユーロ、英ポンド、人民元で表示できます。米ドル以外は
  [Frankfurter](https://frankfurter.dev) のレート（1 日 1 回取得）で換算します。

### 対応するエージェント

見つかったものは自動で集計に入ります。設定の「エージェント」で外すと、そのデータは読みません。

| エージェント | 読むもの | 金額 |
|---|---|---|
| Claude Code | `~/.claude/projects` | 公式の API 単価で計算 |
| Codex | `~/.codex/sessions` | 公式の API 単価で計算 |
| GitHub Copilot | `~/.copilot/session-state` | 公式の API 単価で計算 |
| Cursor | Cursor の使用量 API | Cursor の記録と公式価格表 |
| OpenCode | `~/.local/share/opencode` の DB | OpenCode の記録。無ければ API 単価で計算 |
| Grok Build | `~/.grok/sessions` | Grok Build の記録 |
| Pi | `~/.pi/agent/sessions` | Pi の記録。無ければ API 単価で計算 |

金額は API の公開単価に換算した目安で、定額プランの請求額ではありません。単価が分からないモデルは「—」と
表示し、合計に含めません。Cursor でプランの枠内に収まった利用は、請求が発生しないので数えません。

### 通信

プロンプトや使用履歴を Mac の外へ送ることはありません。通信するのは次のときだけです。

| 通信先 | いつ | 送るもの |
|---|---|---|
| GitHub Releases | 起動時と 1 時間ごと | なし（更新の確認だけ） |
| Cursor の使用量 API | Cursor にサインインしているとき | Cursor の認証情報と日付の範囲 |
| Cursor の価格表 | Cursor があるとき、1 日 1 回 | なし |
| Frankfurter | 米ドル以外の表示のとき、1 日 1 回 | なし |
| Firebase Crashlytics | 配布版がクラッシュしたとき | クラッシュの診断情報 |
| Firebase Analytics | 配布版で、設定で許可したときだけ | アプリの操作（匿名） |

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
  Budget --> Core
  Settings --> Core
  Analytics --> Core
```

データの流れは **取得（sources）→ 整形・合算（Store）→ 表示（UI）**。検証物は [`App/Tests/`](App/Tests/)（`UnitTests` が `swift test` の対象。TestDocs / E2E は実行しない／別ランナー）。決定の正本は [`Docs/adr/`](Docs/adr/README.ja.md)。

## コントリビュート

PR 歓迎です — [CONTRIBUTING.md](CONTRIBUTING.md) を参照してください。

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
