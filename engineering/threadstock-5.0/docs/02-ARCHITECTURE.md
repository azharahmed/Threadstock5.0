# 02 | Architecture & Integration Contract

## Target: modular monolith first
Use one coherent domain backend initially, partitioned into modules: Identity & Tenancy; Catalog; Pricing; Inventory; Procurement; Commerce; Invoicing; Customers; Reporting; Notifications; AI Intelligence; Operations/Audit.

These are **logical boundaries**, not instructions to create independent microservices.

## Client → trusted service → persistence
- **Frontend:** displays views, gathers intent, validates usability, handles local ephemeral state, never declares stock/money/permission truth.
- **API/domain service:** authenticates, authorises, checks tenant and branch scope, validates contract, enforces domain rules and produces transactionally consistent operations.
- **Database:** enforces relationships, uniqueness, nonnegative constraints where valid, atomic effects and auditability; policy checks where direct data APIs are exposed.
- **Jobs/outbox:** notifications, exports, sync, reporting and external integration triggered reliably.
- **AI service:** filtered read capabilities, structured proposals and auditable authorised tools only.

## API conventions (candidate)
- Explicit schema versioning and stable error codes (`STOCK_INSUFFICIENT`, `PERMISSION_DENIED`, `CONFLICT`, `VALIDATION_ERROR`, `RETRYABLE_UNAVAILABLE`).
- Authenticated caller and scoped tenant/branch from trusted identity, not blindly trusting `tenant_id` in a request body.
- For mutations, include idempotency key and optional `expected_version` for optimistic conflict detection.
- Validate server-side. Sanitise error responses; correlation ID in errors and logs.
- Retain traceable audit IDs for consequential operations.
- Use cursor pagination for growing lists where appropriate. Avoid unbounded exports.

### Example candidate operation (concept only)
```json
{
  "operation": "confirm_sale",
  "tenant_context": "resolved from authenticated membership",
  "branch_id": "validated branch reference",
  "idempotency_key": "stable unique token for one checkout attempt",
  "lines": [{"variant_id":"<real-variant-id>","quantity":1}],
  "payment_intent": "validated by server"
}
```
No API implementation is implied. Actual request fields are subject to schema and financial policy.

## External integration pattern
Payment, SMS/WhatsApp, barcode devices, e-commerce channel and accounting connectors must use purpose-built adapters, retries with bounded backoff, idempotent webhooks and signed event verification. Store provider reference IDs and never trust callback payloads without verification.

## System evolution criteria
Introduce Redis for measured caching/coordination needs, queues for measured job throughput, independent services when release cadence/isolation demands it, and CQRS only if write/read performance justifies the additional consistency complexity.

## Architecture decision records
Use `templates/ADR-TEMPLATE.md` when choosing: database provider; auth solution; tenant structure; offline sale model; ledger storage; invoice numbering; pricing policy; web stack; AI provider; hosting region; or any change affecting data contracts.
