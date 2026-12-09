# 13 | Offline-first & Synchronisation — Decision Required

## Core rule
Offline support is a **set of workflow guarantees**, not a toggle. Distinguish *locally captured*, *queued*, *sent*, *server accepted*, *server rejected* and *conflict needs review*.

## Workflow classification
| Activity | Candidate offline policy | Risk |
|---|---|---|
| View recent catalog | Cached, with staleness label | Low |
| Draft purchase order | Local draft, sync later | Medium |
| Cycle count | Local count draft with version conflict detection | Medium/high |
| Change catalog price | Do not globally apply until server acceptance | High |
| Confirm sale and collect money | **Do not claim confirmed** without robust specific design | Critical |
| Transfer or return | Pending until server transaction | High |

## Protocol requirements
Device identity; locally generated stable operation IDs; idempotency keys; journalled persistence; retries/backoff; server version checks; ordering per aggregate; conflict policies; authoritative validation on sync; visibility of pending counts; encryption of local data; wipe on revoked device/role where technically enforceable.

## Conflict policies
- Inventory quantity: cannot blindly last-write-win; use events and server adjudication.
- Product metadata: explicit fields/versions, conflict resolution rules.
- Price changes: effective timestamps/versioned pricing and policy.
- Drafts: may merge when no cross-record invariants are broken.

## Failure tests
App killed mid-sync; duplicate retry; network flap; device clock drift; membership revoked while offline; two devices sell same unit; invoice number allocated offline; local storage corrupted; branch changed; long unsynced queue.

**Do not enable offline final sale until the business owner explicitly accepts the oversell, payment, tax, refund and reconciliation model.**
