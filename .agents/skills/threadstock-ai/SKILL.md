---
name: threadstock-ai
description: Build auditable, tenant-safe fashion retail AI insights and automations. Use for AI business intelligence, demand forecasting, reorder recommendations, natural language analytics or agents that could call APIs or update business data.
---

# Build auditable, tenant-safe fashion retail AI insights and automations

## When to use
Use for AI business intelligence, demand forecasting, reorder recommendations, natural language analytics or agents that could call APIs or update business data.

## Preconditions
Follow `AGENTS.md`, read the relevant docs and obey existing repository policies. Skills do not override approvals.

## Procedure
1. Read `engineering/threadstock-5.0/docs/09-AI-SYSTEM.md` and the metric/data contracts. Map the exact business question and authoritative source.
2. Gate all source retrieval by authenticated tenant/branch membership. Minimise PII and restrict fields.
3. Compute critical numeric aggregates deterministically; use AI to explain, rank or forecast, never to make up ledgers or financial totals.
4. Create validated structured output, source provenance/freshness, confidence/assumptions and safe fallbacks.
5. Build evaluation fixtures: realistic retail seasonality, missing data, trend reversal, cold start, stale PO, prompt injection and cross-tenant attempts.
6. Log model/prompt version, tool operations, latency and cost without leaking secrets or private payloads.
7. Separate read-only queries, approval-required proposals and authorised writes. Execute writes only via trusted policy-checked backend commands with idempotency.
8. Demonstrate failure and cancellation safely; expose uncertainty in the UI.

## Stop conditions
Unapproved supplier order, refund, user access change, stock write or external email/message; direct raw SQL from unrestricted model output; unverified source and fabricated KPIs.
