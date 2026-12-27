<p align="center">
  <img src="Assets/banner.svg" alt="Tokfuel" width="100%"/>
</p>

<h1 align="center">Tokfuel</h1>

<p align="center">
  <strong>See what AI coding costs you — from the menu bar.</strong>
</p>

<p align="center">
  A macOS app (⛽️) that reads the usage history of Claude Code, Codex, and other agents and shows what it cost.<br/>
  No setup. Everything is calculated on your Mac.
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2014%2B-1B1B1F?style=flat-square&logo=apple"/>
  <a href="https://github.com/akidon0000/Tokfuel/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/akidon0000/Tokfuel/actions/workflows/ci.yml/badge.svg"/></a>
  <a href="https://github.com/akidon0000/Tokfuel/releases"><img alt="Release" src="https://img.shields.io/github/v/release/akidon0000/Tokfuel?style=flat-square"/></a>
</p>

<p align="center">
  <a href="https://tokfuel.github.io/Tokfuel/"><strong>Download for macOS</strong></a> ·
  <a href="README.md">English</a> ·
  <a href="README.ja.md">日本語</a>
</p>

---

<p align="center">
  <img src="Assets/screenshot.png" alt="Screenshot of the usage window" width="720"/>
</p>

## Features

- ⛽️ **See at a glance whether you're overspending**

  The menu bar shows today's cost. Set a budget and the fuel pump becomes a tank, filled to
  the level of what remains. It turns orange near the limit and red past it, with a notification.

- 📋 **See what you spent it on, in the menu**

  Click the icon for today's cost, how it compares with your usual spending by this time, and
  the projects that cost the most.

- 📊 **See when and on what, in the window**

  View a day, week, month, or year next to a breakdown by project, model, or agent. Select a
  row to highlight its share in the chart. Click a bar to open that day or month. Press ⇧⌘E to
  export the current period as CSV.

- 🗂 **Keeps counting after history is deleted**

  Claude Code deletes history after 30 days. Tokfuel keeps only the fields it needs for up to
  two years, so comparisons with last month and yearly totals don't shrink. It never stores
  conversation content.

