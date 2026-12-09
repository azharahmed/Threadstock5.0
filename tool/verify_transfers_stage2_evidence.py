#!/usr/bin/env python3
"""
ThreadStock 5.0 — Transfers Stage 2 Bounded Verification & Evidence Runner
Covers:
  1. Reviewed Stage 1 Docker locality resolution & pinned context/host arguments.
  2. Container identity verification (com.supabase.cli.project = 'threadstock').
  3. Authenticated HTTP mutation authorization & cross-tenant denial (Item 2).
     - Fail-closed exact match: HTTP status AND parsed response["code"] equality.
  4. Actual overlapping concurrent transactions from separate connections (Item 3).
     - Explicit threading.Barrier synchronization passed to each worker.
     - Bounded barrier timeouts (10s) and timeout error propagation.
     - Both duplicate-action responses asserted before printing PASS.
     - Unrelated psql backend PIDs removed; lock wait reported as NOT MEASURED.
     - Concurrency workers extracted as importable module-level functions.
  5. Multi-line transactional rollback verification (Item 4).
     - Deterministic UUID ordering (v_a1 < v_a2) guarantees valid line precedes failing line under "ORDER BY variant_id, id".
  6. Line-level receipt quantity controls & audited recovery (Item 5).
     - Keyed by exact line UUID.
     - Discrepancy resolution aligned with exact 069 signature (p_transfer_id, p_resolution_notes) and 'received' status.
     - Mandatory request_id for audited recovery, replay safety, shortage > 1 unit.
  7. Exact fixture ownership, manifest persistence, teardown & residual checks (Item 6).
     - Planned identities saved before Auth creation; each returned UID persisted immediately.
     - Server-controlled app_metadata provenance.
     - Failures recorded without deleting ledger evidence; all entity IDs preserved in manifest.
     - No direct auth.users inserts, no local JWT signing, no secret fallbacks.
  8. Invariance of protected baselines & Migration 066.
"""

import concurrent.futures
import json
import os
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

CONTAINER = "supabase_db_threadstock"
ENDPOINT = "http://127.0.0.1:55321"

PILOT_BIZ_ID = "11111111-1111-1111-1111-111111111111"
SILK_TRENCH_BIZ_ID = "88889999-aaaa-bbbb-cccc-179198600006"
SILK_TRENCH_VAR_ID = "dddd9999-eeee-ffff-0000-179198600006"
SILK_TRENCH_LOC_ID = "aaaa9999-bbbb-cccc-dddd-179198600006"

CONFIG_LOCAL = "config/supabase.local.json"
CONFIG_SERVICE = "config/supabase.service.json"


# =============================================================================
# STAGE 1 DOCKER TARGET RESOLVER & CONTAINER IDENTITY VERIFICATION
# =============================================================================

def test_docker_endpoint_locality(endpoint: str) -> dict:
    r"""
    Validates Docker daemon endpoint locality matching Stage 1 safety specifications:
      - Rejects unsupported transports (ssh://, ftp://, ftps://, ws://, wss://).
      - Rejects remote named pipes (npipe:////remote-machine/pipe/..., \\remote-host\pipe\...).
      - Accepts verified local named pipes (npipe:////./pipe/..., \\.\pipe\...).
      - Rejects TCP endpoints with userinfo credentials (tcp://user:pass@127.0.0.1:2375).
      - Rejects substring spoofing (tcp://localhost.example.com:2375, tcp://127.0.0.1.example.com:2375).
      - Strictly restricts TCP hosts to ('127.0.0.1', 'localhost', '::1', '[::1]').
      - Accepts verified local unix socket (unix:///var/run/docker.sock).
    """
    if not endpoint or not endpoint.strip():
        return {"is_valid": False, "reason": "Empty Docker endpoint."}
    raw = endpoint.strip()

    # Reject unsupported remote schemes
    lower_raw = raw.lower()
    for scheme in ("ssh://", "ftp://", "ftps://", "ws://", "wss://"):
        if lower_raw.startswith(scheme):
            return {"is_valid": False, "reason": f"Unsupported transport scheme: {raw}"}

    # Named pipes (Windows):
    if lower_raw.startswith("npipe:") or raw.startswith("\\\\"):
        stripped = raw
        if lower_raw.startswith("npipe:"):
            stripped = raw[6:].lstrip("/\\")
        else:
            stripped = raw.lstrip("\\")
        normalized = stripped.replace("/", "\\")
        if normalized.startswith(".\\pipe\\") or normalized == ".\\pipe":
            return {"is_valid": True, "transport": "npipe", "target": raw}
        return {
            "is_valid": False,
            "reason": f"Rejected remote-machine or malformed named pipe: {raw}. Permitted format: local pipe \\\\.\\pipe\\..."
        }

    # Unix sockets (Linux/macOS)
    if lower_raw.startswith("unix:"):
        path = raw[5:]
        if path.startswith("//"):
            path = path[2:]
        if path.startswith("/"):
            return {"is_valid": True, "transport": "unix", "target": raw}
        return {"is_valid": False, "reason": f"Malformed unix socket path: {raw}"}

    # TCP / HTTP / HTTPS
    if lower_raw.startswith(("tcp://", "http://", "https://")):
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
            raise RuntimeError(f"SECURITY HALT: Failed to inspect host for Docker context [{effective_ctx}]: {e}")
        if proc.returncode != 0:
            raise RuntimeError(f"SECURITY HALT: Failed to inspect host for Docker context [{effective_ctx}] (exit code {proc.returncode}): {proc.stderr.strip()}")
        ctx_host = proc.stdout.strip()
        if not ctx_host:
            raise RuntimeError(f"SECURITY HALT: Host inspection for Docker context [{effective_ctx}] returned empty output.")
        chk = test_docker_endpoint_locality(ctx_host)
        if not chk["is_valid"]:
            raise RuntimeError(f"SECURITY HALT: Docker context [{effective_ctx}] is not local: {chk['reason']}")
        return ["--context", effective_ctx]

    if host is not None and host.strip():
        raw_host = host.strip()
        chk = test_docker_endpoint_locality(raw_host)
        if not chk["is_valid"]:
            raise RuntimeError(f"SECURITY HALT: DOCKER_HOST [{raw_host}] is not local: {chk['reason']}")
        return ["-H", raw_host]

    # Resolve active default context
    try:
        ctx_proc = subprocess.run(["docker", "context", "show"], capture_output=True, text=True)
    except Exception as e:
        raise RuntimeError(f"SECURITY HALT: Failed to discover active Docker context with exception: {e}")

    if ctx_proc.returncode != 0:
        raise RuntimeError(f"SECURITY HALT: Failed to discover active Docker context (exit code {ctx_proc.returncode}): {ctx_proc.stderr.strip()}")

    active_ctx = ctx_proc.stdout.strip()
    if not active_ctx:
        raise RuntimeError("SECURITY HALT: Active Docker context discovery returned empty output.")

    try:
        insp_proc = subprocess.run(
            ["docker", "context", "inspect", active_ctx, "--format", "{{.Endpoints.docker.Host}}"],
            capture_output=True, text=True
        )
    except Exception as e:
        raise RuntimeError(f"SECURITY HALT: Failed to inspect host for default Docker context [{active_ctx}]: {e}")

    if insp_proc.returncode != 0:
        raise RuntimeError(f"SECURITY HALT: Failed to inspect host for default Docker context [{active_ctx}] (exit code {insp_proc.returncode}): {insp_proc.stderr.strip()}")

    ctx_host = insp_proc.stdout.strip()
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


def assert_target_container_identity(container_name: str = CONTAINER) -> bool:
    """Verifies container running state and project label identity ('threadstock')."""
    cmd = ["docker"] + get_docker_target_args() + ["inspect", container_name, "--format", "{{.State.Running}}|{{.Config.Image}}|{{json .Config.Labels}}"]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0 or not res.stdout.strip():
        raise RuntimeError(f"SECURITY HALT: Container [{container_name}] inspection failed: {res.stderr.strip()}")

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


class NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    """Rejects HTTP redirects unconditionally to ensure direct endpoint execution."""
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(req.full_url, code, f"Redirect to {newurl} forbidden", headers, fp)


OPENER = urllib.request.build_opener(NoRedirectHandler())


def load_keys():
    with open(CONFIG_LOCAL, "r", encoding="utf-8") as f:
        local_cfg = json.load(f)
    with open(CONFIG_SERVICE, "r", encoding="utf-8") as f:
        srv_cfg = json.load(f)
    return local_cfg["SUPABASE_PUBLISHABLE_KEY"], srv_cfg["SUPABASE_SERVICE_ROLE_KEY"]


PUB_KEY, SRV_KEY = load_keys()


def write_manifest_atomic(manifest_path, manifest_data):
    """Writes manifest JSON file atomically using a temporary file and atomic replace."""
    tmp_path = f"{manifest_path}.tmp"
    with open(tmp_path, "w", encoding="utf-8") as f:
        json.dump(manifest_data, f, indent=2)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp_path, manifest_path)


def psql(sql, timeout=30):
    cmd = [
        "docker"
    ] + get_docker_target_args() + [
        "exec", "-i", CONTAINER,
        "psql", "-U", "postgres", "-d", "postgres",
        "-X", "-t", "-A", "-v", "ON_ERROR_STOP=1", "-c", sql
    ]
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    if res.returncode != 0:
        raise RuntimeError(f"psql failed ({res.returncode}): {res.stderr}\nSQL: {sql}")
    return res.stdout.strip()


def http_req(method, path, headers=None, body=None, endpoint=ENDPOINT, opener=OPENER):
    """
    HTTP client using standard library.
    Always includes publishable API key for PostgREST unless overridden.
    Rejects redirects unconditionally.
    """
    url = f"{endpoint}{path}"
    req_headers = {"apikey": PUB_KEY}
    if headers:
        req_headers.update(headers)
    data = json.dumps(body).encode("utf-8") if body is not None else None
    if data is not None:
        req_headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=req_headers, method=method)
    try:
        with opener.open(req, timeout=15) as resp:
            raw = resp.read().decode("utf-8")
            parsed = json.loads(raw) if raw else None
            return resp.status, parsed, None
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8")
        parsed = None
        try:
            parsed = json.loads(raw)
        except Exception:
            pass
        return e.code, parsed, raw
    except Exception as e:
        return 0, None, str(e)


def assert_auth_denial(status_code: int, parsed_response: dict, raw_response: str, expected_status: int = 403, expected_code: str = "42501"):
    """
    Shared fail-closed authorization assertion.
    Strictly requires exact HTTP status code AND parsed response['code'] equality.
    Replaces loose OR conditions.
    """
    if status_code != expected_status:
        raise AssertionError(f"Expected HTTP status {expected_status}, got {status_code}. Raw: {raw_response}")
    if not isinstance(parsed_response, dict):
        raise AssertionError(f"Expected parsed JSON error object, got: {raw_response}")
    actual_code = parsed_response.get("code")
    if actual_code != expected_code:
        raise AssertionError(f"Expected error code '{expected_code}', got '{actual_code}'. Raw: {raw_response}")


def admin_create_user(email, password, run_id, role_marker):
    """
    Creates user using GoTrue Admin Auth API (/auth/v1/admin/users) with service role key.
    Attaches server-controlled app_metadata provenance.
    """
    headers = {
        "apikey": SRV_KEY,
        "Authorization": f"Bearer {SRV_KEY}",
        "Content-Type": "application/json"
    }
    body = {
        "email": email,
        "password": password,
        "email_confirm": True,
        "app_metadata": {"run_id": run_id, "marker": role_marker, "stage": "stage2_evidence"},
        "user_metadata": {"run_id": run_id, "marker": role_marker}
    }
    code, parsed, err = http_req("POST", "/auth/v1/admin/users", headers, body)
    if code not in (200, 201) or not parsed or "id" not in parsed:
        raise RuntimeError(f"Failed to create user {email}: HTTP {code} - {err}")
    return parsed["id"]


def user_login(email, password):
    """Logs in user via password-grant OAuth2 (/auth/v1/token?grant_type=password)."""
    body = {"email": email, "password": password}
    code, parsed, err = http_req("POST", "/auth/v1/token?grant_type=password", body=body)
    if code != 200 or not parsed or "access_token" not in parsed:
        raise RuntimeError(f"Failed to login user {email}: HTTP {code} - {err}")
    return parsed["access_token"]


# =============================================================================
# EXTRACTED MODULE-LEVEL CONCURRENCY WORKERS (IMPORTABLE & TESTABLE)
# =============================================================================

def worker_concurrent_ship(t_id, conn_name, barrier, headers, endpoint=ENDPOINT, opener=OPENER):
    """Worker for concurrent shipping synchronized by a shared threading.Barrier."""
    try:
        barrier.wait(timeout=10)
    except threading.BrokenBarrierError:
        raise RuntimeError(f"Barrier broken or timed out for {conn_name}")
    t_start = time.perf_counter()
    code, resp, raw = http_req("POST", "/rest/v1/rpc/ship_stock_transfer", headers, {"p_transfer_id": t_id}, endpoint=endpoint, opener=opener)
    t_end = time.perf_counter()
    return {
        "conn": conn_name,
        "transfer_id": t_id,
        "start": t_start,
        "end": t_end,
        "duration_ms": round((t_end - t_start) * 1000, 2),
        "lock_wait": "NOT MEASURED",
        "status_code": code,
        "response": resp,
        "raw": raw
    }


def worker_concurrent_receive(t_id, conn_name, barrier, headers, lines=None, endpoint=ENDPOINT, opener=OPENER):
    """Worker for concurrent receiving synchronized by a shared threading.Barrier."""
    try:
        barrier.wait(timeout=10)
    except threading.BrokenBarrierError:
        raise RuntimeError(f"Barrier broken or timed out for {conn_name}")
    t_start = time.perf_counter()
    body = {"p_transfer_id": t_id}
    if lines is not None:
        body["p_lines"] = lines
    code, resp, raw = http_req("POST", "/rest/v1/rpc/receive_stock_transfer", headers, body, endpoint=endpoint, opener=opener)
    t_end = time.perf_counter()
    return {
        "conn": conn_name,
        "transfer_id": t_id,
        "start": t_start,
        "end": t_end,
        "duration_ms": round((t_end - t_start) * 1000, 2),
        "lock_wait": "NOT MEASURED",
        "status_code": code,
        "response": resp,
        "raw": raw
    }


def worker_concurrent_cancel(t_id, conn_name, barrier, headers, reason="Race cancel", endpoint=ENDPOINT, opener=OPENER):
    """Worker for concurrent cancellation synchronized by a shared threading.Barrier."""
    try:
        barrier.wait(timeout=10)
    except threading.BrokenBarrierError:
        raise RuntimeError(f"Barrier broken or timed out for {conn_name}")
    t_start = time.perf_counter()
    code, resp, raw = http_req("POST", "/rest/v1/rpc/cancel_stock_transfer", headers, {"p_transfer_id": t_id, "p_reason": reason}, endpoint=endpoint, opener=opener)
    t_end = time.perf_counter()
    return {
        "conn": conn_name,
        "transfer_id": t_id,
        "start": t_start,
        "end": t_end,
        "duration_ms": round((t_end - t_start) * 1000, 2),
        "lock_wait": "NOT MEASURED",
        "status_code": code,
        "response": resp,
        "raw": raw
    }


