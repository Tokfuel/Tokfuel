---
title: "Build a native usage ledger and show limits and cost per account"
status: Proposed
proposed: 2026-12-27
accepted:
supersedes:
issue: "#5"
---

# Build a native usage ledger and show limits and cost per account

[日本語](./0003-native-usage-ledger.ja.md)

## Decision

> What was decided about the architecture or solution

### Decision

**Remove the bundled retok script. Read each agent's history in Swift and combine it into one ledger. Show each account's remaining limit in the menu bar, and limits, cost, and tokens in the popover that opens from it.**

| Question | Where to look |
|---|---|
| How much can I still use? | The menu bar (what's left per account) |
| When does it reset? | Limits in the popover |
| How much, when, and on what? | Cost and Tokens in the popover |
| Am I about to pass a limit I set? | Caps and notifications |

- The ledger's unit is one hour × account × project × model. Changing the period or grouping does not re-read history
- Prices live in a table in the code, copied from the official pages. A model missing from the table shows "—" and is left out of the total
- Parsed records stay in `~/Library/Application Support/Tokfuel/history/` for up to two years. Conversation content is never stored
- An account is a config folder (`CLAUDE_CONFIG_DIR` or `CODEX_HOME`). `~/.claude-*` and `~/.codex-*` folders that hold history are found automatically
- Remaining limits come only from what each agent received itself: `.claude.json` for Claude, `rate_limits` in the history for Codex, and the usage API for Cursor
- Only pay-as-you-go accounts get a cost. Pricing flat-rate use at API rates gives an amount nobody pays, and it can't be added to real charges
- The screen can be narrowed to chosen accounts. The choice is remembered, and Settings decides separately what the menu bar shows
- A cap can target chosen accounts and models. A model family, such as every Opus, can be a target
- Detected agents are counted without any setup and can be excluded in Settings. Excluded agents are not read
- FSEvents reports history changes. A 10-minute refresh remains for Cursor, which is fetched over the network, and for limits, which change with time

### Summary of alternatives

Cost and tokens for any period or cap are queries on the ledger. A separate analysis process is not needed.

## Context

> Background, problem, and goal for this decision

### Background

A bundled Python script, retok, calculated cost. A 360 × 520 pt popover showed everything.

### Problems

1. **Prices were outdated, so totals were too high**
   - retok priced Claude Opus 5.5 at $5 input and $25 output. The official price is $4 and $20. For the real history on one Mac, the Claude total for the same period fell from $143.58 to $88.77.
   - GPT-5.6 was missing from its table and matched the GPT-5 price by prefix.
2. **Past totals shrank**
   - Claude Code deletes history after 30 days by default, so "this year" only covered what was left.
3. **Python was required**
   - Macs without `python3` showed no cost, and the dependency blocked App Store submission (#5).
4. **The popover had too many jobs**
   - A quick check and a detailed analysis had equal weight on one screen.
5. **Limits were missing, and work and personal use were mixed**
   - People on flat-rate plans want to know what is left before what it cost. Tokfuel read only one config folder even when people had split them.

## Consideration

> Other options and what was weighed

### Options: calculation

| Option | Solution | Overview |
|--------|----------|----------|
| 1 | **Status quo** | Run retok as a child process |
| 2 | **Native ledger** | Read in Swift and store the result |
| 3 | **Another tool** | Bundle ccusage or similar |

| Criterion | 1 Status quo | 2 Native ledger | 3 Another tool |
|-----------|--------------|-----------------|----------------|
| Extra runtime | × Needs Python | ◎ None | × Needs Node or similar |
| Changing the period | × Recalculates each time | ◎ No re-read | × Recalculates each time |
| Deleted history | × Lost | ◎ Kept | × Lost |
| Price updates | △ Wait for upstream | ○ Fix it here; past usage is repriced too | △ Wait for upstream |

### Options: interface

| Option | Solution | Verdict |
|--------|----------|---------|
| 1 | **Status quo** | Rejected. It has no limits and mixes overview and analysis |
| 2 | **Menu and window** | Prototyped and rejected. A standard menu can't line up bars and reset times, and details took two steps |
| 3 | **A 440 pt wide popover** | Adopted. The HIG prefers a menu but allows a popover when the functionality is too complex for one. Dragging it off keeps it as a window |

A first-run screen that asked people to pick agents was also prototyped and dropped. The HIG says not to ask for setup information the app can detect.

### Overall assessment

| Option | Assessment | Verdict |
|--------|------------|---------|
| Calculation 2: native ledger | Removes the dependency and protects past totals | **Adopted** |
| Interface 3: popover | One click opens it; switch between limits, cost, and tokens | **Adopted** |

## Consequences

> Expected results and impact on the system or project

### Expected benefits

1. Every feature works without `python3`
2. A new agent needs only a reader to appear in totals and on screen
3. Correcting a price also corrects stored past usage

### Technical risks and mitigations

| Risk | Detail | Mitigation |
|------|--------|------------|
| Prices go stale | A new model has no cost until it is added to the table | Show "—" so it is noticeable; never borrow the price of a similar name |
| History formats change | These formats are not public contracts | Report an unreadable database separately from no usage |
| Not verified on real data | OpenCode, GitHub Copilot, Grok Build, and Pi were tested only with synthetic history | Compare with a real user's history before moving this ADR to Accepted |
| Limits go stale | Claude and Codex limits update only while in use | Show their age after 30 minutes; treat a window past its reset time as restored |
| Limit formats change | `.claude.json` and similar files are not public contracts | Hide only the limits when unreadable; keep showing cost and tokens |
| Fewer features | The ring gauge, pulsing icon, prompt count, per-session table, and appearance switch are gone | Restore one only after naming the question it answers |

## References

> Related links

- Issues: [#5](https://github.com/Tokfuel/Tokfuel/issues/5), [#169](https://github.com/Tokfuel/Tokfuel/issues/169)
- Related ADR: [0002-layer-spm-modules](../0002-layer-spm-modules/0002-layer-spm-modules.md) (layer direction is unchanged; fetching lives in `TokfuelAgents` and `TokfuelCursor`)
- Prices: [Anthropic](https://platform.claude.com/docs/en/about-claude/pricing), [OpenAI](https://developers.openai.com/api/docs/pricing) (checked 2026-12-27)
- HIG: [The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar), [Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers), [Settings](https://developer.apple.com/design/human-interface-guidelines/settings), [Charting data](https://developer.apple.com/design/human-interface-guidelines/charting-data)
- usagimaru (Japanese): [macOS settings window guidelines](https://zenn.dev/usagimaru/articles/b2a328775124ef), [Forms of macOS application UI](https://zenn.dev/usagimaru/articles/867f57a0acb39c), [A Logical Approach to UI Design](https://speakerdeck.com/usagimaru/a-logical-approach-to-ui-design-how-to-think-and-engage), [Striving for Little Big Details](https://speakerdeck.com/usagimaru/striving-for-little-big-details)
- History formats: [T3 Code](https://github.com/pingdotgg/t3code/tree/d2b4e4b2800cad298d1d508390fda68370d7a6d0/packages)
