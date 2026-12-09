# ThreadStock 5.0 | Engineering System

**Purpose:** A portable, implementation-ready specification and set of AI-agent instructions for evolving ThreadStock into a dependable luxury fashion inventory and commerce operating system.

**Status:** Proposed engineering standards and product requirements, **not** a claim that existing application code or database objects have been inspected, implemented, or tested. All repository-specific details are subject to an initial audit.

## Open this first

- **`MASTER_BLUEPRINT.md`** — master product + architecture + quality contract.
- **`AGENTS.md`** — canonical repository agent instructions for coding agents that discover `AGENTS.md`.
- **`agent.md`** — requested convenience entry point; links to the canonical instructions.
- **`skill.md`** — requested guide to the reusable skill pack.
- **`.agents/skills/*/SKILL.md`** — focused reusable skills with triggers, steps and proof requirements.
- **`docs/`** — detailed specifications, source-of-truth candidates and decision registers.
- **`templates/`** — mandatory feature, architecture-decision, pull-request, release and incident templates.
- **`ThreadStock_5.0_Master_Document.docx`** — human-readable formatted master document (also available outside this folder).

## Adopt safely in your existing repository

1. Extract the ZIP into a **new temporary folder**, rather than blindly replacing project files.
2. Run **read-only discovery** against your code, migrations, schema, environment configuration, and tests. See `docs/11-EXISTING-PROJECT-AUDIT.md`.
3. Review differences between these proposed standards and the actual app. Record confirmed architecture and unresolved product decisions.
4. Merge `AGENTS.md` only after checking for any existing instructions and precedence rules. Do not overwrite existing guidance without reconciliation.
5. Install relevant `.agents/skills/.../SKILL.md` files in your repository. Keep requested lowercase `agent.md` / `skill.md` as human-readable companions, not as a promise of automatic agent discovery.
6. Implement features in vertical slices through development → validation → peer/independent review → staging → separately approved release.

## Project assumptions to verify

- Product: ThreadStock 5.0, a premium fashion inventory, retail and AI commerce operating system.
- Existing product context: Flutter, PostgreSQL/Supabase have been discussed. Neon/Nhost or other backend options may also be under evaluation. **Do not assert the active provider until repository and deployment configuration are inspected.**
- Supported devices and editions, billing model, tax jurisdiction, offline expectations and business policy are **open decisions**.
- This kit defines quality standards and target behaviour; it does not create a backend, install packages, access production, or enable policies by itself.

## Safety rule

**No auto-approval of destructive migrations, production deployments, production data changes, tenant-wide permission changes, credential access, or external financial transactions.** Agents may autonomously plan, code, test and prepare review-ready changes in permitted development environments.
