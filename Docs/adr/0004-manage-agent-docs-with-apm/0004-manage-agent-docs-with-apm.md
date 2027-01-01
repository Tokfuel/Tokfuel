---
title: "Manage agent skills and the working agreement with apm, and commit the output"
status: Proposed
proposed: 2027-01-01
accepted:
supersedes:
issue:
---

# Manage agent skills and the working agreement with apm, and commit the output

[日本語](./0004-manage-agent-docs-with-apm.ja.md)

## Decision

**Keep the sources of the skills and the working agreement in `.apm/`, deploy them with apm to where each agent reads them, and commit the deployed files too.**

- Claude Code reads `.claude/skills/` and `.claude/rules/`. Codex and Cursor read `.agents/skills/` and `AGENTS.md`. There is no `CLAUDE.md`.
- When deployment or the git hooks are not set up, a notice with the fix appears at session start and on commit. Pull requests fail when the sources and the output differ.

Leaving the output out of git keeps diffs small, but people who only clone the repository would not get the rules. This is a public repository, so reaching them comes first.

## Context

Skills lived in `.agents/skills/`, with hand-made symlinks from `.claude`, `.cursor` and `.codex`. `CLAUDE.md` was also a symlink to `AGENTS.md`.

1. **Links are maintained by hand.** Every change in supported agents or locations needs link edits.
2. **External skills cannot be pinned.** Skills from other repositories have to be copied by hand.

## Consideration

| Aspect | 1. Status quo (symlinks) | 2. apm, output ignored | 3. apm, output committed |
|--------|--------------------------|------------------------|--------------------------|
| Rules available right after clone | Yes | No, not until deployed | Yes |
| Who needs apm | Nobody | Everyone | Only people editing the sources |
| Following location changes | By hand | Left to apm | Left to apm |
| Diff size | Sources only | Sources only | The same change appears three times |
| Risk of drift | None, one copy | Drifts on each machine | Possible if deployment is forgotten; CI stops it |

Option 3 is adopted. Option 1 keeps the manual upkeep, and option 2 does not reach outside contributors.

## Consequences

Claude Code, Codex and Cursor read the same rules and skills right after clone, and anyone with an unfinished setup is told what to run.

| Risk | Mitigation |
|------|------------|
| Someone edits the output directly and loses the change | Stated at the top of the agreement; the notice and CI catch it |
| Larger review diffs | `.gitattributes` marks the output as generated so it is collapsed |
| More places to rewrite the rules through auto-merge | `.apm/` and the related files are added to the feedback guard |
| The notice does not appear | Codex and Cursor rely on an instruction rather than a hook, so commits and pull requests check as well |

## References

- Procedure: [skills.md](../../handbook/skills.md)
- Prior example: [Ajimi ADR 0040](https://github.com/akidon0000/Ajimi/blob/470fd5a/Docs/adr/0040-manage-skills-and-agent-memo-with-apm.md), which does not commit the output
