import Ignite

struct UsageGuideJA: StaticPage {
    var path = "/ja/docs/usage"
    var title = "使い方ガイド — Tokfuel"
    var description = "Tokfuel のインストール方法と、表示される内容の読み方。"
    var layout: DocsLayout { DocsLayout(page: .usage, language: .ja) }

    var body: some HTML {
        VStack(alignment: .leading, spacing: 24) {
            Text("使い方ガイド").docsTitle()

            Text("インストール").docsSubheading()

            List {
                ListItem {
                    Text {
                        "ダウンロードページか "
                        Link("GitHub Releases", target: "https://github.com/Tokfuel/Tokfuel/releases/latest")
                        " から Tokfuel-x.y.z.dmg を取得する。"
                    }
                }
                ListItem { Text("開いて Tokfuel.app を Applications にドラッグする。") }
                ListItem {
                    Text("""
                    起動する — リリースは Developer ID 署名・Apple の公証済みなので \
                    Gatekeeper の警告なしに開く。
                    """)
                }
            }
            .listMarkerStyle(.ordered)

            Text("""
            macOS 14 以降が必要。ほかに入れるものは無い。
            """)
            .foregroundStyle(.secondary)

            Text("メニューバーで確かめる").docsSubheading()

            Text("""
            ⛽️ アイコンの横に今日のコストが出る。クリックするとメニューが開き、いつもの同じ \
            時刻との差と、今日コストの大きいプロジェクトが分かる。設定で予算を決めると、 \
            給油機が残りの予算だけ満ちて見える。目安に近づくとオレンジ、超えると赤になり、 \
            それぞれ 1 回だけ知らせる。
            """)
            .foregroundStyle(.secondary)

            Text("ウインドウで調べる").docsSubheading()

            Text("""
            メニューの「使用状況を表示」でウインドウが開く。日、週、月、年を切り替え、矢印で \
            前後の期間へ動く。表はプロジェクト、モデル、エージェントで分けられる。行を選ぶと \
            グラフの中のそのぶんに色がつき、棒をクリックするとその日や月に入る。「ファイル」 \
            メニューから、表示中の期間を CSV に書き出せる。
            """)
            .foregroundStyle(.secondary)

            Text("対応するエージェント").docsSubheading()

            Text("""
            Claude Code、Codex、Cursor、OpenCode、GitHub Copilot、Grok Build、Pi に対応する。 \
            見つかったものは自動で集計に入り、設定の「エージェント」で外せる。外したものの \
            データは読まない。
            """)
            .foregroundStyle(.secondary)

            Text("金額の意味").docsSubheading()

            Text("""
            金額は API の公開単価に換算した目安で、定額プランの請求額ではない。単価が \
            分からないモデルは「—」と表示し、合計に含めない。
            """)
            .foregroundStyle(.secondary)

            Text("アップデート").docsSubheading()

            Text("""
            新しいバージョンがあると、メニューにアップデートの項目が \
            出る。検知は起動時と以後 24 時間ごとの GitHub Releases ポーリング。 \
            ダウンロードは項目を選んだときだけ。
            """)
            .foregroundStyle(.secondary)

            Text("もっと読む").docsSubheading()

            HStack(spacing: 16) {
                Link("アーキテクチャ", target: "\(sitePath)/ja/docs/architecture")
                    .linkStyle(.underline(.heavy))
                Link("プライバシー", target: "\(sitePath)/ja/docs/privacy")
                    .linkStyle(.underline(.heavy))
                Link("機能一覧（GitHub）", target: "https://github.com/Tokfuel/Tokfuel/blob/main/README.ja.md")
                    .linkStyle(.underline(.heavy))
            }
        }
        .frame(maxWidth: 720)
    }
}
