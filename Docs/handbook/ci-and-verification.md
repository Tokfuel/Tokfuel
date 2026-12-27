# CI と検証

- 読み手: PR を出す開発者・エージェント
- 目的: ローカルと GitHub Actions の検証ゲートを揃える

## ローカル（必須）

```bash
swift test
swift build -c release
```

UI や配布に触れた変更では、必要に応じて `bash Scripts/build.sh` や `bash Scripts/screenshot.sh` も実行する。

## GitHub Actions

| Workflow | トリガー | 内容 |
|---|---|---|
| [ci.yml](../../.github/workflows/ci.yml) | `App/**` 等の変更 | macOS 上で `swift test`。配布物を組み立て、起動するところまで確かめる |
| [site-ci.yml](../../.github/workflows/site-ci.yml) | `Site/**` の変更 | Site のビルド |
| [ui-preview.yml](../../.github/workflows/ui-preview.yml) | ラベル `ui-preview 📸` | メニューバー、使用状況、設定などの画像プレビュー |
| [bump-version.yml](../../.github/workflows/bump-version.yml) | 毎朝 5:00 / 手動 | 版を上げる PR を開く（定期実行は、前回のリリースからアプリが変わった日だけ） |
| [release.yml](../../.github/workflows/release.yml) | `Info.plist` が main で変わったとき | 配布ビルド・起動確認・公証・GitHub Release |
| [testflight.yml](../../.github/workflows/testflight.yml) | アプリが変わる変更が main に入ったとき / 手動 | sandbox 版を TestFlight へ配る（[testflight.md](testflight.md)） |

`ci.yml` は path filter 付きのため、docs / Site だけの PR では Unit Test ジョブが走らない（未起動は Expected）。

## リリース

1. `bump-version.yml` が版を上げる PR を開く。minor / major は Actions から手動で選ぶ
2. 出荷してよければ PR をマージする。見送るなら閉じる（次にアプリが変わるまで開き直さない）
3. `release.yml` がテスト、組み立て、起動確認、公証を通してから、タグと GitHub Release を作る

自動マージはしない。main は承認を必須にしていて、`GITHUB_TOKEN` でのマージは `release.yml` も起動しない。
途中で失敗した版はタグが付かないので、直してからジョブを再実行すればよい。

## UI 変更の追加要件

表示を変える PR では、同じ差分で次も更新する。

- `ScreenshotRenderer.screens` の画面（README 用も同じ仕組みで撮る）
- [ui-preview.yml](../../.github/workflows/ui-preview.yml) の `ORDER` / `screen_title`
- Point-Free VRT 参考画像（`SNAPSHOT_TESTING_RECORD=all swift test --filter MatchesReference`）

詳細は [AGENTS.md](../../AGENTS.md) の検証ゲート節と [implementation](../../.agents/skills/implementation/SKILL.md) スキル。

## TestDocs

シナリオの正本は [`App/Tests/TestDocs/`](../../App/Tests/TestDocs/)。作業規範は [`AGENTS.md`](../../App/Tests/TestDocs/AGENTS.md)。
