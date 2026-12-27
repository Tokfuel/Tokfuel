---
title: "Build a native usage ledger and show it in a menu and a window"
status: Proposed
proposed: 2026-12-27
accepted:
supersedes:
issue: "#5"
---

# Build a native usage ledger and show it in a menu and a window

[日本語](./0003-native-usage-ledger.ja.md)

## Decision

> What was decided about the architecture or solution

### Decision

**Remove the bundled retok script. Read each agent's history in Swift and combine it into one ledger. Replace the large popover with a menu and a window.**

| Question | Where to look |
|---|---|
| Am I overspending today? | The menu bar icon and amount |
| What did I spend it on today? | The standard menu that opens from the icon |
| When, and on what? | The usage window |

- The ledger's unit is one hour × agent × project × model. Changing the period or grouping does not re-read history
- Prices live in a table in the code, copied from the official pages. A model missing from the table shows "—" and is left out of the total
- Parsed records stay in `~/Library/Application Support/Tokfuel/history/` for up to two years. Conversation content is never stored
- Detected agents are counted without any setup and can be excluded in Settings. Excluded agents are not read
- FSEvents reports history changes. A 10-minute refresh remains for Cursor, which is fetched over the network, and for the comparison text

### Summary of alternatives

People have three questions, and each is a query on the ledger. A separate analysis process is not needed.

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
   - A quick check and a detailed analysis shared one screen. The HIG asks for a menu, not a popover, from a menu bar extra.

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
| 1 | **Status quo** | Rejected. It mixes overview and analysis |
| 2 | **Menu and window** | Adopted. It follows forms Mac users know: the battery menu and Screen Time |
| 3 | **A large 720 pt popover** | Rejected. The HIG warns against oversized popovers, and one that closes when you use another app is poor for comparing |

A first-run screen that asked people to pick agents was also prototyped and dropped. The HIG says not to ask for setup information the app can detect.

### Overall assessment

| Option | Assessment | Verdict |
|--------|------------|---------|
| Calculation 2: native ledger | Removes the dependency and protects past totals | **Adopted** |
| Interface 2: menu and window | Gives each purpose its own place | **Adopted** |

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
| Fewer features | The ring gauge, pulsing icon, prompt count, per-session table, and appearance switch are gone | Restore one only after naming the question it answers |

## References

> Related links

- Issues: [#5](https://github.com/Tokfuel/Tokfuel/issues/5), [#169](https://github.com/Tokfuel/Tokfuel/issues/169)
- Related ADR: [0002-layer-spm-modules](../0002-layer-spm-modules/0002-layer-spm-modules.md) (layer direction is unchanged; fetching lives in `TokfuelAgents` and `TokfuelCursor`)
- Prices: [Anthropic](https://platform.claude.com/docs/en/about-claude/pricing), [OpenAI](https://developers.openai.com/api/docs/pricing) (checked 2026-12-27)
- HIG: [The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar), [Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers), [Settings](https://developer.apple.com/design/human-interface-guidelines/settings), [Charting data](https://developer.apple.com/design/human-interface-guidelines/charting-data)
- usagimaru (Japanese): [macOS settings window guidelines](https://zenn.dev/usagimaru/articles/b2a328775124ef), [Forms of macOS application UI](https://zenn.dev/usagimaru/articles/867f57a0acb39c), [A Logical Approach to UI Design](https://speakerdeck.com/usagimaru/a-logical-approach-to-ui-design-how-to-think-and-engage), [Striving for Little Big Details](https://speakerdeck.com/usagimaru/striving-for-little-big-details)
- History formats: [T3 Code](https://github.com/pingdotgg/t3code/tree/d2b4e4b2800cad298d1d508390fda68370d7a6d0/packages)
