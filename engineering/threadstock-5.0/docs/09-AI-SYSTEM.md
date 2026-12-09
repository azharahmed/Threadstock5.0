# 09 | AI Business Intelligence, Forecasting & Agent Actions

## Product promise
AI must be a trustworthy business assistant, not a stochastic replacement for accounting logic. Insights come from authorised source data with defined metric contracts and measured forecast quality.

## Candidate intelligence capabilities
- Demand and sales forecast by variant/branch/time period.
- Low-stock prioritisation and purchase recommendations using lead time, seasonality, on-order supply and economic order limits.
- Dead-stock/aging analysis; sell-through and return-rate insights.
- Plain-language report questions tied to approved aggregate queries.
- Margin anomaly and stock discrepancy explanations.
- Vendor lead time and purchase fulfilment reliability analysis.
- Guided automation proposals requiring approval before sending external orders or changing records.

## AI request flow
1. Authenticate identity and tenant/branch entitlements.
2. Select approved metric or read-only query route.
3. Retrieve minimal relevant records and redact unneeded PII.
4. Apply deterministic aggregation/validation before model reasoning.
5. Ask model for structured results using validated schema.
6. Recompute numeric claims and validate citations to original rows/aggregates.
7. Present assumptions, freshness, uncertainty, period and recommendations.
8. If action requested, generate a proposal; check policy, thresholds and human approval.
9. Execute a trusted typed backend command with idempotency; audit result.

## Evaluation & guardrails
Hold-out datasets and adversarial tests for: wrong stock totals, fabricated sales, cross-tenant leak, prompt injection through vendor names, unsupported forecast confidence, duplicate procurement, inconsistent currencies, negative margin and unsafe external actions. Track error rate, calibration, cost, latency and abandonment.

## Model and data governance
Provider must be configurable and not embedded in clients. Record model version, parameters, prompt template version, input-data snapshot/time, result and cost where safe. Retention and training usage follow the approved privacy policy. Set per-tenant quotas and fallbacks. Never silently let AI invent a KPI.

## Risk classification
- **Tier 1 / read only:** explanations, forecasts, business questions. Safe to surface after verification.
- **Tier 2 / proposal:** suggested reorder, promotion, adjustment. Requires explicit user review.
- **Tier 3 / execution:** supplier order, inventory write, refund, bulk messaging. Requires strict role + policy + approval + audit; do not delegate unrestricted authority.
