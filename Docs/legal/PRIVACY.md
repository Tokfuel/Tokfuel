# Tokfuel Privacy Policy

*Last updated: 2026-12-27*

This policy describes what data the Tokfuel macOS app reads, stores, and transmits. It is written for Tokfuel users and for App Store review.

## Summary

Tokfuel has no accounts and never sends prompts or local transcripts anywhere. Usage data read from supported agents (Claude Code, Codex, Cursor, OpenCode, GitHub Copilot, Grok Build, and Pi) stays on your Mac by default. Distribution builds send crash reports to Firebase Crashlytics. Anonymous usage analytics (Firebase Analytics) are also on by default; you can turn them off from the first screen you open or in Settings. The app also makes a small number of other disclosed network requests (exchange rates, GitHub Releases update checks, and — if you use Cursor — Cursor's price table and dashboard usage).

## Data the app reads locally

To visualize your usage, Tokfuel reads files that each agent already writes on your Mac. Agents found on this Mac are counted from the start. Turn one off under **アカウント** (Accounts) in Settings and Tokfuel does not read its data.

- **Claude Code history** under `~/.claude/projects/` — Tokfuel extracts times, models, token counts, and working folder paths, and calculates cost.
- **Claude Code's state file** (`~/.claude.json`, or `.claude.json` inside a separate config folder) — only the remaining limits, plan type, and model prices. The name and email address in the same file are not used, stored, or sent.
- **Cursor's sign-in** (`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`), if Cursor is installed — Tokfuel reads only the auth token it needs to request your Cursor usage. It does not read conversation content.
- **Codex history** under `~/.codex/sessions/` — the same fields, used to calculate cost, plus remaining limits and plan type.
- **Separate config folders** (`~/.claude-*`, `~/.codex-*`, and folders you add in Settings) — the same fields as Claude Code and Codex, counted as separate accounts.
- **OpenCode's database** (`~/.local/share/opencode/`) and session history from **GitHub Copilot** (`~/.copilot/session-state/`), **Grok Build** (`~/.grok/sessions/`), and **Pi** (`~/.pi/agent/sessions/`) — the same fields plus recorded costs.

All processing happens on your device. So that totals survive after an agent deletes old history, Tokfuel stores the extracted fields (time, model, token counts, working folder path, and cost) in `~/Library/Application Support/Tokfuel/history/` for up to two years. It never stores conversation content. You can delete the stored history at any time under **プライバシー** (Privacy) in Settings. Derived data (aggregates, settings, notification state) is stored only in `~/Library/Application Support/Tokfuel/` and in the app's user defaults. That derived data is not sent to Firebase.

Tokfuel currently reads only the local files of the tools listed above. If a future version adds support for other AI coding tools, it will read those tools' local files the same way — on-device only — and this policy will be updated to name them.

## Network requests

Tokfuel makes network requests only in these cases, and never sends your Claude Code transcripts or prompts:

- **Exchange rate (opt-in).** When you switch the display currency from US dollars, the app fetches the daily rates for the supported currencies from the [Frankfurter API](https://frankfurter.dev) (`api.frankfurter.dev`), at most once per day. The request carries no usage data, no identifiers, and no content from your Mac. With the currency left at USD (the default), this request never happens.
- **App update check (automatic).** Once at launch and every hour, `UpdateChecker` asks the public GitHub Releases API (`api.github.com`) for the latest Tokfuel release, so the app can offer an in-app update. The request carries no usage data and no identifiers. The release file itself is downloaded from GitHub only when you choose **アップデート** (Update). The TestFlight version does not make this check.
- **Cursor price table (automatic, if Cursor is detected).** To refine Cursor cost estimates, `CursorPricingService` fetches Cursor's own published price table from `cursor.com/docs/models-and-pricing` once a day. This is a page fetch only — no usage data is sent.
- **Cursor dashboard usage (if Cursor is installed and you're signed in).** `CursorDashboardService` calls Cursor's dashboard usage API (`api2.cursor.sh`) using the session token already stored locally in Cursor's own `state.vscdb`. A usage request carries only that auth header and a date range, and a plan-allowance request carries only the auth header — no prompts, no local transcripts. If a request fails, the app shows what it fetched before.
- **Crash reporting (distribution builds, no consent prompt).** Builds produced for GitHub Releases and TestFlight enable Firebase Crashlytics and send stack traces plus device / OS / app version diagnostics when the app crashes. Prompts, costs, file paths, and transcripts are not included. Development builds (`Scripts/build.sh`, `swift build`) never configure Firebase, so this request does not occur there.
- **Usage analytics (distribution builds, opt-out).** The app sends anonymous app-UI events (launch, screen opened, which setting changed, and similar) to Firebase Analytics. The default is ON. The first screen you open says so and lets you decline, and you can turn it off later with **使用状況の統計を匿名で送信** (Send anonymous usage statistics) in Settings. If you declined in an earlier version, it stays OFF. Prompts, costs, token counts, paths, account and cap names, and Skill / MCP names derived from Claude or Cursor are never sent. When OFF, Analytics collection is disabled. Development builds never send analytics regardless of the toggle.

- **Showing usage on iPhone (opt-in).** If you turn on **iPhone に残量を表示する** in Settings, the Mac app saves account names, agent type, plan and billing type, remaining limits and reset times, today's cost and token counts, and the Mac's name to your own iCloud (a private CloudKit database), and Tokfuel on your iPhone reads it. The developer cannot read it. Prompts, transcripts, project names, and file paths are not included. It is off by default, and turning it off deletes what was saved.

As with any web request, the operators of these APIs technically see standard connection metadata such as your IP address.

## What Tokfuel does not do

- No accounts or sign-in.
- No advertising or advertising-identifier tracking.
- No prompts, transcripts, or project paths leave your Mac. Cost amounts and token counts leave it only when you turn on the iPhone display above, and then only to your own iCloud.
- No Crashlytics or Analytics traffic from development builds.

## Changes to this policy

This policy lives in the [Tokfuel repository](https://github.com/Tokfuel/Tokfuel); any change is visible in its git history. If collection changes in a future version, this policy will be revised in the same release that introduces the change.

## Contact

Questions or concerns: <akidon0000@gmail.com>, or open an issue at <https://github.com/Tokfuel/Tokfuel/issues>.
