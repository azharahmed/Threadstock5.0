# 11 | Mandatory Existing-Project Audit — Before Coding

**Read-only first.** This document prevents a coding agent from pretending that ThreadStock is a brand-new empty application or that a provider shown in prior discussion is necessarily the active backend.

## Inventory the actual implementation
- Repository origin, active branch, clean/dirty working tree, lockfiles, language/framework versions and package managers.
- Flutter app targets and actual route/navigation architecture, state management, design tokens and accessibility testing.
- Backend SDKs, API endpoints, database project/branch refs and active environment variables (display **names**, not secret values).
- Existing schema, migration sequence, RLS/policies/grants, functions, triggers, storage buckets, auth mappings and tenant-scoped keys.
- Features truly integrated vs mocked/incomplete; which screens load actual data; background jobs and error states.
- CI, unit/integration/e2e tests, lint rules, runtime error monitoring, backup/recovery and deployment process.
- External providers (payments, notification, barcode hardware, AI) and their privilege boundaries.

## Risk inspection order
1. Production credentials or CLI links pointing at real production.
2. Service-role/privileged key exposure in clients.
3. Tenant/branch cross-access.
4. Sale, return, transfer and receiving transaction integrity.
5. Existing invoice numbering, pricing and tax correctness.
6. Migration drift, orphan rows, duplicate SKU/barcodes and stock reconciliation.
7. Existing test failures, UI overflows and performance bottlenecks.
8. Unreliable AI metrics or prompts acting as unauthorised data sources.

## No-change baseline report
```text
Repository / current branch:
Framework and exact versions:
Current DB provider and environment (redacted):
Auth provider / roles:
Schema/migrations (observed, not guessed):
Existing modules verified:
Incomplete or mock-only modules:
Current CI/tests (commands and exit status):
Critical data/security risks:
Proposed changes (smallest safe scope):
Open business decisions requiring approval:
Production access performed: NO
```

## Migration/vendor switch policy
Never migrate Supabase to Neon, Nhost or vice versa solely because a different provider is appealing or free. Build a compatibility map of auth, RLS, functions, file storage, realtime, jobs, SQL extensions, backups, tenant security, costs, outages and cutover/rollback. Test data migration and reconcile counts, foreign keys, balances and invoices before an approved switch.

## What to report
Observed evidence; uncertainties; safe next steps; tests performed; explicit blockers. **Do not claim the application is production-ready based only on repository inspection.**
