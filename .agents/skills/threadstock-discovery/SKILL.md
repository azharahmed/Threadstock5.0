---
name: threadstock-discovery
description: Audit an existing ThreadStock codebase and database before changes. Use when starting in an unfamiliar ThreadStock repository, reviewing a feature that may be partially implemented, inspecting migration history, or proposing any backend/provider change.
---

# Audit an existing ThreadStock codebase and database before changes

## When to use
Use when starting in an unfamiliar ThreadStock repository, reviewing a feature that may be partially implemented, inspecting migration history, or proposing any backend/provider change.

## Preconditions
Follow `AGENTS.md`, read the relevant docs and obey existing repository policies. Skills do not override approvals.

## Procedure
1. Read root `AGENTS.md`, `engineering/threadstock-5.0/MASTER_BLUEPRINT.md` and `engineering/threadstock-5.0/docs/11-EXISTING-PROJECT-AUDIT.md`.
2. Check working tree, branch, project layout, Flutter/build configuration, provider clients, existing instructions and tests **without modifying anything**.
3. Determine database environment and linkage without exposing credentials. Explicitly distinguish production from development/staging.
4. Map existing routes, data sources, auth/roles, migrations, policies, functions and unimplemented/mock modules.
5. Identify the requested feature's current state and reuse opportunities. Check existing alternatives before proposing a rewrite.
6. Produce a factual audit with evidence, risks, missing permissions, migration hazards, and smallest proposed change.

## Must not
Do not alter production, execute schema migrations, print secrets, infer provider from old discussions, or claim untested functionality exists.

## Output
A baseline audit using the exact template in `engineering/threadstock-5.0/docs/11-EXISTING-PROJECT-AUDIT.md`, including test commands and their statuses.
