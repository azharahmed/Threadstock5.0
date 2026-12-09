# ThreadStock 5.0 — Owner Decision Log

Before any policy-dependent implementation, record **one explicit business choice** with date, owner and status. Do not guess defaults from this template.

| ID | Decision | Pending choice / evidence | Status |
|---|---|---|---|
| 001 | Current repository + branch | Confirm actual path/repo and environment | OPEN |
| 002 | Active backend and data owner | Supabase/Neon/Nhost/other; preserve source of truth | OPEN |
| 003 | Tenants, branches and role hierarchy | Owner approval, regional/branch policies | OPEN |
| 004 | Inventory model | Per variant/location, lot/serial if needed, stock valuation | OPEN |
| 005 | Overselling | Default prevent, or formal backorder workflow | OPEN |
| 006 | Offline transaction finality | Pending until server commit unless specially designed | OPEN |
| 007 | Tax jurisdictions | Qualified compliance verification | OPEN |
| 008 | Invoice series and credit notes | Legal numbering, void and refund process | OPEN |
| 009 | Discounts and overrides | Approval thresholds and audit expectations | OPEN |
| 010 | Payment methods and providers | Gateway/POS/cash/credit and reconciliation | OPEN |
| 011 | Multi-currency support | Base currency, conversion and rounding | OPEN |
| 012 | Returns and exchanges | Window, restocking, damaged items, receipt policy | OPEN |
| 013 | Mobile/web/desktop scope | Supported devices and differentiated features | OPEN |
| 014 | AI execution privileges | Read-only first; actions through approved commands | OPEN |
| 015 | Data residency and retention | Regions, backups, deletion/legal policy | OPEN |
| 016 | Release authority | Who approves high-impact changes and production | OPEN |

## Decision record format
`DEC-XXX | YYYY-MM-DD | Owner | Business choice | Alternatives | Justification | Impacted modules | Acceptance tests | Approved by`
