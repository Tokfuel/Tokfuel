# TestFlight への配布

- 読み手: 配布を見る開発者、エージェント
- 目的: main から TestFlight までの流れと、証明書の更新手順の正本（決定の経緯は [ADR-0004](../adr/0004-testflight-sandbox-build/0004-testflight-sandbox-build.ja.md)）

## 普段の流れ

アプリが変わる変更を main にマージすると、[testflight.yml](../../.github/workflows/testflight.yml) が社内テスターへ配る。人の操作は要らない。
版は `Info.plist` のまま、ビルド番号だけを UTC の時刻（`20261227.142230` の形）で増やす。失敗したら Actions の「Run workflow」でやり直す。

| | TestFlight | GitHub Release（DMG） |
|---|---|---|
| 配る時機 | アプリが変わるマージごと | `Info.plist` の版を上げたとき |
| 相手 | App Store Connect の社内テスター | 誰でも |
| 動く場所 | App Sandbox の中 | sandbox なし |
| 更新 | TestFlight が行う | アプリ内の「アップデート」 |
| スクリプト | `Scripts/testflight.sh` | `Scripts/release.sh` |

## 初回と、年 1 回の証明書の更新

1. `asc auth login` と `gh auth login` を済ませる
2. `bash Scripts/setup-testflight-signing.sh` を実行する。証明書 2 つとプロファイルを作り、Secrets に入れる

証明書は 1 年で切れる。期限は自動では知らされない。

| Secret | 中身 |
|---|---|
| `MAS_APP_P12` / `MAS_INSTALLER_P12` | アプリ用と .pkg 用の証明書 |
| `MAS_P12_PASSWORD` | 上の 2 つのパスワード |
| `MAS_PROVISIONING_PROFILE` | Mac App Store 用プロファイル |
| `APP_STORE_CONNECT_*` | 公証と共用の API キー |

## 手元の Mac から送る

Mac 版は `bash Scripts/testflight.sh upload`、iPhone 版は `bash Scripts/testflight-ios.sh upload`。
iPhone 版は Xcode にサインインしたチームのアカウントでプロファイルを作る。CI からの iPhone 版の配布はまだ無い。

## iCloud（iPhone への表示）

コンテナは `iCloud.com.akidon0000.tokfuel`。TestFlight 版は CloudKit の Production を使うので、
レコードの形を変えたら [CloudKit Console](https://icloud.developer.apple.com/) で Production へ反映する。
レコード型 `MacSnapshot` のフィールドは `payload`（Encrypted Bytes）の 1 つ。
Mac 用のプロファイルは、App ID に iCloud を足したあとに作り直す。

## 手元で sandbox の動きを確かめる

```bash
bash Scripts/testflight.sh build   # dist-mas/Tokfuel.app（ad-hoc 署名。何も送らない）
```

ホームのファイルを読む処理を足すときは `UserHome.url` を使う。`homeDirectoryForCurrentUser` は sandbox の中ではコンテナを指し、エラーも出ずに履歴が空になる。

## 制約

- データの置き場所はコンテナの中（`~/Library/Containers/com.akidon0000.tokfuel/`）になる。DMG 版の台帳は引き継がない
- 「フォルダを追加」で選んだホームの外のフォルダは、開き直すと読めなくなる
- 社外テスターへの配布と App Store への提出には Apple の審査がある。ホーム全体の読み取りは一時的な例外の権限なので、そのままでは通らない見込み
