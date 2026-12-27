import Ignite

struct PrivacyOverviewEN: StaticPage {
    var path = "/docs/privacy"
    var title = "Privacy & network policy — Tokfuel"
    var description = "Tokfuel is local-only. Here's the full list of the few requests it makes and why."
    var layout: DocsLayout { DocsLayout(page: .privacy, language: .en) }

    var body: some HTML {
        VStack(alignment: .leading, spacing: 24) {
            Text("Privacy & network policy").docsTitle()

            Text("""
            Tokfuel never sends usage data — prompts, transcripts, costs, or paths — \
            from any agent off your Mac. That rule has exactly \
            the exceptions below, and nothing else.
            """)
            .foregroundStyle(.secondary)

            List {
                ListItem {
                    Text {
                        Code("ExchangeRateService")
                        " — once a day, unless amounts are shown in US dollars, fetches "
                        "exchange rates from "
                        Link("Frankfurter", target: "https://frankfurter.dev")
                        ". No usage data in the request."
                    }
                }
                ListItem {
                    Text {
                        Code("CursorPricingService")
                        " — once a day, if Cursor is detected on your Mac, fetches "
                        "Cursor's own published price table to correct Cursor cost "
                        "estimates. No usage data is sent; a model without a price is "
                        "shown as unpriced rather than guessed."
                    }
                }
                ListItem {
                    Text {
                        Code("CursorDashboardService")
                        " — if Cursor is installed and you're signed in, calls Cursor's "
                        "own dashboard usage API using the session token Cursor already "
                        "keeps locally. Only an auth header and a date range are sent — "
                        "never prompts or transcripts. If that fails, shows "
                        "what it fetched before."
                    }
                }
                ListItem {
                    Text {
                        Code("UpdateChecker")
                        " — polls the public GitHub Releases API at launch and every hour "
                        "to detect a new version. The release asset itself only "
                        "downloads when you choose Update. No usage data, "
                        "transcripts, or identifiers in these requests."
                    }
                }
                ListItem {
                    Text("""
                    Crash reporting via Firebase Crashlytics — distribution builds \
                    only, no consent prompt, no prompts or costs included. \
                    Development builds never configure Firebase.
                    """)
                }
                ListItem {
                    Text("""
                    Anonymous Firebase Analytics for app-UI events — distribution \
                    builds only. On by default; turn it off from the first screen or in Settings.
                    """)
                }
            }

            Text("""
            Everything else — cost analysis, caps, charts, CSV export — runs \
            entirely on-device by reading usage history the agents \
            already keep on your Mac.
            """)
            .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                Link("Privacy Policy", target: "https://github.com/Tokfuel/Tokfuel/blob/main/Docs/legal/PRIVACY.md")
                    .linkStyle(.underline(.heavy))
                Link("Terms of Use", target: "https://github.com/Tokfuel/Tokfuel/blob/main/Docs/legal/TERMS.md")
                    .linkStyle(.underline(.heavy))
            }
        }
        .frame(maxWidth: 720)
    }
}
