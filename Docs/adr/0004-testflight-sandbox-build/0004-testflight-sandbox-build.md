---
title: "Ship a sandboxed build to TestFlight automatically"
status: Proposed
proposed: 2026-12-27
accepted:
supersedes:
issue: "#13"
---

# Ship a sandboxed build to TestFlight automatically

[日本語](./0004-testflight-sandbox-build.ja.md)

## Decision

**Keep the DMG, and also send an App Sandbox build to internal TestFlight testers on every merge that changes the app.**

- Read agent history through a temporary-exception entitlement that grants read-only access to the home folder. Writes stay inside the container.
- Turn off self-update in the TestFlight build.
- Sign with dedicated distribution certificates stored in repository secrets.

Asking users to pick folders suits App Store review but breaks the zero-setup ground rule. Internal testing has no review, so the exception is enough.

## Context

#13 dropped the App Store version because a sandboxed app could not read `~/.claude`, and limited distribution to the DMG. The DMG ships only when the version is bumped, so trying a change on main meant building it locally.

1. **TestFlight on macOS requires App Sandbox.** Inside it, `homeDirectoryForCurrentUser` points at the container and history looks empty.
2. **Self-update does not work.** A sandboxed app cannot replace itself.

## Consideration

| Criterion | 1. Status quo (DMG only) | 2. Ask for folders | 3. Read-only home exception |
|---|---|---|---|
| Works right after install | Yes | No, folders must be picked first | Yes |
| Changes on main are easy to try | Needs a local build | Delivered per merge | Delivered per merge |
| Review | None | Likely to pass | None for internal testers; external testing and the App Store would likely be refused |
| Verdict | **Rejected** | **Rejected** (breaks ground rule 2) | **Adopted** |

We also tried Apple's cloud-managed certificates, but the current API key lacks access. That would need an Admin key in the secrets, and a leak would affect the whole account, so we chose narrowly scoped certificates.

## Consequences

1. Merged changes reach internal testers without a version bump.
2. The TestFlight build cannot modify agent history.

| Risk | Detail | Mitigation |
|---|---|---|
| Certificate expiry | Delivery stops after one year | Recreate with `Scripts/setup-testflight-signing.sh` |
| Separate ledger | History from the DMG version is not carried over | Documented in the handbook |
| No App Store path | Review would likely refuse the exception | Revisit option 2 if we decide to submit |

## References

- Issues: #13, #28
- Procedure (Japanese): [testflight.md](../../handbook/testflight.md)
- Related: [ADR-0003](../0003-native-usage-ledger/0003-native-usage-ledger.md)
