# agent.md — ThreadStock 5.0

This is the user-requested lowercase companion file. **The canonical repository-wide agent instructions are in [`AGENTS.md`](AGENTS.md)**; the lowercase filename is not assumed to be auto-discovered by Codex or other agents.

## Mandatory rules
Read `AGENTS.md` and `MASTER_BLUEPRINT.md` before work. Audit existing code/database first. Implement real functionality with correct backend permissions, transactions, automated tests, and truthful completion reports. Use the task-specific `.agents/skills/*/SKILL.md` workflow. Preserve existing code and data unless an approved migration/ADR authorises changes.

**Stop for explicit approval:** production or destructive changes; changing tenant privilege models; key/secret access; sending real invoices or financial transactions; external nonreversible actions.

**Every change must include:** feature goal, actual files inspected, authoritative data flow, acceptance tests, results, and remaining risks.
