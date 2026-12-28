# Tokfuel プライバシーポリシー

*最終更新: 2026-12-27*

このポリシーは、macOS アプリ Tokfuel がどのデータを読み取り、保存し、送信するかを説明します。Tokfuel の利用者と App Store 審査に向けた文書です。

## 要約

Tokfuel は個人アカウントを持たず、プロンプトやローカルの transcript を送信しません。対応するエージェント（Claude Code、Codex、Cursor、OpenCode、GitHub Copilot、Grok Build、Pi）から読み取った利用データは、原則として Mac の中にとどまります。配布ビルドでは、クラッシュレポートを Firebase Crashlytics へ送ります。匿名の利用状況アナリティクス（Firebase Analytics）もはじめから送りますが、最初に開いた画面か設定でオフにできます。そのほか、為替レート、GitHub Releases への更新確認、Cursor 利用時の価格表とダッシュボード利用量など、限定的で開示済みの通信があります。

## アプリがローカルで読み取るデータ

利用状況を可視化するため、Tokfuel は各エージェントがすでに Mac 上に書き出しているファイルを読み取ります。この Mac で見つかったエージェントは、はじめから集計の対象になります。設定の「アカウント」で外すと、そのデータは読み取りません。

- **Claude Code の履歴**（`~/.claude/projects/` 以下）：時刻、モデル、トークン数、作業フォルダの場所を取り出し、コストを計算します。
- **Claude Code の状態ファイル**（`~/.claude.json`。設定フォルダを分けている場合はその中の `.claude.json`）：上限の残り、契約の種類、モデルの単価だけを取り出します。同じファイルにある名前やメールアドレスは使わず、保存も送信もしません。
- **Cursor のサインイン情報**（`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`、Cursor 導入時のみ）：Cursor の使用量を照会するための認証トークンだけを読み取ります。会話の内容は読み取りません。
- **Codex の履歴**（`~/.codex/sessions/` 以下）：同じ項目と、上限の残りと契約の種類を取り出し、コストを計算します。
- **分けた設定フォルダ**（`~/.claude-*`、`~/.codex-*` と、設定で追加したフォルダ）：Claude Code、Codex と同じ項目を、別のアカウントとして取り出します。
- **OpenCode のデータベース**（`~/.local/share/opencode/`）、**GitHub Copilot**（`~/.copilot/session-state/`）、**Grok Build**（`~/.grok/sessions/`）、**Pi**（`~/.pi/agent/sessions/`）**の履歴**：同じ項目と、記録済みの金額を取り出します。

処理はすべて端末上で行います。エージェントが古い履歴を消したあとも集計できるよう、取り出した項目（時刻、モデル、トークン数、作業フォルダの場所、金額）を `~/Library/Application Support/Tokfuel/history/` に最長 2 年保存します。会話の内容は保存しません。保存した履歴は、設定の「プライバシー」からいつでも削除できます。集計結果や設定、通知の状態といった派生データは `~/Library/Application Support/Tokfuel/` とアプリのユーザーデフォルトにのみ保存し、Firebase へ送る対象にはしません。

現時点で Tokfuel が読み取るのは、上に挙げたツールのローカルファイルです。将来のバージョンで他の AI コーディングツールへの対応を追加する場合も、同様にそれらのローカルファイルを端末上でのみ処理し、対応時にはこのポリシーを更新して対象ツールを明記します。

## 通信

Tokfuel が通信するのは以下のケースのみで、Claude Code の transcript やプロンプトを送信することはありません。

