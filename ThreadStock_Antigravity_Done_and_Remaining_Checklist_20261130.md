# ThreadStock — Completed Work and Remaining Engineering Checklist

**Snapshot:** 30 November 2026 · Prepared for Azhar's later Antigravity session.

**Use this after the current reporting-authorization correction finishes and its evidence is reviewed.** This is a planning checklist, not authorization to mutate existing QA, deploy, publish or push. No implementation was performed while creating it.

## Current status — read before starting

- **Historical functional acceptance:** the reported ledger is **66/66 gates, 11/11 modules**, for the documented local-QA scope. Preserve its evidence and limits.
- **Fresh installation:** standard Supabase CLI 2.101.0 replay passed all **61 migrations through 077** on fresh PostgreSQL 17.6 with optional seeding disabled.
- **Existing-database upgrade:** the restored-copy execution and data/history preservation checks passed, but **authorization failed**. Do not mark the upgrade or release ready.
- **Current priority:** a Cedar-only sales actor can obtain Birch reporting data and a direct Birch sales row; an inventory-only actor receives reporting data without `sales.view`. Several exposures predate the rehearsal. Migration 062 makes two formerly broken reporting lists return unauthorized data as well.
- **061–063 remain held on existing local QA.** A matching installed function body is not proof that a missing migration version was executed. No fabricated/repaired history is authorized.
- The current correction has been assigned to Antigravity in the conversation, but **no completed fix package has been reviewed here yet**. Its completion must be verified before this checklist advances.
- The last reviewed compatibility baseline is `e3f1ebec6333e1b8d43df35917a6dd3bdfbc0bed`, parent `f0cd2b6707941018fc32995b09135cad031441e6`. These are reference points, not a claim that the still-vulnerable candidate is safe for release. Start future work from the actual reviewed successor after the current fix.

## How to use the checkboxes

- **[x]** means the stated bounded task has evidence or a recorded decision. It does not imply production readiness.
- **[ ]** means the task remains open; a successful test of a different scope does not close it.
- **Partial evidence** means reuse applicable work and investigate only the remaining gap.
- **Not assessed** means unknown, not necessarily missing or defective.
- **Conditional** means first determine whether an actual feature or deployment requires it.
- **Deferred** means do not implement without a measured need and an explicit decision.
- **Design knowledge** means understand and document the choice; no extra service is automatically required.

Do not turn these 111 terms into 111 mandatory implementation projects. Do not calculate a new completion percentage by dividing checked terms by 111: their scopes differ, and several terms are optional tools or background concepts.

For every new check record: **owner, baseline commit, target environment, expected behavior, actual result, evidence path, date, coverage limits and independent-review decision**. Keep secrets and private backups out of review packages.

## A. Completed building blocks — carry forward

- [x] Historical local-QA functional acceptance recorded as 66/66, with documented exclusions. This is the reported acceptance status; the latest formal ledger itself was not attached to the current upgrade package.
- [x] Local release candidate pinned at `f0cd2b6707941018fc32995b09135cad031441e6` in a separate candidate branch.
- [x] Compatibility successor pinned at `e3f1ebec6333e1b8d43df35917a6dd3bdfbc0bed`; focused diff removes 068 self-registration and adapts the config for CLI 2.101.0.
- [x] Standard fresh CLI replay: all 61 migrations through 077, correct ordered history, one 068 row, and zero businesses/sales before fixtures.
- [x] Focused transfer receipt checks: foreign-tenant denial, partial receipt of two units, duplicate receipt with zero extra credit, and final reconciliation to five units.
- [x] Read-only existing local-QA inspection and logical backup; restored disconnected copy matched all 58 original history rows and 63 table fingerprints.
- [x] Exact 061, 062 and 063 SQL applied to the clone only, recording actual execution history; the clone reached 61 versions while preserving the original rows.
- [x] All 129 existing refunds reconciled in the inspected snapshot; the clone installed a validated 063 constraint and rejected an invalid refund. This does not mean 063 is installed on existing QA.
- [x] Reporting permission failures reproduced with verified actor grants and allowed/denied locations, with before/after classification.
- [x] Disposable resources removed and preservation checks recorded for existing QA, pinned refs, main, original Git index, historical evidence and ledger.

### Scoped prior evidence to reuse where applicable

- [x] Automation execution, duplicate handling, explicit retry, rollback and concurrency cases exist for the accepted local scope.
- [x] Role and member uncertainty feedback, failed-refresh locks and one-mutation recovery have repository/widget and relevant native evidence.
- [x] Authenticated tenant/delegation denial matrices and scoped location checks exist for the previously tested actions.
- [x] Windows cold-relaunch persistence and truthful Last Run behavior have module-specific evidence.

