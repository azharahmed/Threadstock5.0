# ThreadStock 5.0 — Prioritised Engineering Roadmap

**Date:** October 9, 2026  
**Auditor:** Lead Architect / Antigravity Engineering System  
**Report Destination:** `engineering/threadstock-5.0/reports/PRIORITISED-ROADMAP.md`  

---

## 1. Roadmap Architecture & Guiding Philosophy

This roadmap organizes future improvements according to strict software engineering risk hierarchy:
1. **Tier 1:** Confirmed Data Integrity & Security Risks
2. **Tier 2:** Incorrect Business Behaviour
3. **Tier 3:** Broken or Disconnected Real Workflows
4. **Tier 4:** Missing Regression & Integration Testing
5. **Tier 5:** Reliability & Performance Problems
6. **Tier 6:** UX Improvements
7. **Tier 7:** Advanced AI & Architectural Enhancements

Every recommended task is scoped as a **small, complete, testable vertical slice**.

---

## 2. Prioritised Improvement Slices

### Tier 1: Confirmed Data Integrity & Security Risks

#### Slice 1.1: Automated Offline Write Persistence Queue
- **Problem:** Currently, sales completed when internet connection is lost are held in an in-memory collection (`_localSales`). If the app is closed before reconnection, these records could be lost.
- **Solution:** Add a persistent local queue (using `hive` or `sqflite`) for un-synced sale mutations, ensuring zero data loss during power cuts or terminal restarts.
- **Safety Boundary:** Read-only verification first; requires product owner approval for local database dependency.
- **Acceptance Test:** Complete sale in airplane mode, kill application process, relaunch, verify sale is queued and automatically syncs when network returns.

#### Slice 1.2: Audit Log Immutability Constraint
- **Problem:** `system_audit_log` records events, but needs a PostgreSQL trigger or policy preventing `UPDATE` or `DELETE` operations even by database admins.
- **Solution:** Add a trigger raising exception on any `UPDATE` or `DELETE` on `system_audit_log` (append-only ledger invariant).
- **Acceptance Test:** Attempt `DELETE FROM system_audit_log` as authenticated user and admin; verify transaction fails with error code.

---

### Tier 2: Incorrect Business Behaviour

#### Slice 2.1: Formal Credit Notes for Post-Sale Refunds
- **Problem:** When an entire sale is returned, the sales stream reflects the return, but formal tax compliance requires issuing an official credit note with its own legal sequential number (e.g. `CN-2026-0001`).
- **Solution:** Add a sequential `credit_note_number` generator to `process_sale_return` RPC and render a printable Credit Note PDF.
- **Acceptance Test:** Return a completed sale; verify credit note document is generated with distinct numbering from the original tax invoice.

#### Slice 2.2: Multi-Currency Exchange Rate Locking
- **Problem:** Base currency defaults to INR (`₹`), but multi-currency transactions need an exchange rate snapshot locked at the exact moment of sale rather than fluctuating over time.
- **Solution:** Store `exchange_rate_numeric` in `sales` and `purchase_orders` to preserve exact historical book value.
- **Acceptance Test:** Create PO in USD with INR base currency; verify exchange rate is locked and immutable in line items.

---

### Tier 3: Broken or Disconnected Real Workflows

#### Slice 3.1: Dynamic Purchase Order Detail View & Receiving Workflow
- **Problem:** `PO10482DetailView` contains hardcoded static data ("_PO10482Item") rather than reading dynamically from the tapped purchase order ID.
- **Solution:** Connect `PODetailView` directly to `PurchasingRepository.getPurchaseOrders()` and implement line-by-line receiving with barcode scanning.
- **Acceptance Test:** Create a new PO with 3 unique SKUs, open its detail screen, verify the exact items display, receive 2 units, and verify source inventory ledger increases by +2.

#### Slice 3.2: Connect Insights Views to Real Database Queries
- **Problem:** `ProfitabilityAnalysisView` and `DeadStockView` in `lib/features/insights/` currently use hardcoded mock cards.
- **Solution:** Create an aggregated PostgreSQL RPC (`get_inventory_profitability_metrics`) joining `product_variants.cost_price_cents` with `sale_items.unit_price_minor` to compute real gross margin and dead stock velocity.
- **Acceptance Test:** View Profitability Analysis in a test store with real sales; verify margins reflect true cost and retail price data.

