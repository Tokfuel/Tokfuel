---
title: "Ask users to register the providers to count"
status: Proposed
proposed: 2026-12-27
accepted:
supersedes:
issue: "#169"
---

# Ask users to register the providers to count

[日本語](./0003-provider-registration.ja.md)

## Decision

> What was decided about the architecture or solution

### Decision

**The popover asks users to pick providers the first time it opens, and Tokfuel reads and totals only those.** Seven are supported: Claude, Codex, Cursor, OpenCode, GitHub Copilot, Grok Build, and Pi.

- A new install reads no source until registration is done. It checks only whether history exists and preselects what it finds
- Existing users keep their previous selection and totals, and are asked to confirm once the next time they open the popover
- The combined / Claude only / Cursor only / Codex only / side-by-side setting is removed. It migrates to registration plus a menu-bar breakdown toggle
- Usage with no recorded cost is shown as unpriced and left out of the total

### Summary of alternatives

Auto-detection alone cannot keep work and personal accounts apart. Adding options to the old setting cannot express combinations of seven providers.

## Context

> Background, problem, and goal for this decision

### Background

Tokfuel read and combined Claude, Codex, and Cursor whenever it found them. A five-way setting narrowed the display, but combinations such as "Claude and Codex" were not possible.

### Problems

1. **Users could not control what is read**
   - The setting filtered only the display. Excluded sources were still read and still made network requests (#169).
2. **Each new provider added another setting**
   - Every provider needed its own "only" option, and the menu-bar breakdown labeled Codex cost as "Cursor".

## Consideration

> Other options and what was weighed

### Options

| Option | Solution | Overview |
|--------|----------|----------|
| 1 | **Status quo** | Read three sources automatically; filter the display five ways |
| 2 | **Registration** | Ask once, then read only what was picked |
| 3 | **Auto-detection only** | Read everything found; let users turn it off later |

### Comparison

| Criterion | 1 Status quo | 2 Registration | 3 Auto-detection only |
|-----------|--------------|----------------|-----------------------|
| First-run effort | ◎ None | ○ One click on a prefilled screen | ◎ None |
| Control over reads | × Excluded sources are still read | ◎ Nothing is read before the choice | △ Read before users notice |
| Adding a provider | × Another option each time | ◎ One more row | ◎ One more row |

Pricing was also compared. T3 Code fetches LiteLLM's price table and computes cost from tokens. Doing that here would need another approved network exception, so Tokfuel uses only the cost each tool recorded.

### Overall assessment

| Option | Assessment | Verdict |
|--------|------------|---------|
| 1: Status quo | No combinations, and excluded sources are still read | **Rejected** |
| 2: Registration | One click makes both the reads and the total clear | **Adopted** |
| 3: Auto-detection only | Work and personal usage mix before users notice | **Rejected** |

## Consequences

> Expected results and impact on the system or project

### Expected benefits

1. Unregistered providers cause no file reads and no network requests
2. Adding a provider takes one catalog entry and a driver

### Technical risks and mitigations

| Risk | Detail | Mitigation |
|------|--------|------------|
| History formats change | Formats such as OpenCode's are not a public contract | An unreadable database shows as a failed fetch, not $0 |
| Not verified on real data | OpenCode, GitHub Copilot, Grok Build, and Pi were tested only with synthetic history | Compare costs against a real user's history before moving this ADR to Accepted |
| Cost is understated | GitHub Copilot and flat-rate plans leave no cost | Label the usage as unpriced and show tokens |

Antigravity stores history in its own binary format, and locating Muse Code's history requires launching its CLI. Both are out of scope for now.

## References

> Related links

- Issue: [#169](https://github.com/Tokfuel/Tokfuel/issues/169)
- Related ADR: [0002-layer-spm-modules](../0002-layer-spm-modules/0002-layer-spm-modules.md) (`TokfuelAgents` belongs to the sources layer)
- External: [T3 Code usage page](https://github.com/pingdotgg/t3code/blob/d2b4e4b2800cad298d1d508390fda68370d7a6d0/apps/web/src/components/usage/UsagePage.tsx), [access dialog](https://github.com/pingdotgg/t3code/blob/d2b4e4b2800cad298d1d508390fda68370d7a6d0/apps/web/src/components/usage/UsageAccessDialog.tsx)