These checks do not cover the newly found reporting exposure, production configuration, every cache, every retry boundary, complete offline operation, or deployment.

## B. Current task — must close first

- [ ] Review the reporting correction's exact source and evidence; do not assume it is complete because work has started.
- [ ] Enforce the required grant and saved location scope across all six reporting RPCs: `get_sales_reporting_summary`, `get_sales_reporting_series`, `get_sales_reporting_transactions`, `get_customer_reporting_metrics`, `get_sales_transactions`, and `list_sale_returns`.
- [ ] Protect exposed direct sales/refund reads and related item/view paths; hiding UI controls is insufficient.
- [ ] Verify explicit unauthorized-location requests disclose no protected data. Omitted, null or “all” filters must include only authorized locations, as defined by the approved contract.
- [ ] Verify owners retain correct results; Cedar sales actors receive only permitted data; inventory-only, foreign-tenant, anonymous and revoked actors cannot obtain protected reports.
- [ ] Preserve customer metrics, financial totals, refund reconciliation, audit behavior and legitimate POS operations.
- [ ] Verify a forward-only correction on both a fresh full replay and a restored-copy upgrade. Keep unsafe intermediate definitions unexposed during the proposed upgrade.
- [ ] Prove data and original history preservation; record new versions only after their reviewed SQL actually executes.
- [ ] Package independent readbacks, focused regressions, SQL/API coverage limits and cleanup evidence; obtain the correction review decision.
- [ ] Update the target-specific 061–063 decision and proposed apply commands. Changing existing QA remains a separate authorization.

**Exit:** the reporting blocker is explicitly closed by reviewed evidence. Preserve the historical 66/66 ledger and record the new release disposition separately.

## C. Later Antigravity workstreams

### 1 — Evidence register and supported scope

- [ ] Identify the actual reviewed successor commit after the current correction; preserve previous pinned candidates.
- [ ] Read the accepted coverage limits and carry forward applicable tests instead of repeating unchanged suites.
- [ ] Classify every term in section D and assign an owner and evidence path for every required item.
- [ ] Record pilot workload assumptions: tenants, users/cashiers, catalog size, sales volume, media, AI usage and devices.
- [ ] Define supported offline behavior, invitation entry paths and release platforms. Keep native Retry/external-link claims limited until verified.
- [ ] Agree measurable pilot goals and stop criteria; do not invent an uptime guarantee.

### 2 — Security and access

- [ ] Close the current reporting authorization blocker first.
- [ ] Inventory Auth, Data API, RPC, Storage and any custom backend exposure, including grants, RLS, definer/invoker behavior and location filtering.
- [ ] Verify expiry, refresh, sign-out, revocation and tenant-switch cache clearing on the current release candidate.
- [ ] Review operator account access, MFA, least privilege and recovery ownership.
- [ ] Confirm service-role, database, SMTP and AI credentials are server-side and absent from client builds, logs and archives.
- [ ] Assess rate limits and cost controls for Auth, invitations, uploads and AI; test useful rejection behavior.
- [ ] Test SQL injection and only the web/URL-fetch attack surfaces that actually exist; document CORS/CSRF/XSS/SSRF applicability.
- [ ] Verify production HTTPS/certificate behavior in the separately authorized environment; never ship disabled certificate verification.

### 3 — Backup and disaster recovery

- [ ] Agree recovery point and recovery time objectives with Azhar.
- [ ] Inventory database data, Storage object bytes, required configuration and any secrets requiring separate recovery handling.
- [ ] Document backup ownership, schedule, retention, encryption and access control for the intended hosting plan.
- [ ] Restore database and media together into isolation; validate catalog images, logos, history and representative documents.
- [ ] Measure actual restoration time and data currency; verify business and permission readbacks.
- [ ] Document the operator recovery runbook and rehearse it. Database metadata or successful backup creation alone is insufficient.

### 4 — Observability and support

- [ ] Inventory existing logs and remove sensitive tokens, passwords and unnecessary customer payloads.
- [ ] Add or verify safe request correlation from customer error to authoritative server outcome.
- [ ] Measure critical failures, latency, capacity and backup age; add job/sync metrics only when those features exist.
- [ ] Define SLIs/SLOs and a small set of actionable alerts, each with an owner.
- [ ] Trigger a controlled failure and prove alert delivery and investigation.
- [ ] Write incident severity, communication, rollback/restore and escalation procedures; name primary and backup responders.

### 5 — Performance and offline behavior

