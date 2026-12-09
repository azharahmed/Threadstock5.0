# Contributing to ThreadStock 5.0

## Branching & Pull Request Policy (PR-Only Merges to `main`)

`main` is the protected release baseline. Direct commits or direct pushes to `main` are discouraged locally and blocked on GitHub once branch protection is applied.

1. **Create a scoped topic branch** from an up-to-date `main`:
   - `feat/<short-slug>` — new vertical-slice functionality
   - `fix/<short-slug>` — defect or regression fix
   - `chore/<short-slug>` — tooling, hygiene, dependency, or CI maintenance
   - `sec/<short-slug>` — security, RLS, or authorization hardening
2. **Keep commits atomic:** One cohesive concern per commit with a Conventional Commit prefix (`feat:`, `fix:`, `refactor:`, `chore:`, `sec:`, `test:`).
3. **Open a Pull Request** against `main` using `.github/PULL_REQUEST_TEMPLATE.md` and satisfy every required CI gate:
   - `Secret & Repo Hygiene Scan` (tracked forbidden-file check + Gitleaks)
   - `Flutter Analyze & Hermetic Test Suite` (`flutter analyze --no-pub --fatal-infos --fatal-warnings lib test integration_test tool` + `flutter test --no-pub --exclude-tags live_local_docker`)
   - `Clean DB Migration Replay & RLS Isolation Tests` (`supabase db reset --no-seed` + RLS/ACL/search_path/Realtime verification + `supabase/tests/*.sql`)

## One-Time Local Git Hooks Setup

Enable the repository's version-controlled pre-commit (secret/cache/bloat blocker) and pre-push (`main` direct-push blocker) hooks once per clone:

```bash
git config core.hooksPath .githooks
```

## Enforcing PR-Only Branch Protection on GitHub (`main`)

Repository owners can apply the canonical branch-protection policy stored in `.github/branch-protection-main.json` via the GitHub CLI:

```bash
gh api \
  --method PUT \
  -H "Accept: application/vnd.github+json" \
  repos/azharahmed/ThreadStock5.0/branches/main/protection \
  --input .github/branch-protection-main.json
```

## Repository Hygiene Rules

- **Runtime caches & preferences:** Never write runtime caches (`onboarding_progress_*.json`, `user_preferences.json`, `*_cache.json`, `pending_*.json`) inside the repository's `config/` folder. Use `AppRuntimeStorage` (backed by `path_provider` / `%LOCALAPPDATA%\ThreadStock` on Windows).
- **Secrets:** Never commit `config/supabase.service.json`, `config/supabase.local.json`, or `supabase/functions/.env*`.
- **Evidence archives:** Store release packages, QA snapshots, logs, and ZIP archives outside the Git workspace (e.g. `D:\Threadstock5.0_Archive\` or GitHub Releases), never inside `review_packages/`, `scratch/`, or `build_*` directories.
- **Static analysis:** Keep `analysis_options.yaml` strict (`avoid_empty_else`, `cancel_subscriptions`, `close_sinks`, `unawaited_futures`) with zero analyzer issues across `lib/`, `test/`, `integration_test/`, and `tool/`.
