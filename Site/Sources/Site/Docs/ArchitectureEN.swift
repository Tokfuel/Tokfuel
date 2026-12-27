import Ignite

struct ArchitectureEN: StaticPage {
    var path = "/docs/architecture"
    var title = "Architecture — Tokfuel"
    var description = "SPM layers (UI → Store → sources), UsageStore, and the per-source services."
    var layout: DocsLayout { DocsLayout(page: .architecture, language: .en) }

    var body: some HTML {
        VStack(alignment: .leading, spacing: 24) {
            Text("Architecture").docsTitle()

            Text("""
            Tokfuel is a SwiftUI menu-bar app with no server component. Every number \
            it shows comes from usage history that Claude Code, Codex, and other agents \
            already keep on your Mac.
            """)
            .foregroundStyle(.secondary)

            Text("SPM layers").docsSubheading()

            Text("""
            App code under App/ is split into SPM targets. Dependencies flow \
            UI → Store → sources; the Tokfuel executable wires the concrete types.
            """)
            .foregroundStyle(.secondary)

            Section {
                Include("architecture.svg")
            }
            .class("tf-arch-diagram")

            List {
                ListItem {
                    Text {
                        Code("TokfuelUI")
                        " — the menu, usage window, and settings"
                    }
                }
                ListItem {
                    Text {
                        Code("TokfuelStore")
                        " — aggregation and UI-facing shaping ("
                        Code("UsageStore")
                        ")"
                    }
                }
                ListItem {
                    Text {
                        Code("TokfuelAgents")
                        " / "
                        Code("TokfuelCursor")
                        " / "
                        Code("TokfuelBudget")
                        " — fetch and domain sources"
                    }
                }
                ListItem {
                    Text {
                        Code("TokfuelSettings")
                        " / "
                        Code("TokfuelAnalytics")
                        " / "
                        Code("TokfuelCore")
                        " — settings, opt-in Analytics, shared types"
                    }
                }
            }

            Text {
                "Data flows fetch → shape / aggregate → present. The decision record is "
                Link("ADR-0002", target: "https://github.com/Tokfuel/Tokfuel/blob/main/Docs/adr/0002-layer-spm-modules/0002-layer-spm-modules.md")
                "; the repository README has the same dependency diagram."
            }
            .foregroundStyle(.secondary)

            Text("UsageLedger: all history in one ledger").docsSubheading()

            Text("""
            UsageLedger (in TokfuelCore) reduces every agent's records to one hour × agent × \
            project × model. Changing the period or grouping is a query on it, never a re-read. \
            UsageStore (in TokfuelStore) owns the ledger and is the one @MainActor object every \
            view reads from.
            """)
            .foregroundStyle(.secondary)

            Text("TranscriptArchive: reading only what's new").docsSubheading()

            Text("""
            TranscriptArchive (in TokfuelAgents) reads only the part of each history file that \
            was added, and keeps the fields needed for totals on your Mac for up to two years. \
            Past totals hold even after an agent deletes old history. FSEvents reports file changes.
            """)
            .foregroundStyle(.secondary)

            Text("ModelPricing: the price table").docsSubheading()

            Text("""
            ModelPricing (in TokfuelCore) holds the official prices. A model missing from it \
            shows "—" and never borrows the price of a similar name. Token counts are what is \
            stored, so correcting a price also corrects past usage.
            """)
            .foregroundStyle(.secondary)

            Text("BudgetMonitor").docsSubheading()

            Text("""
            BudgetMonitor (in TokfuelBudget) watches UsageStore's totals against the \
            monthly and daily limits in AppSettings, and fires a heads-up exactly once \
            each time a threshold is crossed. The alert window itself is assembled by \
            the App / UI side.
            """)
            .foregroundStyle(.secondary)

            Text("Per-source services").docsSubheading()

            List {
                ListItem {
                    Text {
                        Code("CursorDashboardService")
                        " — when Cursor is installed and signed in, calls Cursor's own "
                        "dashboard usage API using the session token Cursor already "
                        "keeps in its local state.vscdb. Falls back to a local SQLite "
                        "token snapshot when signed out or offline."
                    }
                }
                ListItem {
                    Text {
                        Code("CursorPricingService")
                        " — fetches Cursor's own published price table once a day to "
                        "price fallback-path usage. Never guesses a rate for an unpriced "
                        "model; it's shown as unpriced instead."
                    }
                }
                ListItem {
                    Text {
                        Code("ExchangeRateService")
                        " — fetches the USD→JPY rate from Frankfurter once a day, only "
                        "when JPY display is enabled."
                    }
                }
                ListItem {
                    Text {
                        Code("UpdateChecker")
                        " — polls GitHub Releases for a newer version at launch and "
                        "then every 24 hours; downloads only when you click Update."
                    }
                }
                ListItem {
                    Text {
                        Code("CSVExport")
                        " — turns the current period into CSV rows, entirely on-device."
                    }
                }
                ListItem {
                    Text {
                        Code("AnalyticsService")
                        " — the single surface for opt-in, distribution-build-only "
                        "Firebase Analytics events; a no-op everywhere else."
                    }
                }
            }

            Text("The App/ tree").docsSubheading()

            Text("""
            Per ADR-0001, app-related trees live under App/. Site, Docs, and Scripts \
            stay outside. Verification artifacts sit in App/Tests/ beside the SPM \
            layer packages (App/Tokfuel*).
            """)
            .foregroundStyle(.secondary)

            List {
                ListItem {
                    Text {
                        Code("App/Tokfuel*")
                        " — executable and libraries (UI / Store / sources)"
                    }
                }
                ListItem {
                    Text {
                        Code("App/Tests/UnitTests")
                        " — what "
                        Code("swift test")
                        " runs"
                    }
                }
                ListItem {
                    Text {
                        Code("App/Tests/{IntegrationTests,E2E,TestDocs}")
                        " — integration, end-to-end, and scenario docs (see Testing)"
                    }
                }
            }

            Text("Related docs").docsSubheading()

            HStack(spacing: 16) {
                Link("ADR index", target: "\(sitePath)/docs/adr")
                    .linkStyle(.underline(.heavy))
                Link("Tests & verification", target: "\(sitePath)/docs/testing")
                    .linkStyle(.underline(.heavy))
                Link("Browse App/ on GitHub", target: "https://github.com/Tokfuel/Tokfuel/tree/main/App")
                    .linkStyle(.underline(.heavy))
            }
        }
        .frame(maxWidth: 720)
    }
}