- [ ] Profile representative Flutter navigation, large lists, images, sign-in cycles and memory usage in an appropriate performance build.
- [ ] Count requests and identify N+1 reads; collect slow-query plans before adding indexes.
- [ ] Measure p50/p95/p99 and throughput under the agreed pilot workload plus headroom.
- [ ] Verify capacity and pool limits for actual backend connections; Flutter stays on the authorized API path.
- [ ] Test concurrent critical stock/money actions and confirm unchanged reconciliation.
- [ ] Test network loss before/during/after writes; keep uncertain outcomes distinct and prevent duplicate effects.
- [ ] Validate durable pending operations, local sensitive data and reconnection policy wherever offline operation is supported.
- [ ] Test stale device clocks, timezones and permission revocation without granting authority from cached state.

### 6 — Windows delivery and staging

- [ ] Pin SDK, dependencies, CLI, database compatibility and clean-build inputs.
- [ ] Automate the selected regression, security and fresh-replay checks in CI; local scripts alone do not establish CI coverage.
- [ ] Build and identify a Windows release installer, including its signing and distribution decisions.
- [ ] Verify startup configuration, installation, update interruption, old-client compatibility and rollback behavior.
- [ ] Use a separately authorized staging environment for current critical customer flows and relevant API boundaries.
- [ ] Verify native invitation launching and workspace Retry only if included in the supported rollout; otherwise state the limitation explicitly.
- [ ] Retain source/build/installer identity, checksums, release notes and an approved rollback/restore plan.

### 7 — Controlled pilot

- [ ] Obtain separate rollout approval naming customer scope, devices and supported features.
- [ ] Establish support contacts, customer onboarding, measured goals and stop criteria.
- [ ] Release to a small named cohort and watch correct business outcomes, not only crash counts.
- [ ] Review real errors, latency, cost, restore readiness and customer feedback before widening scope.

### 8 — Growth and optional architecture

- [ ] Review measured bottlenecks before selecting queues, more compute, replicas or partitions.
- [ ] If durable jobs are approved, define idempotency, retries, backpressure, dead-letter handling, monitoring and authorized replay.
- [ ] Keep unattended business execution outside scope until separately designed, secured, tested and approved.
- [ ] Defer Kubernetes, Helm, sharding and multi-region deployment unless a documented requirement justifies them.

## D. Complete 111-term status register

The checkboxes here concern the stated topic's readiness review, not simply whether a tool name appears in the repository. Most items are open because no complete evidence was supplied for that scope. Conditional/knowledge rows can be closed by a documented applicable decision; they do not automatically require implementation.

### Requests and API infrastructure

- [ ] **1. Rate Limiting — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Review Auth, invitation, upload and AI limits; verify server enforcement and useful 429 feedback.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **2. Caching — Partial evidence.**
  - Known: Scoped cache, business-switch and invalidation fixes have prior widget/native evidence. A whole-application cache inventory remains unverified.
  - Next: Audit tenant and actor cache keys, expiry, sign-out clearing and permission-change invalidation.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **3. Load Balancing — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Document the hosted path; add application balancing only when operating multiple backends.
  - Timing: Platform / growth. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **4. Reverse Proxies — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Document gateway routes, trusted headers, request sizes and timeouts; avoid an unnecessary extra proxy.
  - Timing: Platform / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **5. API Gateways — Partial evidence.**
  - Known: Local gateway/Data API and authenticated RPC paths have been exercised. The reporting read exposure is an open server authorization defect.
  - Next: Inventory the Supabase API entry points and enforce authentication, grants and endpoint limits.
  - Timing: Platform / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **6. CI/CD — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Pin toolchains, automate curated tests and fresh replay, archive build identity, and require explicit deployment approval.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [x] **7. Docker — Evidenced — local scope only.**
  - Known: Docker-based local QA and disposable replay/restore isolation and cleanup are demonstrated. No production Docker or self-hosting claim is made.
  - Next: Reuse proven disposable QA and replay runners; document pinned images and deterministic cleanup.
  - Timing: Carry forward / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **8. Kubernetes — Deferred — measured need required.**
  - Known: No current requirement or measured bottleneck has been established for implementing this.
  - Next: Defer unless a self-hosted multi-service workload has an operational need that simpler hosting cannot meet.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **9. Service Discovery — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Document existing endpoints; use platform discovery rather than inventing a service registry.
  - Timing: Platform / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **10. Circuit Breakers — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Consider for AI and third-party calls; expose degraded states and bound recovery probes.
  - Timing: Pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **11. Timeouts — Partial evidence.**
  - Known: Bounded database/process deadlines exist in reviewed migration runners. Application-wide request deadlines are not yet inventoried.
  - Next: Inventory network, database and job deadlines; preserve uncertain-write identity rather than report false failure or success.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **12. Retries — Partial evidence.**
  - Known: Automation retry, duplicate delivery and uncertain-write recovery have scoped backend/widget/native evidence. This is not evidence for every endpoint.
  - Next: Reuse verified retry contracts and classify safe reads, definitive denials and uncertain writes separately.
  - Timing: Carry forward / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **13. Exponential Backoff — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Use bounded backoff with jitter for transient failures, honoring Retry-After where applicable.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **14. Idempotency — Partial evidence.**
  - Known: Automation execution and cumulative transfer receipts have demonstrated duplicate safety. Payment, import and offline-sync coverage needs its own inventory.
  - Next: Carry forward automation and receipt evidence; audit sale, payment, refund, import and sync boundaries for gaps.
  - Timing: Carry forward / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

