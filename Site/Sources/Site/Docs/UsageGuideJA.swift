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
            macOS 14 以降と、コスト分析用の python3（Xcode Command Line Tools に \
            同梱済み）が必要。python3 が無い場合はコスト分析だけが緩やかに縮退し、 \
            それ以外の機能は動き続ける。
            """)
            .foregroundStyle(.secondary)

            Text("メニューバーの見方").docsSubheading()

            Text("""
            ⛽️ アイコンは今日または今月のコスト、パーセント、リングゲージのいずれかを \
            表示する（設定で選択）。予算のしきい値に近づくとオレンジ、超えると赤に \
            変わる。クリックするとポップオーバーが開き、現在のコスト、今日／今週／ \
            今月／今年の推移チャート、モデル別内訳、高コストのセッションが見られる。
            """)
            .foregroundStyle(.secondary)

            Text("予算").docsSubheading()

            Text("""
            設定で月次・日次の上限を独立に設定できる。しきい値に近づくと、 \
            通知・フローティングアラートウィンドウ・両方のいずれかで一度だけ \
            知らせる。
            """)
            .foregroundStyle(.secondary)

            Text("プロバイダの登録").docsSubheading()

            Text("""
            初回にポップオーバーを開くと、使用量を見るプロバイダを選ぶ画面が出る。 \
            対応するのは Claude、Codex、Cursor、OpenCode、GitHub Copilot、Grok \
            Build、Pi。この Mac に履歴があるものは選択済みで、選ばなかった \
            プロバイダのデータは読まない。あとから設定か、ポップオーバー左上の \
            メニューで変えられる。
            """)
            .foregroundStyle(.secondary)

            Text("""
            Cursor は Cursor 自身のダッシュボード API から取得する。取得できない \
            ときはその旨を表示するので、$0 が「未使用」と誤解されることはない。 \
            GitHub Copilot のように金額の記録が無い利用は「単価不明」と表示し、 \
            合計には足さない。
            """)
            .foregroundStyle(.secondary)

            Text("利用状況のエクスポート").docsSubheading()

            Text("""
            ポップオーバーの ⋯ メニューから、表示中の期間の日次・月次 CSV を \
            書き出せる。期間合計とモデル別コスト内訳も含む。チームの利用額を \
            手動で集計する管理者向けで、それ自体が外部に送信されることはない。
            """)
            .foregroundStyle(.secondary)

            Text("設定でよく触る項目").docsSubheading()

            List {
                ListItem {
                    Text("メニューバー表示 — 今日／今月の金額、パーセント、リングゲージ。")
                }
                ListItem {
                    Text("予算 — 月次・日次の上限と、通知／フローティングアラートの出し方。")
                }
                ListItem {
                    Text("プロバイダ — 集計するプロバイダの登録と解除。")
                }
                ListItem {
                    Text("JPY 表示 — 有効時のみ為替レートを 1 日 1 回取得（利用データは送らない）。")
                }
                ListItem {
                    Text("Analytics — 配布ビルドのみ。同意するまで OFF。送信面は AnalyticsService に集約。")
                }
            }

            Text("アップデート").docsSubheading()

            Text("""
            新しいバージョンがあると、ポップオーバーの上部にアップデートボタンが \
            出る。検知は起動時と以後 24 時間ごとの GitHub Releases ポーリング。 \
            アセットのダウンロードはボタンを押したときだけ。
            """)
            .foregroundStyle(.secondary)

            Text("もっと読む").docsSubheading()

            HStack(spacing: 16) {
                Link("アーキテクチャ", target: "\(sitePath)/ja/docs/architecture")
                    .linkStyle(.underline(.heavy))
                Link("プライバシー", target: "\(sitePath)/ja/docs/privacy")
                    .linkStyle(.underline(.heavy))
                Link("機能一覧（GitHub）", target: "https://github.com/Tokfuel/Tokfuel#-features")
                    .linkStyle(.underline(.heavy))
            }
        }
        .frame(maxWidth: 720)
    }
}
