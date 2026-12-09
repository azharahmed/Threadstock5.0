# 12 | Coding Standards and Maintainability

## Baseline
The actual repository tooling and lint setup must be discovered first. Do not introduce a second conflicting architecture or rename public APIs without an ADR.

## General standards
- One clearly owned domain responsibility per module; shared utilities do not become dumping grounds.
- Use typed models, clear error enums, explicit validation and structured logs.
- Put authoritative business rules in tested services/database transactions, not repeated widget code.
- Dependency injection or equivalent explicit composition for network/database providers to ease testing.
- Avoid huge widgets/services/functions; refactor based on practical cohesion, not arbitrary line counts.
- Every important mutation should have a request/correlation ID and stable idempotency semantics.
- No swallowing errors into false-success UI. Distinguish expected domain failures from infrastructure failures.
- Use immutable input/output DTOs or typed schemas where practical.
- Keep configuration environment-specific, with no privileged secrets in frontend builds.
- Review all added dependencies for maintenance status, licensing and security impact.

## Flutter-specific (if confirmed)
- Follow existing state management convention and routing rather than mixing new frameworks indiscriminately.
- Separate views and UI state from repositories, domain services and platform integrations.
- Avoid stale `BuildContext` use after async gaps; guard mounted state where appropriate.
- Correct scroll constraints and keyboard safe area, account for large fonts and long labels.
- Dispose controllers/listeners and do not rebuild expensive subtrees unnecessarily.
- Exercise unit/widget/integration tests and device performance profiles.

## SQL/database-specific
- Version migrations and enforce data ownership and relationships at DB level.
- Use named columns, constrained types and parameterised SQL.
- Test query plans for hot paths with realistic scale.
- Treat schema and RLS changes as security-sensitive and reviewable.

## Review questions
What existing contract does this modify? What fails if a network retry occurs? What if two people do it concurrently? Can a different tenant invoke it? Will it reconcile after a crash? What does the user see when it fails?