### Background work and realtime

- [ ] **15. Message Queues — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Introduce only for approved exports, imports or AI jobs that need durable delivery and bounded workers.
  - Timing: Conditional / pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **16. Pub/Sub — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Choose only for an actual multi-consumer event; define authorization and delivery guarantees.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **17. Event-Driven Architecture — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Keep critical stock and money writes transactional; publish authorized downstream events after commit when needed.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **18. Distributed Transactions — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Prefer one PostgreSQL transaction for current in-database business operations; identify genuine external boundaries first.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **19. Saga Pattern — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Consider for real external payment or fulfillment workflows; compensation is a new business action, not erasure of history.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **20. Dead Letter Queues — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: If queues are introduced, retain failed-job reason, attempt count and an authorized replay process.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **21. Cron Jobs — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Require scoped ownership, overlap prevention, idempotency, visibility and approval before enabling unattended work.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **22. WebSockets — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Verify only the realtime features actually used, including reconnect, tenant filtering and token refresh.
  - Timing: Conditional / pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **23. Long Polling — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Use only if required by a chosen delivery mechanism; avoid adding a second realtime mechanism without need.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **24. Server-Sent Events — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Assess for approved streamed AI or job progress; handle cancellation, authorization and reconnect.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

### Database and concurrency

- [ ] **25. Database Indexing — Partial evidence.**
  - Known: Canonical automation uniqueness/index checks were verified. General production query-index suitability has not been profiled.
  - Next: Measure common tenant, location and date filters; use representative query plans before adding indexes.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **26. Query Optimization — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Profile slow search, sales reporting, stock and history reads on realistic data in staging.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **27. N+1 Queries — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Count requests per screen and replace avoidable repeated reads with appropriately authorized batched queries.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **28. Connection Pooling — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Keep Flutter on the Data API; select appropriate server-side pooling for any backend or worker and check connection budgets.
  - Timing: Platform / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **29. Read Replicas — Deferred — measured need required.**
  - Known: No current requirement or measured bottleneck has been established for implementing this.
  - Next: Consider only after measured read pressure; never use lagging reads to confirm critical writes.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **30. Sharding — Deferred — measured need required.**
  - Known: No current requirement or measured bottleneck has been established for implementing this.
  - Next: Defer; require measured capacity limits, tenant-routing design and a safe migration strategy first.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **31. Partitioning — Deferred — measured need required.**
  - Known: No current requirement or measured bottleneck has been established for implementing this.
  - Next: Consider for large ledgers or audit history only when plans and retention needs justify it.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **32. Replication — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Document the selected hosting plan's guarantees and lag; replication is not a substitute for recoverable backups.
  - Timing: Platform / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **33. Leader Election — Deferred — measured need required.**
  - Known: No current requirement or measured bottleneck has been established for implementing this.
  - Next: Avoid unless replicated schedulers or workers require a single coordinator; consider simpler database ownership leases first.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **34. CAP Theorem — Design knowledge / applicability review.**
  - Known: Understand the trade-off and document how the current platform handles it; no separate custom service is assumed.
  - Next: Use it to reason about disconnected behavior, not as a request to add infrastructure.
  - Timing: Design knowledge. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **35. Eventual Consistency — Partial evidence.**
  - Known: Unconfirmed writes and refresh recovery have scoped evidence. General offline consistency and stale-cache policy remain unverified.
  - Next: Label cached and sync states; keep authoritative stock and monetary decisions on confirmed server state.
  - Timing: Before pilot / design. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **36. Optimistic Locking — Partial evidence.**
  - Known: Stale async ownership and session response guards have scoped evidence. Versioned concurrent-edit protection is not comprehensively inventoried.
  - Next: Audit concurrent edit overwrite risks and use version checks where the current transaction model does not prevent them.
  - Timing: Before pilot / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **37. Pessimistic Locking — Partial evidence.**
  - Known: Reviewed automation rule locking and business transactions have concurrency evidence. Confirm applicability to each additional critical workflow.
  - Next: Reuse stock and automation transaction evidence; keep a documented consistent lock order.
  - Timing: Carry forward. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **38. Distributed Locks — Partial evidence.**
  - Known: Automation uses database advisory coordination. That proves a bounded use case, not a need for a new distributed lock service.
  - Next: Use database-supported coordination where sufficient; do not add another lock service without a justified cross-system need.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **39. Race Conditions — Partial evidence.**
  - Known: Automation and stock concurrency cases have scoped evidence. Newly exposed read and future sync/job boundaries remain to assess.
  - Next: Carry forward relevant concurrency tests; check newly exposed payment, sync and job boundaries.
  - Timing: Carry forward / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **40. Deadlocks — Partial evidence.**
  - Known: The 073 rule-lock change has two-session no-deadlock evidence. Production lock-wait monitoring is not established by that test.
  - Next: Reuse the reviewed rule-lock correction; monitor lock waits and keep transactions short and consistently ordered.
  - Timing: Carry forward / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

