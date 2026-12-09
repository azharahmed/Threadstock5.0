# 08 | Environments, Observability, Backups & Operations

## Environment separation
- **Local:** safe sample/nonproduction data, mock external payments, isolated credentials.
- **Staging:** close to production topology and permissions; representative anonymised data; rehearsals of migrations and rollback.
- **Production:** change-controlled, monitored, backed up, access-logged, least-privilege.

Never assume a CLI link is staging. Before database changes explicitly inspect project reference, host, environment variables, credential role and approval state. Refuse if environment is ambiguous.

## CI/CD policy
Source branch → checks → review → merge → staged deployment → integration/e2e/smoke checks → release approval → controlled production deploy. Any schema destruction, permission expansion, billing change or irreversible external integration requires dedicated review.

## Monitoring and targets
Capture user-facing operation result, API latency p50/p95, 4xx/5xx split, crash rate, migration health, db pool pressure, queue lag, outbox age, failed stock reconciliation, anomalous return rate and AI cost. Define SLOs from measured baselines; no invented uptime guarantees.

## Backup/recovery
Backups are useful only if recoverable. Establish encryption, access rules, retention, RPO (maximum acceptable data loss) and RTO (maximum recovery time). Rehearse a restore to isolated staging. Verify foreign keys, invoice sequences, transaction ledger, file attachments and tenant boundaries after restore.

## Incident handling
1. Detect and classify severity.
2. Stop unsafe transactions or isolate affected functionality using an approved procedure.
3. Preserve logs, request IDs and other evidence; protect private data.
4. Communicate impact, owner and known workaround.
5. Restore or roll back safely; reconcile records and money/stock consequences.
6. Complete post-incident review and add regression tests.

## Operating playbooks to prepare
Bad deployment, database unavailable, sale posting mismatch, payment duplicate, invoice numbering collision, storage failure, branch sync conflict, privileged token leaked, tenant data incident, AI wrong recommendation. See `templates/INCIDENT-PLAYBOOK.md`.
