# ThreadStock 5.0 — Performance Baseline & Bottleneck Remediation Report (Section 7.1)

**Recorded:** 2026-12-09  
**Target Architecture:** Flutter Windows Desktop POS + Live Hosted Supabase PostgreSQL 17.11 (`Threadstock5.0`, `ahxyembxddwdtvvkdjeh`)

---

## 1. Summary of All 4 Section 7.1 Bottlenecks Resolved

| Bottleneck | Before | After (Verified) | Guard / Verification |
| :--- | :--- | :--- | :--- |
| **7.1.1 Unbounded `.select()` Scans** | 100 unbounded queries risking silent PostgREST `1,000`-row truncation & HTTP 414 URI overflow | **0 unbounded `.select()` queries** across all **12 high-volume tables** (`sales`, `sale_items`, `inventory_balances`, `product_variants`, `inventory_ledger`, `sale_returns`, `products`, `product_media`, `purchase_orders`, `stock_transfers`, `customers`, `suppliers`); `product_media` lookups chunked in batches of `50` + `.limit(500)`; heavy analytics offloaded to Migration `085` PostgreSQL RPCs + composite scale indexes | [core_pagination_and_query_bounds_test.dart](file:///D:/Threadstock5.0/test/core_pagination_and_query_bounds_test.dart) |
| **7.1.2 Realtime Sync vs. 30s Polling** | `0` Realtime channels; blind 30s Inventory polling timer | `inventory_balances`, `sales`, and `stock_transfers` enabled on `supabase_realtime` with `REPLICA IDENTITY FULL` (Migration `085`); `RealtimeSyncService` subscribes tenant-scoped (`business_id=eq.<id>`) with `350ms` coalescing debounce; `InventoryProductsView` automatically cancels the 30s fallback timer whenever Realtime is connected | [core_realtime_sync_service_test.dart](file:///D:/Threadstock5.0/test/core_realtime_sync_service_test.dart) & [core_performance_baseline_7_1_test.dart](file:///D:/Threadstock5.0/test/core_performance_baseline_7_1_test.dart) |
| **7.1.3 Rebuild Blast Radius & Controller Leaks** | 11+ undisposed controllers (`damaged_stock_view.dart`, `api_webhooks_view.dart`, plus 4 unsafe `showDialog().whenComplete(ctrl.dispose)` dialogs); monolithic views repainting full desktop layout | **0 undisposed controllers** (`TextEditingController`, `ScrollController`, `FocusNode`, `AnimationController`) and **0 unsafe `.whenComplete(dispose)` dialog controllers** (migrated to `DialogControllerScope`); `RepaintBoundary` layers added around catalog, cart, table, and drawer panes in `new_sale_view.dart`, `inventory_products_view.dart`, and `create_new_product_view.dart` | [core_app_logger_test.dart](file:///D:/Threadstock5.0/test/core_app_logger_test.dart) & [core_performance_baseline_7_1_test.dart](file:///D:/Threadstock5.0/test/core_performance_baseline_7_1_test.dart) |
| **7.1.4 Quantitative Performance Baselines** | Zero benchmark scripts or recorded baselines | Automated Flutter micro-benchmark + guard runner ([run_perf_baseline.ps1](file:///D:/Threadstock5.0/tool/run_perf_baseline.ps1)) and rollback-safe 10K-SKU / 100K-sales SQL `EXPLAIN (ANALYZE, BUFFERS)` harness ([perf_benchmark_10k_100k.sql](file:///D:/Threadstock5.0/tool/perf_benchmark_10k_100k.sql)) | Executed locally via `tool/run_perf_baseline.ps1` |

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
- **Production Safety Note:** Do not execute the 100K synthetic insert transaction against the free-tier Nano (`512 MB RAM`) production database. Execute against a dedicated staging PostgreSQL 17 instance via:
  ```powershell
  .\tool\run_perf_baseline.ps1 -StagingDbUrl "postgresql://<user>:<pass>@<staging-host>:5432/postgres"
  ```
- **Flutter Desktop Frame-Timing Capture (`--profile`):**
  ```powershell
  flutter run -d windows --profile --trace-skia
  ```