def check_pilot_baseline(phase):
    print(f"[{time.strftime('%X')}] Checking Pilot Baseline ({phase})...")
    tc = int(psql(f"SELECT count(*) FROM public.stock_transfers WHERE business_id = '{PILOT_BIZ_ID}';"))
    ilc = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE business_id = '{PILOT_BIZ_ID}';"))
    poc = int(psql(f"SELECT count(*) FROM public.purchase_orders WHERE business_id = '{PILOT_BIZ_ID}';"))
    sc = int(psql(f"SELECT count(*) FROM public.suppliers WHERE business_id = '{PILOT_BIZ_ID}';"))
    slc = int(psql(f"SELECT count(*) FROM public.sales WHERE business_id = '{PILOT_BIZ_ID}';"))
    cc = int(psql(f"SELECT count(*) FROM public.customers WHERE business_id = '{PILOT_BIZ_ID}';"))
    src = int(psql(f"SELECT count(*) FROM public.sale_returns WHERE business_id = '{PILOT_BIZ_ID}';"))
    st_bal = psql(f"SELECT available_qty || ':' || damaged_qty FROM public.inventory_balances WHERE business_id = '{SILK_TRENCH_BIZ_ID}' AND variant_id = '{SILK_TRENCH_VAR_ID}' AND location_id = '{SILK_TRENCH_LOC_ID}';")

    assert tc == 19, f"transfers mismatch: {tc} != 19"
    assert ilc == 47, f"ledger mismatch: {ilc} != 47"
    assert poc == 22, f"PO mismatch: {poc} != 22"
    assert sc == 1, f"suppliers mismatch: {sc} != 1"
    assert slc == 1, f"sales mismatch: {slc} != 1"
    assert cc == 1, f"customers mismatch: {cc} != 1"
    assert src == 1, f"returns mismatch: {src} != 1"
    assert st_bal == "95:15", f"Silk Trench Coat balance mismatch: {st_bal} != 95:15"
    print(f"[{time.strftime('%X')}] Pilot baseline verified: 19 trf, 47 ledg, 22 po, 1 sup, 1 sale, 1 cust, 1 ret, Silk Trench (95/15).")
    return {
        "transfers": tc, "ledger": ilc, "purchase_orders": poc,
        "suppliers": sc, "sales": slc, "customers": cc, "sale_returns": src, "silk_trench_balance": st_bal
    }


