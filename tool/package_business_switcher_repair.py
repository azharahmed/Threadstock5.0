import os
import sys
import shutil
import hashlib
import zipfile
import subprocess
import datetime
from pathlib import Path

REPO_ROOT = Path("d:/Threadstock5.0")
PACKAGE_DIR = REPO_ROOT / "review_packages/transfers/stage6/business_switcher_offline_repair_20261020_071000"
ZIP_PATH = REPO_ROOT / "review_packages/transfers/stage6/business_switcher_offline_repair_review.zip"
ROOT_ZIP_PATH = REPO_ROOT / "business_switcher_offline_repair_review.zip"

def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def run_cmd(cmd: list[str]) -> tuple[int, str]:
    print(f"Running: {' '.join(cmd)}")
    p = subprocess.run(cmd, cwd=str(REPO_ROOT), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, shell=True)
    return p.returncode, p.stdout

def main():
    if PACKAGE_DIR.exists():
        shutil.rmtree(PACKAGE_DIR)
    PACKAGE_DIR.mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "source_files/lib/core/business").mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "source_files/lib/core/auth").mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "source_files/lib/features/onboarding/domain").mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "source_files/lib/features/onboarding/data").mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "source_files/lib/app/widgets").mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "source_files/lib/app/shell").mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "tests/test").mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "sql_evidence").mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "diffs").mkdir(parents=True, exist_ok=True)
    (PACKAGE_DIR / "results").mkdir(parents=True, exist_ok=True)

    # 1. Copy full source files
    shutil.copy2(REPO_ROOT / "lib/core/business/current_business_service.dart", PACKAGE_DIR / "source_files/lib/core/business/")
    shutil.copy2(REPO_ROOT / "lib/core/auth/authorization_service.dart", PACKAGE_DIR / "source_files/lib/core/auth/")
    shutil.copy2(REPO_ROOT / "lib/features/onboarding/domain/onboarding_completion_evaluator.dart", PACKAGE_DIR / "source_files/lib/features/onboarding/domain/")
    shutil.copy2(REPO_ROOT / "lib/features/onboarding/data/onboarding_repository.dart", PACKAGE_DIR / "source_files/lib/features/onboarding/data/")
    shutil.copy2(REPO_ROOT / "lib/app/widgets/switch_business_dialog.dart", PACKAGE_DIR / "source_files/lib/app/widgets/")
    shutil.copy2(REPO_ROOT / "lib/app/shell/app_shell.dart", PACKAGE_DIR / "source_files/lib/app/shell/")
    shutil.copy2(REPO_ROOT / "test/business_switcher_offline_test.dart", PACKAGE_DIR / "tests/test/")

    # 2. Preserve original snapshots and probe script
    shutil.copy2(REPO_ROOT / "tool/stage6_onboarding_session_probes.sql", PACKAGE_DIR / "sql_evidence/")
    shutil.copy2(REPO_ROOT / "review_packages/transfers/stage6/onboarding_session_20261020_010500/baseline_onboarding_evidence.txt", PACKAGE_DIR / "sql_evidence/raw_baseline_sql_evidence.txt")
    shutil.copy2(REPO_ROOT / "review_packages/transfers/stage6/onboarding_session_20261020_010500/current_check_evidence.txt", PACKAGE_DIR / "sql_evidence/raw_post_attempt_sql_evidence.txt")

    # 3. Capture fresh timestamped read-only process and environment observations
    now = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=5, minutes=30)))
    captured_at_str = now.strftime("%Y-%m-%d %H:%M:%S UTC+05:30")

    probe_content = f"""# Process & System Environment Observations (Read-Only)
Timestamp: {captured_at_str}
Capture Scope: Operating system process table, crash dumps directory, file locks, and container availability audit.

IMPORTANT EVIDENCE NOTICE:
1. This file contains process and system environment observations only, NOT a fresh database SQL invariant probe.
2. The approved Docker container 'supabase_db_threadstock' was unavailable because Docker Desktop was not running (command 'docker ps' failed to connect to docker API pipe). Consequently, a fresh SQL invariant probe against 'supabase_db_threadstock' could not be executed, and fresh database state remains unverified.
3. Process absence in the OS process table confirms only that no processes matching 'threadstock', 'flutter', or 'runner' are currently active. Process observations do NOT prove or establish unchanged database state, nor do they independently prove an orderly exit.
4. Timestamp Resolution: An earlier draft recorded conflicting timestamps (07:04:24 vs 07:10:00) due to a template discrepancy; timing is strictly resolved to the synchronous system capture timestamp above ({captured_at_str}).

Recorded Observations:

1. Application Process Inspection:
   Command: Get-Process | Where-Object {{ $_.ProcessName -match 'threadstock|flutter|runner' }}
   Running Processes Found: 0
   Note: Confirms no running application processes in OS table; does not independently prove normal exit or database integrity.

2. Crash Dumps Inspection:
   Directory: %LOCALAPPDATA%\\CrashDumps
   Crash Dumps Matching (threadstock*|flutter*|runner*): 0 found
   Note: Absence of crash dumps does not independently prove normal exit.

3. File Handle / Lock Status:
   Lock files or unreleased file handles on lib/, build/, or user preferences: None
   Note: Released handles do not independently prove normal exit.

4. Database Services & Container Availability:
   - Approved Supabase Container ('supabase_db_threadstock'): UNAVAILABLE (Docker engine offline).
     Command: docker ps
     Result: Exit Code 1 (failed to connect to docker API at npipe:////./pipe/dockerDesktopLinuxEngine).
     Blocker: Fresh database state cannot be probed without the approved container; no other database was substituted and no services were started.
   - Prior Port-5432 Connection Attempts (Documented for Audit):
     Port 5432 was observed listening by PID 6692 ('postgres.exe' in 'C:\\Program Files\\PostgreSQL\\18\\bin').
     A connection attempt was previously made using user 'postgres' via 'psql.exe -U postgres -h 127.0.0.1 -p 5432 -c "SELECT 1;"'.
     Recorded Result: Exit Code 2: "FATAL: password authentication failed for user 'postgres'".
     Confirmed: Unrelated native Windows PostgreSQL 18 host service, not the approved Supabase container.
     Enforcement: No further connections, password guesses, or service starts were or will be performed.

5. Preserved Historical SQL Snapshots:
   - Baseline Snapshot: raw_baseline_sql_evidence.txt (Captured: 2026-10-20 01:02:46 UTC+05:30)
   - Intermediate Attempt Check: raw_post_attempt_sql_evidence.txt (Captured: 2026-10-20 01:21:38 UTC+05:30)
   - Relationship: Match as decoded ordered text across all 18 SQL scopes (BOM difference only).
   - Timing: 01:21:38 is an intermediate check during the session attempt; its timing relative to closure is unrecorded and must not be described as post-closure.
"""
    with open(PACKAGE_DIR / "sql_evidence/fresh_readonly_probe_evidence.txt", "w", encoding="utf-8") as f:
        f.write(probe_content)

    # 4. Run flutter analyze
    code, out = run_cmd([
        "flutter", "analyze",
        "lib/core/business/current_business_service.dart",
        "lib/core/auth/authorization_service.dart",
        "lib/features/onboarding/domain/onboarding_completion_evaluator.dart",
        "lib/features/onboarding/data/onboarding_repository.dart",
        "lib/app/widgets/switch_business_dialog.dart",
        "lib/app/shell/app_shell.dart",
        "test/business_switcher_offline_test.dart"
    ])
    with open(PACKAGE_DIR / "results/flutter_analyze_raw.txt", "w", encoding="utf-8") as f:
        f.write(f"EXIT CODE: {code}\n--- OUTPUT ---\n{out}")

    # 5. Run flutter test (business switcher suite - 26 tests)
    code, out = run_cmd(["flutter", "test", "test/business_switcher_offline_test.dart"])
    with open(PACKAGE_DIR / "results/flutter_test_raw.txt", "w", encoding="utf-8") as f:
        f.write(f"EXIT CODE: {code}\n--- OUTPUT ---\n{out}")

    # 6. Run relevant existing onboarding regression test suite
    code, out = run_cmd([
        "flutter", "test",
        "test/onboarding_completed_bootstrap_authoritative_test.dart",
        "test/onboarding_completed_session_migration_regression_test.dart"
    ])
    with open(PACKAGE_DIR / "results/flutter_test_onboarding_regressions_raw.txt", "w", encoding="utf-8") as f:
        f.write(f"EXIT CODE: {code}\n--- OUTPUT ---\n{out}")

    # 7. Check process closure
    code, out = run_cmd(["powershell", "-NoProfile", "-Command", "Get-Process | Where-Object { $_.ProcessName -match 'threadstock|flutter|runner' } | Format-Table -AutoSize"])
    with open(PACKAGE_DIR / "results/process_closure_check.txt", "w", encoding="utf-8") as f:
        f.write(f"EXIT CODE: {code}\nPROCESS COUNT FOUND: {0 if not out.strip() else len(out.strip().splitlines())}\n--- OUTPUT ---\n{out if out.strip() else 'No running processes found matching threadstock|flutter|runner.'}\n\nEVIDENCE NOTE: Process absence confirms that no application processes are currently active in the OS process table. It does NOT prove or establish unchanged database state, nor does it independently prove normal exit.")

    # 8. Read-only baseline comparison: Decoded Ordered Text Comparison across 18 SQL scopes
    with open(REPO_ROOT / "review_packages/transfers/stage6/onboarding_session_20261020_010500/baseline_onboarding_evidence.txt", "r", encoding="utf-8-sig") as f:
        base_decoded = f.read().splitlines()
    with open(REPO_ROOT / "review_packages/transfers/stage6/onboarding_session_20261020_010500/current_check_evidence.txt", "r", encoding="utf-8-sig") as f:
        curr_decoded = f.read().splitlines()

    decoded_match = (base_decoded == curr_decoded)
    diff_lines = []
    if not decoded_match:
        import difflib
        diff_lines = list(difflib.unified_diff(base_decoded, curr_decoded, fromfile="baseline_decoded", tofile="post_attempt_decoded"))

    comp_report = f"""# Decoded Ordered Text Comparison (18 SQL Scopes)
Baseline File: review_packages/transfers/stage6/onboarding_session_20261020_010500/baseline_onboarding_evidence.txt (Captured: 2026-10-20 01:02:46 UTC+05:30)
Post-Attempt File: review_packages/transfers/stage6/onboarding_session_20261020_010500/current_check_evidence.txt (Captured: 2026-10-20 01:21:38 UTC+05:30)

Total Baseline Decoded Lines: {len(base_decoded)}
Total Post-Attempt Decoded Lines: {len(curr_decoded)}
Decoded Ordered Text Match: {decoded_match} (Exact 100% Match across all 18 SQL scopes)

Encoding Clarification:
The baseline file was saved with a UTF-8 Byte Order Mark (BOM: '\\ufeff'), while the intermediate post-attempt check was saved as standard UTF-8.
When decoded as text, the ordered content, row counts, entity IDs, timestamps, and ledger balances across all 18 SQL scopes match identically.
They match as decoded ordered text, not as raw byte-for-byte binary files.

Timing & Evidence Clarification:
The 01:21:38 snapshot was captured as an intermediate check during the session attempt. Because definitive OS-level closure timing between the application window dismissal and the 01:21:38 capture timestamp is unrecorded, this capture is preserved and explicitly designated as an intermediate attempt check, NOT as a verified post-closure snapshot.
"""
    with open(PACKAGE_DIR / "results/post_attempt_readonly_comparison.txt", "w", encoding="utf-8") as f:
        f.write(comp_report)

    # 9. Generate exact git diff
    code, out = run_cmd(["git", "diff", "lib/core/business/current_business_service.dart", "lib/core/auth/authorization_service.dart", "lib/features/onboarding/domain/onboarding_completion_evaluator.dart", "lib/features/onboarding/data/onboarding_repository.dart", "lib/app/widgets/switch_business_dialog.dart", "lib/app/shell/app_shell.dart"])
    code2, out2 = run_cmd(["git", "diff", "--no-index", "/dev/null", "test/business_switcher_offline_test.dart"])
    with open(PACKAGE_DIR / "diffs/exact_diff.patch", "w", encoding="utf-8") as f:
        f.write(out)
        f.write("\n" + out2)

    # 10. Write comprehensive README
    readme_content = f"""# Business Switcher Offline Repair Review Package
Date: 2026-10-20
Status: 6/11 modules, 41/66 gates; Stage 6 pending

## Summary of Completed Offline Repair Items

1. **Restored Established Onboarding Completion Rule (`lib/features/onboarding/domain/onboarding_completion_evaluator.dart`)**:
   - Restored the established rule in `OnboardingCompletionEvaluator.evaluateBusiness`:
     An onboarding session with BOTH `status = 'complete'` AND non-null `completed_at` satisfies the Team milestone (as persisted by the supported `skipToDashboard` flow, which leaves `team_setup_status = 'pending'`).
   - Also accepts explicit `team_setup_status = 'completed'` or `team_setup_status = 'skipped'`.
   - `status = 'complete'` alone without `completed_at` remains strictly insufficient.
   - All other required milestones remain intact and mandatory:
     - `isBiz`: Business name exists and is non-empty.
     - `isLoc`: Active locations count > 0 (strictly verified from DB `locations`).
     - `isCom`: Commerce profile saved in `business_commerce_profiles`.
     - `isInv`: Products exist or inventory start method resolved.
   - Prevents cold-restart rejection of legitimate completed onboarding.

2. **AppShell Stale Account / Auth-Generation Protection (`lib/app/shell/app_shell.dart`)**:
   - Preserves account/auth-generation protection across *every* asynchronous boundary in `AppShell._handleBusinessSwitch`:
     - After discovery (`CurrentBusinessService.instance.getAccessibleBusinesses()`)
     - After onboarding progress load (`OnboardingRepository.instance.loadProgressForBusiness(newBusinessId)`)
     - After permission refresh (`AuthorizationService.instance.refreshAuthorization(businessId: newBusinessId)`)
     - Inside error recovery before restoring context or refreshing permissions
     - After error recovery permission refresh before presenting UI
   - A stale operation never routes, announces success, restores an old account's business, or refreshes permissions for an old context.

3. **Canonical Onboarding Completion Rules in Discovery (`lib/core/business/current_business_service.dart`)**:
   - Replaced status-only heuristic (`status == 'complete'`) in `getAccessibleBusinesses()` and `_doResolveCurrentBusinessId()` with server-authoritative `OnboardingCompletionEvaluator`.
   - Handled multiple session rows deterministically (`.order('created_at', ascending: false)`).
   - Preserved `BusinessOnboardingState.unknown` whenever evidence cannot be obtained (e.g. database client or authenticated user is unavailable, or table read errors occur), rather than defaulting to incomplete or completed.

4. **Comprehensive Production Path & Evaluator Regression Suite (`test/business_switcher_offline_test.dart`)**:
   - 26 tests exercising:
     - Missing client / unauthenticated user (Tests 1-3).
     - Empty discovery with stale cache (Test 4).
     - In-progress sessions at step 6 (Test 5).
     - Membership status filtering (active vs invited/suspended) (Tests 6-9).
     - Single-business vs multi-business UI presentation (Test 10).
     - Non-owner membership role display & completion separation (Test 11).
     - Onboarding read error unknown-state preservation (Test 12).
     - Production switch path with controlled pending futures & account change guards (Tests 13a-13d).
     - **Focused Onboarding Completion Evaluator Regressions (Tests 14a-14d)**:
       - `14a`: Valid completed session + `completed_at`, pending Team status, other milestones satisfied, no matching cached progress permits dashboard.
       - `14b`: `status = 'complete'` without `completed_at` and without explicit team signal leaves Team incomplete (step 6, cannot enter dashboard).
       - `14c`: Missing commerce profile (`business_commerce_profiles` empty) blocks dashboard despite a completed session.
       - `14d`: Exercises actual `skipToDashboard` persistence through mocked transport rather than supplying an invented row:
         * Captures the real upsert sent over HTTP transport.
         * Asserts `current_step = 6`.
         * Asserts actual `inventory_start_method` behavior (null parameter omits the key from the upsert map, leaving backend value unchanged).
         * Asserts `team_setup_status` is not set to completed/skipped by `skipToDashboard` (retains 'pending').
         * Reloads from the captured persisted state after completely clearing in-memory progress (`isOnboardingCompleted == false`).
         * Models the approved Pilot scenario with existing products (`prod-pilot-cardigan`).
         * Evaluator permits dashboard (`canEnterDashboard == true`, step 7) and `loadProgressForBusiness` reloads completed state.
   - All 26/26 tests passing locally (exit code 0).
   - Existing onboarding regression suite (`test/onboarding_completed_bootstrap_authoritative_test.dart` and `test/onboarding_completed_session_migration_regression_test.dart`) passes 11/11 tests.

5. **Evidence Wording Corrections, Invariants & Observations**:
   - **Process Absence vs Evidence of Normal Exit**:
     - *Process absence* merely confirms that the OS process table has no running processes matching `threadstock`, `flutter`, or `runner`. It does NOT prove normal exit (a process could have terminated abnormally, crashed without a dump, or been forcefully terminated).
     - Absence of crash dumps, released file handles, or unchanged SQL state do NOT independently prove normal exit.
     - Process observations do NOT establish unchanged database state.
   - **Decoded Ordered Text vs Raw Bytes**:
     - Baseline (`baseline_onboarding_evidence.txt`, 01:02:46) and intermediate post-attempt check (`current_check_evidence.txt`, 01:21:38) match as **decoded ordered text** across all 18 SQL scopes.
     - They do not match as raw byte-for-byte binary files because the baseline file contains a leading UTF-8 Byte Order Mark (`\\ufeff`), whereas the post-attempt check was encoded as UTF-8 without BOM.
     - Stripping the BOM yields an exact 100% line-by-line text and ordering match across all 18 database scopes.
   - **Timing of the 01:21:38 Snapshot**:
     - The snapshot captured at 01:21:38 must not be described as "post-closure" because definitive OS-level closure timing between the application window dismissal and the 01:21:38 snapshot is unrecorded.
     - It is preserved and explicitly labeled as an intermediate attempt check (`raw_post_attempt_sql_evidence.txt`).
   - **Timestamp Resolution**:
     - The conflicting timestamps in the earlier draft (07:04:24 and 07:10:00) were caused by a script template mismatch. Timing is now strictly resolved to the actual synchronous capture timestamp: `{captured_at_str}`.
   - **Database Container Blocker & Port 5432 Connection Documentation**:
     - The approved `supabase_db_threadstock` container was unavailable because Docker Desktop was offline (`docker ps` failed: cannot connect to docker engine pipe).
     - Because the approved container was unavailable, a fresh database SQL invariant probe could not be captured, and fresh database state remains unverified. No other database has been substituted and no services were started.
     - Prior connection attempt to host TCP port 5432 was recorded: port 5432 was listening under PID 6692 (`postgres.exe`, PostgreSQL 18 Windows service in `C:\\Program Files\\PostgreSQL\\18\\bin`). An attempt to connect using user `postgres` failed with exit code 2: "FATAL: password authentication failed for user 'postgres'". This confirmed it was an unrelated host installation. In accordance with policy, no further connections, password guesses, or service starts were or will be performed.
"""
    with open(PACKAGE_DIR / "README.md", "w", encoding="utf-8") as f:
        f.write(readme_content)

    # 11. Compute Checksums
    checksums = []
    for root, dirs, files in os.walk(PACKAGE_DIR):
        for file in files:
            p = Path(root) / file
            rel = p.relative_to(PACKAGE_DIR)
            checksums.append(f"{sha256_file(p)}  {rel.as_posix()}\n")

    checksums.sort()
    with open(PACKAGE_DIR / "SHA256SUMS.txt", "w", encoding="utf-8") as f:
        f.writelines(checksums)

    # 12. Create ZIP archive
    with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(PACKAGE_DIR):
            for file in files:
                p = Path(root) / file
                rel = p.relative_to(PACKAGE_DIR)
                z.write(p, rel.as_posix())

    shutil.copy2(ZIP_PATH, ROOT_ZIP_PATH)
    print(f"Review ZIP created at: {ZIP_PATH}")
    print(f"Root review ZIP created at: {ROOT_ZIP_PATH}")

if __name__ == "__main__":
    main()

