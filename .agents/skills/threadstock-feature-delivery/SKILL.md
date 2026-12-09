---
name: threadstock-feature-delivery
description: Ship one complete ThreadStock business feature across UI, backend and data. Use for any requested feature such as quick sales, a new inventory report, barcode scanning, vendor management or analytics dashboard.
---

# Ship one complete ThreadStock business feature across UI, backend and data

## When to use
Use for any requested feature such as quick sales, a new inventory report, barcode scanning, vendor management or analytics dashboard.

## Preconditions
Follow `AGENTS.md`, read the relevant docs and obey existing repository policies. Skills do not override approvals.

## Procedure
1. Run discovery skill if baseline not documented.
2. Write `engineering/threadstock-5.0/templates/FEATURE-SPEC-TEMPLATE.md` fields: actor, goal, happy/negative paths, state machine, permission scope, metrics and rollback.
3. Identify existing domain code and authoritative data source; implement only the smallest safe vertical slice.
4. Define data contract and failure semantics. UI must not invent success when backend failed.
5. Implement UI, trusted service, persistence and audit hooks; support loading, empty, validation, permission, error and appropriate offline states.
6. Add unit, integration, permission and end-to-end tests plus concurrency/retry tests if money or stock changes.
7. Verify responsive layout, large text, keyboard overlap and affected platforms.
8. Review untrusted inputs, data leakage, logs, retry safety and backwards compatibility.
9. Fill PR evidence template; only mark completed when the integrated workflow is actually verified.

## Verification
Provide command, result and evidence for every relevant gate, distinguishing PASS/FAIL/NOT RUN. Show expected vs actual outcomes.

## Stop conditions
Unresolved consequential business rule, unsafe production target, missing permission for destructive operations, secrets access, unapproved live payments/financial actions.
