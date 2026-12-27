import Ignite

struct ArchitectureJA: StaticPage {
    var path = "/ja/docs/architecture"
    var title = "アーキテクチャ — Tokfuel"
    var description = "UI → Store → sources の SPM レイヤーと、UsageStore・各ソースの役割。"
    var layout: DocsLayout { DocsLayout(page: .architecture, language: .ja) }

    var body: some HTML {
        VStack(alignment: .leading, spacing: 24) {
            Text("アーキテクチャ").docsTitle()

            Text("""
            Tokfuel はサーバーを持たないネイティブのメニューバーアプリ。表示する \
            数字は、各エージェントが Mac に残している使用履歴を読んで作る。
            """)
            .foregroundStyle(.secondary)

            Text("SPM レイヤー").docsSubheading()

            Text("""
            アプリ本体は App/ 配下の複数 SPM target に分かれる。依存の向きは \
            UI → Store → sources。executable（Tokfuel）が具象を組み立てる。
            """)
            .foregroundStyle(.secondary)

            Section {
                Include("architecture.svg")
            }
            .class("tf-arch-diagram")
            .attribute("aria-label", "Tokfuel の SPM レイヤー図")

            List {
                ListItem {
                    Text {
                        Code("TokfuelUI")
                        " — メニュー、使用状況のウインドウ、設定"
                    }
                }
                ListItem {
                    Text {
                        Code("TokfuelStore")
                        " — 合算と UI 向け整形（"
                        Code("UsageStore")
                        "）"
                    }
                }
                ListItem {
                    Text {
                        Code("TokfuelAgents")
                        " / "
                        Code("TokfuelCursor")
                        " / "
                        Code("TokfuelBudget")
                        " — 取得・判定などの sources"
                    }
                }
                ListItem {
                    Text {
                        Code("TokfuelSettings")
                        " / "
                        Code("TokfuelAnalytics")
                        " / "
                        Code("TokfuelCore")
                        " — 設定、任意の Analytics、横断型"
                    }
                }
            }

            Text {
                "データの流れは取得 → 整形・合算 → 表示。決定の正本は "
                Link("ADR-0002", target: "https://github.com/Tokfuel/Tokfuel/blob/main/Docs/adr/0002-layer-spm-modules/0002-layer-spm-modules.ja.md")
                "。リポジトリ README にも同じ依存図がある。"
            }
            .foregroundStyle(.secondary)

            Text("UsageLedger：全履歴を畳んだ台帳").docsSubheading()

            Text("""
            UsageLedger（TokfuelCore）は、全エージェントの記録を「1 時間 × エージェント × \
            プロジェクト × モデル」に畳んだもの。期間や切り口を変えても履歴は読み直さず、 \
            ここへの問い合わせだけで答える。UsageStore（TokfuelStore）がこれを持ち、全ビューが \
            参照する唯一の @MainActor オブジェクトになる。
            """)
            .foregroundStyle(.secondary)

            Text("TranscriptArchive：履歴を追記分だけ読む").docsSubheading()

            Text("""
            TranscriptArchive（TokfuelAgents）は、履歴ファイルの増えた部分だけを読み、集計に \
            要る項目を Mac の中に最長 2 年残す。エージェントが古い履歴を消しても、過去の合計は \
            変わらない。ファイルの変化は FSEvents で受け取る。
            """)
            .foregroundStyle(.secondary)

            Text("ModelPricing：単価表").docsSubheading()

            Text("""
            ModelPricing（TokfuelCore）は公式ページの単価を持つ。表に無いモデルは「—」とし、 \
            似た名前の単価では代用しない。保存するのはトークン数なので、単価を直すと過去分にも効く。
            """)
            .foregroundStyle(.secondary)

            Text("BudgetMonitor").docsSubheading()

            Text("""
            BudgetMonitor（TokfuelBudget）は UsageStore の合計値を AppSettings の月次・日次の \
            上限と突き合わせ、しきい値を超えるたびに一度だけ知らせる。アラートウィンドウの \
            表示は App / UI 側が組み立てる。
            """)
            .foregroundStyle(.secondary)

            Text("ソース別の Service").docsSubheading()

            List {
                ListItem {
                    Text {
                        Code("CursorDashboardService")
                        " — Cursor がインストール済みでサインインもされていれば、"
                        "Cursor が state.vscdb に保持済みのセッショントークンを使って "
                        "Cursor 自身のダッシュボード使用量 API を呼ぶ。サインアウトや "
                        "オフライン時はローカル SQLite のトークンスナップショットへ "
                        "フォールバックする。"
                    }
                }
                ListItem {
                    Text {
                        Code("CursorPricingService")
                        " — Cursor 自身が公開する価格表を 1 日 1 回取得し、"
                        "フォールバック経路の利用を補正する。価格を引けないモデルは "
                        "当て推量のレートを使わず、単価不明として扱う。"
                    }
                }
                ListItem {
                    Text {
                        Code("ExchangeRateService")
                        " — JPY 表示を有効にしたときだけ、Frankfurter から USD→JPY "
                        "レートを 1 日 1 回取得する。"
                    }
                }
                ListItem {
                    Text {
                        Code("UpdateChecker")
                        " — 起動時と以後 24 時間ごとに GitHub Releases をポーリングし、"
                        "新しいバージョンを検知する。リリースアセットのダウンロードは "
                        "アップデートボタンを押したときだけ。"
                    }
                }
                ListItem {
                    Text {
                        Code("CSVExport")
                        " — 表示中の期間の明細を、端末上だけで CSV に変換する。"
                    }
                }
                ListItem {
                    Text {
                        Code("AnalyticsService")
                        " — オプトイン・配布ビルド限定の Firebase Analytics イベント"
                        "送信を一元化する窓口。それ以外のビルドでは何もしない。"
                    }
                }
            }

            Text("App/ の木").docsSubheading()

            Text("""
            ADR-0001 により、アプリ関連は App/ 配下に集約する。Site・Docs・Scripts は \
            対象外。検証物は App/Tests/ にまとめ、本体の SPM レイヤー（App/Tokfuel*）と \
            並べる。
            """)
            .foregroundStyle(.secondary)

            List {
                ListItem {
                    Text {
                        Code("App/Tokfuel*")
                        " — executable と各 library（UI / Store / sources）"
                    }
                }
                ListItem {
                    Text {
                        Code("App/Tests/UnitTests")
                        " — "
                        Code("swift test")
                        " の対象"
                    }
                }
                ListItem {
                    Text {
                        Code("App/Tests/{IntegrationTests,E2E,TestDocs}")
                        " — 結合・通し・シナリオ設計（役割はテストページを参照）"
                    }
                }
            }

            Text("関連ドキュメント").docsSubheading()

            HStack(spacing: 16) {
                Link("ADR 一覧", target: "\(sitePath)/ja/docs/adr")
                    .linkStyle(.underline(.heavy))
                Link("テストと検証", target: "\(sitePath)/ja/docs/testing")
                    .linkStyle(.underline(.heavy))
                Link("GitHub で App/ を見る", target: "https://github.com/Tokfuel/Tokfuel/tree/main/App")
                    .linkStyle(.underline(.heavy))
            }
        }
        .frame(maxWidth: 720)
    }
}