### Runtime, scaling and releases

- [ ] **41. Memory Leaks — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Profile repeated navigation, image viewing, large lists and sign-in cycles; dispose streams, controllers and listeners.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **42. Garbage Collection — Design knowledge / applicability review.**
  - Known: Understand the trade-off and document how the current platform handles it; no separate custom service is assumed.
  - Next: Measure allocation pressure and pauses in Flutter; do not attempt to replace runtime memory management.
  - Timing: Platform / performance. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **43. Thread Safety — Partial evidence.**
  - Known: Session generations and late-response guards have widget evidence. A complete isolate/shared-state review has not been performed.
  - Next: Audit asynchronous ownership and isolate boundaries; an await can create a stale-state race even without shared threads.
  - Timing: Before pilot / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **44. Backpressure — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Bound imports, upload batches, event buffers and AI jobs; show progress or capacity feedback.
  - Timing: Before pilot / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **45. Autoscaling — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Verify actual service capabilities and limits; introduce scaling only with workload metrics and spend controls.
  - Timing: Growth / platform. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **46. Horizontal Scaling — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Keep custom backend state external and job delivery idempotent before multiplying workers.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **47. Vertical Scaling — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Compare query tuning and larger compute against measured bottlenecks and budget.
  - Timing: Growth / platform. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **48. CDN — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Evaluate existing Storage asset delivery, image sizes, privacy and cache behavior before adding another CDN.
  - Timing: Platform / pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **49. Edge Caching — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Prefer public or safely scoped assets; do not cache private business responses under shared keys.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **50. Cache Invalidation — Partial evidence.**
  - Known: Scoped tenant/logo/session cache fixes have prior evidence, including the subsequent logo follow-up reported before the release candidate. Reconfirm the current candidate and all critical caches.
  - Next: Test logo changes, business switching, permission revocation, stock changes and sign-out; carry forward accepted fixes.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **51. Feature Flags — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Use for pilot exposure and risky integrations; flags never replace server authorization.
  - Timing: Before pilot / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **52. Blue-Green Deployment — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Consider for custom backend availability; keep database changes backward compatible with both versions.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **53. Canary Releases — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Use a small customer or device cohort and monitor errors, reconciliation and rollback criteria.
  - Timing: Pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **54. Rolling Deployments — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Use only for self-managed multi-instance services; validate compatibility with older desktop clients.
  - Timing: Platform / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **55. Rollbacks — Partial evidence.**
  - Known: Rollback of actions and audit failures, plus disposable restore/data comparison, has been exercised. A release installer and operational recovery drill remain open.
  - Next: Rehearse app rollback and forward database correction or verified restore; do not blindly reverse data migrations.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **56. Health Checks — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Check Auth, Data API, Storage and critical RPC availability without business writes or sensitive output.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **57. Liveness & Readiness Probes — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Configure only for services operated by us; dependency failure should not cause pointless restart loops.
  - Timing: Platform / conditional. Evidence/owner/date: _to be linked by Antigravity_.

### Observability

- [ ] **58. Monitoring — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Create a minimal operational view for failures, latency, capacity, storage and backup age.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **59. Logging — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Use structured errors, safe request identifiers and redaction; keep passwords, tokens and customer payloads out.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **60. Distributed Tracing — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Start with request correlation; add end-to-end traces when the actual service chain needs them.
  - Timing: Pilot / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **61. Metrics — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Measure critical action failures, latency percentiles, database utilization, job depth and sync conflicts.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **62. Alerts — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Test routing and ownership for sustained failures, backup problems and financial or stock reconciliation anomalies.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **63. SLOs — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Set realistic pilot goals from measured critical workflows; avoid claiming an untested uptime guarantee.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **64. SLIs — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Define successful checkout, authoritative stock reads and response times, including measurement windows.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **65. Error Budgets — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Use measured failures to decide whether to ship features or prioritize reliability.
  - Timing: Pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **66. Observability — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Ensure one failed business action can be traced safely from UI feedback to server outcome.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

