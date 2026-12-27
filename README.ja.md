<p align="center">
  <img src="Assets/banner.svg" alt="Tokfuel" width="100%"/>
</p>

<h1 align="center">Tokfuel</h1>

<p align="center">
  <strong>AI コーディングのコストをメニューバーから一目で。</strong>
</p>

<p align="center">
  macOS 向けの軽量な SwiftUI メニューバーアプリ（⛽️）です。<br/>
  Claude Code が <code>~/.claude/projects/</code> に書き出すトランスクリプトを読み、<br/>
  （Codex、Cursor、OpenCode、GitHub Copilot、Grok Build、Pi も選んで足せます。）<br/>
  今日・期間のコストを表示します。初回に見たいプロバイダを選ぶだけで、すべて Mac の中で完結します。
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
  <img src="Assets/screenshot.png" alt="ポップオーバーのスクリーンショット" width="560"/>
</p>

## 特長

- 💵 **コストが一目で**

  期間の合計とプロバイダ別のコスト、日別/累積グラフ（今日 / 今週 / 今月 / 今年の暦窓。週の始まりは設定で土・日・月を選択）。処理トークンとキャッシュの内訳、モデル別・日別・セッション別の表。予算が暦月で表示が「今月」のときは上限の参照線、それ以外の暦月予算では月末着地の目安が出ます。

- 🧩 **プロバイダを選んで登録**

  初回にポップオーバーを開くと、見たいプロバイダを選ぶ画面が出ます。この Mac に履歴があるものは
  選択済みです。選ばなかったプロバイダのデータは読みません。あとから設定の「プロバイダ」か、
  ポップオーバー左上のメニューで変えられます。

  | プロバイダ | 読むもの | 金額 |
  |---|---|---|
  | Claude | `~/.claude/projects` | retok の価格表で推定 |
  | Codex | `~/.codex/sessions` | retok の価格表で推定 |
  | Cursor | Cursor の使用量 API | Cursor の記録と公式価格表 |
  | OpenCode | `~/.local/share/opencode` の DB | OpenCode が記録した金額 |
  | Grok Build | `~/.grok/sessions` | Grok Build が記録した金額 |
  | Pi | `~/.pi/agent/sessions` | Pi が記録した金額 |
  | GitHub Copilot | `~/.copilot/session-state` | なし（トークン数だけ） |

  履歴に金額が無い利用は、推測の単価で埋めずに「単価不明」と表示し、合計にも足しません。

- 🖱️ **Cursor も**

  Cursor がインストールされていてログイン済みなら、Cursor 自身のダッシュボード API から
  今日の使用量を取り、同じ合計とグラフに含めます（Cursor がディスクに持つセッションを
  使うだけで、トークンの手貼りは不要です）。オフラインや未ログインのときはローカルの
  トークンスナップショットに落ちます（Cursor 3.x では下限推定になりがちです）。その場合は
  ポップオーバーがその旨を出すので、0 円を「使っていない」と読み違えません。プランの枠内で
  請求が発生しない利用（ダッシュボードの Cost 列が「-」の分）は実際に請求されないので、
  金額に足しません。金額欄が読めないイベントは、ローカル経路と同じように Cursor 公式の
  価格表から金額を出します。価格表に無いモデルは当て推量の単価を作らず 0 円のままです。
  サインイン切れが
  原因のときは Cursor を前面に出すボタンが出ます。サインインは Cursor 自身の画面で行い、
  Tokfuel は新しいセッションを拾い直すだけです。
  フォールバック用の価格表は公式公開表から 1 日 1 回更新します。
  「高コストのセッション」には Cursor の会話も Claude と並べて出します
  （会話単位の内訳はダッシュボード API に無いため、ローカルデータベースから起こした推定です）。

- 🤖 **Codex も**

  Codex CLI のセッションログ（`~/.codex/sessions/`）があれば、同梱の retok スクリプトが
  持つ Codex 向け価格表でコストを見積り、専用の色とモデル別の行で表示します。

- 🚨 **予算**

  月と 1 日の上限を独立に設定。
  上限が近づくと ⛽️ アイコンがオレンジ、超過で赤になって知らせます。
  知らせ方は通知・アラートウィンドウ（全画面の Space でも前面に出ます）・両方から選べます。
  どれを選んでも、出るのはレベルが上がったときの 1 回だけです。

- 📊 **メニューバー表示**

  見る指標（今日、今月、両方、プロンプト数）と見せ方（金額、パーセント、リング、
  リング + パーセント、アイコンのみ）を組み合わせて選べます。「予算までの残り」も選択できます。
  パーセントとゲージの分母は、予算上限か過去 30 日の日次平均です。
  ゲージの形はリング（⛽️ アイコンと並べる／置き換える）か、⛽️ アイコン自身が下から
  塗り上がるタンクから選べます。予算内は青、しきい値でオレンジ、超過で赤になり、
  今日と今月は別々に色が変わります。金額はプロバイダ別に並べることもできます。設定にプレビュー付き。

