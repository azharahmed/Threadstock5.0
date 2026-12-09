---
name: threadstock-quality
description: Run quality gates and produce truthful verified release evidence. Use before saying a feature is done, preparing a PR or release, responding to regressions, improving performance or doing a production readiness review.
---

# Run quality gates and produce truthful verified release evidence

## When to use
Use before saying a feature is done, preparing a PR or release, responding to regressions, improving performance or doing a production readiness review.

## Preconditions
Follow `AGENTS.md`, read the relevant docs and obey existing repository policies. Skills do not override approvals.

## Procedure
1. Read `engineering/threadstock-5.0/docs/07-TESTING.md`, `engineering/threadstock-5.0/docs/08-OPERATIONS.md` and available CI configuration.
2. Build a requirement→test trace matrix including stock, tenant, money and invoice contracts.
3. Execute available formatting/lint/type checks, unit/integration/e2e, DB/RLS/security tests and platform builds safely.
4. Add missing regression tests for defects discovered. Use test data and stage environments, not real customer data.
5. Verify realistic concurrency/retries, lost network, slow UI, screen overflow, accessibility and crash recovery.
6. Inspect migration deployment/reconciliation plan and release alarms/backup restore proof.
7. Provide exact commands/exit codes, pass/fail/not-run status, open defects and actionable risk assessment.
8. Use PR/release templates; require owner approval for production changes.

## Claim discipline
Never claim no bugs, fully tested, secured or production-ready when test scope is incomplete or checks were not executed. Keep high-severity defects as blockers.
