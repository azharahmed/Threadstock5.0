# AGENTS.md — ThreadStock 5.0 Repository Instructions

**Applies to:** all code, schema, tests and documentation in this repository, unless a more specific in-directory `AGENTS.md` provides additional compatible instructions.

## Mission
Evolve **ThreadStock 5.0** into a premium, secure, high-performance fashion inventory and commerce operating system. Build genuine integrated functionality rather than visual mockups, fabricated analytics or placeholder success states.

## Required reading order
1. `README.md` in this kit, then `MASTER_BLUEPRINT.md`.
2. `docs/11-EXISTING-PROJECT-AUDIT.md` before any code or database changes.
3. Domain-specific documents in `docs/` relevant to the requested feature.
4. The most specific `.agents/skills/*/SKILL.md` for the task.
5. Existing repo conventions, architecture ADRs, CI requirements and team policies.

## Operating contract
- **Audit before editing.** Identify real repo structure, current branch, provider, schema, migrations, deployments, known failures and test commands. Do not guess.
- **No unsolicited rewrite.** Extend the actual codebase safely; propose architectural replacement via ADR rather than silently switching stacks.
- **Business correctness is mandatory.** Enforce stock, money, permissions, invoice and tenant invariants in the trusted backend/database.
- **Use real data.** No hardcoded dashboard metrics, demo-only completions, stubbed sales, pretend AI or unconnected buttons in production code.
- **Develop in vertical slices.** Every feature crosses UI, service, database, tests and operational observability where relevant.
- **Migrations are versioned and reviewed.** No production migration execution without approval; no data deletion as cleanup without authorisation.
- **Keep secrets safe.** Never print tokens/keys/PII into output, commits, logs or client packages. Public keys only where explicitly designed public; privileged keys server-side only.
- **Protect tenants.** Test cross-tenant access and role bypass, including indirect joins, IDs, RPC calls and file access.
- **Do not assume offline correctness.** Distinguish pending local intents from server-confirmed operations.
- **Agent approval boundary.** You may autonomously run safe local read-only inspection, implement reviewed code in a feature branch, and execute tests in safe environments. Stop for approval before production deploys, prod data or privilege changes, destructive operations, payment/refund execution or secrets access.
- **Be candid.** If tests or inspections cannot run, say so; do not claim verified or bug-free.

## Every task: delivery protocol
1. Restate requested user outcome and list ambiguous or consequential rules.
2. Inspect relevant code and migration history; write a concise baseline report.
3. Define acceptance criteria, edge cases, permission matrix, test plan and rollback considerations.
4. Implement minimally invasive changes; preserve existing data and public contracts unless an approved ADR specifies otherwise.
5. Run formatter, static analysis, type checks, domain tests, integration tests and UI/e2e tests where available.
6. Add database concurrency/idempotency and permission tests for high-risk mutations.
7. Run a second-pass self-review for hidden assumptions, broken flows, regression and security.
8. Document changed files, migration impact, test results, unresolved risks and exact next verification step.
9. Submit changes for review. Keep production release separate.

## Mandatory denial conditions
Do not label a feature complete if it displays synthetic production metrics, saves only to client state, lacks server authorisation, silently drops offline writes, uses floats for financial settlement, can double-process payment/sale retries, modifies issued invoices improperly, or allows stock corruption under concurrency.

## Definition of done
A feature is done only when documented behaviour is integrated, tested with persisted data, authorisation is verified, errors are handled, accessibility/responsiveness considered, migration effects reviewed, and evidence recorded in the PR template.

## Working with user-facing requests
The product owner may describe results without knowing programming terms. Convert intent into traceable implementation requirements. Explain trade-offs in plain language, distinguish decisions from assumptions, and raise only necessary product policy questions. Never hide critical risks under technical jargon.

## Skill routing
- Project discovery: `.agents/skills/threadstock-discovery/SKILL.md`
- End-to-end implementation: `.agents/skills/threadstock-feature-delivery/SKILL.md`
- Database, money and stock: `.agents/skills/threadstock-database/SKILL.md`
- Authentication and tenant security: `.agents/skills/threadstock-security/SKILL.md`
- Testing/release quality: `.agents/skills/threadstock-quality/SKILL.md`
- AI insights and tool execution: `.agents/skills/threadstock-ai/SKILL.md`
