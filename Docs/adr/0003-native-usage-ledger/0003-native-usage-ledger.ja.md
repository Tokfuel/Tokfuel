---
title: "使用履歴を自前の台帳に集計し、メニューとウインドウで見せる"
status: Proposed
proposed: 2026-12-27
accepted:
supersedes:
issue: "#5"
---

# 使用履歴を自前の台帳に集計し、メニューとウインドウで見せる

[English](./0003-native-usage-ledger.md)

## Decision（決定事項）

> アーキテクチャやソリューションの意思決定の内容

### 決定事項

**同梱の retok を外し、各エージェントの履歴を Swift で読んで 1 つの台帳にまとめる。画面は大きなポップオーバーをやめ、メニューとウインドウに分ける。**

| 知りたいこと | 見る場所 |
|---|---|
| 今日は使いすぎか | メニューバーのアイコンと金額 |
| 今日は何に使ったか | アイコンから開く標準のメニュー |
| いつ、何に使ったか | 使用状況のウインドウ |

- 台帳は「1 時間 × エージェント × プロジェクト × モデル」の単位で持つ。期間や切り口を変えても履歴を読み直さない
- 単価はコード内の表に公式ページの値を書く。表に無いモデルは金額を作らず「—」とし、合計に含めない
- 読んだ記録は `~/Library/Application Support/Tokfuel/history/` に最長 2 年残す。会話の内容は残さない
- 見つかったエージェントは設定なしで集計に含め、設定で外せるようにする。外したものは読まない
- 履歴の変化は FSEvents で受け取る。10 分ごとの更新は、通信で取る Cursor と比較の文のために残す

### 比較・検討内容の要約

知りたいことは 3 つで、どれも台帳への問い合わせで答えられる。別プロセスの分析ツールは要らない。

## Context（経緯・背景情報）

> この意思決定が行われる背景、問題点、目的など

### 背景

コストは同梱の Python スクリプト retok が計算していた。表示は 360 × 520 pt のポップオーバーにまとめていた。

### 課題

1. **単価が古く、金額が高めに出ていた**
   - retok は Claude Opus 5.5 を入力 $5・出力 $25 で計算していた。公式の単価は $4・$20 である。ある Mac の実際の履歴では、同じ期間の Claude の合計が $143.58 から $88.77 に下がった。
   - GPT-5.6 は表に無く、前方一致した GPT-5 の単価で計算していた。
2. **過去の合計が減っていく**
   - Claude Code は既定で 30 日を過ぎた履歴を消す。「今年」は残っているぶんの合計でしかなかった。
3. **Python が要る**
   - `python3` の無い Mac ではコストが出ず、App Store への申請も妨げていた（#5）。
4. **ポップオーバーに役割を詰め込んでいた**
   - ひと目で済む確認と、腰を据えた分析が同じ画面にあった。HIG はメニューバーのアイコンからはポップオーバーではなくメニューを出すよう求めている。

## Consideration（比較・検討内容）

> 他に検討した選択肢や検討した内容

### 比較対象: 集計

| 案 | ソリューション | 概要 |
|----|----------------|------|
| 案1 | **現状維持** | retok を子プロセスで動かす |
| 案2 | **自前の台帳** | Swift で読み、結果を保存する |
| 案3 | **別ツールへ置き換え** | ccusage などを同梱する |

| 評価項目 | 案1 現状維持 | 案2 自前の台帳 | 案3 別ツール |
|----------|--------------|----------------|--------------|
| 追加の実行環境 | × Python が要る | ◎ 要らない | × Node などが要る |
| 期間の切り替え | × そのつど再集計 | ◎ 読み直さない | × そのつど再集計 |
| 消えた履歴 | × 失われる | ◎ 残せる | × 失われる |
| 単価の更新 | △ 上流の更新を待つ | ○ 自分で直す。直すと過去分にも効く | △ 上流の更新を待つ |

### 比較対象: 画面

| 案 | ソリューション | 判断 |
|----|----------------|------|
| 案1 | **現状維持** | 不採用。概要と分析が混ざる |
| 案2 | **メニューとウインドウ** | 採用。バッテリーのメニューとスクリーンタイムという、Mac の利用者が知っている型に乗れる |
| 案3 | **720 pt の大きなポップオーバー** | 不採用。HIG は大きすぎるポップオーバーを避けるよう求めている。別のアプリを操作すると閉じるので、見比べる作業にも向かない |

初回にエージェントを選んでもらう画面も試作し、採らなかった。HIG は、自動で分かることを設定として尋ねないよう求めている。

### 総合評価

| 案 | 総合評価 | 判定 |
|----|----------|------|
| 集計 案2: 自前の台帳 | 依存が消え、過去の合計も守れる | **採用** |
| 画面 案2: メニューとウインドウ | 目的ごとに画面が分かれる | **採用** |

## Consequences（結果）

> 予期される結果。意思決定がシステムやプロジェクトに与える影響

### 期待される効果

1. `python3` なしで全機能が動く
2. エージェントを増やすとき、読み取り部分を足すだけで集計と画面に載る
3. 単価を直すと、保存済みの過去分にも効く

### 技術的リスクと対策

| リスク | 内容 | 対策 |
|--------|------|------|
| 単価の陳腐化 | 新しいモデルは表に載るまで金額が出ない | 「—」と表示して気づけるようにする。似た名前の単価は使わない |
| 履歴形式の変更 | 各ツールの保存形式は公開仕様ではない | 読めない DB は未使用と区別して知らせる |
| 実データでの未検証 | OpenCode、GitHub Copilot、Grok Build、Pi は合成した履歴でしか試していない | 利用者の履歴で突き合わせてから Accepted にする |
| 機能の減少 | リング表示、明滅、期間中のプロンプト数、セッション別の表、外観の切り替えを外した | 要望があれば、どの問いに答えるものかを確かめてから戻す |

## References（参照）

> 関連リンク

- Issue: [#5](https://github.com/Tokfuel/Tokfuel/issues/5)、[#169](https://github.com/Tokfuel/Tokfuel/issues/169)
- 関連 ADR: [0002-layer-spm-modules](../0002-layer-spm-modules/0002-layer-spm-modules.ja.md)（層の向きは変えない。取得は `TokfuelAgents` と `TokfuelCursor` にまとめる）
- 単価: [Anthropic](https://platform.claude.com/docs/en/about-claude/pricing)、[OpenAI](https://developers.openai.com/api/docs/pricing)（2026-12-27 に確認）
- HIG: [The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)、[Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers)、[Settings](https://developer.apple.com/design/human-interface-guidelines/settings)、[Charting data](https://developer.apple.com/design/human-interface-guidelines/charting-data)
- usagimaru: [macOS設定ウインドウのガイドライン](https://zenn.dev/usagimaru/articles/b2a328775124ef)、[macOSアプリケーションのUI形態の主な分類](https://zenn.dev/usagimaru/articles/867f57a0acb39c)、[ロジカルなUIデザイン](https://speakerdeck.com/usagimaru/a-logical-approach-to-ui-design-how-to-think-and-engage)、[「ちょっといいUI」を目指す努力](https://speakerdeck.com/usagimaru/striving-for-little-big-details)
- 履歴形式の参考: [T3 Code](https://github.com/pingdotgg/t3code/tree/d2b4e4b2800cad298d1d508390fda68370d7a6d0/packages)
