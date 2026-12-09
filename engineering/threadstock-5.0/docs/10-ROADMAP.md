# 10 | Phased Roadmap & Prioritisation

## Rule: stability before novelty
Do not start a new AI capability while existing stock, sales, invoices, role enforcement or backups are demonstrably unsafe. Apply severity and dependency ordering rather than implementing every feature simultaneously.

| Phase | Objective | Completion evidence |
|---|---|---|
| 0 | Inventory existing product, providers, schema, state and tests | Current-state map, gap register, risks and confirmed commands |
| 1 | Close critical data/security defects | Stock/payment/tenant regression suite passing |
| 2 | Complete fashion commerce journeys | Catalog → receipt → quick sale → invoice → return/transfer E2E |
| 3 | Polish cross-platform experience | Responsive / accessibility report, performance baseline |
| 4 | Release reliable reporting + AI | Metric contracts, forecast evaluations, no AI privilege escapes |
| 5 | Production hardening and growth | Monitoring, restore rehearsal, release checklist, load observations |

## Example backlog order
1. Real schema and backend discovery.
2. Tenant/branch and permissions audit.
3. Variant/barcode and quantity integrity.
4. Sale transaction and retry safety.
5. Return and issued-invoice lifecycle.
6. Vendor receiving and stock transfer reconciliation.
7. KPI definition and SQL-level reconciliation.
8. Premium UX for high-volume workflows.
9. Demand forecast evaluation + read-only AI assistant.
10. Offline protocol based on explicitly approved guarantees.

## Release trains
Each release should be a narrow vertical outcome that a real business user can test, rather than a bundle of unrelated interface screens. Use feature flags and independent approvals for migrations and operational change.

## Owner sign-off areas
Financial/tax compliance, invoice structure, permissions, role hierarchy, employee approval thresholds, refunds, negative stock, offline sale finality, customer data policy, supported devices, and AI-initiated external actions.
