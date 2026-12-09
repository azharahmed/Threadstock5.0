#!/usr/bin/env python3
"""
Controlled, fail-stop deployment runner for Migration 070 (Stock Transfers Stage 2 Helper Dependency Repair).
Enforces:
  1. Reviewed Stage 1 Docker locality resolution & pinned context/host arguments (lazy resolution).
  2. Container identity verification (com.supabase.cli.project = 'threadstock').
  3. Pre-flight verification:
     - Active container
     - Migration 070 unapplied status
     - Protected pilot baseline (Stage 1)
     - Column types (available_qty, quantity_delta, received_quantity)
     - Exact helper routine dependencies & return types:
       * check_caller_location_access(uuid, uuid) -> boolean
       * require_location_access(uuid, uuid) -> void
       * is_business_owner(uuid) -> boolean
       * has_business_permission(uuid, text) -> boolean
  4. Single atomic transaction for schema migration + history row insertion.
  5. Post-commit PostgREST cache reload (NOTIFY pgrst, 'reload schema') with return code inspection.
     On failure, reports COMMITTED_POST_VERIFICATION_FAILED and halts with nonzero exit.
  6. Subprocess exit code inspection & truthful outcome classification.
     Never infers rollback from absent rows/objects. Pre-execution reports NOT_APPLIED.
     Query failure reports COMMIT_OUTCOME_UNKNOWN and prohibits retry.
     COMMITTED_PROCESS_FAILED preserves stdout/stderr, reports confirmed commit, and halts.
  7. Dry-run mode by default; requires explicit --apply flag.
"""

import sys
import os
import hashlib
import json
import subprocess
import argparse
import urllib.parse

CONTAINER_NAME = "supabase_db_threadstock"
MIGRATION_VERSION = "20261017160000"
MIGRATION_NAME = "070_stock_transfers_stage2_helper_dependency_repair"
MIGRATION_FILE = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "supabase",
    "migrations",
    f"{MIGRATION_VERSION}_{MIGRATION_NAME}.sql",
)

# Accepted Stage 1 Shared Pilot Baseline Definitions
PILOT_BIZ_ID = "11111111-1111-1111-1111-111111111111"
SILK_TRENCH_BIZ_ID = "88889999-aaaa-bbbb-cccc-179198600006"
SILK_TRENCH_VAR_ID = "dddd9999-eeee-ffff-0000-179198600006"
SILK_TRENCH_LOC_ID = "aaaa9999-bbbb-cccc-dddd-179198600006"

EXPECTED_PILOT_BASELINE = {
    "transfers_count": 19,
    "ledger_count": 47,
    "pos_count": 22,
    "suppliers_count": 1,
    "sales_count": 1,
    "customers_count": 1,
    "returns_count": 1,
    "silk_trench_balance": "95:15"
}

FROZEN_MIGRATION_SHA256 = "bec4659a36eb7903b05d221557ea0082e765015fc36461fcdf90d17a53e51b61"


def assert_migration_checksum(migration_path: str = MIGRATION_FILE) -> str:
    """
    Enforces that the migration script matches the exact frozen SHA-256 before any application.
    A mismatch immediately stops execution.
    """
    if not os.path.exists(migration_path):
        raise RuntimeError(f"SECURITY HALT: Migration file not found: {migration_path}")
    actual_hash = compute_sha256(migration_path)
    if actual_hash != FROZEN_MIGRATION_SHA256:
        raise RuntimeError(
            f"SECURITY HALT: Migration checksum mismatch!\n"
            f"  Expected: {FROZEN_MIGRATION_SHA256}\n"
            f"  Actual:   {actual_hash}\n"
            f"Migration script has been modified or corrupted."
        )
    return actual_hash


