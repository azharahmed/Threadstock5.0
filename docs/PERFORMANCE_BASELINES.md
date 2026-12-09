# ThreadStock 5.0 — Performance Baselines & Scale Verification

**Recorded:** 2026-12-09  
**Backend:** Hosted Supabase `Threadstock5.0` (`ahxyembxddwdtvvkdjeh`, `ap-south-1` Mumbai, Nano compute — PostgreSQL 17.11, migrations `001`–`085`)  
**Client:** Flutter Windows x64 (`--profile` & `--release` builds + hermetic widget benchmark suite)

---

## 1. Database Scale Benchmark (10,002 SKUs / 100,000 Sales)

Executed live against hosted PostgreSQL 17.11 using [perf_benchmark_10k_100k.sql](../tool/perf_benchmark_10k_100k.sql) inside an isolated, strictly rolled-back transaction (`BEGIN; ... ROLLBACK;`) so **zero** synthetic rows persisted to production.

### Synthetic Dataset Seeded Inside Rolled-Back Transaction
| Table | Rows Seeded |
| :--- | ---: |
| `products` | 1,667 |
| `product_variants` (SKUs) | 10,002 |
| `inventory_balances` (across 3 locations) | 10,002 |
| `inventory_ledger` (`stock_in` + `sale`) | 20,004 |
| `sales` (across 365 days, 3 locations) | 100,000 |
| `sale_items` | 100,000 |
| `sale_returns` | 2,000 |

### Live `EXPLAIN (ANALYZE, BUFFERS)` Results (Authenticated Tenant Owner + RLS)
| # | Query / RPC | Plan (ms) | Exec (ms) | Shared Hit Blocks | Shared Read Blocks | Returned Rows | Notes |
| :---: | :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| 1 | `get_location_inventory_totals(biz)` (10K balances) | 1.08 | **884.81** | 651 | 0 | 3 | Replaces downloading 10,002 raw balance rows to `LocationsView`. |
| 2 | `get_inventory_product_aggregates(biz, loc1)` (10K SKUs, 1 loc) | 0.45 | **272.83** | 7,383 | 0 | 1,667 | Server-aggregated stock per product. |
| 3 | `get_stock_ageing_ledger_anchors(biz, loc1)` (20K ledger, 1 loc) | 0.03 | **276.08** | 719 | 0 | 3,334 | Eliminates downloading full `inventory_ledger` to `StockAgeingRepository`. |
| 4 | `get_demand_forecast_velocity(biz, loc1, now(), 30)` (20K ledger) | 0.04 | **70.73** | 690 | 0 | 3,334 | Sub-100ms 30-day velocity aggregation. |
| 5 | `get_insights_sales_period_summary(biz, loc1, 30d)` (100K sales + 100K items + 2K returns) | 0.02 | **1,341.02** | 56,446 | 0 | 1 JSONB | Replaces ~42 paged HTTP requests across `sales`/`sale_items`/`sale_returns`. |
| 6 | `read_sales_history_page(biz, loc1, NULL, false, 50, 0)` (100K sales) | 0.02 | **2,729.47** | 202,824 | 1 | 1 JSONB | **P3 optimization target:** CTE `matched` currently materializes all 100K sales to compute exact `total_count` before `LIMIT 50`; switching to keyset cursor pagination + approximate/cached total will bring this under 30ms. |
| 7 | Direct indexed sales page (`idx_sales_biz_loc_status_created`, `LIMIT 500`) | 0.46 | **14.74** | 576 | 0 | 500 | Composite index from migration `085` serves 500-row pages from 100K sales in **14.74ms** with zero disk reads. |

### Command to Reproduce
```powershell
supabase db query --linked -f "tool/perf_benchmark_10k_100k.sql"
```

---

## 2. Live Hosted Supabase Realtime Cross-Client Sync Baseline

Executed live against hosted `https://ahxyembxddwdtvvkdjeh.supabase.co` (`ap-south-1`) via [verify_hosted_realtime_sync.dart](../tool/verify_hosted_realtime_sync.dart) using **two independent authenticated Supabase client sessions** (`Client A` writer + `Client B` subscriber) plus a **third isolated tenant client** (`Tenant Other`).

| Metric | Measured Result | Status |
| :--- | :--- | :---: |
| `inventory_balances` UPDATE (`25 -> 19`) cross-client propagation | **492 ms** | PASS |
| `sales` INSERT cross-client propagation | **541 ms** | PASS |
| Cross-tenant Realtime isolation (`Tenant Other` events received) | **0 events** | PASS |
| Client debounce coalescing (`RealtimeSyncService`, 5 burst events) | **1 UI refresh** (350ms window) | PASS |
| Blind 30s polling ticks fired when Realtime connected | **0 ticks** | PASS |

*Verification scope note:* Tested with two independent authenticated clients on one Windows workstation against live hosted `Threadstock5.0` (with ephemeral QA tenant created and deleted in `finally`). Full 2-physical-PC LAN/WAN field QA remains an operator walkthrough step using the same hosted backend.

---

## 3. Flutter UI & Pagination Baselines

Measured via [perf_baseline_benchmark_test.dart](../test/perf_baseline_benchmark_test.dart) (`flutter test --no-pub test/perf_baseline_benchmark_test.dart`):

| Benchmark | Before P2 Fix | After P2 Fix | Improvement |
| :--- | ---: | ---: | :---: |
| 10,000-SKU client pagination (`SupabasePagination.fetchAllPaged`, 20 × 500 rows) | Unbounded (truncated at 1,000 rows) | **5–8 ms** (10,000 rows complete) | Complete + bounded |
| `InventoryProductsView` mount (1,000 products / 6,000 SKUs, debug test runner) | **37,488 ms** (`O(N^2 log N)` sort + 1,000 unpaginated rows) | **2,762 ms** (single sort + 50-row table pagination) | **13.6× faster** |
| `InventoryProductsView` status filter toggle (1,000 products) | **4,439 ms** | **595 ms** | **7.5× faster** |

### Windows `--profile` Build Verification
- Command: `flutter build windows --profile --no-pub`
- Target artifact: `build/windows/x64/runner/Profile/threadstock.exe` (for DevTools frame-timing capture under `flutter run -d windows --profile`).