def main():
    run_id = uuid.uuid4().hex[:8]
    manifest_path = f"tool/manifests/stage2_evidence_{run_id}.json"
    os.makedirs("tool/manifests", exist_ok=True)
    print(f"=== ThreadStock 5.0 — Transfers Stage 2 Evidence Verification (Run: {run_id}) ===")

    # Pre-flight container identity verification
    assert_target_container_identity(CONTAINER)

    pre_baseline = check_pilot_baseline("Pre-Execution")

    manifest = {
        "run_id": run_id,
        "created_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "stage": "initialized",
        "baseline_checks": {"pre_execution": pre_baseline},
        "planned_users": {},
        "users": {},
        "businesses": {},
        "locations": {},
        "roles": {},
        "memberships": {},
        "team_members": {},
        "products": {},
        "variants": {},
        "transfers": {},
        "transfer_lines": {},
        "recoveries": {},
        "evidence": {}
    }
    write_manifest_atomic(manifest_path, manifest)

    # Deterministic entity IDs
    b_a = str(uuid.uuid4())
    b_b = str(uuid.uuid4())
    loc_src = str(uuid.uuid4())
    loc_dst = str(uuid.uuid4())
    loc_b = str(uuid.uuid4())
    p_a1 = str(uuid.uuid4())
    p_a2 = str(uuid.uuid4())

    # Deterministic UUID ordering for multi-line rollback (v_a1 < v_a2 strictly enforced)
    u1, u2 = str(uuid.uuid4()), str(uuid.uuid4())
    v_a1, v_a2 = (u1, u2) if u1 < u2 else (u2, u1)

    p_b = str(uuid.uuid4())
    v_b = str(uuid.uuid4())
    role_cashier_id = str(uuid.uuid4())

    manifest["businesses"]["tenant_a"] = b_a
    manifest["businesses"]["tenant_b"] = b_b
    manifest["locations"]["src"] = loc_src
    manifest["locations"]["dst"] = loc_dst
    manifest["locations"]["b_loc"] = loc_b
    manifest["products"]["a1"] = p_a1
    manifest["products"]["a2"] = p_a2
    manifest["products"]["b"] = p_b
    manifest["variants"]["a1"] = v_a1
    manifest["variants"]["a2"] = v_a2
    manifest["variants"]["b"] = v_b
    manifest["roles"]["cashier_view_only"] = role_cashier_id

    pwd_owner_a = f"PwdOwnerA_{run_id}!Aa1"
    pwd_cashier_a = f"PwdCashierA_{run_id}!Aa1"
    pwd_owner_b = f"PwdOwnerB_{run_id}!Aa1"

    email_owner_a = f"trf2_own_a_{run_id}@test.local"
    email_cashier_a = f"trf2_csh_a_{run_id}@test.local"
    email_owner_b = f"trf2_own_b_{run_id}@test.local"

    # Save planned identities BEFORE Auth creation
    manifest["planned_users"] = {
        "owner_a": email_owner_a,
        "cashier_a": email_cashier_a,
        "owner_b": email_owner_b
    }
    manifest["stage"] = "identities_planned"
    write_manifest_atomic(manifest_path, manifest)

    try:
        print(f"[{time.strftime('%X')}] 1. Creating ephemeral personas via Admin Auth API...")
        u_owner_a = admin_create_user(email_owner_a, pwd_owner_a, run_id, "owner_a")
        manifest["users"]["owner_a"] = {"id": u_owner_a, "email": email_owner_a}
        write_manifest_atomic(manifest_path, manifest)

        u_cashier_a = admin_create_user(email_cashier_a, pwd_cashier_a, run_id, "cashier_a")
        manifest["users"]["cashier_a"] = {"id": u_cashier_a, "email": email_cashier_a}
        write_manifest_atomic(manifest_path, manifest)

        u_owner_b = admin_create_user(email_owner_b, pwd_owner_b, run_id, "owner_b")
        manifest["users"]["owner_b"] = {"id": u_owner_b, "email": email_owner_b}
        manifest["stage"] = "personas_created"
        write_manifest_atomic(manifest_path, manifest)

        print(f"[{time.strftime('%X')}] 2. Staging run-owned relational fixtures...")
        setup_sql = f"""
        BEGIN;
        -- Businesses
        INSERT INTO public.businesses (id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range)
        VALUES
            ('{b_a}', '{u_owner_a}', 'Tenant A {run_id}', 'retail', 'US', 'USD', '2-5'),
            ('{b_b}', '{u_owner_b}', 'Tenant B {run_id}', 'retail', 'US', 'USD', '2-5');

        -- Locations
        INSERT INTO public.locations (id, business_id, name, location_type, status)
        VALUES
            ('{loc_src}', '{b_a}', 'Atelier Source {run_id}', 'warehouse', 'active'),
            ('{loc_dst}', '{b_a}', 'Boutique Dest {run_id}', 'retail_store', 'active'),
            ('{loc_b}', '{b_b}', 'Foreign Depot {run_id}', 'warehouse', 'active');

        -- Custom Role for Cashier (transfers.view only)
        INSERT INTO public.roles (id, business_id, name, is_system, location_scope)
        VALUES ('{role_cashier_id}', '{b_a}', 'Cashier View Only', false, 'all');

        -- Assign cashier
        INSERT INTO public.memberships (business_id, user_id, status)
        VALUES ('{b_a}', '{u_cashier_a}', 'active');

        INSERT INTO public.team_members (business_id, user_id, role_id, status)
        VALUES ('{b_a}', '{u_cashier_a}', '{role_cashier_id}', 'active');

        INSERT INTO public.role_permissions (role_id, permission_id)
        SELECT '{role_cashier_id}', p.id FROM public.permissions p
        WHERE p.code = 'transfers.view';

        -- Products & Variants
        INSERT INTO public.products (id, business_id, name, track_stock_levels, status)
        VALUES
            ('{p_a1}', '{b_a}', 'Silk Blouse {run_id}', true, 'active'),
            ('{p_a2}', '{b_a}', 'Cashmere Scarf {run_id}', true, 'active'),
            ('{p_b}', '{b_b}', 'Foreign Coat {run_id}', true, 'active');

        INSERT INTO public.product_variants (id, product_id, sku, retail_price_cents, cost_price_cents, status)
        VALUES
            ('{v_a1}', '{p_a1}', 'SKU-A1-{run_id}', 25000, 10000, 'active'),
            ('{v_a2}', '{p_a2}', 'SKU-A2-{run_id}', 15000, 6000, 'active'),
            ('{v_b}', '{p_b}', 'SKU-B-{run_id}', 45000, 20000, 'active');

        -- Initial Inventory Balances
        -- Variant 1: 100 units at loc_src
        -- Variant 2: 2 units at loc_src
        INSERT INTO public.inventory_balances (business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty)
        VALUES
            ('{b_a}', '{loc_src}', '{v_a1}', 100, 0, 0),
            ('{b_a}', '{loc_src}', '{v_a2}', 2, 0, 0);

        COMMIT;
        """
        psql(setup_sql)

        manifest["stage"] = "fixtures_staged"
        write_manifest_atomic(manifest_path, manifest)

        print(f"[{time.strftime('%X')}] 3. Authenticating personas via HTTP password grant...")
        tok_cashier_a = user_login(email_cashier_a, pwd_cashier_a)
        tok_owner_b = user_login(email_owner_b, pwd_owner_b)
        tok_owner_a = user_login(email_owner_a, pwd_owner_a)

        headers_cashier = {"Authorization": f"Bearer {tok_cashier_a}"}
        headers_foreign = {"Authorization": f"Bearer {tok_owner_b}"}
        headers_owner = {"Authorization": f"Bearer {tok_owner_a}"}

        # =========================================================================
        # ITEM 2: Genuine Authenticated HTTP Mutation Verification
        # =========================================================================
        print(f"[{time.strftime('%X')}] 4. Testing Authenticated HTTP Mutation Authorization & Cross-Tenant Denial...")
        
        create_body = {
            "p_business_id": b_a,
            "p_source_location_id": loc_src,
            "p_destination_location_id": loc_dst,
            "p_status": "draft",
            "p_notes": "Auth HTTP Test Transfer",
            "p_lines": [{"variant_id": v_a1, "product_name": "Silk Blouse", "sku": f"SKU-A1-{run_id}", "quantity": 10}]
        }
        code, res_draft, err = http_req("POST", "/rest/v1/rpc/create_stock_transfer", headers_owner, create_body)
        assert code == 200 and res_draft and "id" in res_draft and res_draft.get("status") == "draft", f"Owner failed to create draft transfer: {code} - {err} ({res_draft})"
        trf_auth_id = res_draft["id"]
        manifest["transfers"]["auth_test_draft"] = trf_auth_id
        write_manifest_atomic(manifest_path, manifest)

        bal_before_a1 = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a1}';"))
        ledger_cnt_before = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE reference_id = '{trf_auth_id}';"))

        # Test 2.1: Unauthorized cancellation by Cashier (only transfers.view)
        code_cancel_csh, parsed_csh, raw_csh = http_req("POST", "/rest/v1/rpc/cancel_stock_transfer", headers_cashier, {"p_transfer_id": trf_auth_id, "p_reason": "Cashier illegal cancel"})
        assert_auth_denial(code_cancel_csh, parsed_csh, raw_csh, 403, "42501")
        print(f"   [PASS] 2.1 Unauthorized cancellation rejected: HTTP {code_cancel_csh} (SQLSTATE 42501 exact match).")

        # Test 2.2: Cross-tenant ship attempt by Foreign Owner
        code_ship_for, parsed_ship_for, raw_ship_for = http_req("POST", "/rest/v1/rpc/ship_stock_transfer", headers_foreign, {"p_transfer_id": trf_auth_id})
        assert_auth_denial(code_ship_for, parsed_ship_for, raw_ship_for, 403, "42501")
        print(f"   [PASS] 2.2 Cross-tenant dispatch rejected: HTTP {code_ship_for} (SQLSTATE 42501 exact match).")

        # Verify state after rejected attempts: 100% UNCHANGED
        st_status = psql(f"SELECT status FROM public.stock_transfers WHERE id = '{trf_auth_id}';")
        bal_after = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a1}';"))
        ledger_cnt_after = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE reference_id = '{trf_auth_id}';"))
        assert st_status == "draft", f"Status altered on rejected attempts: {st_status}"
        assert bal_before_a1 == bal_after == 100, f"Balance altered on rejected attempts: {bal_after}"
        assert ledger_cnt_before == ledger_cnt_after == 0, f"Ledger altered on rejected attempts: {ledger_cnt_after}"
        print(f"   [PASS] Unchanged verification: transfer status remains 'draft', balance = 100, ledger rows = 0.")

        # Legitimate ship
        code_ship, res_ship, err = http_req("POST", "/rest/v1/rpc/ship_stock_transfer", headers_owner, {"p_transfer_id": trf_auth_id})
        assert code_ship == 200 and res_ship and res_ship.get("status") == "in_transit", f"Ship failed: {code_ship} - {err} ({res_ship})"

        # Test 2.3: Cross-tenant receive attempt by Foreign Owner
        code_rcv_for, parsed_rcv_for, raw_rcv_for = http_req("POST", "/rest/v1/rpc/receive_stock_transfer", headers_foreign, {"p_transfer_id": trf_auth_id})
        assert_auth_denial(code_rcv_for, parsed_rcv_for, raw_rcv_for, 403, "42501")
        print(f"   [PASS] 2.3 Cross-tenant receipt rejected: HTTP {code_rcv_for} (SQLSTATE 42501 exact match).")

        # Test 2.4: Cross-tenant cancellation attempt by Foreign Owner
        code_cnl_for, parsed_cnl_for, raw_cnl_for = http_req("POST", "/rest/v1/rpc/cancel_stock_transfer", headers_foreign, {"p_transfer_id": trf_auth_id, "p_reason": "Illegal foreign cancel"})
        assert_auth_denial(code_cnl_for, parsed_cnl_for, raw_cnl_for, 403, "42501")
        print(f"   [PASS] 2.4 Cross-tenant cancellation rejected: HTTP {code_cnl_for} (SQLSTATE 42501 exact match).")

        assert psql(f"SELECT status FROM public.stock_transfers WHERE id = '{trf_auth_id}';") == "in_transit"

        # =========================================================================
        # ITEM 4: Multi-Line Rollback Verification (Deterministic UUID Order)
        # =========================================================================
        print(f"[{time.strftime('%X')}] 5. Testing Multi-Line Transactional Rollback (v_a1 < v_a2 deterministic order)...")
        create_multiline = {
            "p_business_id": b_a,
            "p_source_location_id": loc_src,
            "p_destination_location_id": loc_dst,
            "p_status": "draft",
            "p_notes": "Multiline Rollback Test",
            "p_lines": [
                {"variant_id": v_a1, "product_name": "Silk Blouse", "sku": f"SKU-A1-{run_id}", "quantity": 5},
                {"variant_id": v_a2, "product_name": "Cashmere Scarf", "sku": f"SKU-A2-{run_id}", "quantity": 10}
            ]
        }
        code, res_ml, err = http_req("POST", "/rest/v1/rpc/create_stock_transfer", headers_owner, create_multiline)
        assert code == 200 and res_ml and "id" in res_ml and res_ml.get("status") == "draft", f"Create multiline failed: {code} - {err} ({res_ml})"
        trf_ml_id = res_ml["id"]
        manifest["transfers"]["multiline_test"] = trf_ml_id
        write_manifest_atomic(manifest_path, manifest)

        bal_v1_pre = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a1}';")) # 90
        bal_v2_pre = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a2}';")) # 2

        code_ship_ml, _, raw_ml = http_req("POST", "/rest/v1/rpc/ship_stock_transfer", headers_owner, {"p_transfer_id": trf_ml_id})
        assert code_ship_ml != 200 and "Insufficient stock" in str(raw_ml), f"Expected Insufficient stock failure, got {code_ship_ml}: {raw_ml}"

        bal_v1_post = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a1}';"))
        bal_v2_post = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a2}';"))
        ml_status = psql(f"SELECT status FROM public.stock_transfers WHERE id = '{trf_ml_id}';")
        ml_ledger = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE reference_id = '{trf_ml_id}';"))

        assert bal_v1_pre == bal_v1_post == 90, f"Variant 1 was not rolled back: {bal_v1_post} != 90"
        assert bal_v2_pre == bal_v2_post == 2, f"Variant 2 altered: {bal_v2_post} != 2"
        assert ml_status == "draft", f"Transfer status was not rolled back: {ml_status}"
        assert ml_ledger == 0, f"Ledger entries written on failed ship: {ml_ledger}"
        print(f"   [PASS] Multi-line rollback: Line 1 (valid, {v_a1}) preceded Line 2 (failing, {v_a2}) and was completely rolled back.")

        # =========================================================================
        # ITEM 3: Actual Overlapping Concurrent Transactions
        # =========================================================================
        print(f"[{time.strftime('%X')}] 6. Running Actual Overlapping Concurrent Transactions from Separate Connections...")

        # Concurrency 3.1: Competing transfers for insufficient combined stock (90 available, each asks 60)
        c1_body = {
            "p_business_id": b_a,
            "p_source_location_id": loc_src,
            "p_destination_location_id": loc_dst,
            "p_status": "draft",
            "p_notes": "Concurrent Transfer C1",
            "p_lines": [{"variant_id": v_a1, "product_name": "Silk Blouse", "sku": f"SKU-A1-{run_id}", "quantity": 60}]
        }
        c2_body = {
            "p_business_id": b_a,
            "p_source_location_id": loc_src,
            "p_destination_location_id": loc_dst,
            "p_status": "draft",
            "p_notes": "Concurrent Transfer C2",
            "p_lines": [{"variant_id": v_a1, "product_name": "Silk Blouse", "sku": f"SKU-A1-{run_id}", "quantity": 60}]
        }
        code_c1, res_c1, err_c1 = http_req("POST", "/rest/v1/rpc/create_stock_transfer", headers_owner, c1_body)
        assert code_c1 == 200 and res_c1 and "id" in res_c1 and res_c1.get("status") == "draft", f"Create c1 failed: {code_c1} - {err_c1} ({res_c1})"
        t_c1 = res_c1["id"]
        manifest["transfers"]["concurrent_c1"] = t_c1
        write_manifest_atomic(manifest_path, manifest)

        code_c2, res_c2, err_c2 = http_req("POST", "/rest/v1/rpc/create_stock_transfer", headers_owner, c2_body)
        assert code_c2 == 200 and res_c2 and "id" in res_c2 and res_c2.get("status") == "draft", f"Create c2 failed: {code_c2} - {err_c2} ({res_c2})"
        t_c2 = res_c2["id"]
        manifest["transfers"]["concurrent_c2"] = t_c2
        write_manifest_atomic(manifest_path, manifest)

        barrier_31 = threading.Barrier(2)

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
            f1 = executor.submit(worker_concurrent_ship, t_c1, "Worker-1", barrier_31, headers_owner)
            f2 = executor.submit(worker_concurrent_ship, t_c2, "Worker-2", barrier_31, headers_owner)
            res_worker1 = f1.result()
            res_worker2 = f2.result()

        codes = [res_worker1["status_code"], res_worker2["status_code"]]
        assert 200 in codes, f"At least one ship must succeed, got {codes}"
        assert (codes[0] == 200 and codes[1] != 200) or (codes[1] == 200 and codes[0] != 200), f"Expected exactly one 200 and one failure, got {codes}"
        winner = res_worker1 if res_worker1["status_code"] == 200 else res_worker2
        loser = res_worker2 if res_worker1["status_code"] == 200 else res_worker1
        assert "Insufficient stock" in str(loser["raw"]), f"Expected loser to fail with Insufficient stock: {loser['raw']}"

        bal_after_compete = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a1}';"))
        assert bal_after_compete == 30, f"Expected 90 - 60 = 30, got {bal_after_compete}"
        print(f"   [PASS] 3.1 Overlapping competing transfers: Winner ({winner['conn']}, {winner['duration_ms']}ms, HTTP {winner['status_code']}) succeeded; Loser ({loser['conn']}, {loser['duration_ms']}ms, HTTP {loser['status_code']}) failed with Insufficient stock. Balance strictly conserved at 30.")

        # Concurrency 3.2: Duplicate dispatch of the SAME transfer (Reviewed RPC contract: original + idempotent replay HTTP 200)
        dup_body = {
            "p_business_id": b_a,
            "p_source_location_id": loc_src,
            "p_destination_location_id": loc_dst,
            "p_status": "draft",
            "p_notes": "Duplicate Ship Test",
            "p_lines": [{"variant_id": v_a1, "product_name": "Silk Blouse", "sku": f"SKU-A1-{run_id}", "quantity": 15}]
        }
        code_dup, res_dup, err_dup = http_req("POST", "/rest/v1/rpc/create_stock_transfer", headers_owner, dup_body)
        assert code_dup == 200 and res_dup and "id" in res_dup and res_dup.get("status") == "draft", f"Create dup failed: {code_dup} - {err_dup} ({res_dup})"
        t_dup = res_dup["id"]
        manifest["transfers"]["duplicate_ship"] = t_dup
        write_manifest_atomic(manifest_path, manifest)

        bal_pre_dup = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a1}';")) # 30

        barrier_32 = threading.Barrier(2)

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
            f_dup1 = executor.submit(worker_concurrent_ship, t_dup, "DupShip-Worker-1", barrier_32, headers_owner)
            f_dup2 = executor.submit(worker_concurrent_ship, t_dup, "DupShip-Worker-2", barrier_32, headers_owner)
            r_dup1 = f_dup1.result()
            r_dup2 = f_dup2.result()

        assert r_dup1["status_code"] == 200, f"Duplicate dispatch worker 1 failed with unexpected status {r_dup1['status_code']} (HTTP 400 violates contract): {r_dup1['raw']}"
        assert r_dup2["status_code"] == 200, f"Duplicate dispatch worker 2 failed with unexpected status {r_dup2['status_code']} (HTTP 400 violates contract): {r_dup2['raw']}"
        dup_replays = [r["response"].get("idempotent_replay") is True for r in (r_dup1, r_dup2)]
        assert dup_replays.count(True) == 1, f"Expected exactly one original action and one idempotent replay, got: {r_dup1['response']}, {r_dup2['response']}"

        bal_post_dup = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a1}';"))
        dup_ledger_cnt = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE reference_id = '{t_dup}' AND event_type = 'transfer_out';"))
        assert bal_pre_dup - bal_post_dup == 15, f"Stock deducted multiple times! Pre: {bal_pre_dup}, Post: {bal_post_dup}"
        assert dup_ledger_cnt == 1, f"Duplicate ledger entries written: {dup_ledger_cnt} != 1"
        print(f"   [PASS] 3.2 Duplicate dispatch race: Reviewed RPC contract verified (original HTTP 200 + idempotent replay HTTP 200). Exactly 1 stock deduction (15 units) and exactly 1 ledger row.")

        # Concurrency 3.3: Duplicate receipt of the same in-transit transfer (Reviewed RPC contract: original + idempotent replay HTTP 200)
        barrier_33 = threading.Barrier(2)

        dst_bal_pre_rcv = int(psql(f"SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances WHERE location_id = '{loc_dst}' AND variant_id = '{v_a1}';"))

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
            f_rcv1 = executor.submit(worker_concurrent_receive, t_dup, "DupRcv-Worker-1", barrier_33, headers_owner)
            f_rcv2 = executor.submit(worker_concurrent_receive, t_dup, "DupRcv-Worker-2", barrier_33, headers_owner)
            r_rcv1 = f_rcv1.result()
            r_rcv2 = f_rcv2.result()

        assert r_rcv1["status_code"] == 200, f"Duplicate receipt worker 1 failed with unexpected status {r_rcv1['status_code']} (HTTP 400 violates contract): {r_rcv1['raw']}"
        assert r_rcv2["status_code"] == 200, f"Duplicate receipt worker 2 failed with unexpected status {r_rcv2['status_code']} (HTTP 400 violates contract): {r_rcv2['raw']}"
        rcv_replays = [r["response"].get("idempotent_replay") is True for r in (r_rcv1, r_rcv2)]
        assert rcv_replays.count(True) == 1, f"Expected exactly one original receipt and one idempotent replay, got: {r_rcv1['response']}, {r_rcv2['response']}"

        dst_bal_post_rcv = int(psql(f"SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances WHERE location_id = '{loc_dst}' AND variant_id = '{v_a1}';"))
        rcv_ledger_cnt = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE reference_id = '{t_dup}' AND event_type = 'transfer_in';"))

        assert dst_bal_post_rcv - dst_bal_pre_rcv == 15, f"Duplicate receipt credited stock twice! Pre: {dst_bal_pre_rcv}, Post: {dst_bal_post_rcv}"
        assert rcv_ledger_cnt == 1, f"Duplicate transfer_in ledger entries written: {rcv_ledger_cnt} != 1"
        print(f"   [PASS] 3.3 Duplicate receipt race: Reviewed RPC contract verified (original HTTP 200 + idempotent replay HTTP 200). Exactly 1 stock addition (15 units) and exactly 1 ledger row.")

        # Concurrency 3.4: Race between receipt and cancellation of in-transit transfer (5 units)
        race_body = {
            "p_business_id": b_a,
            "p_source_location_id": loc_src,
            "p_destination_location_id": loc_dst,
            "p_status": "draft",
            "p_notes": "Receipt vs Cancel Race",
            "p_lines": [{"variant_id": v_a1, "product_name": "Silk Blouse", "sku": f"SKU-A1-{run_id}", "quantity": 5}]
        }
        code_race, res_race, err_race = http_req("POST", "/rest/v1/rpc/create_stock_transfer", headers_owner, race_body)
        assert code_race == 200 and res_race and "id" in res_race and res_race.get("status") == "draft", f"Create race failed: {code_race} - {err_race} ({res_race})"
        t_race = res_race["id"]
        manifest["transfers"]["race_rcv_cancel"] = t_race
        write_manifest_atomic(manifest_path, manifest)

        code_ship_race, res_ship_race, err_ship_race = http_req("POST", "/rest/v1/rpc/ship_stock_transfer", headers_owner, {"p_transfer_id": t_race})
        assert code_ship_race == 200 and res_ship_race and res_ship_race.get("status") == "in_transit", f"Dispatch race failed: {code_ship_race} - {err_ship_race} ({res_ship_race})"

        bal_after_race_ship = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a1}';"))
        assert bal_after_race_ship == 10, f"Expected source balance after race ship 15 - 5 = 10, got {bal_after_race_ship}"

        barrier_34 = threading.Barrier(2)

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
            f_r = executor.submit(worker_concurrent_receive, t_race, "RaceRcv-Worker", barrier_34, headers_owner)
            f_c = executor.submit(worker_concurrent_cancel, t_race, "RaceCnl-Worker", barrier_34, headers_owner)
            r_r = f_r.result()
            r_c = f_c.result()

        final_race_status = psql(f"SELECT status FROM public.stock_transfers WHERE id = '{t_race}';")
        assert r_r["status_code"] == 200, f"Receipt should have succeeded with 200, got {r_r['status_code']}: {r_r['raw']}"
        assert r_c["status_code"] != 200 and ("Cannot cancel" in str(r_c["raw"]) or "P0001" in str(r_c["raw"]) or r_c["status_code"] in (400, 403)), (
            f"In-transit cancellation should be rejected, got {r_c['status_code']}: {r_c['raw']}"
        )
        assert final_race_status == "received", f"Unexpected status: {final_race_status}"
        dst_bal_post_race = int(psql(f"SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances WHERE location_id = '{loc_dst}' AND variant_id = '{v_a1}';"))
        assert dst_bal_post_race == 20, f"Expected destination balance after race receipt 15 + 5 = 20, got {dst_bal_post_race}"
        print(f"   [PASS] 3.4 Race resolved: Both responses asserted. Receipt succeeded (HTTP 200), Cancellation rejected with fail-closed in-transit policy (HTTP {r_c['status_code']}). Final status = 'received', destination balance = 20.")

        # =========================================================================
        # ITEM 5: Line Quantity Receipt & Audited Recovery Verification
        # =========================================================================
        print(f"[{time.strftime('%X')}] 7. Testing Line-Level Receipt Quantity Controls & Audited Recovery...")
        qty_body = {
            "p_business_id": b_a,
            "p_source_location_id": loc_src,
            "p_destination_location_id": loc_dst,
            "p_status": "draft",
            "p_notes": "Line Quantity Receipt Test",
            "p_lines": [{"variant_id": v_a1, "product_name": "Silk Blouse", "sku": f"SKU-A1-{run_id}", "quantity": 10}]
        }
        code_qty, res_qty, err_qty = http_req("POST", "/rest/v1/rpc/create_stock_transfer", headers_owner, qty_body)
        assert code_qty == 200 and res_qty and "id" in res_qty and res_qty.get("status") == "draft", f"Create qty transfer failed: {code_qty} - {err_qty} ({res_qty})"
        t_qty = res_qty["id"]
        manifest["transfers"]["line_qty_shortage"] = t_qty
        write_manifest_atomic(manifest_path, manifest)

        code_ship_qty, res_ship_qty, err_ship_qty = http_req("POST", "/rest/v1/rpc/ship_stock_transfer", headers_owner, {"p_transfer_id": t_qty})
        assert code_ship_qty == 200 and res_ship_qty and res_ship_qty.get("status") == "in_transit", f"Dispatch shortage transfer failed: {code_ship_qty} - {err_ship_qty} ({res_ship_qty})"

        bal_after_qty_ship = int(psql(f"SELECT available_qty FROM public.inventory_balances WHERE location_id = '{loc_src}' AND variant_id = '{v_a1}';"))
        assert bal_after_qty_ship == 0, f"Expected final source balance 10 - 10 = 0, got {bal_after_qty_ship}"

        line_id = psql(f"SELECT id FROM public.stock_transfer_lines WHERE transfer_id = '{t_qty}';")
        assert line_id and len(line_id.strip()) > 0, f"Expected valid line_id for transfer {t_qty}, got empty"
        manifest["transfer_lines"]["qty_test_line"] = line_id
        write_manifest_atomic(manifest_path, manifest)

        dst_bal_pre_short = int(psql(f"SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances WHERE location_id = '{loc_dst}' AND variant_id = '{v_a1}';"))
        assert dst_bal_pre_short == 20, f"Expected destination balance prior to shortage receipt = 20, got {dst_bal_pre_short}"

        # Receive 7 units out of 10 (shortage of 3 units > 1 unit)
        rcv_short_body = {
            "p_transfer_id": t_qty,
            "p_lines": [{"line_id": line_id, "received_quantity": 7}]
        }
        code_short, res_short, err_short = http_req("POST", "/rest/v1/rpc/receive_stock_transfer", headers_owner, rcv_short_body)
        assert code_short == 200 and res_short, f"Receipt failed: {code_short} - {err_short} ({res_short})"
        assert res_short.get("status") == "in_transit", f"Expected partial receipt status 'in_transit', got: {res_short.get('status')}"
        assert res_short.get("units_credited") == 7, f"Expected units_credited=7, got: {res_short.get('units_credited')}"
        assert res_short.get("total_shipped") == 10, f"Expected total_shipped=10, got: {res_short.get('total_shipped')}"
        assert res_short.get("total_received") == 7, f"Expected total_received=7, got: {res_short.get('total_received')}"
        assert res_short.get("has_discrepancy") is True, f"Expected has_discrepancy=True, got: {res_short.get('has_discrepancy')}"
        assert res_short.get("idempotent_replay") is False, f"Expected idempotent_replay=False, got: {res_short.get('idempotent_replay')}"

        # Verify persisted header remains in_transit before discrepancy resolution
        st_qty_pre_res = psql(f"SELECT status FROM public.stock_transfers WHERE id = '{t_qty}';")
        assert st_qty_pre_res == "in_transit", f"Persisted status before discrepancy resolution must be 'in_transit', got: {st_qty_pre_res}"

        dst_bal_post_short = int(psql(f"SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances WHERE location_id = '{loc_dst}' AND variant_id = '{v_a1}';"))
        short_ledger_delta = int(psql(f"SELECT quantity_delta FROM public.inventory_ledger WHERE reference_id = '{t_qty}' AND event_type = 'transfer_in';"))
        short_line_rcv = int(psql(f"SELECT received_quantity FROM public.stock_transfer_lines WHERE transfer_id = '{t_qty}';"))

        assert dst_bal_post_short - dst_bal_pre_short == 7, f"Destination credited wrong amount: {dst_bal_post_short - dst_bal_pre_short} != 7"
        assert dst_bal_post_short == 27, f"Expected destination balance post-shortage 20 + 7 = 27, got {dst_bal_post_short}"
        assert short_ledger_delta == 7, f"Ledger recorded wrong delta: {short_ledger_delta} != 7"
        assert short_line_rcv == 7, f"Line received_quantity mismatch: {short_line_rcv} != 7"
        print(f"   [PASS] Line quantity controls: Transferred 10, received 7 -> status 'in_transit', units_credited=7, header in_transit, destination credited +7 (bal=27), ledger delta +7.")

        # Discrepancy resolution aligned with exact 069 signature (p_transfer_id, p_resolution_notes)
        code_disc, res_disc, err_disc = http_req("POST", "/rest/v1/rpc/resolve_transfer_discrepancy", headers_owner, {
            "p_transfer_id": t_qty,
            "p_resolution_notes": "Carrier lost carton of 3 units"
        })
        assert code_disc == 200, f"Discrepancy resolution failed: {code_disc} - {err_disc}"
        assert res_disc.get("status") == "received", f"Expected status 'received', got: {res_disc.get('status')}"
        assert res_disc.get("discrepancy_resolved") is True, f"Expected discrepancy_resolved=True, got: {res_disc}"

        # Audited Stock Recovery (shortage of 3 units > 1 unit)
        req_uuid = str(uuid.uuid4())
        manifest["recoveries"]["req_uuid"] = req_uuid
        write_manifest_atomic(manifest_path, manifest)

        # 1. Null request_id rejection
        code_null_req, _, raw_null_req = http_req("POST", "/rest/v1/rpc/recover_resolved_transfer_stock", headers_owner, {
            "p_transfer_id": t_qty, "p_line_id": line_id, "p_quantity": 3, "p_recovery_notes": "Found missing carton", "p_request_id": None
        })
        assert code_null_req != 200 and ("22023" in str(raw_null_req) or "mandatory" in str(raw_null_req)), f"Expected rejection on null request_id: {raw_null_req}"

        # 2. Valid recovery of 3 units
        dst_bal_pre_rec = int(psql(f"SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances WHERE location_id = '{loc_dst}' AND variant_id = '{v_a1}';"))
        ledger_cnt_pre_rec = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE reference_id = '{t_qty}';"))
        assert dst_bal_pre_rec == 27, f"Expected destination balance prior to recovery = 27, got {dst_bal_pre_rec}"

        code_rec, res_rec, err_rec = http_req("POST", "/rest/v1/rpc/recover_resolved_transfer_stock", headers_owner, {
            "p_transfer_id": t_qty, "p_line_id": line_id, "p_quantity": 3, "p_recovery_notes": "Carrier found missing carton", "p_request_id": req_uuid
        })
        assert code_rec == 200 and res_rec, f"Stock recovery failed: {code_rec} - {err_rec} ({res_rec})"
        # Migration 069 exact return contract: id, line_id, request_id, recovered_quantity, new_total_accounted, all_accounted, idempotent_replay
        assert res_rec.get("id") == t_qty, f"Expected id == {t_qty}, got: {res_rec.get('id')}"
        assert res_rec.get("line_id") == line_id, f"Expected line_id == {line_id}, got: {res_rec.get('line_id')}"
        assert res_rec.get("request_id") == req_uuid, f"Expected request_id == {req_uuid}, got: {res_rec.get('request_id')}"
        assert res_rec.get("recovered_quantity") == 3, f"Expected recovered_quantity == 3, got: {res_rec.get('recovered_quantity')}"
        assert res_rec.get("new_total_accounted") == 10, f"Expected new_total_accounted == 10, got: {res_rec.get('new_total_accounted')}"
        assert res_rec.get("all_accounted") is True, f"Expected all_accounted == True, got: {res_rec.get('all_accounted')}"
        assert res_rec.get("idempotent_replay") is False, f"Expected idempotent_replay == False, got: {res_rec.get('idempotent_replay')}"

        dst_bal_post_rec = int(psql(f"SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances WHERE location_id = '{loc_dst}' AND variant_id = '{v_a1}';"))
        ledger_cnt_post_rec = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE reference_id = '{t_qty}';"))
        assert dst_bal_post_rec - dst_bal_pre_rec == 3, f"Expected +3 recovery credit, got {dst_bal_post_rec - dst_bal_pre_rec}"
        assert dst_bal_post_rec == 30, f"Expected destination balance post-recovery 27 + 3 = 30, got {dst_bal_post_rec}"
        assert ledger_cnt_post_rec - ledger_cnt_pre_rec == 1, f"Expected exactly 1 new ledger row on recovery, got delta {ledger_cnt_post_rec - ledger_cnt_pre_rec}"

        # 3. Idempotent replay with SAME request_id (credits 0, no balance or ledger increase)
        code_rep, res_rep, err_rep = http_req("POST", "/rest/v1/rpc/recover_resolved_transfer_stock", headers_owner, {
            "p_transfer_id": t_qty, "p_line_id": line_id, "p_quantity": 3, "p_recovery_notes": "Carrier found missing carton", "p_request_id": req_uuid
        })
        assert code_rep == 200 and res_rep, f"Idempotent replay failed: {code_rep} - {err_rep} ({res_rep})"
        assert res_rep.get("id") == t_qty, f"Expected id == {t_qty}, got: {res_rep.get('id')}"
        assert res_rep.get("line_id") == line_id, f"Expected line_id == {line_id}, got: {res_rep.get('line_id')}"
        assert res_rep.get("request_id") == req_uuid, f"Expected request_id == {req_uuid}, got: {res_rep.get('request_id')}"
        assert res_rep.get("recovered_quantity") == 0, f"Expected recovered_quantity == 0 on replay, got: {res_rep.get('recovered_quantity')}"
        assert res_rep.get("idempotent_replay") is True, f"Expected idempotent_replay == True, got: {res_rep.get('idempotent_replay')}"

        dst_bal_post_rep = int(psql(f"SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances WHERE location_id = '{loc_dst}' AND variant_id = '{v_a1}';"))
        ledger_cnt_post_rep = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE reference_id = '{t_qty}';"))
        assert dst_bal_post_rep == dst_bal_post_rec == 30, f"Replay altered balance: {dst_bal_post_rep} != 30"
        assert ledger_cnt_post_rep == ledger_cnt_post_rec, f"Replay created unexpected ledger entries: {ledger_cnt_post_rep} != {ledger_cnt_post_rec}"

        # 4. Conflicting replay with SAME request_id but different quantity
        code_conf, _, raw_conf = http_req("POST", "/rest/v1/rpc/recover_resolved_transfer_stock", headers_owner, {
            "p_transfer_id": t_qty, "p_line_id": line_id, "p_quantity": 2, "p_recovery_notes": "Conflicting quantity", "p_request_id": req_uuid
        })
        assert code_conf != 200 and "22023" in str(raw_conf), f"Expected 22023 on conflicting recovery payload: {raw_conf}"
        print(f"   [PASS] Audited Recovery verified: Shortage of 3 units (>1 unit) recovered (new_total_accounted=10, all_accounted=True), replay safety verified (0 delta, no ledger change), conflict rejected (22023), null request_id rejected.")

        # =========================================================================
        # ITEM 6: Retain Run-Owned Fixtures & Stock-Action Evidence for QA Audit
        # =========================================================================
        print(f"[{time.strftime('%X')}] 8. Verifying & Retaining Run-Owned Stock-Action Evidence (RETAINED_FOR_QA)...")
        manifest["stage"] = "retaining_evidence"
        write_manifest_atomic(manifest_path, manifest)

        # Query exact counts for run-owned fixtures and evidence
        r_biz = int(psql(f"SELECT count(*) FROM public.businesses WHERE id IN ('{b_a}', '{b_b}');"))
        r_loc = int(psql(f"SELECT count(*) FROM public.locations WHERE id IN ('{loc_src}', '{loc_dst}', '{loc_b}');"))
        r_prod = int(psql(f"SELECT count(*) FROM public.products WHERE id IN ('{p_a1}', '{p_a2}', '{p_b}');"))
        r_var = int(psql(f"SELECT count(*) FROM public.product_variants WHERE id IN ('{v_a1}', '{v_a2}', '{v_b}');"))
        r_trf = int(psql(f"SELECT count(*) FROM public.stock_transfers WHERE business_id IN ('{b_a}', '{b_b}');"))
        r_bal = int(psql(f"SELECT count(*) FROM public.inventory_balances WHERE business_id IN ('{b_a}', '{b_b}');"))
        r_ledg = int(psql(f"SELECT count(*) FROM public.inventory_ledger WHERE business_id IN ('{b_a}', '{b_b}');"))
        r_users = int(psql(f"SELECT count(*) FROM auth.users WHERE id IN ('{u_owner_a}', '{u_cashier_a}', '{u_owner_b}');"))
        r_prof = int(psql(f"SELECT count(*) FROM public.profiles WHERE id IN ('{u_owner_a}', '{u_cashier_a}', '{u_owner_b}');"))
        r_rec = int(psql(f"SELECT count(*) FROM public.stock_transfer_recoveries WHERE transfer_id = '{t_qty}';"))

        retained_counts = {
            "businesses": r_biz,
            "locations": r_loc,
            "products": r_prod,
            "product_variants": r_var,
            "stock_transfers": r_trf,
            "inventory_balances": r_bal,
            "inventory_ledger": r_ledg,
            "auth_users": r_users,
            "profiles": r_prof,
            "stock_transfer_recoveries": r_rec,
        }

        # Assert fixtures and stock-action evidence are genuinely present and retained
        assert r_biz == 2, f"Expected 2 retained businesses, found {r_biz}"
        assert r_loc == 3, f"Expected 3 retained locations, found {r_loc}"
        assert r_prod == 3, f"Expected 3 retained products, found {r_prod}"
        assert r_var == 3, f"Expected 3 retained variants, found {r_var}"
        assert r_trf >= 5, f"Expected at least 5 retained stock transfers, found {r_trf}"
        assert r_ledg >= 4, f"Expected at least 4 retained ledger records, found {r_ledg}"
        assert r_users == 3, f"Expected 3 retained auth users, found {r_users}"
        assert r_prof == 3, f"Expected 3 retained profiles, found {r_prof}"
        assert r_rec >= 1, f"Expected at least 1 retained recovery record, found {r_rec}"

        # Persist exact IDs, counts, outcomes, and baseline checks into manifest
        manifest["retained_counts"] = retained_counts
        manifest["retained_fixture_ids"] = {
            "businesses": [b_a, b_b],
            "locations": [loc_src, loc_dst, loc_b],
            "products": [p_a1, p_a2, p_b],
            "variants": [v_a1, v_a2, v_b],
            "transfers": [trf_auth_id, trf_ml_id, t_c1, t_c2, t_dup, t_race, t_qty],
            "users": [u_owner_a, u_cashier_a, u_owner_b],
            "roles": [role_cashier_id],
            "recoveries": [req_uuid],
        }
        manifest["outcomes"] = {
            "auth_denial_cashier": "PASS_SQLSTATE_42501",
            "cross_tenant_denial": "PASS_SQLSTATE_42501",
            "multiline_rollback": "PASS_ATOMIC_ROLLBACK",
            "concurrent_competing_ship": "PASS_EXACTLY_ONE_WINNER",
            "concurrent_duplicate_ship": "PASS_EXACTLY_ONE_DISPATCH",
            "concurrent_duplicate_receive": "PASS_EXACTLY_ONE_RECEIPT",
            "race_receive_vs_cancel": "PASS_FAIL_CLOSED_IN_TRANSIT",
            "line_quantity_shortage": "PASS_SHORTAGE_RECORDED",
            "discrepancy_resolution": "PASS_STATUS_RECEIVED",
            "audited_recovery": "PASS_MANDATORY_KEY_IDEMPOTENT_REPLAY"
        }
        manifest["final_disposition"] = "RETAINED_FOR_QA"

        post_baseline = check_pilot_baseline("Post-Execution")
        manifest["baseline_checks"]["post_execution"] = post_baseline
        manifest["stage"] = "completed"
        manifest["status"] = "SUCCESS"
        write_manifest_atomic(manifest_path, manifest)

        print(f"   [PASS] Run-owned stock-action evidence retained for QA audit.")
        print(f"   [PASS] Exact fixture IDs, counts, and outcomes persisted to manifest.")
        print(f"   [PASS] Final disposition: RETAINED_FOR_QA.")

        print(f"\n=== STAGE 2 EVIDENCE VERIFICATION COMPLETED (Run: {run_id}, Disposition: RETAINED_FOR_QA) ===")

    except Exception as e:
        manifest["status"] = "FAILED"
        manifest["failure_error"] = str(e)
        manifest["failure_time"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        write_manifest_atomic(manifest_path, manifest)
        print(f"\n[!] RUN FAILURE: {e}")
        print(f"[!] Preserving all database fixtures and ledger rows without deletion for forensic audit.")
        print(f"[!] Manifest recorded at: {manifest_path}")
        raise


if __name__ == "__main__":
    main()