### Security

- [ ] **67. Secrets Management — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Keep service-role, database, SMTP and AI secrets server-side; inventory rotation, access and recovery procedures.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **68. IAM — Partial evidence.**
  - Known: Role/delegation, action-denial and location-scope cases have evidence. Current reporting and direct-sales reads violate required grant/location scope.
  - Next: Reuse role and delegation evidence; verify hosting-console access, MFA and least-privilege operational accounts.
  - Timing: Carry forward / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **69. OAuth — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: If social sign-in or integrations are offered, verify redirect binding, PKCE or state as applicable and account linkage.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **70. JWT Rotation — Partial evidence.**
  - Known: Session-expiry and revocation feedback has scoped widget/native evidence. Signing-key rotation, refresh behavior and operational procedures need explicit verification.
  - Next: Test expiry, refresh, sign-out and revocation; distinguish signing-key rotation from access-token renewal.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **71. TLS — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Verify production HTTPS and certificate validation; never ship disabled certificate verification.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **72. Encryption at Rest — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Verify hosted database and object settings, local sensitive cache protection, key access and backup protection.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **73. Encryption in Transit — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Verify every app, API, database and storage route, including uploads and operational connections.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **74. WAF — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Assess provider protections and exposed custom endpoints; configure controls for a documented threat rather than assume coverage.
  - Timing: Platform / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **75. DDoS Protection — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Document provider coverage, account limits, rate controls and the incident response path.
  - Timing: Platform / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **76. CORS — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Audit if a web client or browser flow exists; CORS does not authorize users and does not protect a native API.
  - Timing: Conditional / web. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **77. CSRF — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Review cookie-authenticated web surfaces and callback flows; native bearer-token calls have a different threat model.
  - Timing: Conditional / web. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **78. SQL Injection — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Review parameter binding and dynamic SQL in RPCs and tooling; test validation at actual exposed boundaries.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **79. XSS — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Review Flutter web, embedded webviews, HTML email and exported HTML where present; use safe rendering.
  - Timing: Conditional / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **80. SSRF — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Audit URL-fetching AI, image and import features; restrict destinations and block internal-address access where relevant.
  - Timing: Conditional / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

### Recovery and platform limits

- [ ] **81. Database Migrations — BLOCKED / partial evidence.**
  - Known: Fresh 61/61 replay and clone-only execution/data preservation passed. Existing-target reporting permissions failed; 061–063 remain held.
  - Next: Carry forward 61/61 standard replay; finish the 061–063 target-history assessment and restored-copy upgrade rehearsal.
  - Timing: Carry forward / current. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **82. Schema Versioning — Partial evidence.**
  - Known: Versioned migrations and local commit/build identity are recorded. Compatibility with older installed desktop clients is not yet established.
  - Next: Record app/API/database compatibility and support older installed clients with compatible contract changes.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **83. Disaster Recovery — Partial evidence.**
  - Known: A database-only restored-copy rehearsal preserved 63 table fingerprints. Complete database plus Storage/config recovery with measured objectives is not yet proved.
  - Next: Define acceptable data loss and recovery time, then measure a full restore including Storage and configuration.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **84. Backups — Partial evidence.**
  - Known: A read-only logical dump was successfully restored on a disconnected clone. This does not establish a backup schedule, retention or Storage-object restoration.
  - Next: Inventory database, Storage objects and required configuration; verify restoration, not just successful backup creation.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **85. Failover — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Document available provider behavior and a tested manual fallback; avoid promising zero downtime without evidence.
  - Timing: Platform / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **86. Multi-Region Deployment — Deferred — measured need required.**
  - Known: No current requirement or measured bottleneck has been established for implementing this.
  - Next: Defer until business recovery or latency requirements justify replication, routing, residency and consistency costs.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **87. Chaos Engineering — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Start with bounded disposable tests for network loss, read failure, token expiry and dependency outage.
  - Timing: Pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **88. Cost Optimization — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Track database, Storage egress, realtime and AI usage per tenant; set budgets and abuse limits.
  - Timing: Before pilot / pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **89. Cold Starts — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Measure only the functions or AI workers actually used; include timeout and user feedback behavior.
  - Timing: Pilot / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **90. Serverless Limits — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Inventory chosen platform limits and constrain expensive work or move it to an approved worker when justified.
  - Timing: Before pilot / conditional. Evidence/owner/date: _to be linked by Antigravity_.

### Performance and networking