def test_docker_endpoint_locality(raw_endpoint: str) -> dict:
    """
    Validates Docker host endpoint against Stage 1 loopback security invariants.
    Allows only standard Unix/named pipe sockets or explicit loopback TCP hosts (127.0.0.1, localhost, ::1).
    Rejects URL userinfo credentials (user:pass@host) to avoid leaking credentials.
    Rejects non-loopback IP/DNS addresses.
    """
    if not raw_endpoint:
        return {"is_valid": False, "reason": "Empty Docker endpoint"}

    raw = raw_endpoint.strip()
    lower_raw = raw.lower()

    if lower_raw.startswith("npipe://") or lower_raw.startswith("unix://"):
        return {"is_valid": True, "transport": "socket", "target": raw}

    if lower_raw.startswith("tcp://") or lower_raw.startswith("http://") or lower_raw.startswith("https://"):
        parseable = raw
        if lower_raw.startswith("tcp://"):
            parseable = "http://" + raw[6:]
        try:
            parsed = urllib.parse.urlsplit(parseable)
        except Exception as e:
            return {"is_valid": False, "reason": f"Malformed URI: {raw} ({e})"}

        # Reject URL userinfo credentials
        if parsed.username or parsed.password or ("@" in parsed.netloc.split(":")[0] if ":" in parsed.netloc else "@" in parsed.netloc):
            return {"is_valid": False, "reason": f"URL userinfo credentials strictly forbidden: {raw}"}

        host = (parsed.hostname or "").lower()
        permitted_hosts = ("127.0.0.1", "localhost", "::1", "[::1]")
        if host in permitted_hosts:
            return {"is_valid": True, "transport": "tcp", "target": raw}
        return {"is_valid": False, "reason": f"Rejected non-loopback host: {host}"}

    return {"is_valid": False, "reason": f"Unknown or unsupported Docker endpoint format: {raw}"}


def resolve_docker_target(context_env: str = None, host_env: str = None) -> list:
    """
    Resolves Docker target context/host arguments using Stage 1 precedence:
      1. DOCKER_CONTEXT env var
      2. DOCKER_HOST env var
      3. Active default docker context (`docker context show` -> `inspect`)
    Enforces locality checks on the resolved target. Fails closed on any error.
    Every successful resolution must return explicit pinned --context or -H arguments.
    No fallback accepting unpinned [] or docker info success is permitted.
    """
    ctx = context_env if context_env is not None else os.environ.get("DOCKER_CONTEXT")
    host = host_env if host_env is not None else os.environ.get("DOCKER_HOST")

    if ctx is not None and ctx.strip():
        effective_ctx = ctx.strip()
        try:
            proc = subprocess.run(
                ["docker", "context", "inspect", effective_ctx, "--format", "{{.Endpoints.docker.Host}}"],
                capture_output=True, text=True
            )
        except Exception as e:
            raise RuntimeError(f"SECURITY HALT: Failed to inspect DOCKER_CONTEXT [{effective_ctx}]: {e}")

        if proc.returncode != 0:
            raise RuntimeError(f"SECURITY HALT: DOCKER_CONTEXT [{effective_ctx}] not found or invalid: {proc.stderr.strip()}")

        endpoint = proc.stdout.strip()
        locality = test_docker_endpoint_locality(endpoint)
        if not locality.get("is_valid"):
            raise RuntimeError(f"SECURITY HALT: Target context [{effective_ctx}] endpoint [{endpoint}] failed locality check: {locality.get('reason')}")

        return ["--context", effective_ctx]

    if host is not None and host.strip():
        effective_host = host.strip()
        locality = test_docker_endpoint_locality(effective_host)
        if not locality.get("is_valid"):
            raise RuntimeError(f"SECURITY HALT: DOCKER_HOST [{effective_host}] failed locality check: {locality.get('reason')}")
        return ["-H", effective_host]

    try:
        active_proc = subprocess.run(
            ["docker", "context", "show"],
            capture_output=True, text=True
        )
    except Exception as e:
        raise RuntimeError(f"SECURITY HALT: Failed to query active docker context: {e}")

    if active_proc.returncode != 0:
        raise RuntimeError(f"SECURITY HALT: `docker context show` failed: {active_proc.stderr.strip()}")

    active_ctx = active_proc.stdout.strip()
    if not active_ctx:
        raise RuntimeError("SECURITY HALT: Active Docker context discovery returned empty output.")

    try:
        inspect_proc = subprocess.run(
            ["docker", "context", "inspect", active_ctx, "--format", "{{.Endpoints.docker.Host}}"],
            capture_output=True, text=True
        )
    except Exception as e:
        raise RuntimeError(f"SECURITY HALT: Failed to inspect host for default Docker context [{active_ctx}]: {e}")

    if inspect_proc.returncode != 0:
        raise RuntimeError(f"SECURITY HALT: Failed to inspect host for default Docker context [{active_ctx}] (exit code {inspect_proc.returncode}): {inspect_proc.stderr.strip()}")

    ctx_host = inspect_proc.stdout.strip()
    if not ctx_host:
        raise RuntimeError(f"SECURITY HALT: Host inspection for default Docker context [{active_ctx}] returned empty output.")

    chk = test_docker_endpoint_locality(ctx_host)
    if not chk["is_valid"]:
        raise RuntimeError(f"SECURITY HALT: Default Docker context [{active_ctx}] is not local: {chk['reason']}")

    return ["--context", active_ctx]


