# 手元の Mac から配布する

- 読み手: 配布を行う管理者と AI エージェント
- 目的: GitHub Actions の [`release.yml`](../../.github/workflows/release.yml) を使えないときに、同じ手順を手元で行う

通常の配布は、版を上げる PR のマージで `release.yml` が行う（[ci-and-verification.md](ci-and-verification.md)）。

## コマンド

```bash
bash Scripts/release-local.sh             # 公証済み DMG を dist/ に作る。公開しない
bash Scripts/release-local.sh --publish   # 続けてタグと GitHub Release を作る
bash Scripts/release-local.sh --rebuild   # 出荷済みの版で DMG を作る（動作確認用）
```

版は `Info.plist` の値を使う。同じタグが origin にあれば何もしないで終わる。
`--publish` は、作業ツリーがきれいで `HEAD` が `origin/main` と同じときだけ動く。

CI との違いは次のとおり。

- README と Site のスクリーンショットを更新する PR は作らない。
- 起動確認は一時的な HOME で行う。
- `--publish` を付けないビルドは、dSYM を Crashlytics に送らない。

## Mac の準備

| 必要なもの | 内容 |
|---|---|
| Xcode | `release.sh` がユニバーサルビルドする |
| `gh` | `--publish` のときだけ、書き込み権限で認証しておく |
| Developer ID Application 証明書 | Team `XSC9AJPSP3`。秘密鍵がログインキーチェーンにあること。作れるのは Account Holder だけ |
| App Store Connect API キー | `APP_STORE_CONNECT_KEY_ID`、`APP_STORE_CONNECT_ISSUER_ID`、`APP_STORE_CONNECT_KEY_PATH`。未設定なら `~/.asc/config.json` を読む |
| Finder の操作許可 | DMG のレイアウトに使う。システム設定の「プライバシーとセキュリティ」→「オートメーション」 |

画面にログインした状態で実行する。初回は Finder の操作と、署名鍵の利用を尋ねるダイアログが出る。
