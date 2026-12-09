# 07 | Automated Quality, Security & Release Gates

## Testing pyramid and environments
| Layer | Required coverage | Execution |
|---|---|---|
| Static | Formatting, lint, null-safety/type analysis, secret scans | Every PR |
| Unit | Money, stock, tax policy, pricing, permission decisions, forecast calculations | Every PR |
| Database | Constraints, transactions, tenant-safe FKs, RLS, migrations, reconciliation | Every PR for DB changes |
| API integration | Authentication, errors, idempotency, retry, payment callbacks, contracts | Every service change |
| End-to-end | Purchase receipt → stock → sale → invoice → return → dashboard | Critical flow release gate |
| Concurrency | Last-unit checkout, invoice series contention, concurrent return/stock count | High-risk workflows |
| UI | Small/large screens, text scaling, keyboard overlap, loading/empty/error/offline | Relevant platform changes |
| Security | Tenant breakout, branch bypass, role escalation, data exports | Security and release gate |
| Non-functional | p95, realistic concurrent load, crash/recovery, restore drill | Staging release gate |

## Acceptance evidence format
Each feature record must include the baseline behaviour, proposed contract, test command, exact exit status, meaningful test output, database migration IDs, screenshots or recordings if UI changed, and stated untested paths. Tests not run must be marked **NOT RUN**, never 'passed'.

## Critical release blockers
- Tenant isolation or role bypass.
- Negative stock/overselling under a no-backorder policy.
- Sale retries cause extra payments, stock deduction or invoice.
- Unreconciled totals in real reports.
- Hardcoded privileged keys in apps.
- Migration breaks current data, cannot be verified or has no recovery plan.
- Missing error path where failed persistence is displayed as success.

## Suggested CI pipeline (adapt to repo)
1. Dependency/secret checks.
2. Format and static analysis (e.g., `dart format`, `flutter analyze` if Flutter repo confirmed).
3. Unit tests and coverage of critical domain rules.
4. Isolated database migration + permissions + integration tests.
5. Build for affected platform(s).
6. UI/end-to-end smoke path against staging.
7. Generate test report and deployment candidate; **do not auto-promote to production**.

## Definition of done
Requirements reviewed; implemented actual system flow; database rules enforced; unit/integration/e2e where applicable; edge and concurrency tests; permission negative tests; responsive/a11y checks; observability; approval for risky changes; truthful status report.

## Hermetic Test Environment & Supabase Harness
- **Central Harness**: [`test/helpers/test_supabase_harness.dart`](file:///d:/Threadstock5.0/test/helpers/test_supabase_harness.dart) provides an offline, hermetic initialization of Supabase with mock initial values for `SharedPreferences`.
- **Zero Live Network Calls**: Tests MUST NOT connect to live cloud Supabase instances (`*.supabase.co`). All network operations in unit/widget tests must use local repositories, mock HTTP clients, or the hermetic test harness.
- **Zero Production Credentials**: Test suites must never contain live Supabase service keys or production JWTs. Use dummy keys (`dummy_test_anon_key_for_hermetic_unit_tests_only`) within local harness endpoints (`https://test.threadstock.local`).
- **State Isolation**: Repository caches (e.g., `LocationRepository.clearLocalState()`, `CategoryRepository.clearLocalState()`, `ProductMediaRepository.clearLocalState()`) must be cleared in test `setUp` and `tearDown` to ensure tests are deterministic and order-independent.