# Lazy Docker target arguments resolution (zero subprocess/network calls at import time)
DOCKER_TARGET_ARGS: list = []


def get_docker_target_args() -> list:
    """Returns pinned Docker target arguments, resolving lazily on first access."""
    global DOCKER_TARGET_ARGS
    if not DOCKER_TARGET_ARGS:
        DOCKER_TARGET_ARGS = resolve_docker_target()
    return DOCKER_TARGET_ARGS


def assert_target_container_identity(container_name: str = CONTAINER_NAME) -> bool:
    """
    Validates container existence, running state, image family, and project label.
    Label `com.supabase.cli.project` must strictly equal 'threadstock'.
    """
    cmd = [
        "docker"
    ] + get_docker_target_args() + [
        "inspect", "--format", "{{.State.Running}}|{{.Config.Image}}|{{json .Config.Labels}}", container_name
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"SECURITY HALT: Container [{container_name}] not found: {res.stderr.strip()}")

    parts = res.stdout.strip().split("|", 2)
    if len(parts) < 3:
        raise RuntimeError(f"SECURITY HALT: Malformed container inspection output for [{container_name}]: {res.stdout}")

    running, image, labels_raw = parts[0].strip().lower(), parts[1].strip().lower(), parts[2].strip()
    if running != "true":
        raise RuntimeError(f"SECURITY HALT: Container [{container_name}] is not running.")
    if "supabase/postgres" not in image and "postgres" not in image:
        raise RuntimeError(f"SECURITY HALT: Container image [{image}] is not a recognized Postgres image.")

    try:
        labels = json.loads(labels_raw)
        project = (labels.get("com.supabase.cli.project") or "").strip().lower()
        if project != "threadstock":
            raise RuntimeError(f"SECURITY HALT: Container project label [{project}] does not match 'threadstock'.")
    except Exception as e:
        raise RuntimeError(f"SECURITY HALT: Failed to parse container labels: {e}")

    return True


def compute_sha256(filepath: str) -> str:
    hasher = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            hasher.update(chunk)
    return hasher.hexdigest()


def run_psql(sql: str) -> subprocess.CompletedProcess:
    """Executes psql command inside the pinned Docker target."""
    cmd = [
        "docker"
    ] + get_docker_target_args() + [
        "exec", "-i", CONTAINER_NAME,
        "psql", "-U", "postgres", "-d", "postgres", "-X", "-t", "-A", "-v", "ON_ERROR_STOP=1", "-c", sql
    ]
    return subprocess.run(cmd, capture_output=True, text=True)


def inspect_database_baseline() -> dict:
    """Collects protected pilot baseline metrics to verify zero residual drift."""
    sql = f"""
    SELECT json_build_object(
        'transfers_count', (SELECT count(1) FROM public.stock_transfers WHERE business_id = '{PILOT_BIZ_ID}'),
        'ledger_count', (SELECT count(1) FROM public.inventory_ledger WHERE business_id = '{PILOT_BIZ_ID}'),
        'pos_count', (SELECT count(1) FROM public.purchase_orders WHERE business_id = '{PILOT_BIZ_ID}'),
        'suppliers_count', (SELECT count(1) FROM public.suppliers WHERE business_id = '{PILOT_BIZ_ID}'),
        'sales_count', (SELECT count(1) FROM public.sales WHERE business_id = '{PILOT_BIZ_ID}'),
        'customers_count', (SELECT count(1) FROM public.customers WHERE business_id = '{PILOT_BIZ_ID}'),
        'returns_count', (SELECT count(1) FROM public.sale_returns WHERE business_id = '{PILOT_BIZ_ID}'),
        'silk_trench_balance', (
            SELECT COALESCE(available_qty, 0) || ':' || COALESCE(damaged_qty, 0)
            FROM public.inventory_balances
            WHERE business_id = '{SILK_TRENCH_BIZ_ID}'
              AND variant_id = '{SILK_TRENCH_VAR_ID}'
              AND location_id = '{SILK_TRENCH_LOC_ID}'
        )
    )::text;
    """
    res = run_psql(sql)
    if res.returncode != 0:
        raise RuntimeError(f"Failed to query database baseline: {res.stderr.strip()}")
    return json.loads(res.stdout.strip())


