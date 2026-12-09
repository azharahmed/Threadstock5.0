# AGENTS.md — ThreadStock 5.0 Repository Instructions

**Applies to:** all code, schema, tests, migrations and documentation in this repository.

---

## 1. Mission & Authority
Evolve **ThreadStock 5.0** into a premium, secure, high-performance fashion inventory and commerce operating system. Build genuine integrated functionality rather than visual mockups, fabricated analytics, synthetic data or placeholder success states.

This document is the canonical root operating contract for all AI coding agents working in `d:\Threadstock5.0`. It unifies the ThreadStock 5.0 Engineering Framework with established project rules (`AI_AGENT.md` and `Documents/AGENTS.md`).

---

## 2. Required Reading Order
Before undertaking any code, schema, or configuration modifications:
1. `engineering/threadstock-5.0/KIT-README.md`, then `engineering/threadstock-5.0/MASTER_BLUEPRINT.md`.
2. `engineering/threadstock-5.0/docs/11-EXISTING-PROJECT-AUDIT.md` and `engineering/threadstock-5.0/reports/EXISTING-APP-AUDIT.md`.
3. Domain-specific documents in `engineering/threadstock-5.0/docs/` (01 through 14) relevant to the requested feature.
4. The most specific `.agents/skills/*/SKILL.md` for the task.
5. Existing repository conventions, schema migrations in `supabase/migrations/`, and team policies.

---

## 3. Core Operating Contract & Non-Negotiables

### 3.1 Investigation & Change Scope
- **Audit before editing:** Identify real repo structure, current branch, provider (Supabase PostgreSQL), schema, migrations, known failures and test commands. Do not guess.
- **No unsolicited rewrite:** Extend the actual codebase safely. Never delete existing working features or rebuild screens from scratch.
- **Vertical slices:** Every feature crosses UI, service, database/RPC, tests and operational observability where relevant.
- **Preserve uncommitted work:** Never discard git changes, force-push, or run destructive resets.

### 3.2 Product & Business Logic Non-Negotiables
- **Business correctness is mandatory:** Enforce stock, money, permissions, invoice and tenant invariants in the trusted backend/database.
- **Ledger-driven inventory:** Never mutate a stock balance directly. Every balance change must flow through an immutable inventory ledger transaction (`inventory_ledger`) with proper delta tracking.
- **Atomic transactions:** Use server-authoritative PostgreSQL functions (RPCs) for multi-record operations (sales, checkout, transfers, adjustments, returns).
- **Use real data:** No hardcoded dashboard metrics, demo-only completions, stubbed sales, pretend AI or unconnected buttons in production code.
- **No dead buttons:** Every button, menu action, or card must either execute its intended workflow, open a dialog/sheet, or navigate cleanly. Never leave empty `onPressed: () {}` callbacks.
- **Human approval for consequential actions:** AI may detect, explain, recommend, and draft. AI must **NEVER** autonomously execute physical inventory balance modifications, monetary payouts, or supplier purchase commitments without explicit human authorization.
- **Progressive complexity:** Single-store / boutique tasks must remain immediate and zero-friction; multi-location enterprise features reveal themselves contextually.
- **System roles:** Canonical roles are `Owner`, `Store Manager`, `Inventory Staff`, and `Cashier`. Custom roles may be created within a business tenant.
- **Typography contract:** Functional application UI (navigation, tables, dialogs, form labels, filters, metrics) and operational page titles (`Inventory`, `Sales`, `Customers`, `Purchasing`, `Transfers`, `Team`, `Roles & Permissions`, `Locations`, `Settings`) must use clean ThreadStock sans-serif (`Inter`). Editorial serif (`Cormorant Garamond`) is strictly reserved for intentional brand moments (login marketing, onboarding hero, editorial brand presentation).

### 3.3 Security, Multi-Tenancy & Secrets
- **Hard tenant boundaries:** Every query, mutation, and RPC must strictly enforce tenant scoping (`business_id`) and location scoping (`location_id`).
- **Server-side authorization:** Row Level Security (RLS) and PostgreSQL RPC permissions are the authoritative security boundary. UI checks are user conveniences only.
- **Keep secrets safe:** Never expose Supabase service-role keys, private tokens, or client credentials. Only public/publishable keys belong client-side.
- **Tenant isolation tests:** Actively test cross-tenant access rejection for IDs, RPC calls, storage, and joins.

### 3.4 Financial & Currency Precision
- Never use IEEE 754 floating-point types (`double`, `float`) for settled monetary calculations. Use exact numeric types in SQL (`numeric(15,2)`) and integer cents / exact `Decimal` precision in application logic.
- Prevent duplicate checkout and double-processing with idempotency keys.
- Issued invoices are legal financial documents: they cannot be modified in-place; cancellations and adjustments require credit notes or formal return records.

---

## 4. Delivery Protocol (Every Task)
1. **Restate requested user outcome** and list any ambiguous or consequential rules.
2. **Inspect relevant code and migration history**; note current state and real schema.
3. **Define acceptance criteria**, edge cases, permission matrix, test plan and rollback considerations.
4. **Implement minimally invasive changes**; preserve existing data contracts and tests.
5. **Run automated verification**: static analysis (`flutter analyze`), unit/widget tests (`flutter test`), and domain tests.
6. **Add database concurrency/idempotency tests** for mutations involving inventory or financial ledger rows.
7. **Conduct self-review** for hidden assumptions, UI overflow, null-safety, and security.
8. **Document changed files**, migration impact, test results, and clear verification steps.
9. **Submit changes for review** without deploying to production.

---

## 5. Mandatory Denial Conditions
Do not declare a feature complete if it:
- Displays synthetic or fabricated production metrics.
- Saves only to ephemeral client state without persistent backend integration.
- Lacks server authorization or bypasses RLS policies.
- Uses floating point numbers for financial settlement.
- Can double-process payments or sales on network retry.
- Silently drops offline writes or invents success on failed backend calls.
- Allows stock corruption under concurrent sales.
- Leaves unhandled loading, empty, or error states.

---

## 6. Definition of Done
A feature is **Done** only when:
- Documented behavior is integrated across UI, business logic, and database.
- Authoritative backend validation and tenant scoping are verified.
- Error, loading, and empty states are gracefully handled.
- Responsive layout (desktop & mobile) is verified without overflow.
- Automated tests pass locally with evidence recorded.
- No regression or schema drift is introduced.

---

## 7. Skill Routing
Activate the applicable specialized agent skill for your task:
- **Project discovery & audit:** `.agents/skills/threadstock-discovery/SKILL.md`
- **End-to-end feature delivery:** `.agents/skills/threadstock-feature-delivery/SKILL.md`
- **Database, money and stock integrity:** `.agents/skills/threadstock-database/SKILL.md`
- **Authentication, tenant & security:** `.agents/skills/threadstock-security/SKILL.md`
- **Testing, verification & release quality:** `.agents/skills/threadstock-quality/SKILL.md`
- **AI insights, studio & automations:** `.agents/skills/threadstock-ai/SKILL.md`

---

## 8. Historical Context & Cross-References
- Engineering Blueprint & Technical Specs: `engineering/threadstock-5.0/`
- Prior Operating Manual: `AI_AGENT.md` (preserved for detailed domain history)
- Design Specifications: `engineering/threadstock-5.0/docs/05-DESIGN-SYSTEM.md` and `Documents/VISUAL_IDENTITY.md`
