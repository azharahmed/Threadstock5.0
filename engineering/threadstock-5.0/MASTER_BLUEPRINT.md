# THREADSTOCK 5.0
## Master Product, Architecture & Engineering Blueprint

**Version:** 1.0 | **Classification:** Working design standard | **Date:** 09 October 2026

> This blueprint defines the **target operating principles** for ThreadStock 5.0. It does not state that any feature is already implemented or that the current repo has been audited. Real code, schema, usage and business requirements take precedence until deliberately changed by an approved decision record.

### 1. Product vision

Build a premium, mobile-first fashion inventory and commerce operating system in which every stock movement, sale, return, invoice, vendor interaction, report and AI recommendation is grounded in **real, authorised, reconcilable business data**. The experience should feel restrained and luxurious without sacrificing accessibility or operational speed.

**Non-negotiable outcomes:** correctness; tenant isolation; reliable sales and inventory accounting; great multi-platform UX; explainable AI; testability; observability; recoverability; and iterative maintainability.

### 2. Target capabilities and boundaries

| Domain | Core capability | Critical rule |
|---|---|---|
| Organisation | Businesses, branches, users, permissions | No cross-tenant access; branch permissions enforced server-side |
| Catalog | Style, SKU, variants, barcodes, size/color, prices | SKU and barcode uniqueness policy explicit within defined scope |
| Inventory | Receipts, movements, reservations, adjustments, transfers | Immutable movement trail or equivalent auditable ledger; atomic mutation |
| Commerce | Cart, quotations if applicable, sales, payments, returns | Server authoritative totals; idempotent sale; clear lifecycle |
| Invoicing | Invoice issue, revision via credit/debit mechanisms as applicable | Non-colliding numbering; authorised immutable issued records |
| Purchasing | Vendors, purchase orders, goods received, landed costs | Receipt impacts stock only after valid acceptance |
| Refill | Reorder suggestions, transfers, procurement recommendations | Availability and outstanding orders not double counted |
| Analytics | Sales, margin, aging, sell-through, inventory valuation | Defined metric grain, currency, date basis and exclusions |
| AI | Forecasting, insights, natural-language analysis, suggestions | Least privilege, grounding, evaluation and approval for writes |
| Operations | Offline handling, device usability, audit, monitoring | No silent data loss; conflicts surfaced and resolved |

**Product decisions awaiting confirmation:** wholesale vs retail, POS hardware, GST/tax regions, return/exchange policy, negative stock, multi-currency, multi-warehouse, offline sales, customer loyalty, multi-company billing, AI provider, and web-versus-mobile capability split.

### 3. Source-of-truth precedence

1. Executed and audited code + actual database schema describe **what exists**.
2. Approved PRD, acceptance criteria, ADRs and security policy describe **what should exist**.
3. This blueprint describes target standards when no approved product decision overrides them.
4. AI-generated assumptions are proposals, never silent facts.

Discrepancies must be recorded in an audit or ADR; agents must not unilaterally delete code, restructure the database, or change business meaning to fit this file.

### 4. Recommended architecture

**Default:** modular monolith + managed PostgreSQL + secure backend business operations. Re-evaluate only after measured scaling or isolation needs.

**Clients:** Flutter for Android/iOS and optionally Windows/macOS; web can be Flutter Web or a web-native application where SEO, deep browser integrations, or differentiated admin interaction warrant it. Client technology is an ADR decision, not a mandate to rewrite existing UI.

**Backend:** trusted application services or authorised database functions for inventory, sales, invoicing, transfers and money movement. Use authenticated API contracts, typed request/response validation, centralised domain rules, request correlation and consistent error codes.

**Persistence:** PostgreSQL. Changes via version-controlled migrations, constraints and transactional workflows. Never depend exclusively on frontend validation or client-calculated stock balances.

**Cross-cutting:** identity, tenant-scoped permission enforcement, secrets management, file storage, background workers, auditing, monitoring, backup/restore, CI/CD and feature flags where needed.

**Avoid initially:** unnecessary microservices, CQRS everywhere, multiple conflicting caches, direct AI-to-database writes or unbounded autonomous actions.

### 5. Critical domain invariants

