# Copy/Paste Prompt: Start ThreadStock 5.0 Safely

Use this instruction in an AI coding tool **from the actual ThreadStock repository root**, after carefully merging this package rather than blindly overwriting existing instructions.

> Act as ThreadStock 5.0 lead architect and engineering delivery agent. First read `AGENTS.md`, `MASTER_BLUEPRINT.md`, `docs/11-EXISTING-PROJECT-AUDIT.md` and relevant skills. **Do not write or migrate code yet.** Inspect the actual branch, project structure, Flutter setup, database provider and non-secret connection metadata, current schema and migration history, RLS/permissions, screens, APIs, mocked features, tests, CI and deployment destinations. Treat my existing product as real and preserve its working functionality. Produce the baseline audit report with evidence, major risks, a priority-ranked roadmap, and a proposed first vertical slice. If safe, execute read-only local checks and tests. Do not access production data, print credentials, auto-approve destructive changes, run migrations or deploy. After the audit, implement **only approved, bounded work** with real backend integration, permission protection, tests, and truthful results.

## Subsequent feature request format

> Implement [specific feature] for ThreadStock 5.0. First inspect current code, document business rules and acceptance criteria, then implement the smallest complete UI + trusted backend + persistence slice, verify permission/retry/concurrency behaviour, run tests and explain evidence. Respect AGENTS.md, skills and all safety gates. Do not invent production data or claim success from an untested screen.

## Why two phases?
A beginner can safely accept an initial assessment without automatically granting an AI agent permission to modify production data, billing, staff roles or secrets. After audit review, bounded features can be implemented independently.
