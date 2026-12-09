# 04 | Business Logic & Acceptance Scenarios

## Authoritative definitions — require product sign-off
- `on_hand`: units physically held and accepted into a designated inventory state.
- `sellable_on_hand`: on-hand minus quarantined/damaged/unavailable categories as defined.
- `available_to_sell`: sellable on-hand − active reservations − other contractual holds.
- `gross_sales`, `net_sales`, `refunds`, `cost_of_goods_sold`, `gross_margin`, `stock_valuation`, `sell_through`: **each requires a precise metric contract** with formula, date basis, tax inclusion, discounts, channel, refunds, and currency.
- `invoice_issued`: legally and operationally issued, distinct from sale drafted and sale confirmed.

## Acceptance scenario matrix
| ID | Scenario | Expected behaviour |
|---|---|---|
| INV-01 | 1 item left; two concurrent checkouts each request 1 | At most one succeeds under no-backorder policy; final stock 0 |
| INV-02 | Client resends confirmed checkout after timeout | Original result returned; no duplicate sale, stock movement or invoice |
| INV-03 | Checkout contains an unknown barcode | User-friendly rejection; nothing charged or posted |
| INV-04 | Sale fails after provisional stock operation | Whole database transaction rolls back |
| INV-05 | Tenant A submits Tenant B variant ID | No data disclosure or transaction; authorised rejection |
| INV-06 | Sale discount exceeds role approval limit | Rejected or requires explicit approved override |
| INV-07 | Return quantity exceeds net purchased-minus-returned | Rejected transactionally |
| INV-08 | Damaged return is accepted | Record return but do not increase sellable inventory |
| INV-09 | Transfer dispatched but not yet received | Source available decreases; destination available does not increase prematurely |
| INV-10 | Transfer arrives short | Record discrepancy and resolution; no invisible balance increase |
| INV-11 | Offline checkout requested | Policy-dependent; stays visibly pending until server acceptance |
| INV-12 | Two invoices race for same numbering series | Unique legal identifier for each issued invoice |
| INV-13 | API result arrives after user navigates back | UI preserves authoritative completion state without phantom double-submit |
| INV-14 | Date range covers multiple timezones | Reports disclose timezone and inclusive/exclusive boundary rules |
| INV-15 | AI suggests refill while supplier PO is already open | Open PO included; avoid duplicate order proposal |
| INV-16 | Retried payment provider webhook | Process once; retain original provider event reference |

## Detailed sale lifecycle (candidate)
`draft → pricing_validated → payment_pending → confirmed → partially_returned / fully_returned` with failed/cancelled states. Precisely define when payment, stock and invoice become committed. Reconcile payment gateway events, and use provider-native refund/void semantics. No state skip without approved reason.

## Price and tax rules
Prices carry effective date and currency. Discount stacking and override policies are explicit. Monetary rounding is defined at line or document level and verified on invoices, refunds and tax postings. Tax/legal jurisdiction must be separately approved and reviewed by a qualified adviser; this kit does not prescribe legal invoice compliance.

## Reconciliation jobs
Daily checks should detect inconsistent sale totals, double movements, stale reservations, unfinished transfers, invoice gaps and unposted external payment settlements. Alert and propose corrections; never silently change financial history.

## Purchase Order Receiving Lifecycle & Invariants
- **Server-Authoritative:** All receipt mutations execute atomically via PostgreSQL RPC `receive_purchase_order_lines(p_purchase_order_id, p_receipt_idempotency_key, p_received_items)`. No client may directly insert or update `inventory_balances`, `inventory_ledger`, `purchase_order_lines`, or `purchase_order_receipts`.
- **Partial Receiving Supported:** Multi-line and multi-session partial receiving is supported. A purchase order transitions across `ordered` / `in_transit` -> `partially_received` -> `received` strictly based on cumulative received quantities compared against ordered lines.
- **Audit Logging & Receipts:** Every receiving transaction writes an immutable audit record to `purchase_order_receipts` (header) and `purchase_order_receipt_lines` (items), preserving historical receipt unit cost and receiving actor metadata.
- **Ledger Invariant:** Every received item generates an `inventory_ledger` row with canonical `source = 'purchase'`, `event_type = 'stock_in'`, and `reference_type = 'purchase_order'`. Notes column is not required.
- **Destination Location Authority:** Receiving strictly increments inventory at the purchase order's assigned destination (`purchase_orders.destination_location_id`), preventing cross-store redirection even if the user has a different location selected in the application header. Destination location is mandatory and receiving fails safely if the destination location is inactive or invalid.
- **Historical Snapshots:** Historical PO snapshots (`product_name`, `sku`, `unit_cost_cents`) are preserved at order creation time and never overwritten by subsequent catalog edits. Current catalog data is used for visual enrichment only. Receipt history uses `purchase_order_receipt_lines.unit_cost_cents` for historical receipt costs.
- **Barcode Receiving:** Barcode input matches exact SKU or barcode on the PO and increments line quantity by 1. Scanning items not on the PO or items already fully received produces clear contextual rejection banners.
- **Idempotency Guarantee:** Enforced via client-generated UUID (`p_receipt_idempotency_key`). Retried requests return the identical receipt response with `idempotent_replay: true` without duplicate stock increments or double-receipting.
- **Shared Invalidation Architecture:** Successful receiving triggers `InventoryChangeNotifier.instance.notifyInventoryChanged()` and `ReportingRefreshCoordinator.instance.notifySalesDataChanged(...)`. PO Detail, PO List, Inventory Balances, Product Activity, and Low Stock state update immediately across the app without manual refresh or re-login.
- **Legacy Backend Compatibility:** The legacy backend RPC `public.receive_purchase_order(uuid, uuid)` is retained in the database solely for backwards compatibility but is deprecated. Active Flutter callers in the repository = 0.

## Definition of a real feature
A sale or goods receipt isn't finished when its animation succeeds. It is finished only when database commit is authoritative, payment/receipt state is reconciled where applicable, stock is correct, invoice/receipt rules are met, retry remains safe, permission checks pass, and recovery is possible.