- [ ] **91. Latency — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Measure end-to-end search, checkout, save and startup time on realistic devices and data.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **92. Throughput — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Load-test the expected pilot workload plus agreed headroom in staging; preserve correctness under load.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **93. P99 Latency — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Record tail behavior under representative workloads and clearly state sample size and measurement conditions.
  - Timing: Before pilot / measure. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **94. Tail Latency — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Investigate slow outliers, lock waits and retry amplification, not only average speed.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **95. Network Partitions — Partial evidence.**
  - Known: Controlled lost/contradictory responses and safe refreshes have evidence. Broader offline and connection-loss behavior still needs an explicit policy and tests.
  - Next: Test dropped connections during sales and writes; show pending or unconfirmed state and reconcile without duplicate effects.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **96. Clock Skew — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Use server-authoritative ordering and expiry checks; test device clock differences and timezone boundaries.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **97. DNS — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Check production domains, resolution failures and certificate renewal ownership; keep local and hosted endpoints distinct.
  - Timing: Platform / before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **98. TCP vs UDP — Design knowledge / applicability review.**
  - Known: Understand the trade-off and document how the current platform handles it; no separate custom service is assumed.
  - Next: Understand dependency choices; do not redesign Flutter-to-Supabase communication without a measured requirement.
  - Timing: Design knowledge. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **99. HTTP/2 & HTTP/3 — Design knowledge / applicability review.**
  - Known: Understand the trade-off and document how the current platform handles it; no separate custom service is assumed.
  - Next: Use supported secure client/provider transports; optimizing business queries matters before custom protocol work.
  - Timing: Platform / design. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **100. gRPC — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Keep existing Data API and SQL RPC contracts unless new service-to-service workloads justify another protocol.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

### Integrations and operations

- [ ] **101. Webhooks — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: When enabled, verify signatures, freshness, tenant routing, idempotency, durable processing and replay behavior.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **102. API Versioning — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Document compatible RPC changes and older Windows client support; add new versions for breaking changes.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **103. Semantic Versioning — Partial evidence.**
  - Known: Candidate commits and build hashes are pinned. Customer-facing app release numbering and compatibility policy remain unverified.
  - Next: Assign app releases and change notes consistently; use a separate schema/API compatibility record.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **104. Infrastructure as Code — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Record reproducible configuration and environment differences without committing secrets.
  - Timing: Pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **105. Terraform — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Choose it only when the infrastructure inventory and change frequency justify it; no automatic migration from current workflows.
  - Timing: Conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **106. Helm Charts — Deferred — measured need required.**
  - Known: No current requirement or measured bottleneck has been established for implementing this.
  - Next: Not required without a justified Kubernetes deployment.
  - Timing: Growth / conditional. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **107. Build Caching — Conditional — assess applicability.**
  - Known: No complete current implementation/configuration evidence was supplied. Implement only for a supported feature or justified deployment requirement.
  - Next: Optimize CI after deterministic correctness; key caches by SDK, dependencies and platform and verify clean builds.
  - Timing: Pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **108. Dependency Hell — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Pin SDK/CLI/dependencies, audit licenses and known advisories, and test updates in a separate candidate.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **109. Production Incidents — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Prepare severity definitions, customer communication, rollback decisions and evidence-preserving runbooks.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **110. On-Call — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Assign primary and backup contacts and realistic coverage for the pilot.
  - Timing: Before pilot. Evidence/owner/date: _to be linked by Antigravity_.

- [ ] **111. Postmortems — Verification needed.**
  - Known: Not established by the reviewed evidence. Inspect before deciding whether code, configuration or only documentation is needed.
  - Next: Record impact, cause, detection, recovery and concrete prevention actions without blame.
  - Timing: Pilot. Evidence/owner/date: _to be linked by Antigravity_.

## E. Additional ThreadStock checks outside the video's terms

- [ ] Tenant/location isolation: verify all newly changed endpoints and direct reads, including aggregates and metadata.
- [ ] Stock/money integrity: preserve authoritative transactions, integer minor-unit calculations, tax/refund rules and audit atomicity.
- [ ] Offline policy: define what can be accepted offline, local durability, conflict resolution and overselling exposure; do not promise guaranteed stock availability while disconnected without a design that provides it.
- [ ] Device security: protect tokens, tenant caches and pending operations; clear inaccessible data appropriately.
- [ ] Imports/exports: validate scope, file contents/limits, duplicates and partial-failure recovery.
- [ ] Accessibility: verify keyboard focus, scaling, contrast, comprehensible feedback and representative customer devices.
- [ ] AI grounding: test against real authorized data with provenance and meaningful uncertainty.
- [ ] AI action boundaries: keep approval-required POs/transfers and stock/payment authority in deterministic authorized server workflows.
- [ ] AI prompt injection and output validation: treat model content and imported text as untrusted.
- [ ] AI evaluation and cost: create a small versioned business-question benchmark, abstention cases, quality checks and usage limits before expanding AI exposure.
- [ ] Data lifecycle and support: define retention/deletion/export/recovery behavior and support ownership for the actual customer scope.

