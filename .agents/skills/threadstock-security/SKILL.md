---
name: threadstock-security
description: Review authorization, tenant isolation and secret boundaries in ThreadStock. Use for login, session, role grants, branch policies, RLS, API authorization, storage permissions, audit logging and any AI/external integration with privileged actions.
---

# Review authorization, tenant isolation and secret boundaries in ThreadStock

## When to use
Use for login, session, role grants, branch policies, RLS, API authorization, storage permissions, audit logging and any AI/external integration with privileged actions.

## Preconditions
Follow `AGENTS.md`, read the relevant docs and obey existing repository policies. Skills do not override approvals.

## Procedure
1. Read `engineering/threadstock-5.0/docs/06-SECURITY.md`; map actor, tenant, branch, resource, action and security boundary.
2. Inspect actual auth provider/roles and permission evaluation code, server functions, Postgres grants/RLS and file storage policies.
3. Make a role/permission matrix with allowed and rejected cases; cover exports, deep links, RPC, indirect references and service paths.
4. Apply least privilege; server validates actor scope even if UI hides restricted functions.
5. Ensure privileged keys only run in trusted environments; use secure rotation/storage, no secret logs.
6. Test invalid token, wrong branch/tenant, guessed record IDs, permission escalation, request manipulation, replay, rate limits and AI tool permission escape.
7. Produce findings ranked by severity with exploit path, evidence, recommended fix and re-test.

## Must stop before
Changing production grants or policies, exposing credentials, large-scale PII export, modifying production session ownership or destructive changes without approval.