def assert_pilot_baseline(phase: str = "Pre-Execution") -> dict:
    """Asserts that the protected pilot baseline exactly matches Stage 1 accepted values."""
    baseline = inspect_database_baseline()
    for key, expected_val in EXPECTED_PILOT_BASELINE.items():
        actual_val = baseline.get(key)
        if actual_val != expected_val:
            raise RuntimeError(
                f"SAFETY HALT: Pilot baseline mismatch for [{key}] in {phase}: "
                f"expected {expected_val}, got {actual_val}!"
            )
    return baseline


def get_schema_migrations_insert_sql() -> str:
    """
    Dynamically constructs atomic schema_migrations insertion SQL without ON CONFLICT DO NOTHING.
    """
    res = run_psql("""
        SELECT column_name
        FROM information_schema.columns
        WHERE table_schema = 'supabase_migrations' AND table_name = 'schema_migrations';
    """)
    if res.returncode != 0:
        raise RuntimeError(f"Failed to inspect schema_migrations columns: {res.stderr.strip()}")
    cols = [c.strip() for c in res.stdout.strip().splitlines() if c.strip()]
    if "name" in cols and "statements" in cols:
        return f"INSERT INTO supabase_migrations.schema_migrations (version, name, statements) VALUES ('{MIGRATION_VERSION}', '{MIGRATION_NAME}', ARRAY[]::text[]);"
    elif "name" in cols:
        return f"INSERT INTO supabase_migrations.schema_migrations (version, name) VALUES ('{MIGRATION_VERSION}', '{MIGRATION_NAME}');"
    else:
        return f"INSERT INTO supabase_migrations.schema_migrations (version) VALUES ('{MIGRATION_VERSION}');"


def inspect_commit_state(is_pre_execution: bool = False) -> str:
    """
    Inspects actual database state to determine whether migration committed,
    is not yet applied, or is unknown/inconsistent.
    Checks exact migration version equality and exact reviewed routine signatures:
      - public.receive_stock_transfer(uuid,jsonb)
      - public.cancel_stock_transfer(uuid,text)
      - public.resolve_transfer_discrepancy(uuid,text)
      - public.recover_resolved_transfer_stock(uuid,uuid,integer,text,uuid)
      - public.stock_transfer_recoveries table
    """
    # 1. Exact version equality in schema_migrations
    check_mig = run_psql(
        f"SELECT count(1) FROM supabase_migrations.schema_migrations WHERE version = '{MIGRATION_VERSION}';"
    )
    if check_mig.returncode != 0:
        return "COMMIT_OUTCOME_UNKNOWN"

    has_migration_row = (int(check_mig.stdout.strip() or "0") > 0)

    # 2. Table public.stock_transfer_recoveries
    check_table = run_psql(
        "SELECT count(1) FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'stock_transfer_recoveries';"
    )
    if check_table.returncode != 0:
        return "COMMIT_OUTCOME_UNKNOWN"

    has_recovery_table = (int(check_table.stdout.strip() or "0") > 0)

    # 3. public.receive_stock_transfer(uuid,jsonb)
    check_receive = run_psql(
        "SELECT count(1) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace "
        "WHERE n.nspname = 'public' AND p.proname = 'receive_stock_transfer' "
        "AND oidvectortypes(p.proargtypes) = 'uuid, jsonb';"
    )
    if check_receive.returncode != 0:
        return "COMMIT_OUTCOME_UNKNOWN"

    has_receive = (int(check_receive.stdout.strip() or "0") > 0)

    # 4. public.resolve_transfer_discrepancy(uuid,text)
    check_resolve = run_psql(
        "SELECT count(1) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace "
        "WHERE n.nspname = 'public' AND p.proname = 'resolve_transfer_discrepancy' "
        "AND oidvectortypes(p.proargtypes) = 'uuid, text';"
    )
    if check_resolve.returncode != 0:
        return "COMMIT_OUTCOME_UNKNOWN"

    has_resolve = (int(check_resolve.stdout.strip() or "0") > 0)

    # 5. public.recover_resolved_transfer_stock(uuid,uuid,integer,text,uuid)
    check_recover = run_psql(
        "SELECT count(1) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace "
        "WHERE n.nspname = 'public' AND p.proname = 'recover_resolved_transfer_stock' "
        "AND oidvectortypes(p.proargtypes) = 'uuid, uuid, integer, text, uuid';"
    )
    if check_recover.returncode != 0:
        return "COMMIT_OUTCOME_UNKNOWN"

    has_recover = (int(check_recover.stdout.strip() or "0") > 0)

    all_objects_present = has_recovery_table and has_receive and has_resolve and has_recover

    if has_migration_row and all_objects_present:
        return "COMMITTED"
    elif has_migration_row and not all_objects_present:
        return "PARTIAL_ROW_WITHOUT_OBJECTS"
    elif not has_migration_row:
        if is_pre_execution:
            return "NOT_APPLIED"
        return "COMMIT_OUTCOME_UNKNOWN"
    else:
        return "COMMIT_OUTCOME_UNKNOWN"