- **為替レート（オプトイン）**：表示通貨を米ドル以外に切り替えると、[Frankfurter API](https://frankfurter.dev)（`api.frankfurter.dev`）から対応する通貨の為替レートを 1 日 1 回まで取得します。利用データ、識別子、Mac 上のコンテンツは一切含みません。通貨が USD（既定値）のままなら、この通信は発生しません。
- **アプリの更新確認（自動）**：アプリ内アップデートを提案するため、`UpdateChecker` が起動時と以後 1 時間ごとに、GitHub の公開 Releases API（`api.github.com`）へ Tokfuel の最新リリースを問い合わせます。リクエストに利用データや識別子は含みません。リリースファイル自体のダウンロードは、画面の**アップデート**を選んだときにのみ行います。TestFlight 版では、この確認を行いません。
- **Cursor の価格表（自動、Cursor 導入時）**：Cursor のコスト見積りを精緻化するため、`CursorPricingService` が `cursor.com/docs/models-and-pricing` から公開価格表を 1 日 1 回取得します。ページ取得のみで、利用データは送信しません。
- **Cursor のダッシュボード利用量（Cursor 導入かつサインイン時）**：`CursorDashboardService` が、Cursor 自身のローカル `state.vscdb` にすでに保存されているセッショントークンを使い、Cursor のダッシュボード利用量 API（`api2.cursor.sh`）を呼び出します。使用量の照会では認証ヘッダーと日付範囲だけを、契約の利用枠の照会では認証ヘッダーだけを送り、プロンプトやローカル transcript は含めません。失敗したときは、前回までに取得した分を表示します。
- **クラッシュレポート（配布ビルド、同意不要）**：GitHub Release や TestFlight など配布用にビルドしたアプリでは、Firebase Crashlytics へクラッシュ時のスタックトレースと端末・OS・アプリバージョンなどの診断情報を送ります。プロンプト、コスト、ファイルパス、transcript は含みません。開発用ビルド（`Scripts/build.sh` や `swift build`）では Firebase を起動せず、この通信は発生しません。
- **利用状況アナリティクス（配布ビルド、オプトアウト可）**：Firebase Analytics へ匿名のアプリ操作イベント（起動、画面の表示、変更した設定の種類など）を送ります。既定値は ON で、最初に開いた画面でお知らせし、その場で断れます。あとから設定の「使用状況の統計を匿名で送信」でもオフにできます。以前のバージョンで断った場合は、OFF のままです。プロンプト、コスト、トークン数、パス、アカウントやキャップの名前、Skill / MCP 名など Claude / Cursor 由来のデータは送りません。OFF のときは Analytics の収集を無効化し、開発用ビルドでは設定に関わらず送りません。

- **iPhone への表示（オプトイン）**：設定の「iPhone に残量を表示する」をオンにすると、アカウント名、エージェントの種類、プランと支払い方、上限の残りと回復時刻、今日のコストとトークン数、Mac の名前を、あなた自身の iCloud（Apple の CloudKit のプライベートデータベース）へ保存し、あなたの iPhone の Tokfuel がそれを読みます。開発者は内容を読めません。プロンプト、transcript、プロジェクト名、ファイルパスは含みません。初期状態はオフで、オフにすると保存した内容を削除します。

一般の Web リクエストと同様、これらの API の運営者は IP アドレスなどの標準的な接続メタデータを技術的に受け取ります。

## Tokfuel がしないこと

- アカウント作成やサインインを求めません。
- 広告やトラッキング（広告 ID の利用）を行いません。
- プロンプト、transcript、プロジェクトパスを外部へ送りません。コスト金額とトークン数は、上の「iPhone への表示」をオンにしたときに、あなた自身の iCloud へ保存する場合を除き、送りません。
- 開発用ビルドから Crashlytics / Analytics を送りません。

## このポリシーの変更

このポリシーは [Tokfuel リポジトリ](https://github.com/Tokfuel/Tokfuel)で管理し、変更はすべて git 履歴で確認できます。収集内容が変わる場合は、その変更を導入するリリースと同時にこのポリシーを改訂します。

## 連絡先

質問や懸念は <akidon0000@gmail.com> まで、または <https://github.com/Tokfuel/Tokfuel/issues> に Issue を立ててください。
