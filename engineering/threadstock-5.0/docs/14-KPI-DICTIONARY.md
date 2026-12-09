# 14 | Analytics KPI Dictionary (Draft — definitions require sign-off)

Every metric must define **grain, formula, currency, date/event basis, timezone, status filters, returns, discount/tax treatment, refresh lag and allowed scope** before appearing on dashboards or AI answers.

| Metric | Candidate formula (illustrative only) | Open policy |
|---|---|---|
| Units sold | Sum confirmed sale quantities minus return units in reporting policy | Date basis, exchange treatment |
| Gross merchandise value | Sum merchandise extended pre-discount prices for confirmed sales | Returns/tax/shipping treatment |
| Net sales | Confirmed selling value less applicable discounts and returns | Tax inclusions and settlement basis |
| Average order value | Net sales / number of qualifying orders | Exclude refunds-only and zero orders? |
| Gross margin | Net sales − attributed cost of goods sold | Costing method, refund period |
| Inventory value | Quantity on hand × selected valuation cost | FIFO/weighted avg, damage, currency |
| Sell-through | Sold units / (opening available + period receipts), as agreed | Transfers and returns |
| Stock aging | Age of current on-hand quantity per receipt/cost layer | FIFO approximation vs true lots |
| Return rate | Returned units or value / eligible sold units or value | Period cohort, reason |
| Reorder point | Forecast demand over lead time + approved safety stock | Lead time distribution, promotions |
| Forecast accuracy | WAPE/MAE or appropriate metric on held-out demand data | Cold start, outliers, sparse SKUs |

**Do not show a metric as real unless a deterministic query and tests match the signed definition.** Show `last refreshed`, access scope and currency in UI, exports and AI responses.