---

### Tier 4: Missing Regression & Integration Testing

#### Slice 4.1: Automated CI Pipeline Configuration
- **Problem:** The repository has 100 test files and 0 static analysis errors locally, but lacks a GitHub Actions CI workflow script (`.github/workflows/ci.yml`) to enforce gates on every push.
- **Solution:** Add `.github/workflows/ci.yml` running `flutter analyze` and `flutter test`.
- **Acceptance Test:** Trigger GitHub Actions workflow; verify clean run of test suite and analysis with status badge.

#### Slice 4.2: End-to-End POS Checkout Integration Test
- **Problem:** Unit tests verify repositories, but an end-to-end automated widget test simulating item scan -> cart add -> customer select -> payment -> invoice display will guard against UI regressions.
- **Solution:** Implement `test/integration/e2e_pos_checkout_flow_test.dart`.
- **Acceptance Test:** Automated test executes complete flow and verifies UI state transitions without mocks.

---

### Tier 5: Reliability & Performance Problems

#### Slice 5.1: Real-Time Inventory Balance Subscriptions
- **Problem:** Multi-terminal boutiques need instant inventory updates when another register sells the last unit of a SKU.
- **Solution:** Hook `Supabase.instance.client.channel('inventory_balances')` into `InventoryChangeNotifier` to push real-time stock drops to open cash register screens.
- **Acceptance Test:** Simulate sale on terminal A; verify terminal B immediately reflects updated available stock without manual page refresh.

#### Slice 5.2: Production Error Monitoring & Crash Reporting
- **Problem:** App crashes or network timeouts currently log to console or debug logger.
- **Solution:** Integrate Sentry / Firebase Crashlytics with privacy-preserving error scrubbers (zero PII, zero tokens logged).
- **Acceptance Test:** Trigger simulated test exception; verify crash event is recorded with stack trace and app version.

---

### Tier 6: UX Improvements

#### Slice 6.1: Thermal Receipt Printer USB/Bluetooth Direct Protocol
- **Problem:** Invoices currently open via standard PDF print dialog. POS registers benefit from direct ESC/POS thermal printing to 80mm/58mm receipt printers.
- **Solution:** Add ESC/POS thermal receipt formatter for fast, silent printing at checkout.
- **Acceptance Test:** Format receipt; verify receipt preview fits 80mm thermal paper layout.

#### Slice 6.2: Desktop Multi-Tab Navigation Contexts
- **Problem:** Switching between Sales and Inventory loses in-progress filter or search context.
- **Solution:** Preserve scroll positions and filter state across navigation transitions using `PageStorageKey` and state restoration.
- **Acceptance Test:** Filter Inventory by "Silk", navigate to Overview, return to Inventory; verify "Silk" filter remains active.

---

### Tier 7: Advanced AI & Architectural Enhancements

#### Slice 7.1: Live AI Studio Demand Forecasting Integration
- **Problem:** `DemandForecastRepository` evaluates readiness conditions accurately, but proposal generation uses simulated recommendation cards.
- **Solution:** Connect proposal generation to a secure serverless backend proxy invoking Google Gemini 2.0 Flash / Pro with grounded catalog and sales context.
- **Safety Rule:** Human approval must remain mandatory before any proposed reorder is submitted to a supplier.
- **Acceptance Test:** Run AI demand forecast on a store with >14 days history; verify structured proposal is returned, presented for human review, and only written upon explicit approval.

---

## 3. Recommended Immediate Next Task

**Proposed Next Feature:**
**Slice 3.1: Dynamic Purchase Order Detail View & Receiving Workflow**

*Rationale:* The purchase order backend, database tables, and creation flow are already implemented and tested. Eliminating the static mock view (`PO10482DetailView`) and connecting the real detail screen directly to `PurchasingRepository` will complete the supply chain cycle without introducing schema changes or risking live financial data.