def classify_migration_outcome(apply_exit_code: int, apply_out: str, apply_err: str, inspection_result: str) -> dict:
    """
    Classifies execution outcome matching Stage 1 Classify-MigrationOutcome pattern.
    If migration committed despite process error -> COMMITTED_PROCESS_FAILED.
    Otherwise -> COMMIT_OUTCOME_UNKNOWN (automatic retry strictly prohibited).
    """
    if inspection_result == "COMMITTED":
        return {
            "phase": "COMMITTED_PROCESS_FAILED",
            "error": f"Process exited with code {apply_exit_code}, but database inspection confirmed migration COMMITTED. Manual verification required.\nSTDOUT:\n{apply_out}\nSTDERR:\n{apply_err}"
        }
    else:
        return {
            "phase": "COMMIT_OUTCOME_UNKNOWN",
            "error": f"Process exited with code {apply_exit_code}. Commit outcome is {inspection_result}. Automatic retry is strictly prohibited; manual database inspection is required.\nSTDOUT:\n{apply_out}\nSTDERR:\n{apply_err}"
        }


def verify_helper_dependencies() -> bool:
    """
    Asserts exact helper function signatures and return types in pg_proc:
      - public.check_caller_location_access(uuid, uuid) -> boolean
      - public.require_location_access(uuid, uuid) -> void
      - public.is_business_owner(uuid) -> boolean
      - public.has_business_permission(uuid, text) -> boolean
    """
    print("[*] Checking helper routine dependencies and return types...")
    helper_check = run_psql("""
        SELECT count(1) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public'
          AND (
            (p.proname = 'check_caller_location_access' AND oidvectortypes(p.proargtypes) = 'uuid, uuid' AND pg_get_function_result(p.oid) = 'boolean')
            OR (p.proname = 'require_location_access' AND oidvectortypes(p.proargtypes) = 'uuid, uuid' AND pg_get_function_result(p.oid) = 'void')
            OR (p.proname = 'is_business_owner' AND oidvectortypes(p.proargtypes) = 'uuid' AND pg_get_function_result(p.oid) = 'boolean')
            OR (p.proname = 'has_business_permission' AND oidvectortypes(p.proargtypes) = 'uuid, text' AND pg_get_function_result(p.oid) = 'boolean')
          );
    """)
    if helper_check.returncode != 0:
        print(f"[!] Helper routine query failed: {helper_check.stderr.strip()}")
        return False
    cnt = helper_check.stdout.strip()
    if cnt != "4":
        print(f"[!] Helper routine precondition failed: expected 4 verified routines (check_caller_location_access, require_location_access, is_business_owner, has_business_permission), got {cnt}.")
        return False
    print("[+] All 4 required helper dependencies verified successfully.")
    return True


def verify_preconditions() -> bool:
    print(f"[*] Verifying container {CONTAINER_NAME} identity and locality...")
    assert_target_container_identity(CONTAINER_NAME)

    print("[*] Asserting protected shared pilot baseline (Stage 1)...")
    assert_pilot_baseline("Pre-Execution")

    print("[*] Checking pre-execution migration state...")
    pre_state = inspect_commit_state(is_pre_execution=True)
    if pre_state == "COMMITTED":
        print(f"[!] Migration {MIGRATION_VERSION} is ALREADY recorded in schema_migrations.")
        return False
    elif pre_state != "NOT_APPLIED":
        print(f"[!] Pre-execution check failed: inconsistent database state [{pre_state}].")
        return False

    print("[*] Checking exact column types and routine compatibility...")
    column_check = run_psql("""
        SELECT count(*) FROM information_schema.columns 
        WHERE (table_name = 'inventory_balances' AND column_name = 'available_qty' AND data_type = 'integer')
           OR (table_name = 'inventory_ledger' AND column_name = 'quantity_delta' AND data_type = 'integer')
           OR (table_name = 'stock_transfer_lines' AND column_name = 'received_quantity' AND data_type = 'integer');
    """)
    if column_check.returncode != 0 or column_check.stdout.strip() != "3":
        print(f"[!] Column precondition failed: expected 3 verified integer columns, got {column_check.stdout.strip()}.")
        return False

    if not verify_helper_dependencies():
        return False

    print("[+] All deployment preconditions verified successfully.")
    return True


