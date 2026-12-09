# 03 | Conceptual Data Model and Database Integrity

## First rule
Inventory the **actual** existing schema, foreign keys, triggers, policies, functions, migrations, data volumes, and conflicting historical models before making design changes. Table names below are conceptual.

## Candidate domain entities
| Aggregate | Conceptual records | Critical constraints |
|---|---|---|
| Tenancy | organisation, branch, membership, role_grant | membership scoped to organisation and authorised branches |
| Product | style, variant, barcode, category, brand, attribute | variant stable ID; unique SKU/barcode in defined scope |
| Inventory | location, stock_movement, reservation, count, adjustment | tenant-safe foreign keys, unique event references, atomic posting |
| Procurement | vendor, purchase_order, po_line, goods_receipt | receiving amount tied to accepted PO quantities and disposition |
| Commerce | sale, sale_line, tender, return, return_line | line reference to variant; amounts exact; idempotent confirmation |
| Billing | invoice, invoice_line, credit_note, invoice_sequence | uniqueness per legal series, status changes audited |
| Intelligence | derived_kpi, forecast_run, recommendation, ai_tool_audit | source metadata, version, time window, model/provenance |

## Tenant safety
For every operational table, record `tenant_id` or enforce equivalent parent ownership. In PostgreSQL, prefer composite tenant-safe FK `(tenant_id, parent_id) → (tenant_id, id)` where feasible, plus security policies. Check `WITH CHECK` on writes, storage object ownership, RPC authorization, joins and exported reports.

## Inventory ledger candidate
Event fields: `event_id`, `tenant_id`, `branch_id`, `location_id`, `variant_id`, `event_type`, `quantity_delta`, `unit`, `source_type`, `source_id`, `occurred_at`, `posted_at`, `actor_id`, `idempotency_key`, `reason_code`, `correlation_id`.

**Balance reconciliation:** on-hand by variant+location = sum(posted relevant deltas); available = sellable on-hand minus active reservations and holds. Maintain materialised/current balance only as an atomic projection with reconciliation checks. Choose cost layer policy (FIFO/weighted average/etc.) explicitly; do not infer inventory valuation from selling price.

## Transaction design
- Sale: validate status + price and tax policy; atomically claim available quantity; persist sale/lines/tenders and movement; commit once.
- Return: validate original sale line, returnable quantity, restock status and refund; write return record and applicable movement; prevent double return.
- Transfer: source outbound and transit; destination receipt with recorded shortage/damage resolution, in a well-defined state machine.
- Goods receipt: quantity accepted, rejected/quarantined counts and PO updates must reconcile in a database transaction.

## Idempotency
Use a unique `(tenant_id, operation_type, idempotency_key)` or equivalent; repeated request returns the original result and cannot double-decrement stock or issue a second invoice. Key reuse with a different payload must produce an explicit conflict.

## Migration policy
1. Confirm active DB provider/region/environment and linked environment. Never assume local CLI is pointed at staging.
2. Snapshot schema and create tested backup/restore plan.
3. Make a backwards-compatible migration with explicit data verification queries.
4. Test against representative staging data, including tenant cross-link violations and concurrency.
5. Gate deployment and cleanup separately; no cascade delete surprises.
6. Reconcile ledgers, monetary totals, foreign keys, invoice sequences and cross-tenant integrity post-change.

## Data quality checks
- orphaned lines, duplicate barcodes, missing currency, unexpectedly negative stock, stale reservations, multiple invoice numbers, missing ledger source refs, unbalanced transfers, time ambiguities, and report discrepancies.

## Example expected invariant (pseudocode)
```text
BEGIN TRANSACTION
  Validate authenticated tenant, membership, branch, variant and sale state.
  Insert/retrieve idempotency record (reject conflicting payload).
  Apply atomic conditional stock deduction for all required lines.
  Insert sale, lines, payment references and stock movement entries.
  Allocate invoice identifier if the sale is legally invoiceable now.
  Commit.
ON ERROR: roll back all related changes and return truthful status.
```
Never copy pseudocode into production without adapting lock order, isolation, financial and legal requirements.