- ⚡ **使用中は追従**

  何も動いていないときの更新は 10 分間隔です。今日のコストが動いた瞬間から 5 分間だけ
  1 分間隔に上げ（動くたびに 5 分へ延長）、その間は ⛽️ アイコンが明滅して追従中であることを
  示します。通信は増えません。速める動作と明滅はそれぞれ設定でオフにでき、低電力モードと
  「視差効果を減らす」が有効なときは明滅しません。

- 🎨 **外観**

  設定でシステム / ライト / ダークを選べます。ポップオーバー、設定、About に効き、
  「システム」は macOS の外観に追従します。

- 💱 **ドル / 日本円**

  予算入力を含む全金額の通貨を切り替え。
  レートは [Frankfurter](https://frankfurter.dev) から 1 日 1 回取得します。

- 🔄 **アプリ内アップデート**

  起動時と以後 24 時間ごとに [GitHub Releases](https://github.com/akidon0000/Tokfuel/releases)
  へ新しいバージョンがないか確認し、見つかるとポップオーバーの ⋯ の隣に「アップデート」
  ボタンを出します。ワンクリックでリリースをダウンロードして署名を検証し、アプリを
  差し替えて再起動します。

- 📤 **CSV 書き出し**

  ポップオーバーの ⋯ メニューに「日別」「月別」2 つの書き出し項目があり、表示中の期間を
  CSV に保存します。日別は 1 行 1 日（日付・コスト・出力トークン数）、月別は同じ値を
  暦月単位で合算して 1 行 1 か月にします。どちらも期間合計（プロンプト数・API
  リクエスト数・キャッシュヒット率）とモデル別のコスト内訳を添えます。すべて retok の
  レポートに元からある値で、新しい走査はしません。チームの支出を手元で集計したい
  管理者向けの機能で（各メンバーが書き出したファイルを共有する運用を想定）、
  書き出し自体はどこにも送信しません。

- 🔒 **ローカルファースト**

  プロンプトと transcript は Mac から出しません。通信するのは為替レート取得（オプトイン）、
  GitHub Releases への更新確認（起動時と以後 24 時間ごと。リリースファイルのダウンロードは
  アップデートを押したときだけ）、Cursor 導入時の価格表の 1 日 1 回の更新、Cursor ログイン時の
  ダッシュボード使用量照会（認証と日付範囲のみ。プロンプト本文は送りません）、**配布ビルド**での
  Crashlytics クラッシュレポート（同意プロンプトなし）、および設定で許可したときだけの
  匿名 Firebase Analytics（アプリ UI 操作）です。開発用ビルドでは Firebase を起動しません。
  詳細は[プライバシーポリシー](Docs/legal/PRIVACY.ja.md)と[利用規約](Docs/legal/TERMS.ja.md)へ。

## インストール

1. [ダウンロードページ](https://tokfuel.github.io/Tokfuel/)または
   [Releases](https://github.com/akidon0000/Tokfuel/releases) から `Tokfuel-x.y.z.dmg` をダウンロード。
2. 開いて `Tokfuel.app` を `Applications` へドラッグ。
3. そのまま起動できます — リリースは Developer ID 署名済み・Apple による公証済みのため、
   Gatekeeper の警告は出ません。

**動作環境**

- macOS 14 以降
- コスト分析に `python3`（Xcode Command Line Tools に同梱）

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
  Claude["TokfuelClaude"]
  Cursor["TokfuelCursor"]
  Codex["TokfuelCodex"]
  Agents["TokfuelAgents<br/>OpenCode・Copilot・Grok・Pi"]
  Budget["TokfuelBudget"]
  Analytics["TokfuelAnalytics"]
  Core["TokfuelCore"]

  App --> UI
  App --> Store
  App --> Settings
  App --> Claude
  App --> Cursor
  App --> Codex
  App --> Agents
  App --> Budget
  App --> Analytics
  App --> Core

  UI --> Store
  UI --> Settings
  UI --> Core

  Store --> Settings
  Store --> Claude
  Store --> Cursor
  Store --> Codex
  Store --> Budget
  Store --> Core

  Claude --> Core
  Cursor --> Core
  Codex --> Core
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

- **コスト分析** — [retok](https://github.com/d-date/retok) を無改変で同梱。
  © [Daiki Matsudate (@d-date)](https://github.com/d-date)、[MIT License](App/TokfuelClaude/Resources/LICENSE-retok)。
- **アプリアイコン** — [Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer) でデザイン。
  ソースドキュメントは [Tokfuel/icon](https://github.com/Tokfuel/icon) にあります。
- **使用量画面のデザインと各プロバイダの履歴形式** — [T3 Code](https://github.com/pingdotgg/t3code)（MIT License、© T3 Tools Inc.）を参考に SwiftUI で実装。
- **為替レート** — [Frankfurter](https://frankfurter.dev)。
- **ロードマップ規約** — [bajutsu](https://github.com/bajutsu-e2e/bajutsu) の Issue 駆動開発ワークフローを参考に設計。

## ライセンス

[MIT](LICENSE) © [Tokfuel](https://github.com/Tokfuel)
