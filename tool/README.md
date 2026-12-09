# ThreadStock 5.0 — Tooling & Verification Index (`tool/`)

This directory contains active operational, verification, performance, and QA harness scripts for ThreadStock 5.0.

## Lifecycle & Hygiene Rules
1. **No one-off packager/archive scripts:** Do not commit timestamped ZIP assemblers (`assemble_*`, `package_*`, `build_stage*`), raw stdout `.txt` dumps, or backup copies (`*.bak`, `*.original`, `*.rejected`). Archive release evidence externally outside the git tree (`D:\Threadstock5.0_Archive\`).
2. **No secrets or runtime caches:** Never commit `.env*`, `supabase.service.json`, `supabase.local.json`, or `**/__pycache__/`.
3. **Every new script must be indexed here** with its category and purpose.

---

## 1. Hosted Supabase Verification & Performance Benchmarks
| Script | Purpose |
| :--- | :--- |
| `verify_hosted_realtime_sync.dart` | Verifies tenant-scoped Realtime sync (`inventory_balances`, `sales`, `stock_transfers`) against hosted Supabase. |
| `verify_hosted_sessions_and_storage.dart` | Verifies Migration `086` session RPCs (`get_user_sessions`, `revoke_user_session`) and signed `product-media` storage access. |
| `verify_transfers_http_regression.dart` | HTTP-level regression harness for stock transfer RPCs and tenant scoping. |
| `perf_benchmark_10k_100k.sql` | Synthetic 10K-SKU / 100K-sale `EXPLAIN (ANALYZE, BUFFERS)` query benchmark harness. |
| `generate_report.dart` | Generates structured Markdown/HTML verification reports from test runs. |

## 2. Security, Build & Desktop Verification
| Script | Purpose |
| :--- | :--- |
| `audit_build_secrets.py` | Scans release bundles and build outputs for leaked tokens or service-role keys. |
| `VERIFICATION_BUILD_PLAN.md` | Canonical verification build and evidence plan. |
| `execute_verification_build_plan.py` | Orchestrates verification builds and manifest checks. |
| `test_verification_build_runner.py` | Unit tests for the verification build runner. |
| `run_verification_build_once.py` | Single-pass verification build runner. |
| `run_unpack_windows_once.py` | Unpacks and validates Windows build artifacts. |
| `verify_windows_single_instance.py` | Verifies Windows single-instance mutex behavior. |
| `create_sanitized_review_copy_latest.py` | Creates a secret-scrubbed copy of the workspace for external review. |

## 3. Automated Test & Acceptance Runners
| Script Pattern | Purpose |
| :--- | :--- |
| `run_tests.ps1`, `run_return_tests.py`, `test_mock_scenarios.ps1` | Primary test runners for Flutter unit/widget/integration suites. |
| `run_stage1_*.ps1` .. `run_stage6_*.ps1` | Stage-scoped acceptance test runners (Dashboard, Inventory, Products, Sales, Purchasing, Transfers). |
| `run_attempt_*.ps1`, `run_operator_walkthrough.ps1` | Targeted repair and operator walkthrough runners. |
| `run_stage5_sequential_verification.py`, `run_stage6_*_sequential*.py` | Sequential multi-file verification runners. |
| `stock_counts_stage2_secure_launcher.py`, `stock_counts_stage2_encoding_safe_runner.py` | Encoding-safe and secret-safe launchers for Stock Counts Stage 2 QA. |

## 4. Cold-Restart, Concurrency & Live Harnesses
| Script | Purpose |
| :--- | :--- |
| `stage4_live_process_worker.dart`, `transfers_stage4_live_harness.dart` | Multi-process crash/cold-restart persistence harnesses. |
| `execute_stage4_persistence_probe.py`, `launch_stage4_live_qa.ps1` | Stage 4 durable pending-operation recovery probes. |
| `verify_stage2_concurrency.ps1`, `verify_transfers_stage1_permission_matrix.ps1`, `verify_transfers_stage2_evidence.py` | Concurrency, RBAC matrix, and Stage 2 transfer verification runners. |
| `test_offline_contract_and_propagation.py`, `stage2_probe.py`, `verify_stage2_attempt3_setup.py`, `inspect_results.py`, `stage2_matrix_results.json` | Offline contract verification helpers and Stage 2 matrix fixtures. |

## 5. SQL Probes, Fixtures & Controlled Migration Helpers
| Script | Purpose |
| :--- | :--- |
| `seed_mature_dashboard.sql`, `clear_dashboard_fixtures.sql` | Manual QA fixture seeding and cleanup scripts (never invoked by default tests). |
| `verify_purchasing_stage2_real_actions.sql`, `verify_stage2_auth_and_errors.sql`, `reconciliation_stage2_7781abac.sql`, `test_rpc.sql` | Read-only / transactional SQL verification probes for RPCs and RLS. |
| `stock_counts_stage1_readonly_catalog_probes.sql`, `stage6_onboarding_session_probes.sql`, `stage6_tier_b_readonly_probes.sql`, `qa_onboarding_reversal.sql`, `qa_onboarding_supplement.sql` | Read-only catalog/onboarding verification SQL probes. |
| `apply_migration_064_local.ps1` .. `apply_migration_070_controlled.py` | Historical controlled migration application helpers retained for audit/offline controller tests. |
