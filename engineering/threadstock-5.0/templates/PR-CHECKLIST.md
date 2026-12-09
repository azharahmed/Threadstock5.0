# Pull Request / Agent Delivery Checklist

## Summary
- Business change:
- Files/modules modified:
- User-facing and DB/API changes:

## Verification
- [ ] Reproduced baseline / audited existing implementation.
- [ ] Acceptance criteria met with **real persisted data**.
- [ ] Domain and validation tests added/passed.
- [ ] Tenant/role/branch negative tests passed.
- [ ] Concurrent/retry/idempotency tests where relevant.
- [ ] UI responsive, accessibility and error-state checks.
- [ ] Static/type checks and relevant builds passed.
- [ ] Migration preflight/staging test and recovery documented, if needed.
- [ ] Observability, cost and performance impact considered.
- [ ] Secrets and PII scan complete.
- [ ] All unrun tests and known risks stated explicitly.

## Executed commands and evidence
| Command / check | Result (pass/fail/not run) | Evidence |
|---|---|---|
| | | |

## Approvals needed
- Production deploy? [ ]
- Production DB/privilege changes? [ ]
- External financial or supplier action? [ ]
- High-impact business policy change? [ ]

## Rollback plan
Describe safe revert and any data repair/reconciliation needed.
