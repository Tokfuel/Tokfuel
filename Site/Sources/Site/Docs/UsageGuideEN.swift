import Ignite

struct UsageGuideEN: StaticPage {
    var path = "/docs/usage"
    var title = "Usage guide — Tokfuel"
    var description = "How to install Tokfuel and read what it shows you."
    var layout: DocsLayout { DocsLayout(page: .usage, language: .en) }

    var body: some HTML {
        VStack(alignment: .leading, spacing: 24) {
            Text("Usage guide").docsTitle()

            Text("Install").docsSubheading()

            List {
                ListItem {
                    Text {
                        "Download "
                        Link("Tokfuel-x.y.z.dmg", target: "https://github.com/Tokfuel/Tokfuel/releases/latest")
                        " from the download page or GitHub Releases."
                    }
                }
                ListItem { Text("Open it and drag Tokfuel.app onto Applications.") }
                ListItem {
                    Text("""
                    Launch it — releases are signed with a Developer ID and notarized \
                    by Apple, so it opens with no Gatekeeper warning.
                    """)
                }
            }
            .listMarkerStyle(.ordered)

            Text("""
            Requires macOS 14 or later. Nothing else to install.
            """)
            .foregroundStyle(.secondary)

            Text("Check from the menu bar").docsSubheading()

            Text("""
            The remaining limit of each account — Claude, Codex, Cursor, and more — sits in the \
            menu bar. It turns orange at 20% left and red at 5%. Settings can switch it to \
            today's cost or tokens.
            """)
            .foregroundStyle(.secondary)

            Text("Open it for details").docsSubheading()

            Text("""
            Click to open a panel that switches between cost, tokens, and limits. Cost and tokens \
            cover the last 24 hours, 7, 30, or 90 days with breakdowns, and the chart switches \
            between trend, cumulative, and time of day. Limits shows what is left and when it resets, with a mark where \
            even use would put you. The button at the top right narrows everything to chosen \
            accounts. Drag the panel off the menu bar to keep it open while you work.
            """)
            .foregroundStyle(.secondary)

            Text("Separate accounts").docsSubheading()

            Text("""
            Folders you split with CLAUDE_CONFIG_DIR or CODEX_HOME, such as \
            ~/.claude-enterprise, are found automatically as separate accounts. Add folders in \
            other places under アカウント (Accounts) in Settings, where you also choose names, \
            colors, order, and what appears in the menu bar.
            """)
            .foregroundStyle(.secondary)

            Text("Set caps").docsSubheading()

            Text("""
            Under キャップ (Caps) in Settings, choose accounts and models and set a daily, weekly, \
            or monthly limit in cost or tokens. Tokfuel tells you once as you get close and once \
            when you pass it. It never blocks usage.
            """)
            .foregroundStyle(.secondary)

            Text("Supported agents").docsSubheading()

            Text("""
            Claude Code, Codex, Cursor, OpenCode, GitHub Copilot, Grok Build, and Pi. Agents \
            found on your Mac are counted automatically. Turn one off in Settings and Tokfuel \
            stops reading its data.
            """)
            .foregroundStyle(.secondary)

            Text("What the amounts mean").docsSubheading()

            Text("""
            Cost adds up pay-as-you-go accounts only. Flat-rate plans such as Claude Pro or Codex \
            Plus have no per-use price, so Tokfuel shows their tokens and limits instead. If it \
            guessed the billing type wrong, change it under アカウント (Accounts) in Settings. \
            Amounts use public prices or the agent's own records; unknown prices show "—".
            """)
            .foregroundStyle(.secondary)

            Text("Updates").docsSubheading()

            Text("""
            When a newer version exists, a notice appears at the \
            top of the panel. Detection polls GitHub Releases at launch and every hour \
            after; the download starts only when you choose it.
            """)
            .foregroundStyle(.secondary)

            Text("Read more").docsSubheading()

            HStack(spacing: 16) {
                Link("Architecture", target: "\(sitePath)/docs/architecture")
                    .linkStyle(.underline(.heavy))
                Link("Privacy", target: "\(sitePath)/docs/privacy")
                    .linkStyle(.underline(.heavy))
                Link("Feature list on GitHub", target: "https://github.com/Tokfuel/Tokfuel#-features")
                    .linkStyle(.underline(.heavy))
            }
        }
        .frame(maxWidth: 720)
    }
}
