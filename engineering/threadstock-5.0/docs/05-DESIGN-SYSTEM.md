# 05 | Luxury Design System & Platform Experience

## Design principles
Quiet confidence; content-first; fast operational tasks; black/charcoal foundation with restrained metallic gold; purposeful elevation and blur; accessible text; small but meaningful motion. Inspired by refined hardware/software dashboards, not by excessive decoration.

## Proposed semantic tokens — subject to existing audit
| Token | Candidate | Use |
|---|---|---|
| `surface.canvas.dark` | `#0D0E10` | Background |
| `surface.panel.dark` | `#191A1E` | Panels |
| `text.primary.dark` | `#F3F1EA` | Reading text |
| `text.secondary.dark` | `#B5B2AA` | Secondary copy |
| `accent.gold` | `#C5A66A` | Focused accent; not default body text |
| `stroke.subtle.dark` | `#303136` | Outlines and separators |
| `state.success` | Semantic accessible green | Successful completion |
| `state.warning` | Semantic accessible amber | Recoverable caution |
| `state.error` | Semantic accessible red | Errors and blocks |

**Tokens are proposals; never overwrite an existing locked design system without an approved comparison.** Check contrast in the actual component combinations and text sizes. Gold should not be the only way a status is distinguished.

## Typography specification
- **Functional Application UI:** Clean ThreadStock sans-serif (`Inter`) for all navigation, tables, dialogs, form labels, filters, operational metrics, and page titles (`Inventory`, `Sales`, `Customers`, `Purchasing`, `Transfers`, `Team`, `Roles & Permissions`, `Locations`, `Settings`).
- **Editorial / Brand Moments:** Serif (`Cormorant Garamond`) is strictly reserved for intentional brand moments (login marketing panel, onboarding hero, editorial brand showcases).
- **CRITICAL NON-NEGOTIABLE:** Operational page headers must NOT use the editorial serif. All operational screens must use `ThreadStockTypography.pageTitle(context)` which renders `Inter` sans-serif.

## Layout system
- Mobile: clear primary action, compact task-focused cards, touch targets suited to fingers, safe-area and keyboard-aware layout, responsive typography.
- Tablet: split-view and enhanced browsing where justified.
- Desktop/web: dense yet readable data grids, command bars, keyboard shortcuts, multi-panel workflows and powerful filters.
- Do not force a web dashboard to mimic a phone home screen or vice versa.

## Universal UI states
For each data-driven screen create and test: initial skeleton; successful data; zero records with next action; validation error; network error; permission-denied; delayed/stale data; partial save; offline pending; server conflict; and refresh/retry.

## Accessibility & visual QA
Test compact/large screens, dynamic text, dark/light modes if offered, keyboard/focus, screen readers, translated long labels if applicable, reduced motion, motion sickness and low-end devices. Do not trade accuracy for animations.

## High-frequency flows
- Barcode scanning: focus, scan debounce, item identity, haptic optional, duplicate scan increments quantity safely, clear not-found feedback.
- Checkout: persistent visible basket, unmistakable currency, promotion and tax transparency, guarded confirm action, retry without double charge.
- Inventory counting: large quantities, count-by-location, mis-scan recovery and visible save state.
- Dashboard: authenticated branch/time scope, timestamp of refresh and no fabricated KPIs.

## Animation/performance
Prefer native compositing, short purposeful transitions and skeletons, not full-screen loading videos. Profile on target hardware. Smoothness is a measured requirement, not a claim based on screenshots.
