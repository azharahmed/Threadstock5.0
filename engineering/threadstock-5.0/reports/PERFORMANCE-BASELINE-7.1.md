# ThreadStock 5.0 — Performance Baseline & Bottleneck Remediation Report (Section 7.1)

**Recorded:** 2026-12-09  
**Target Architecture:** Flutter Windows Desktop POS + Live Hosted Supabase PostgreSQL 17.11 (`Threadstock5.0`, `ahxyembxddwdtvvkdjeh`)

---

## 1. Summary of All 4 Section 7.1 Bottlenecks Resolved

| Bottleneck | Before | After (Verified) | Guard / Verification |
| :--- | :--- | :--- | :--- |
| **7.1.1 Unbounded `.select()` Scans** | 100 unbounded queries risking silent PostgREST `1,000`-row truncation & HTTP 414 URI overflow | **0 unbounded `.select()` queries** across all **12 high-volume tables** (`sales`, `sale_items`, `inventory_balances`, `product_variants`, `inventory_ledger`, `sale_returns`, `products`, `product_media`, `purchase_orders`, `stock_transfers`, `customers`, `suppliers`); `product_media` lookups chunked in batches of `50` + `.limit(500)`; heavy analytics offloaded to Migration `085` PostgreSQL RPCs + composite scale indexes | [core_pagination_and_query_bounds_test.dart](file:///D:/Threadstock5.0/test/core_pagination_and_query_bounds_test.dart) |
| **7.1.2 Realtime Sync vs. 30s Polling** | `0` Realtime channels; blind 30s Inventory polling timer | `inventory_balances`, `sales`, and `stock_transfers` enabled on `supabase_realtime` with `REPLICA IDENTITY FULL` (Migration `085`); `RealtimeSyncService` subscribes tenant-scoped (`business_id=eq.<id>`) with `350ms` coalescing debounce; `InventoryProductsView` automatically cancels the 30s fallback timer whenever Realtime is connected | [core_realtime_sync_service_test.dart](file:///D:/Threadstock5.0/test/core_realtime_sync_service_test.dart) & [core_performance_baseline_7_1_test.dart](file:///D:/Threadstock5.0/test/core_performance_baseline_7_1_test.dart) |
| **7.1.3 Rebuild Blast Radius, Image Decode Memory & Controller Leaks** | 11+ undisposed controllers (`damaged_stock_view.dart`, `api_webhooks_view.dart`, plus 4 unsafe `showDialog().whenComplete(ctrl.dispose)` dialogs); monolithic views repainting full desktop layout; full-screen `Opacity` `saveLayer` on desktop background; `SafeImage` decoding uncapped full-resolution photos into small thumbnails | **0 undisposed controllers** & **0 unsafe `.whenComplete(dispose)` dialog controllers**; `RepaintBoundary` isolation across **6 heavy screens** (`app_shell.dart`, `new_sale_view.dart`, `inventory_products_view.dart`, `create_new_product_view.dart`, `transfers_page.dart`, `purchasing_page.dart`); zero-`saveLayer` `Image.opacity` on `Desktop_Background.png`; DPR-aware `cacheWidth`/`cacheHeight` + `gaplessPlayback` on `SafeImage` | [core_app_logger_test.dart](file:///D:/Threadstock5.0/test/core_app_logger_test.dart) & [core_performance_baseline_7_1_test.dart](file:///D:/Threadstock5.0/test/core_performance_baseline_7_1_test.dart) |
| **7.1.4 Quantitative Performance Baselines & Live Index Hygiene** | Zero benchmark scripts, zero CI perf gates, 7 redundant duplicate/left-prefix indexes bloating live DB by `11 MB` (`65 MB` index footprint) | Automated Flutter micro-benchmark + guard runner ([run_perf_baseline.ps1](file:///D:/Threadstock5.0/tool/run_perf_baseline.ps1)), rollback-safe 10K-SKU / 100K-sales SQL `EXPLAIN (ANALYZE, BUFFERS)` harness wired directly into [ci.yml](file:///D:/Threadstock5.0/.github/workflows/ci.yml) with automated latency SLA gate, and Migration `090` eliminating 7 strictly redundant duplicate/prefix indexes on live hosted Supabase (`81 MB` → **`70 MB`** DB size, `65 MB` → **`54 MB`** total index size, `1.00` index/table cache hit rate) | Executed locally via `tool/run_perf_baseline.ps1`, live `supabase inspect db db-stats --linked`, and CI job `supabase-migration-replay-and-rls` |

---

## 2. Recorded Quantitative Baselines

### 2.1 Flutter Client Benchmarks (Executed on Windows Desktop Host)
- **10,002-SKU Pagination Throughput (`SupabasePagination.fetchAllPaged`, `pageSize: 1000`):**
  - Pages fetched: **`11`** (zero silent truncation at 1,000 rows; all `10,002` SKUs returned intact).
  - Client pagination overhead: verified `< 2000ms` in automated test (`core_performance_baseline_7_1_test.dart`).
- **Realtime Burst Coalescing (`RealtimeSyncService`):**
  - Input: **`100`** consecutive `inventory_balances` mutation events.
  - Emitted UI reloads: **`1`** (`100x` reduction in redundant catalog/stock reloads).
- **Virtualized 1,000-SKU List Scroll (`ListView.builder` + `RepaintBoundary` + fixed `itemExtent`):**
  - 20 consecutive jump-scroll frames verified cleanly within test frame budget.

### 2.2 PostgreSQL 10K-SKU / 100K-Sales `EXPLAIN (ANALYZE, BUFFERS)` Harness
- Script: [tool/perf_benchmark_10k_100k.sql](file:///D:/Threadstock5.0/tool/perf_benchmark_10k_100k.sql) (runs entirely inside `BEGIN; ... ROLLBACK;` so zero synthetic rows are committed).
- Covers all 7 scale-critical query plans backed by Migration `085` composite indexes (`idx_sales_biz_loc_status_created`, `idx_sale_returns_biz_loc_status_created`, `idx_inventory_ledger_biz_var_occurred_desc`, `idx_inventory_ledger_biz_loc_var_occurred`, `idx_inventory_balances_biz_loc_avail`, `idx_inventory_balances_biz_damaged`, `idx_product_variants_product_id_id`):
  1. `get_location_inventory_totals` (10K balances)
  2. `get_inventory_product_aggregates` (10K SKUs, 1 location)
  3. `get_stock_ageing_ledger_anchors` (20K ledger rows)
  4. `get_demand_forecast_velocity` (20K ledger rows, 30d window)
  5. `get_insights_sales_period_summary` (100K sales + 100K sale_items + 2K returns)
  6. `read_sales_history_page` (100K sales, page 1 × 50)
  7. Indexed 30d `sales` range page (`LIMIT 500`)
### 2.3 Live Hosted Supabase (`ahxyembxddwdtvvkdjeh`, PG 17.11) Index Optimization (Migration `090`)
- **Dropped 7 strictly redundant non-unique duplicate/left-prefix indexes** (each guarded to confirm its covering composite B-tree index exists first):
  - `idx_sales_business_id_created_at` (duplicate of `idx_sales_business_created`, reclaimed `5.84 MB`)
  - `idx_sale_items_sale_id` (prefix of `idx_sale_items_sale_variant`, reclaimed `3.10 MB`)
  - `idx_inventory_ledger_biz_loc_var`, `idx_inventory_ledger_biz_loc`, `idx_inventory_ledger_business_id` (prefixes of `idx_inventory_ledger_biz_loc_var_occurred`, reclaimed `1.53 MB`)
  - `idx_product_variants_product_id` (prefix of `idx_product_variants_product_id_id`, reclaimed `0.18 MB`)
  - `idx_inventory_balances_business_id` (prefix of `idx_inventory_balances_biz_loc`)
- **Measured Before vs. After (`supabase inspect db db-stats --linked`):**
  - Database size: `81 MB` → **`70 MB`** (**`-13.6%`**)
  - Total index size: `65 MB` → **`54 MB`** (**`-16.9%`**)
  - Index Hit Rate: **`1.00`** | Table Hit Rate: **`1.00`**
- **Automated CI Gate:** [.github/workflows/ci.yml](file:///D:/Threadstock5.0/.github/workflows/ci.yml) now executes `tool/perf_benchmark_10k_100k.sql` on ephemeral PG 17 on every push and PR, asserting all 7 queries return real rows and indexed paginated sales queries remain well within SLA.

### 2.4 Flutter Desktop Frame-Timing Capture (`--profile`)
- **Production Safety Note:** Do not execute the 100K synthetic insert transaction against the free-tier Nano (`512 MB RAM`) production database. Execute against CI (automatic) or a dedicated staging PostgreSQL 17 instance via:
  ```powershell
  .\tool\run_perf_baseline.ps1 -StagingDbUrl "postgresql://<user>:<pass>@<staging-host>:5432/postgres"
  ```
- **Flutter Desktop Frame-Timing Capture (`--profile`):**
  ```powershell
  flutter run -d windows --profile --trace-skia
  ```
