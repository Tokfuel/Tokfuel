# ローカル開発

- 読み手: Tokfuel をビルド・実行する開発者・エージェント
- 前提: macOS 14+、Xcode 16 以上

## 初回セットアップ

```bash
git clone https://github.com/Tokfuel/Tokfuel.git
cd Tokfuel
bash Scripts/setup.sh    # .githooks を core.hooksPath に登録
bash Scripts/swift.sh build
```

Claude Code の transcript が `~/.claude/projects/` にあれば、UI を実データで試せる。

## 日常のコマンド

| コマンド | 用途 |
|---|---|
| `bash Scripts/swift.sh test` | ユニットテスト（`App/Tests/UnitTests`） |
| `bash Scripts/swift.sh build -c release` | リリース構成のビルド |
| `bash Scripts/swift.sh run -c release` | ソースから直接起動 |
| `bash Scripts/build.sh` | `Tokfuel.app` を `/Applications` に配置して起動 |
| `bash Scripts/build.sh --debug` | デバッグビルド（設定のデバッグ節が有効） |
| `bash Scripts/screenshot.sh` | README / Site 用スクリーンショットを再生成 |

## セットアップのお知らせ

`bash Scripts/check-setup.sh` は、済んでいない準備があれば直し方を表示する。エージェントのセッション開始時と、コミット時にも出る（[skills.md](skills.md)）。

## Xcode の選び方

`Scripts/` のビルド用スクリプトは、選択中の Xcode（`xcode-select`、`DEVELOPER_DIR`）が 16 以上で使えればそれを使う。使えなければ、`/Applications` にある 16 以上の Xcode から、正式版の新しい順、次に beta の新しい順で選び、選んだものを表示する。システムの設定は変えない。

`swift` を直接呼ぶときは選び直さない。`invalid active developer path` が出たら `bash Scripts/swift.sh` を使うか、`sudo xcode-select -s <Xcode のパス>` で直す。

## スクリーンショット

`bash Scripts/screenshot.sh` は実 UI から PNG を生成し、次の両方へ書き出す。

- `Assets/screenshot.png`（README）
- `Site/Assets/images/screenshot.png`（GitHub Pages）

UI を変えた PR では、ローカルで生成して両方をコミットする。

## アプリアイコン

デザインの正本は [Tokfuel/icon](https://github.com/Tokfuel/icon)。本リポジトリはエクスポート PNG から ICNS を生成する。

```bash
swift Assets/make-icon.swift
```

## Site

```bash
cd Site && swift run
```

詳細は [Site/DESIGN.ja.md](../../Site/DESIGN.ja.md)。

## 詳細

人間向けの短い入口は [CONTRIBUTING.md](../../CONTRIBUTING.md)。
