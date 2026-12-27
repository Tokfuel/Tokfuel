# Tokfuel Privacy Policy

*Last updated: 2026-12-27*

This policy describes what data the Tokfuel macOS app reads, stores, and transmits. It is written for Tokfuel users and for App Store review.

## Summary

Tokfuel has no accounts and never sends prompts or local transcripts anywhere. Usage data read from the providers you register (Claude Code, Codex, Cursor, OpenCode, GitHub Copilot, Grok Build, and Pi) stays on your Mac by default. Distribution builds send crash reports to Firebase Crashlytics. Usage analytics (Firebase Analytics) are sent only when you explicitly allow them in Settings. The app also makes a small number of other disclosed network requests (exchange rates, GitHub Releases update checks, and — if you use Cursor — Cursor's price table and dashboard usage).

## Data the app reads locally

To visualize your usage, Tokfuel reads files that each tool already writes on your Mac. On a new install it reads nothing until you register providers on the first screen, and it never reads a provider you did not register. To build that screen, it only checks whether each tool's data exists.

- **Transcripts** under `~/.claude/projects/` — used locally to compute Claude Code cost, prompt count, and session count.
- **Cursor's local token database** (`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`), if Cursor is installed — used to estimate Cursor cost. This file is read locally; see below for the one case where a derived value (auth token, date range) leaves the Mac.
- **Codex CLI session logs** under `~/.codex/sessions/`, if present — read on-device (via the bundled retok script) to estimate Codex cost, alongside session and token counts.
- **OpenCode's database** (`~/.local/share/opencode/`) and session history from **GitHub Copilot** (`~/.copilot/session-state/`), **Grok Build** (`~/.grok/sessions/`), and **Pi** (`~/.pi/agent/sessions/`) — only if registered. Tokfuel extracts model names, token counts, and recorded costs on-device.

All processing happens on your device. Derived data (aggregates, settings, notification state) is stored only in `~/Library/Application Support/Tokfuel/` and in the app's user defaults. That derived data is not sent to Firebase.

Tokfuel currently reads only the local files of the tools listed above. If a future version adds support for other AI coding tools, it will read those tools' local files the same way — on-device only — and this policy will be updated to name them.

## Network requests

Tokfuel makes network requests only in these cases, and never sends your Claude Code transcripts or prompts:

- **Exchange rate (opt-in).** When you switch the display currency to JPY, the app fetches the daily USD→JPY rate from the [Frankfurter API](https://frankfurter.dev) (`api.frankfurter.dev`), at most once per day. The request carries no usage data, no identifiers, and no content from your Mac. With the currency left at USD (the default), this request never happens.
- **App update check (automatic).** Once at launch and every 24 hours, `UpdateChecker` asks the public GitHub Releases API (`api.github.com`) for the latest Tokfuel release, so the app can offer an in-app update. The request carries no usage data and no identifiers. The release file itself is downloaded from GitHub only when you click the **Update** button next to the popover's ⋯ menu.
- **Cursor price table (automatic, if Cursor is detected).** To refine Cursor cost estimates, `CursorPricingService` fetches Cursor's own published price table from `cursor.com/docs/models-and-pricing` once a day. This is a page fetch only — no usage data is sent.
- **Cursor dashboard usage (if Cursor is installed and you're signed in).** `CursorDashboardService` calls Cursor's dashboard usage API (`api2.cursor.sh`) using the session token already stored locally in Cursor's own `state.vscdb`. The request carries only that auth header and a date range — no prompts, no local transcripts. On any failure it falls back to local SQLite token snapshots instead.
- **Crash reporting (distribution builds, no consent prompt).** Builds produced for GitHub Releases enable Firebase Crashlytics and send stack traces plus device / OS / app version diagnostics when the app crashes. Prompts, costs, file paths, and transcripts are not included. Development builds (`Scripts/build.sh`, `swift build`) never configure Firebase, so this request does not occur there.
- **Usage analytics (distribution builds, opt-in).** Only when **Allow usage analytics** is ON in Settings does the app send anonymous app-UI events (launch, tab opened, settings key changed, and similar) to Firebase Analytics. The default is OFF. Prompts, costs, paths, and Skill / MCP names derived from Claude or Cursor are never sent. When OFF, Analytics collection is disabled. Development builds never send analytics regardless of the toggle.

As with any web request, the operators of these APIs technically see standard connection metadata such as your IP address.

## What Tokfuel does not do

- No accounts or sign-in.
- No advertising or advertising-identifier tracking.
- No prompts, transcripts, cost amounts, token counts, or project paths sent to Firebase or any other third party.
- No Crashlytics or Analytics traffic from development builds.

## Changes to this policy

This policy lives in the [Tokfuel repository](https://github.com/Tokfuel/Tokfuel); any change is visible in its git history. If collection changes in a future version, this policy will be revised in the same release that introduces the change.

## Contact

Questions or concerns: <akidon0000@gmail.com>, or open an issue at <https://github.com/Tokfuel/Tokfuel/issues>.
