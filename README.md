<p align="center">
  <img src="Assets/banner.svg" alt="Tokfuel" width="100%"/>
</p>

<h1 align="center">Tokfuel</h1>

<p align="center">
  <strong>See what AI coding costs you — from the menu bar.</strong>
</p>

<p align="center">
  A tiny SwiftUI menu-bar app (⛽️) for macOS.<br/>
  It reads the transcripts Claude Code (and Codex, Cursor, OpenCode, GitHub Copilot, Grok Build, or Pi, if you add them) already write<br/>
  under <code>~/.claude/projects/</code>, <code>~/.codex/sessions/</code>, and Cursor's local database,<br/>
  and shows today's and period cost. Zero setup — everything stays on your Mac.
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
  <img src="Assets/screenshot.png" alt="Popover screenshot" width="560"/>
</p>

## Features

- 💵 **Cost at a glance**

  Today's / period cost, daily and cumulative charts for today / this week / this month /
  this year (calendar windows; week start is Sat/Sun/Mon in Settings), with a budget
  reference line when the chart matches a calendar-month budget and a month-end pace
  estimate otherwise. Cost per provider, processed and cached tokens, and tables by
  model, day, and session.

- 🧩 **Pick your providers**

  The first time you open the popover, it asks which providers to show. The ones with
  history on this Mac are preselected. Tokfuel never reads a provider you left out. Change
  the choice later under **Providers** in Settings or from the menu at the popover's top left.

  | Provider | Reads | Cost |
  |---|---|---|
  | Claude | `~/.claude/projects` | Estimated from retok's price table |
  | Codex | `~/.codex/sessions` | Estimated from retok's price table |
  | Cursor | Cursor's usage API | Cursor's records and published prices |
  | OpenCode | Database in `~/.local/share/opencode` | As recorded by OpenCode |
  | Grok Build | `~/.grok/sessions` | As recorded by Grok Build |
  | Pi | `~/.pi/agent/sessions` | As recorded by Pi |
  | GitHub Copilot | `~/.copilot/session-state` | None (tokens only) |

  Usage with no recorded cost is shown as unpriced and left out of the total. Tokfuel
  does not guess a rate.

- 🖱️ **Cursor, too**

  If Cursor is installed and you're signed in, today's Cursor usage is folded into the
  same total and chart via Cursor's own dashboard API (using the session Cursor already
  keeps on disk — nothing to paste). Offline or signed-out, it falls back to local
  token snapshots (often a lower bound on Cursor 3.x) and the popover says so, so a $0
  Cursor figure is never mistaken for "I didn't use it". Usage that your plan covers —
  the rows whose Cost column reads "-" on Cursor's own dashboard — is billed at nothing,
  so it is not added to the total. Events that carry no readable cost field are priced
  from Cursor's published price table instead, the same way the local path is; a model
  the table doesn't list stays at $0 rather than getting a made-up rate. If the reason
  is an expired
  sign-in, the popover offers a button that brings Cursor to the front — you sign in there,
  in Cursor's own UI, and Tokfuel picks the new session up. Pricing for the fallback path is
  refreshed once a day from Cursor's published price table.
  Top sessions lists Cursor conversations next to Claude's, estimated from the local
  database (the dashboard API has no per-conversation breakdown).

- 🤖 **Codex, too**

  If Codex CLI has local session logs (`~/.codex/sessions/`), its cost is estimated with
  the bundled retok script's own Codex pricing and shown in its own color and model rows.

- 🚨 **Budgets**

  Independent monthly and daily limits.
  Near a limit the ⛽️ icon turns orange; over it, red — with a heads-up.
  Choose how you get it: a notification, a floating alert window that follows you into
  full-screen Spaces, or both. Either way it fires once, when the level rises.

- 📊 **Menu-bar readout**

  Pick a metric (today, this month, both, prompts) and how to show it
  (amount, percent, ring gauge, ring + percent, icon only) — or the *remaining* budget.
  Percent and gauges measure against your budget limit or your 30-day daily average.
  The gauge is either a ring (beside the ⛽️ icon or replacing it) or the ⛽️ icon itself
  filling bottom-up like a fuel tank — blue inside budget, orange at the threshold, red over.
  Today and this month are coloured independently. The amount can also be
  split by provider. Live previews in Settings.

