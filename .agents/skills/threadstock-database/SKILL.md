---
name: threadstock-database
description: Design and verify transactional PostgreSQL data integrity for ThreadStock. Use for migrations or changes to SKU, stock ledger, reservations, transfers, sale, invoice, payment, return, vendor, or tenant-safe relationships.
---

# Design and verify transactional PostgreSQL data integrity for ThreadStock

## When to use
Use for migrations or changes to SKU, stock ledger, reservations, transfers, sale, invoice, payment, return, vendor, or tenant-safe relationships.

## Preconditions
Follow `AGENTS.md`, read the relevant docs and obey existing repository policies. Skills do not override approvals.

## Procedure
1. Inspect real schema/migrations, constraints, indexes, RLS, functions and active DB environment. Read `engineering/threadstock-5.0/docs/03-DATA-MODEL.md` and `engineering/threadstock-5.0/docs/04-BUSINESS-LOGIC.md`.
2. Specify old/new invariants, data volumes, row ownership, uniqueness and reconciliation queries.
3. Prefer additive compatibility-preserving migration. Explicitly address tenant-safe FKs, cascade choices and unique barcode/SKU scope.
4. Design trusted atomic operations. Use idempotency for retries and proper locking/conditional updates for concurrent stock mutation.
5. Determine legal invoice issuance semantics, money types and rounding from approved product policy; never invent rules.
6. Write tests: data integrity, duplicate retry, two checkout attempts for last unit, cross-tenant IDs, rollback on mid-operation failure, migration up/down where feasible.
7. Validate staging rehearsal, restore plan, environment identity, post-migration reconciliation and production change approval.

## Mandatory red flags
Client-only stock subtraction; unprotected API table writes; floats for settled currency; issued invoice mutation without legal process; migration automatically targeted at production; permissive cross-tenant joins; hidden balance adjustments.

## Output
Schema diff summary, migration IDs, test evidence, expected balance equation, risk and rollout/rollback plan.
