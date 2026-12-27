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
            Today's cost sits next to the ⛽️ icon. Click it for a menu that compares today \
            with your usual spending by this time and lists the projects that cost the most. \
            Set a budget in Settings and the pump fills to the level of what remains. It turns \
            orange near the limit and red past it, with one notification each time.
            """)
            .foregroundStyle(.secondary)

            Text("Explore in the window").docsSubheading()

            Text("""
            Choose 使用状況を表示 (Show Usage) in the menu to open the window. Switch between day, \
            week, month, and year, and use the arrows to move between periods. Break the table \
            down by project, model, or agent. Select a row to highlight its share in the chart, \
            or click a bar to open that day or month. The File menu exports the current period \
            as CSV.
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
            Amounts are estimates at public API prices, not what a flat-rate plan bills you. A \
            model with no known price shows "—" and is left out of the total.
            """)
            .foregroundStyle(.secondary)

            Text("Updates").docsSubheading()

            Text("""
            When a newer version exists, an update item appears in the \
            menu. Detection polls GitHub Releases at launch and every 24 hours \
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