- 💱 **Five currencies**

  US dollars, Japanese yen, euros, British pounds, and Chinese yuan. Other than dollars,
  amounts use the daily rate from [Frankfurter](https://frankfurter.dev).

The app's interface is in Japanese.

### Supported agents

Agents found on your Mac are counted automatically. Turn one off under **エージェント** (Agents) in
Settings and Tokfuel stops reading its data.

| Agent | Reads | Cost |
|---|---|---|
| Claude Code | `~/.claude/projects` | Official API prices |
| Codex | `~/.codex/sessions` | Official API prices |
| GitHub Copilot | `~/.copilot/session-state` | Official API prices |
| Cursor | Cursor's usage API | Cursor's records and published prices |
| OpenCode | Database in `~/.local/share/opencode` | OpenCode's records, or API prices if missing |
| Grok Build | `~/.grok/sessions` | Grok Build's records |
| Pi | `~/.pi/agent/sessions` | Pi's records, or API prices if missing |

Amounts are estimates at public API prices, not what a flat-rate plan bills you. A model with no
known price shows "—" and is left out of the total. Cursor usage covered by your plan isn't
billed, so it isn't counted.

### Network use

Prompts and usage history never leave your Mac. Tokfuel connects only in these cases:

| Destination | When | What is sent |
|---|---|---|
| GitHub Releases | At launch and every hour | Nothing (update check only) |
| Cursor's usage API | When you're signed in to Cursor | Cursor's credentials and a date range |
| Cursor's price table | Once a day, if Cursor is installed | Nothing |
| Frankfurter | Once a day, unless showing US dollars | Nothing |
| Firebase Crashlytics | When a distributed build crashes | Crash diagnostics |
| Firebase Analytics | Distributed builds, only if you allow it | App actions (anonymous) |

See the [Privacy Policy](Docs/legal/PRIVACY.md) and [Terms](Docs/legal/TERMS.md).

## Install

1. Download `Tokfuel-x.y.z.dmg` from the [download page](https://tokfuel.github.io/Tokfuel/) or
   [Releases](https://github.com/akidon0000/Tokfuel/releases).
2. Open it and drag `Tokfuel.app` onto `Applications`.
3. Launch it — releases are signed with a Developer ID and notarized by Apple, so it opens
   with no Gatekeeper warning.

**Requirements**

- macOS 14 or later

**Build from source**

```bash
git clone https://github.com/akidon0000/Tokfuel.git
cd Tokfuel
bash Scripts/build.sh
```

## Architecture

App code lives under [`App/`](App/). SPM targets follow **UI → Store → sources**; the executable wires them ([ADR-0002](Docs/adr/0002-layer-spm-modules/0002-layer-spm-modules.md)). Arrows are import direction.

```mermaid
flowchart TB
  App["Tokfuel<br/>executable + DI"]
  UI["TokfuelUI"]
  Store["TokfuelStore"]
  Settings["TokfuelSettings"]
  Cursor["TokfuelCursor"]
  Agents["TokfuelAgents<br/>history readers"]
  Budget["TokfuelBudget"]
  Analytics["TokfuelAnalytics"]
  Core["TokfuelCore"]

  App --> UI
  App --> Store
  App --> Settings
  App --> Cursor
  App --> Agents
  App --> Budget
  App --> Analytics
  App --> Core

  UI --> Store
  UI --> Settings
  UI --> Budget
  UI --> Core

  Store --> Settings
  Store --> Core

  Cursor --> Core
  Agents --> Core
  Budget --> Core
  Settings --> Core
  Analytics --> Core
```

Data flows **fetch (sources) → shape / aggregate (Store) → present (UI)**. Verification lives under [`App/Tests/`](App/Tests/) (`UnitTests` is what `swift test` runs; TestDocs / E2E are docs or a separate runner). Decisions are recorded in [`Docs/adr/`](Docs/adr/README.md).

## Contributing

PRs welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

- Tests: `swift test`
- Roadmap: [GitHub Issues](https://github.com/Tokfuel/Tokfuel/issues)
- Architecture decisions: [Docs/adr/README.md](Docs/adr/README.md) ([日本語](Docs/adr/README.ja.md))
- Found a vulnerability? Report it privately — see [SECURITY.md](SECURITY.md).

### Contributors

<div id="contributors">
<!-- readme: contributors -start -->
<table>
	<tbody>
		<tr>
            <td align="center">
                <a href="https://github.com/akidon0000">
                    <img src="https://avatars.githubusercontent.com/u/53287375?v=4&s=100" width="100;" alt="akidon0000"/>
                    <br />
                    <sub><b>akidon0000</b></sub>
                </a>
            </td>
            <td align="center">
                <a href="https://github.com/ParkJong-Hun">
                    <img src="https://avatars.githubusercontent.com/u/81838716?v=4&s=100" width="100;" alt="ParkJong-Hun"/>
                    <br />
                    <sub><b>ParkJong-Hun</b></sub>
                </a>
            </td>
            <td align="center">
                <a href="https://github.com/ken-ty">
                    <img src="https://avatars.githubusercontent.com/u/38717219?v=4&s=100" width="100;" alt="ken-ty"/>
                    <br />
                    <sub><b>ken-ty</b></sub>
                </a>
            </td>
		</tr>
	</tbody>
</table>
<!-- readme: contributors -end -->
</div>

## Acknowledgements

- **Cost analysis** — early versions of Tokfuel were built on [retok](https://github.com/d-date/retok) (© [Daiki Matsudate](https://github.com/d-date)).
- **History formats** — informed by the implementation in [T3 Code](https://github.com/pingdotgg/t3code) (MIT License, © T3 Tools Inc.).
- **Interface design** — informed by [usagimaru's articles and talks on macOS](https://zenn.dev/usagimaru) (Japanese).
- **App icon** — designed with [Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer);
  the source document lives in [Tokfuel/icon](https://github.com/Tokfuel/icon).
- **Exchange rates** — [Frankfurter](https://frankfurter.dev).
- **Roadmap conventions** — adapted from [bajutsu](https://github.com/bajutsu-e2e/bajutsu)'s issue-driven development workflow.

## License

[MIT](LICENSE) © [Tokfuel](https://github.com/Tokfuel).
