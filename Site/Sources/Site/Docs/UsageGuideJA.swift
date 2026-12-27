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
            Claude、Codex、Cursor などの上限の残りが、アカウントごとに並ぶ。残り 20% で \
            オレンジ、5% で赤になる。設定で、今日のコストかトークン数に切り替えられる。
            """)
            .foregroundStyle(.secondary)

            Text("開いて詳しく見る").docsSubheading()

            Text("""
            クリックすると、コスト、トークン、上限を切り替えられる画面が開く。コストとトークンは \
            24 時間、7 日、30 日、90 日の棒グラフと内訳で、棒を指すとその時間や日の値が出る。 \
            上限には残りと回復までの時間が並び、縦の目印は均等に使った場合の位置を示す。 \
            右上のボタンで、会社のアカウントだけのように絞り込める。画面をドラッグして \
            切り離すと、ほかの作業中も出したままにできる。
            """)
            .foregroundStyle(.secondary)

            Text("アカウントを分ける").docsSubheading()

            Text("""
            CLAUDE_CONFIG_DIR や CODEX_HOME で分けた ~/.claude-enterprise のようなフォルダは、 \
            別のアカウントとして自動で見つかる。別の場所にあるフォルダは設定の「アカウント」で \
            足す。名前、色、並び順、メニューバーに出すかどうかも同じ画面で決める。
            """)
            .foregroundStyle(.secondary)

            Text("キャップを決める").docsSubheading()

            Text("""
            設定の「キャップ」で、アカウントとモデルを選んで 1 日、1 週間、1 か月の上限を決める。 \
            コストでもトークン数でもよい。目安に近づいたときと超えたときに 1 回ずつ知らせる。 \
            エージェントの利用は止めない。
            """)
            .foregroundStyle(.secondary)

            Text("対応するエージェント").docsSubheading()

            Text("""
            Claude Code、Codex、Cursor、OpenCode、GitHub Copilot、Grok Build、Pi に対応する。 \
            見つかったものは自動で集計に入り、設定の「アカウント」で外せる。外したものの \
            データは読まない。
            """)
            .foregroundStyle(.secondary)

            Text("金額の意味").docsSubheading()

            Text("""
            コストは従量課金のアカウントだけを足す。Claude の Pro や Codex の Plus のような定額プランは \
            使ったぶんの額が無いので、トークン数と上限で見せる。見分けが違うときは設定の「アカウント」で \
            直せる。額は公開単価か、エージェント自身の記録による。単価が分からないモデルは「—」とする。
            """)
            .foregroundStyle(.secondary)

            Text("アップデート").docsSubheading()

            Text("""
            新しいバージョンがあると、開いた画面の上に知らせが \
            出る。検知は起動時と以後 1 時間ごとの GitHub Releases ポーリング。 \
            ダウンロードは「アップデート」を選んだときだけ。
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
