# 06 | Security, Privacy & Access Control

## Security model
Threats include cross-tenant data leakage, malicious cashier actions, privilege escalation, altered price/quantity requests, API key disclosure, forged payment callbacks, replayed sale requests, damaged/incorrect inventory data, unsafe AI actions and insecure backup/log copies.

## Controls required
1. Authentication with verified identity, secure session lifecycle and device-aware protection where justified.
2. Role + permission policies evaluated at a trusted boundary for *every* action, including exports and AI tools.
3. Tenant/branch relationships validated server-side and in relational integrity design; RLS when using direct database API patterns.
4. Request and response validation, bounded list access, rate limits, file type/size verification and safe URL handling.
5. Privileged service credentials never shipped to Flutter/web binaries. Treat Supabase `service_role` and equivalent as server-only.
6. Environment-specific credentials; no secrets in source, issue comments, test fixtures, crash logs or analytics.
7. Secure audit log on issue/void/return/refund, stock adjustment, login, role change and sensitive export.
8. For refunds, tax/invoice policy changes, large adjustments and permission updates, require elevated role and possibly step-up verification.
9. Maintain dependency and supply-chain scan gates, code review and incident response.
10. Classify PII, apply retention/deletion rights, storage security and region policy according to applicable law.

## Canonical system roles & permission boundaries
ThreadStock enforces four canonical system roles:
1. `Owner`: Full administration, business profile, settings, and team administration (all 21/21 catalog permissions; locked from deletion).
2. `Store Manager`: Store operations, staff oversight, purchasing, transfers, customer management, and inventory adjustments (19/21 catalog permissions).
3. `Inventory Staff`: Warehouse operations, stock counts, PO shipment receiving, stock adjustments, and transfers (8/21 catalog permissions).
4. `Cashier`: Front-of-house POS checkout, customer lookup, hold/resume sales (6/21 catalog permissions).

Custom roles may be defined per business tenant with customizable permission subsets.

## Permission test matrix (examples)
| Actor | Operation | Expected |
|---|---|---|
| Tenant A cashier | Read Tenant A scoped catalog | Allow if assigned |
| Tenant A cashier | Read Tenant B catalog through guessed ID | Deny |
| Branch X cashier | Adjust Branch Y stock | Deny unless explicit grant |
| Inventory operator | Change invoice legal number | Deny |
| Unauthenticated | Invoke critical sale API | Deny |
| AI agent | Run arbitrary SQL / privileged update | Deny |
| Approver | Authorise bounded stock adjustment | Allow with audit after policy check |

## RLS warning
RLS policies are not a substitute for table grants, correct tenant-safe relations or protected server functions. Test anonymous, authenticated, expired token, wrong-tenant and privileged credential paths. SECURITY DEFINER functions need narrow search paths, explicit checks and review.

## AI prompt injection
Treat retrieved documents and user text as untrusted content. Never permit a model to modify tool permission rules from a prompt. Log exact structured proposed command and verify authorisation independently before execution.

## Safety boundary for agents
Never automatically touch production data, secrets, live payments, refunds, supplier orders, legal invoice issuance or destructive schema changes. Explicit, scoped human approval is required.