1. Every transactional entity is owned by exactly one tenant; branch ownership is explicit where relevant.
2. A product *style* may contain SKU variants (size/color/etc.); transaction lines reference the correct variant identity.
3. **Physical stock** is derived from recorded receipts, sales, returns, adjustments and transfers, or maintained by an equivalent reconciled transactional model.
4. **Available-to-sell = sellable on-hand − active reservations − other defined holds**; damaged/quarantined stock is not sellable unless policy explicitly permits it.
5. Every stock-changing operation writes the business event and stock effect atomically. Never update one and omit the other.
6. Concurrent attempts to sell the last unit must be serialised or use a database-enforced atomic conditional update; no accidental oversell unless there is an explicit approved backorder policy.
7. Money uses integer minor units or exact decimal fields with defined currency and rounding policy; no binary float for settled amounts.
8. All client retries for financial/stock mutations use a stable idempotency key scoped to an actor/tenant and operation.
9. Issued invoice identifiers are unique per configured series and period; issued records cannot be casually edited or deleted.
10. Returns and exchanges link to original sale lines, define quantity caps, refund method, re-stock quality state and tax adjustment policy.
11. Stock transfers model both source decrement and destination receipt, including an optional in-transit state; no magical instantaneous reconciliation across disconnected branches.
12. Reports derive from canonical transactional data and disclose time basis, timezone, currency, returns and cancellation handling.
13. Every critical state change has durable audit context: who/when/where/why/correlation ID, protecting sensitive fields.
14. AI may recommend and prepare proposed changes but cannot bypass domain rules, tenant access or approval thresholds.

Details and acceptance examples: `docs/03-DATA-MODEL.md`, `docs/04-BUSINESS-LOGIC.md`.

### 6. Database strategy

Define ERDs and explicit constraints before writing schema migrations. Recommended **candidate** entities: organisations, branches, memberships, roles/permissions, staff devices, styles, product_variants, barcodes, price_lists, stock_locations, stock_movements, reservations, stock_balances (projection if justified), vendors, purchase_orders, purchase_order_lines, goods_receipts, customers, sales, sale_lines, payments, invoices, returns, return_lines, stock_transfers, transfer_lines, audit_events, AI_job_runs, notification_outbox and schema_versions.

These are conceptual names, **not commands to create replacement tables**. First map to existing implementation. Prefer compound tenant-safe relationships or equivalent robust cross-tenant integrity. Adopt row-level security where direct database APIs require it; test policies for reads, writes and foreign key references.

Migrations must be additive and backwards-compatible where practical: preflight → migration → code rollout → verification → deferred cleanup. Stage realistic datasets and test rollback/recovery. Do not run production migration automatically.

### 7. UI/UX direction

**Brand:** minimal luxury; matte black, warm charcoal, controlled gold accents, high-contrast readable text, clean typography, generous spacing, purposeful animation. Follow semantic tokens so light/dark and accessibility remain consistent.

**Typography Contract:** Functional application UI (navigation, tables, form labels, filters, metrics) and operational page titles (`Inventory`, `Sales`, `Customers`, `Purchasing`, `Transfers`, `Team`, `Roles & Permissions`, `Locations`, `Settings`) must use clean ThreadStock sans-serif (`Inter`). Editorial serif (`Cormorant Garamond`) is strictly reserved for intentional brand moments (login marketing, onboarding hero, editorial brand showcase). Operational screens must NOT use the editorial serif for headers.

**Usability:** optimise high-frequency flows (barcode scan, quantity adjustment, sale completion, return, purchase receipt). Use deterministic loading, empty, error, success and offline statuses; avoid hidden essential actions. Protect against keyboard overlap, overflow, dynamic text, network delay and slow devices. Different platform layouts may share logic and design tokens but need not copy the same navigation.

**Accessibility:** accessible labels, keyboard paths, focus management, readable contrast, reduced-motion preference and tested text scaling. Decorative gold must never become low-contrast functional text.

### 8. Security and privacy baseline

Enforce authentication, least-privilege permissions and tenant/branch isolation **at trusted service or database boundaries**; frontend hiding is not authorisation. No secrets in distributed clients; keep privileged credentials server-side. Validate every input. Use bounded pagination, rate limits, request size limits, upload checks, safe logging and incident procedures. Align verification with current OWASP ASVS / API Security guidance as suitable to the app.

**Canonical System Roles:** The system enforces four canonical roles: `Owner` (full administration), `Store Manager` (store operations and team management), `Inventory Staff` (stock counts, receiving, adjustments), and `Cashier` (front-of-house POS and customers). Custom roles may be created within a tenant.

Do not expose full customer PII to analytics or AI without an authorised need. Record data retention, export and deletion policy by applicable jurisdiction. No automatic production secret reads or grants.

### 9. AI architecture

Separate deterministic commerce logic from probabilistic AI reasoning. AI input pipeline: authenticate → authorise → scope retrieval by tenant/branch → minimise/redact data → retrieve trusted context → model → validate structured output → verify claims using source data → optional human approval → trusted business command → audit.

Classify AI actions: (a) read-only recommendations; (b) proposals needing review; (c) authorised writes with explicit approval and enforced limits. Evaluate prompts/models using held-out scenarios; measure factual accuracy, numeric consistency, access leakage, tool-call correctness, latency and cost. Fall back gracefully on model failure.

### 10. Performance, offline and resilience