## F. Evidence anchors already available

Paths below refer to the Windows project root `D:\Threadstock5.0`. Use the current files and verify their hashes before carrying evidence forward. They are references, not approval to rerun scripts.

| Evidence | Windows-relative path | Recorded SHA-256 | What it proves |
|---|---|---|---|
| Initial local candidate | `review_packages/release/local_rc_20261130.zip` | `5e139ba85d6b67b6937db65b0d646fefd03ab1e5a63ff3b4b5194ba27a230b8b` | Controlled replay and bounded catalog/audit/delegation/commerce probes; standard replay originally failed at 068. |
| Replay compatibility | `review_packages/release/replay_compatibility_20261130.zip` | `4bd80ee5dafbcb077281817c2ad6f5728f286e0409aa8c150540b6a902f93aa8` | Standard 61/61 fresh replay and four receipt checks. Its success does not prove the newly tested reporting location/grant rules. |
| Existing-target upgrade rehearsal | `review_packages/release/upgrade_rehearsal_061_063_20261130.zip` | `5fa5ebcd3949e76e6a6ef2916052afc5571aa0128fda6f13e423ee267ed6f2e4` | Clone restoration/execution/data preservation and the confirmed reporting failures. Decision: HOLD. |
| Historical functional ledger | `review_packages/settings/stage6/QA_STATUS_AND_HANDOVER.md` | `0e59bfad5a7087e41a81c7b530a4e6ac42595f61a61b5f56d6dfd8525eacf84d` | Recorded 66/66 local-QA acceptance, as referenced by the release evidence. Preserve its scope and exclusions. |
| Broader explanation | `ThreadStock_Engineering_Readiness_Roadmap_20261130.md` supplied in this conversation | Separate planning document | Definitions and rationale for all 111 terms. This checklist updates the immediate status after the failed authorization rehearsal. |

Specific starting documents for the current blocker:

- `review_packages/release/upgrade_rehearsal_061_063_20261130/REVIEW.md`
- `review_packages/release/upgrade_rehearsal_061_063_20261130/COMMANDS.md`
- `review_packages/release/upgrade_rehearsal_061_063_20261130/logs/06_reporting_permission_decision.json`

## G. Paste into Antigravity later

> The current reporting-authorization task takes priority. Start this readiness backlog only after its completed review package is verified and the release blocker is explicitly resolved. Read this checklist and the actual latest reviewed successor commit; do not assume the old candidate is fixed. Preserve the 66/66 historical local-QA ledger and its exclusions.
>
> First create a versioned readiness register from sections C–E. Classify each item as evidenced for a stated scope, partial evidence, verification needed, confirmed gap, conditional, deferred or not applicable. Attach evidence links and environment/commit identifiers. Reuse applicable accepted tests instead of repeating unchanged suites. Do not mark a managed service feature enabled without inspecting its actual configuration.
>
> Work in small reviewable slices: security and authorization, database plus Storage recovery, diagnostics and incident ownership, measured performance/offline correctness, then Windows release delivery and a separately approved pilot. Implement only confirmed gaps; investigate before rewriting working code. Do not add Kubernetes, sharding, a new gateway or unattended execution just to tick terminology boxes.
>
> Inspect Git state and use an isolated worktree or equivalent checkout for source changes. Preserve unrelated staged/unstaged work, the original index, historical migrations, pinned commits and historical evidence. Keep credentials out of chat/logs/packages. No production access, existing-QA writes, deployment, commit/push or customer rollout is authorized by this planning checklist. Package diffs, relevant test results, limitations and checksums for independent review. Ask for any genuinely missing authorization only after preparing the concrete reviewable result.

## H. Per-task closure template

Copy this for each required item:

- [ ] ID and concern:
- [ ] Owner:
- [ ] Baseline commit / version:
- [ ] Target environment and authorization:
- [ ] Expected behavior and measurement:
- [ ] Reusable prior evidence:
- [ ] Confirmed gap or reason no change is needed:
- [ ] Smallest change or configuration decision:
- [ ] Relevant regression / verification result:
- [ ] Data, permission and compatibility implications:
- [ ] Cleanup and preservation evidence:
- [ ] Package path and checksum:
- [ ] Remaining limits:
- [ ] Independent-review decision and date:

**Final reminder:** complete the current security correction first. A 66/66 historical functional acceptance, a clean schema replay, an operational readiness checklist and production rollout approval are four different claims.