- ⚡ **Keeps up while you work**

  The readout refreshes every 10 minutes when nothing is happening. As soon as today's
  cost moves, it switches to once a minute for the next 5 minutes (extended on every
  further move) and the ⛽️ icon pulses so you can tell it is tracking live. No extra
  network requests. Both the faster refresh and the pulse can be turned off in Settings,
  and the pulse also stops in Low Power Mode or with Reduce Motion enabled.

- 🎨 **Appearance**

  In Settings, choose System / Light / Dark for the popover, Settings, and About.
  System follows macOS Appearance.

- 💱 **USD or JPY**

  Budgets and all amounts switch currency.
  Daily rate via [Frankfurter](https://frankfurter.dev).

- 🔄 **In-app updates**

  At launch and then every hour, the app checks
  [GitHub Releases](https://github.com/akidon0000/Tokfuel/releases) for a newer version
  and shows an **Update** button next to the popover's ⋯ menu. One click downloads the
  release, verifies its code signature, swaps the app in place, and relaunches.

- 📤 **CSV export**

  The popover's ⋯ menu has two export entries — daily and monthly — for the currently
  shown period. Daily writes one row per day (date, cost, output tokens); monthly
  rolls the same numbers up to one row per calendar month. Both add period totals
  (prompts, API requests, cache hit rate) and a per-model cost breakdown — everything
  already in the retok report, no extra scanning. Useful for an admin collecting a
  team's spend by hand (each member exports and shares the file); nothing is sent
  anywhere on its own.

- 🔒 **Local-first**

  Prompts and transcripts never leave your Mac. Network calls are: the opt-in
  exchange-rate fetch; the update check against GitHub Releases at launch and every
  hour (the release file downloads only when you click update); if Cursor is
  installed, the daily price-table refresh; when signed into Cursor, a usage query to
  Cursor's dashboard API (auth + date range only — no prompts); on **distribution
  builds**, Crashlytics crash reports (no consent prompt); and, only if you opt in,
  anonymous Firebase Analytics for app-UI events. Development builds never configure
  Firebase. Details: [Privacy Policy](Docs/legal/PRIVACY.md) · [Terms of Use](Docs/legal/TERMS.md).

## Install

1. Download `Tokfuel-x.y.z.dmg` from the [download page](https://tokfuel.github.io/Tokfuel/) or
   [Releases](https://github.com/akidon0000/Tokfuel/releases).
2. Open it and drag `Tokfuel.app` onto `Applications`.
3. Launch it — releases are signed with a Developer ID and notarized by Apple, so it opens
   with no Gatekeeper warning.

**Requirements**

- macOS 14 or later
- `python3` for the cost analysis (ships with the Xcode Command Line Tools)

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
  Claude["TokfuelClaude"]
  Cursor["TokfuelCursor"]
  Codex["TokfuelCodex"]
  Agents["TokfuelAgents<br/>OpenCode, Copilot, Grok, Pi"]
  Budget["TokfuelBudget"]
  Analytics["TokfuelAnalytics"]
  Core["TokfuelCore"]

  App --> UI
  App --> Store
  App --> Settings
  App --> Claude
  App --> Cursor
  App --> Codex
  App --> Agents
  App --> Budget
  App --> Analytics
  App --> Core

  UI --> Store
  UI --> Settings
  UI --> Core

  Store --> Settings
  Store --> Claude
  Store --> Cursor
  Store --> Codex
  Store --> Budget
  Store --> Core

  Claude --> Core
  Cursor --> Core
  Codex --> Core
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

- **Cost analysis** — [retok](https://github.com/d-date/retok), bundled unmodified.
  © [Daiki Matsudate (@d-date)](https://github.com/d-date), [MIT License](App/TokfuelClaude/Resources/LICENSE-retok).
- **App icon** — designed with [Icon Composer](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer);
  the source document lives in [Tokfuel/icon](https://github.com/Tokfuel/icon).
- **Usage screen design and provider history formats** — reimplemented in SwiftUI with [T3 Code](https://github.com/pingdotgg/t3code) (MIT License, © T3 Tools Inc.) as the reference.
- **Exchange rates** — [Frankfurter](https://frankfurter.dev).
- **Roadmap conventions** — adapted from [bajutsu](https://github.com/bajutsu-e2e/bajutsu)'s issue-driven development workflow.

## License

[MIT](LICENSE) © [Tokfuel](https://github.com/Tokfuel).