Define performance budgets per device/network tier after real measurements. Instrument p50/p95 API latency, screen load time, crash-free usage and database query times. Paginate large lists, index observed query patterns, avoid N+1 requests and cache only where consistent invalidation exists.

Offline should be explicitly classified per workflow: browse cached catalog; draft sale; queued sale; confirmed sale; etc. A locally saved action must not be represented as a globally confirmed transaction. Reconciliation needs durable IDs, sequencing, conflict policy and visible retry/error states. Offline inventory selling is a separate high-risk design decision; do not enable simply by caching data.

### 11. Quality strategy and definition of done

Every vertical slice must have: approved acceptance criteria; typed API/domain rules; migrations if required; happy/negative/permission/concurrency tests; accessibility and responsive checks; zero known critical security failures; logs/metrics; recovery notes; and a reproducible demo with real persisted data.

Required test layers: domain unit, database integration, migration, API contract, RLS/tenant isolation, end-to-end transaction, concurrency/idempotency, regression, platform UX, performance and restore drill. No generic '100% bug-free' guarantees.

### 12. Delivery pipeline

Discover → specify → ADR if required → branch → implement vertical slice → format/lint/type checks → tests → independent review → PR → staging rehearsal → owner approval for production → deploy with rollback and monitoring. Keep separate development, staging and production datasets and credentials. Features requiring a change of identity, authorisation, tax, stock or financial semantics cannot bypass explicit approval.

### 13. Initial roadmap

- **Phase 0: Evidence-based audit.** Inventory code, backend providers, schemas, security policies, broken flows, design, tests and deployments without modifying production.
- **Phase 1: Stabilise correctness.** Permissions, tenant isolation, stock math, transactions, idempotency, invoicing and data integrity; write failing tests first for known issues.
- **Phase 2: Complete commerce journeys.** Catalog → purchase receipt → sale → invoice → return → transfer → reports.
- **Phase 3: Premium multi-platform UX.** Component tokens, consistent navigation, scan flow, loading/empty/error states and performance.
- **Phase 4: Decision intelligence.** KPI definitions, recommendations, forecast evaluation and controlled AI actions.
- **Phase 5: Operational readiness.** Observability, recovery, scale tests, staged release and runbooks.

### 14. Release readiness gates

- Every critical inventory and money flow has real end-to-end tests.
- No demonstrated cross-tenant read/write via client or exposed API.
- Schema migration tested on staging copy with documented rollback/recovery approach.
- Backup restore performed in a nonproduction environment.
- Screens tested at representative device sizes and text scaling.
- Error monitoring, alerts and incident owner established.
- Critical blockers fixed; remaining risks logged and accepted by owner.
- Deployment and database change separately approved.

### 15. Open decision register

| ID | Decision requiring owner input | Safe default |
|---|---|---|
| DEC-001 | Active repository + current backend | Audit first; do not migrate |
| DEC-002 | Tenant/branch hierarchy | Preserve current model until documented |
| DEC-003 | Negative stock / backorders | Prevent negative sellable stock |
| DEC-004 | Offline sale finality | Offline = pending until server accepts |
| DEC-005 | Tax/invoice jurisdiction and format | Configurable and uncommitted until verified |
| DEC-006 | Refund/exchange policy | Require original-sale linkage and approval |
| DEC-007 | Supported platform feature split | Define per-platform matrix |
| DEC-008 | AI writes and thresholds | Read-only by default |
| DEC-009 | Pricing, discounts and promotions | Server calculates final authoritative totals |
| DEC-010 | Billing/SaaS and data retention | Not implemented by assumption |

### 16. Supporting specification index

- `docs/01-PRODUCT-SCOPE.md`: roles, journeys, platform scopes and initial business questions.
- `docs/02-ARCHITECTURE.md`: module boundaries and API conventions.
- `docs/03-DATA-MODEL.md`: conceptual database design, ledger, integrity and migrations.
- `docs/04-BUSINESS-LOGIC.md`: sales, returns, transfers and reconciliation acceptance scenarios.
- `docs/05-DESIGN-SYSTEM.md`: premium UX and accessibility rules.
- `docs/06-SECURITY.md`: security threats, permissions and tenant isolation.
- `docs/07-TESTING.md`: quality matrix, CI and completion evidence.
- `docs/08-OPERATIONS.md`: deployment, monitoring and recovery.
- `docs/09-AI-SYSTEM.md`: guarded intelligence and evaluation.
- `docs/10-ROADMAP.md`: phased delivery and priority sequencing.
- `docs/11-EXISTING-PROJECT-AUDIT.md`: mandatory no-change technical discovery.

**Engineering principle:** correct data and business behaviour come before decoration. A beautiful but untrusted report, sale, invoice, forecast or stock number is an unfinished feature.
