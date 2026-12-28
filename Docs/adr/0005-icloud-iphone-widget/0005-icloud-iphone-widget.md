---
title: "Show remaining limits on iPhone through iCloud"
status: Proposed
proposed: 2026-12-28
accepted:
supersedes:
issue:
---

# Show remaining limits on iPhone through iCloud

[日本語](./0005-icloud-iphone-widget.ja.md)

## Decision

### Decision

**Only when the user turns it on, the Mac writes a usage summary to the user's own private CloudKit database, and an iPhone app and widget read it.**

- Off by default. Turning it off deletes the record
- The payload is stored in `encryptedValues`, with no prompts, project names, or file paths
- In the first version only the TestFlight Mac build sends

### Summary of the comparison

A widget must be able to fetch values by itself. CloudKit allows that without a server of our own.

## Context

### Background

The owner wanted to check remaining limits from an iPhone widget without opening the Mac, and approved iCloud on 2026-12-28.

### Problem

1. **Limits and usage are only known from data on the Mac**
   - The iPhone needs them from the Mac, which is an exception to the local-only rule

## Consideration

### Comparison

| Criterion | 1. CloudKit | 2. Key-value store | 3. Own server |
|---|---|---|---|
| Widget can fetch | Yes | Unreliable unless the app is opened | Yes |
| Third party gets data | No | No | Yes |
| Cost | Schema deploy and profiles | Small | Ongoing operation |

### Verdict

| Option | Assessment | Result |
|---|---|---|
| 1. CloudKit | Meets the need | **Adopted** |
| 2. Key-value store | Does not suit widget-only use | **Rejected** |
| 3. Own server | Too far from local-only | **Rejected** |

## Consequences

### Expected effects

1. Remaining limits are visible without opening the Mac

### Risks and mitigations

| Risk | Detail | Mitigation |
|---|---|---|
| Old values read as current | Updates stop while the Mac sleeps | Always show the age of the value |
| Work usage lands in a personal iCloud | If enabled on a work Mac | Off by default |
| Not available in the DMG build | No iCloud entitlement or profile | Hide the switch; add a Developer ID profile if needed |

## References

- [Design](../../superpowers/specs/2026-12-28-iphone-widget-design.md)
- Related: [ADR-0004](../0004-testflight-sandbox-build/0004-testflight-sandbox-build.md)
