# 01 | Product Scope, Roles & User Journeys

## Product definition
ThreadStock 5.0 is an intelligent operating system for fashion retail operations, with premium interfaces and **real stock, money and workflow integrity**. Feature proposals below require mapping to the existing codebase before implementation.

## Business personas and boundaries
| Persona | Typical workflows | Forbidden by default |
|---|---|---|
| Business owner | Organisation setup, oversight, permissions, financial reports | Unlogged changes to history |
| Branch manager | Branch reports, transfers, approvals, staff oversight | Access to unrelated companies |
| Sales associate/cashier | Scan, search, cart, tender, receipt, allowed returns | Direct price override above limit; role edits |
| Inventory operator | Count, receive, transfer, adjust with reason | Invoice issue, unauthorised adjustment |
| Purchaser | Refill planning, vendor and purchase orders | Arbitrary stock receipt without evidence |
| Accountant | Reconciliation, credit notes, taxes, receivables | Unauthorised physical stock adjustment |
| Analyst | Scoped insights, exports | Modify operational records |
| Platform support | Restricted diagnostic metadata with approvals | Unrestricted tenant data access |

Roles listed are **candidate** roles. Confirm actual role catalog, tenant hierarchy, staff licensing and separation-of-duties policies.

## Core user journeys
1. **Catalog:** create style → add variant(size/color) → allocate SKU/barcode → set pricing → make available in allowed branch.
2. **Purchase and receipt:** approve PO → receive against PO → record quantity/discrepancy/cost → atomically book stock → reconcile PO status.
3. **Quick sale:** authenticate cashier → scan variant → validate sellable stock/prices → apply permitted discount/tax → accept payment → atomically confirm sale and decrement stock → issue receipt/invoice if required.
4. **Return/exchange:** identify original sale → validate policy and unreturned quantity → determine disposition of item → compute refund and tax adjustment → post records once → update stock if sellable.
5. **Transfer:** request → approve if necessary → decrement source/send to transit → receive at destination → reconcile shortages and differences.
6. **Cycle count:** snapshot scope → count → compare against ledger → require reason and approval above variance limit → post audited adjustment.
7. **Refill:** combine sales velocity, lead times, minimum order quantity, available stock and open PO → propose → human approves PO.
8. **Insight:** select tenant/branch/date/metric → query canonical figures → clearly label exclusions, currency, timezone and confidence.
9. **AI forecast:** scoped data → forecast with confidence and assumptions → user reviews recommendation → separately authorised procurement action.

## Platform capability matrix (starting hypothesis)
| Feature | Mobile | Web/desktop |
|---|---|---|
| Quick sales / barcode workflow | Primary | Also supported where appropriate |
| Stock lookup and adjustments | Primary | Full control and bulk tools |
| Heavy catalog import / admin settings | Simple subset | Full tools |
| Advanced analytics/report studio | Condensed summaries | Full exploration and exports |
| Vendor purchasing | Approve/receive | Full planning and management |
| AI assistant | Context-aware assistant | Deep analytics and administration |

**These are hypotheses, not confirmed requirements.** Screen parity is not mandatory; rule parity is.

## Questions needing product policy
- Market/jurisdiction, GST/VAT/invoice rules, supported currencies?
- Sell-on-credit, partial payments, refunds, payment gateway, integration with POS hardware?
- Can a SKU be sold from two devices offline simultaneously? If so, who absorbs shortage and when is sale final?
- Are promotions, discount stacking, loyalty, price lists, serial/lot inventory or consignments required?
- Do warehouses and branches use the same permission and valuation rules?
- What are the audited cost basis, margin and stock valuation methods?

## UX success outcomes
Fast repeat sales; transparent availability; readable item identity; minimal tap depth; safe reversible drafts; customer trust; clear success/error states; branch-safe reports. See `docs/05-DESIGN-SYSTEM.md`.