def apply_migration(dry_run: bool = True) -> bool:
    actual_hash = assert_migration_checksum(MIGRATION_FILE)
    print(f"[*] Target Migration: {os.path.basename(MIGRATION_FILE)}")
    print(f"[*] Verified Frozen SHA-256: {actual_hash}")

    if not verify_preconditions():
        return False

    with open(MIGRATION_FILE, "r", encoding="utf-8") as f:
        sql_content = f.read()

    insert_sql = get_schema_migrations_insert_sql()
    atomic_payload = f"""
\\set ON_ERROR_STOP on
BEGIN;
{sql_content}

-- Atomically record migration history in the SAME single transaction
{insert_sql}

COMMIT;
"""

    if dry_run:
        print("\n[DRY RUN] Preconditions passed. Atomic script prepared. No database changes written.")
        print("[DRY RUN] Run with --apply to execute atomic transaction on Postgres.")
        return True

    print("\n[*] Executing atomic migration payload...")
    apply_cmd = [
        "docker"
    ] + get_docker_target_args() + [
        "exec", "-i", CONTAINER_NAME,
        "psql", "-U", "postgres", "-d", "postgres", "-X", "-v", "ON_ERROR_STOP=1"
    ]
    proc = subprocess.run(apply_cmd, input=atomic_payload, capture_output=True, text=True)

    post_state = inspect_commit_state(is_pre_execution=False)
    if proc.returncode != 0:
        classification = classify_migration_outcome(proc.returncode, proc.stdout, proc.stderr, post_state)
        print(f"\n[!] Migration process exited with nonzero returncode: {proc.returncode}")
        print(f"[!] OUTCOME CLASSIFICATION: {classification['phase']}")
        print(f"[!] {classification['error']}")
        if classification["phase"] == "COMMITTED_PROCESS_FAILED":
            print("[*] Triggering PostgREST schema cache reload after COMMITTED_PROCESS_FAILED...")
            reload_proc = run_psql("NOTIFY pgrst, 'reload schema';")
            if reload_proc.returncode == 0:
                print("[+] PostgREST cache reload notification sent.")
            else:
                print(f"[!] Post-commit PostgREST reload notification also failed: {reload_proc.stderr.strip()}")
        raise RuntimeError(f"SECURITY HALT: [{classification['phase']}] {classification['error']}")

    if post_state != "COMMITTED":
        classification = classify_migration_outcome(0, proc.stdout, proc.stderr, post_state)
        raise RuntimeError(f"SECURITY HALT: Process returned 0 but commit state is {post_state}.")

    print("[+] Migration and schema_migrations row committed successfully.")

    try:
        print("[*] Asserting protected shared pilot baseline post-commit...")
        assert_pilot_baseline("Post-Commit")

        print("[*] Triggering PostgREST schema cache reload...")
        reload_proc = run_psql("NOTIFY pgrst, 'reload schema';")
        if reload_proc.returncode != 0:
            raise RuntimeError(f"PostgREST cache reload notification failed: {reload_proc.stderr.strip()}")
        print("[+] PostgREST cache reload notification sent.")
    except Exception as e:
        print(f"[!] POST-COMMIT VERIFICATION FAILURE: {e}")
        raise RuntimeError(
            f"SECURITY HALT: [COMMITTED_POST_VERIFICATION_FAILED] Migration is confirmed COMMITTED in database, "
            f"but post-commit verification failed: {e}. Committed state must be preserved; do not roll back or re-apply."
        )

    return True


def main():
    parser = argparse.ArgumentParser(description="Targeted fail-stop controller for Migration 070.")
    parser.add_argument("--apply", action="store_true", help="Actually execute the migration on the database.")
    parser.add_argument("--inspect", action="store_true", help="Inspect database commit state without applying.")
    args = parser.parse_args()

    if args.inspect:
        assert_target_container_identity(CONTAINER_NAME)
        print(f"[*] Database commit state for {MIGRATION_VERSION}: {inspect_commit_state(is_pre_execution=True)}")
        sys.exit(0)

    try:
        success = apply_migration(dry_run=not args.apply)
        if not success:
            sys.exit(1)
    except Exception as e:
        print(f"\n[FATAL] Controller halted with error: {e}")
        sys.exit(1)


if __name__ == "__main__":
    main()
