# ThreadStock Canonical Sales & Returns Reporting Contract

This document is the authoritative financial and reporting contract for ThreadStock. All reporting surfaces (Sales Overview, Overview Dashboard, Sales Trend, Returns, Customer Lifetime Spend, Customer Purchase History, Recent Activity, and Location Reporting) must adhere strictly to the definitions, formulas, and timezone rules documented here.

---

## 1. Core Accounting Principles

1. **Original Sales are Immutable**:
   - A completed sale represents a permanent historic invoice event.
   - Never mutate `sales.total_minor`, `sales.subtotal_minor`, or line item records upon return.
2. **Returns are Discrete Financial Events**:
   - A return is an independent event occurring at its own timestamp.
   - Returns contribute negatively to net reporting on the date the return occurs, **not** retroactively on the date the original sale was made.
3. **Integer Minor Units**:
   - All monetary calculations and database models operate exclusively in **integer minor units** (paise / cents).
   - Floating-point representations are strictly restricted to formatting text in the presentation layer.

---

## 2. Metric Definitions & Formulas

| Metric | SQL Expression / Concept | Description |
| :--- | :--- | :--- |
| **Gross Merchandise Sales** (`gross_sales_minor`) | `SUM(sale_items.line_total_minor - sale_items.tax_minor)` | Pre-tax taxable merchandise basis sold across completed sales. |
| **Merchandise Returns** (`returns_subtotal_minor`) | `SUM(completed sale_returns.refund_subtotal_minor)` | Pre-tax merchandise value reversed across completed returns. |
| **Net Sales** (`net_sales_minor`) | `gross_sales_minor - returns_subtotal_minor` | True net merchandise revenue. Excludes tax. |
| **Tax Collected** (`tax_collected_minor`) | `SUM(sales.tax_minor)` | Total tax (GST) billed on completed sales. |
| **Tax Refunded** (`tax_refunded_minor`) | `SUM(completed sale_returns.refund_tax_minor)` | Total tax refunded on completed returns. |
| **Net Tax** (`net_tax_minor`) | `tax_collected_minor - tax_refunded_minor` | Net tax liability remaining with the merchant. |
| **Gross Collected** (`gross_collected_minor`) | `SUM(sales.total_minor)` | Total gross charges collected from customers (merchandise + tax). |
| **Total Refunded** (`refund_total_minor`) | `SUM(completed sale_returns.refund_total_minor)` | Total funds returned to customers (merchandise + tax). |
| **Net Collected** (`net_collected_minor`) | `gross_collected_minor - refund_total_minor` | Total net cash / card / UPI funds retained from transactions. |
| **Orders Count** (`order_count`) | `COUNT(completed sales)` | Number of completed sales in the period. |
| **Returns Count** (`return_count`) | `COUNT(completed sale_returns)` | Number of completed returns processed in the period. |
| **Average Order Value** (`average_order_value_minor`) | `gross_collected_minor / order_count` | Gross charged per completed order. Returns do NOT decrease the original order count. |
| **Items Sold** (`items_sold`) | `SUM(sale_items.quantity)` | Total units sold across completed sales. |
| **Items Returned** (`items_returned`) | `SUM(completed sale_return_items.quantity)` | Total units returned across completed returns. |

---

## 3. Transaction Lifecycle Status

The `sales.status` database column remains immutable (`completed`). The presentation status is deterministically derived from item quantities:

```text
purchased_quantity = SUM(sale_items.quantity)
returned_quantity  = SUM(completed sale_return_items.quantity)
```

| Quantity Condition | Database Return State | UI Status Badge | Badge Styling |
| :--- | :--- | :--- | :--- |
| `returned_quantity == 0` | `'none'` | **Completed** | Muted emerald badge |
| `0 < returned_quantity < purchased_quantity` | `'partially_returned'` | **Partially Returned** | Amber badge |
| `returned_quantity >= purchased_quantity` | `'returned'` | **Returned** | Rose / Purple badge |

*Note: If `returned_quantity >= purchased_quantity`, system fails closed and marks as `Returned`.*

---

## 4. Date Boundaries & Timezones

1. **Authoritative Timezone**:
   - All day-bucketing and KPI filtering utilize the business or location reporting timezone (default: `Asia/Kolkata` / `UTC+05:30`).
   - Device calendar days and raw UTC dates must **never** be used for SQL filtering.
2. **Midnight Rollover Example**:
   - `2026-10-07 18:53:00 UTC` corresponds to `2026-10-08 00:23:00 IST`.
   - In India, this return is counted on **October 8**, not October 7.
3. **Continuous Date Series**:
   - Trend charts must return a continuous row per calendar day within the range, filling days without activity with zeroes.

---

## 5. Location Scope Contract

- `location_id = NULL` or `'all'`: Aggregates transactions across all locations of the business.
- `location_id = <UUID>`: Strictly isolates transactions completed at the specified location.
- Returns belong to the location at which the return was processed.

---

## 6. Shared Invalidation Contract

When a sale is completed or a return is processed:
1. `ReportingRefreshCoordinator.instance.notifySalesDataChanged(businessId, locationId)` is dispatched.
2. All UI surfaces (Sales Overview, Overview Dashboard, Trend, Customers, Recent Activity) immediately reload server-authoritative data without requiring an app restart.
