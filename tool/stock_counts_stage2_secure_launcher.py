"""
Module 08 Stage 2 - Secure Continuation Launcher (Attempt 4)

PREPARED FOR REVIEW. NOT AUTHORIZED TO RUN UNTIL EXPLICITLY APPROVED.

Guarantees:
  * Credentials are read with hidden console input (getpass) and exist only in
    process memory and the child-process environment. They are never placed on a
    command line, written to disk, logged, or printed.
  * Reuses the existing committed QA fixtures. Fixture setup is NOT run.
  * Verifies harness SHA-256 and fixture preconditions before any authentication.
  * Runs the unchanged Rev 4 harness exactly once with --fail-fast. No retries.
  * Saves raw stdout/stderr bytes and the actual exit code to disk BEFORE any display.
  * Captures protected post-run checks even when the harness fails.
  * Never cleans up, resets credentials, or modifies schema/grants/RLS/RPCs.
  * Explicitly compares pre/post protected JSON and transfer probe outputs.
  * Separates harness_exit_code from overall_exit_code, failing overall if any
    post-run condition, limit, balance, or security check fails.
  * Validates workflow counts as non-negative integers (rejects bool, str, null, negative).
  * Validates balance row structure before access without crashing finalization.
"""
from __future__ import annotations

import datetime as _dt
import getpass
import hashlib
import json
import os
import shutil
import subprocess
import sys
from typing import Any, Callable, Dict, List, Optional

REPO = r"d:\Threadstock5.0"
HARNESS_REL = r"review_packages\stock_counts\stage2\preparation_rev4\stock_counts_stage2_real_actions_test.dart"
HARNESS_SHA256 = "b19263cacbce23bcbc11be2fd52cde136dc36a6c89610f4b21559ad1dd2e3940"
PROBE_SQL = os.path.join(REPO, r"tool\stage6_tier_b_readonly_probes.sql")
CONTAINER = "supabase_db_threadstock"
QA_BIZ = "d0000000-0000-0000-0000-000000000008"
VARIANT_A = "d0000000-0000-0000-0000-000000000101"
VARIANT_B = "d0000000-0000-0000-0000-000000000201"
DEFAULT_EVIDENCE_DIR = os.path.join(REPO, r"execution_evidence\stock_counts\stage2_attempt4")

# Exact env-var names consumed by the reviewed harness, mapped to the exact actor.
CREDENTIAL_VARS = [
    ("TEST_OWNER_PASSWORD", "owner@pilot.local"),
    ("TEST_CASHIER_PASSWORD", "cashier@pilot.local"),
    ("TEST_STAFF_PASSWORD", "trf2_csh_a_7781abac@test.local"),
    ("TEST_RIVAL_PASSWORD", "rival@pilot.local"),
]

WORKFLOW_LIMITS = {"stock_counts": 3, "stock_count_lines": 6, "inventory_ledger": 4}
EXPECTED_FINAL = {VARIANT_A: 30, VARIANT_B: 19}

PROTECTED_SQL = """
SELECT json_build_object(
  'historical_counts', (SELECT json_agg(json_build_object(
      'id', sc.id, 'count_number', sc.count_number, 'status', sc.status,
      'line_count', (SELECT count(*) FROM public.stock_count_lines l WHERE l.count_id = sc.id),
      'ledger_count', (SELECT count(*) FROM public.inventory_ledger il WHERE il.reference_id = sc.id)
    ) ORDER BY sc.count_number)
    FROM public.stock_counts sc WHERE sc.count_number IN ('SC-2026-00052','SC-2026-00053')),
  'pilot_business', json_build_object(
    'locations', (SELECT count(*) FROM public.locations WHERE business_id='11111111-1111-1111-1111-111111111111'),
    'products', (SELECT count(*) FROM public.products WHERE business_id='11111111-1111-1111-1111-111111111111'),
    'balances', (SELECT count(*) FROM public.inventory_balances WHERE business_id='11111111-1111-1111-1111-111111111111'),
    'balances_sum_available', (SELECT sum(available_qty) FROM public.inventory_balances WHERE business_id='11111111-1111-1111-1111-111111111111'),
    'ledger', (SELECT count(*) FROM public.inventory_ledger WHERE business_id='11111111-1111-1111-1111-111111111111'),
    'transfers', (SELECT count(*) FROM public.stock_transfers WHERE business_id='11111111-1111-1111-1111-111111111111'))
)::text;
"""

QA_STATE_SQL = f"""
SELECT json_build_object(
  'stock_counts', (SELECT count(*) FROM public.stock_counts WHERE business_id='{QA_BIZ}'),
  'stock_count_lines', (SELECT count(*) FROM public.stock_count_lines WHERE business_id='{QA_BIZ}'),
  'inventory_ledger', (SELECT count(*) FROM public.inventory_ledger WHERE business_id='{QA_BIZ}'),
  'count_ids', (SELECT coalesce(json_agg(json_build_object('id', id, 'count_number', count_number, 'status', status) ORDER BY created_at), '[]'::json)
                FROM public.stock_counts WHERE business_id='{QA_BIZ}'),
  'ledger_rows', (SELECT coalesce(json_agg(json_build_object('id', id, 'variant_id', variant_id, 'event_type', event_type,
                    'reference_type', reference_type, 'quantity_delta', quantity_delta) ORDER BY created_at), '[]'::json)
                  FROM public.inventory_ledger WHERE business_id='{QA_BIZ}'),
  'balances', (SELECT json_agg(json_build_object('id', id, 'variant_id', variant_id, 'available_qty', available_qty,
                 'committed_qty', committed_qty, 'damaged_qty', damaged_qty, 'version', version) ORDER BY variant_id)
               FROM public.inventory_balances WHERE business_id='{QA_BIZ}')
)::text;
"""


class LauncherAbort(Exception):
    """Raised to stop before the harness runs."""


def _now() -> str:
    return _dt.datetime.now(_dt.timezone.utc).isoformat()


def sha256_file(path: str) -> str:
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


def safe_display(data: bytes) -> str:
    return data.decode("utf-8", errors="replace")


def write_json(path: str, obj: Any) -> None:
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(obj, fh, indent=2)


def psql_json(sql: str, runner: Callable = subprocess.run) -> dict:
    cmd = ["docker", "exec", "-i", "-e", "PGCLIENTENCODING=UTF8", CONTAINER,
           "psql", "-U", "postgres", "-d", "postgres", "-X", "-t", "-A", "-v", "ON_ERROR_STOP=1"]
    proc = runner(cmd, input=sql.encode("utf-8"), capture_output=True, text=False)
    if proc.returncode != 0:
        raise LauncherAbort(f"read-only query failed (exit {proc.returncode}): {safe_display(proc.stderr)[:400]}")
    return json.loads(safe_display(proc.stdout).strip())


def run_probe(runner: Callable = subprocess.run) -> bytes:
    with open(PROBE_SQL, "rb") as fh:
        sql_bytes = fh.read()
    cmd = ["docker", "exec", "-i", "-e", "PGCLIENTENCODING=UTF8", CONTAINER,
           "psql", "-U", "postgres", "-d", "postgres", "-X", "-v", "ON_ERROR_STOP=1"]
    proc = runner(cmd, input=sql_bytes, capture_output=True, text=False)
    if proc.returncode != 0:
        raise LauncherAbort(f"transfers probe failed (exit {proc.returncode})")
    return proc.stdout


def validate_qa_state(state: Any) -> Optional[str]:
    """Validates structure and strict data types of QA state dict.

    Requirements:
      * State must be a dictionary.
      * 'stock_counts', 'stock_count_lines', and 'inventory_ledger' must be non-negative integers.
        Explicitly rejects booleans (since bool is a subclass of int in Python), strings, nulls, and negatives.
      * 'balances' must be a list of dictionaries.
      * Each balance row must contain a valid string 'variant_id' and an integer 'available_qty' (not bool).
    """
    if not isinstance(state, dict):
        return f"state is not a dictionary (got {type(state).__name__})"

    count_fields = ("stock_counts", "stock_count_lines", "inventory_ledger")
    for k in count_fields:
        if k not in state:
            return f"missing required field: {k}"
        val = state[k]
        if isinstance(val, bool) or not isinstance(val, int) or val < 0:
            return f"field '{k}' must be a non-negative integer (got {type(val).__name__}: {val!r})"

    if "balances" not in state:
        return "missing required field: balances"
    if not isinstance(state["balances"], list):
        return f"balances must be a list (got {type(state['balances']).__name__})"

    for idx, row in enumerate(state["balances"]):
        if not isinstance(row, dict):
            return f"balance row at index {idx} is not a dictionary (got {type(row).__name__})"
        if "variant_id" not in row or not isinstance(row["variant_id"], str) or not row["variant_id"].strip():
            return f"balance row at index {idx} missing valid string 'variant_id'"
        if "available_qty" not in row:
            return f"balance row at index {idx} missing 'available_qty'"
        qty = row["available_qty"]
        if isinstance(qty, bool) or not isinstance(qty, int):
            return f"balance row at index {idx} 'available_qty' must be an integer (got {type(qty).__name__}: {qty!r})"

    return None


def check_fixture_preconditions(state: dict) -> List[str]:
    malformed = validate_qa_state(state)
    if malformed:
        return [f"malformed pre-run fixture state: {malformed}"]
    problems = []
    for key in ("stock_counts", "stock_count_lines", "inventory_ledger"):
        if state[key] != 0:
            problems.append(f"{key} expected 0, found {state[key]}")
    bal = {b["variant_id"]: b for b in state["balances"]}
    for vid, qty in ((VARIANT_A, 25), (VARIANT_B, 10)):
        b = bal.get(vid)
        if not b or b.get("available_qty") != qty or b.get("version") != 1 or b.get("committed_qty") != 0 or b.get("damaged_qty") != 0:
            problems.append(f"balance {vid} expected {qty}/0/0 v1, found {b}")
    return problems


def evaluate_workflow(state: dict, harness_exit: Optional[int]) -> dict:
    limits = {k: {"limit": v, "actual": state.get(k), "within": (isinstance(state.get(k), int) and not isinstance(state.get(k), bool) and state.get(k) <= v)}
              for k, v in WORKFLOW_LIMITS.items()}
    bal = {}
    if isinstance(state.get("balances"), list):
        for b in state["balances"]:
            if isinstance(b, dict) and isinstance(b.get("variant_id"), str):
                qty = b.get("available_qty")
                if isinstance(qty, int) and not isinstance(qty, bool):
                    bal[b["variant_id"]] = qty
    final = {vid: {"expected": exp, "actual": bal.get(vid), "match": bal.get(vid) == exp}
             for vid, exp in EXPECTED_FINAL.items()}
    limits_ok = all(v["within"] for v in limits.values())
    final_ok = all(v["match"] for v in final.values())
    return {
        "harness_exit_code": harness_exit,
        "limits": limits,
        "limits_ok": limits_ok,
        "final_balances": final,
        "final_balances_ok": final_ok,
        "final_balances_checked": harness_exit == 0,
    }


def collect_credentials(prompt: Callable[[str], str] = getpass.getpass) -> Dict[str, str]:
    """Hidden input. Values are never echoed, logged, or persisted."""
    creds: Dict[str, str] = {}
    for var, actor in CREDENTIAL_VARS:
        value = prompt(f"Verified credential for {actor} ({var}), input hidden: ")
        if not value:
            raise LauncherAbort(f"empty credential for {actor}; aborting before authentication")
        creds[var] = value
    return creds


def build_child_env(creds: Dict[str, str], base: Optional[Dict[str, str]] = None) -> Dict[str, str]:
    env = dict(os.environ if base is None else base)
    for var, _ in CREDENTIAL_VARS:      # drop any inherited values first
        env.pop(var, None)
    env.update(creds)
    return env


def leak_scan(blobs: List[bytes], creds: Dict[str, str]) -> bool:
    """True if any supplied credential appears verbatim in captured output."""
    for v in creds.values():
        needle = v.encode("utf-8")
        if any(needle in b for b in blobs):
            return True
    return False


def run(evidence_dir: str = DEFAULT_EVIDENCE_DIR,
        runner: Callable = subprocess.run,
        prompt: Callable[[str], str] = getpass.getpass,
        flutter_bin: Optional[str] = None) -> int:
    if os.path.exists(evidence_dir) and os.listdir(evidence_dir):
        raise LauncherAbort(f"evidence dir {evidence_dir} already exists and is not empty; refusing to overwrite")
    os.makedirs(evidence_dir, exist_ok=True)
    meta = {"started_at": _now(), "harness": HARNESS_REL, "stage": "preflight"}
    meta_path = os.path.join(evidence_dir, "launcher_metadata.json")
    write_json(meta_path, meta)

    # 1. Harness integrity
    harness_abs = os.path.join(REPO, HARNESS_REL)
    actual = sha256_file(harness_abs)
    meta["harness_sha256"] = actual
    if actual != HARNESS_SHA256:
        meta["stage"] = "aborted_harness_hash"
        write_json(meta_path, meta)
        raise LauncherAbort("harness hash mismatch")

    # 2. Fixture preconditions + protected baselines (read-only)
    pre_qa = psql_json(QA_STATE_SQL, runner)
    write_json(os.path.join(evidence_dir, "pre_run_qa_state.json"), pre_qa)
    problems = check_fixture_preconditions(pre_qa)
    if problems:
        meta.update(stage="aborted_fixture_preconditions", problems=problems)
        write_json(meta_path, meta)
        raise LauncherAbort("fixture preconditions not met: " + "; ".join(problems))
    
    pre_protected = psql_json(PROTECTED_SQL, runner)
    write_json(os.path.join(evidence_dir, "pre_run_protected.json"), pre_protected)
    
    pre_probe = run_probe(runner)
    with open(os.path.join(evidence_dir, "pre_run_transfers_probe.txt"), "wb") as fh:
        fh.write(pre_probe)

    # 3. Credentials (hidden) -> child env only
    creds = collect_credentials(prompt)
    env = build_child_env(creds)

    flutter = flutter_bin or shutil.which("flutter") or r"C:\flutter\bin\flutter.bat"
    cmd = [flutter, "test", HARNESS_REL, "--fail-fast"]
    meta.update(stage="harness_running", command=cmd, harness_started_at=_now())
    write_json(meta_path, meta)

    harness_exit: Optional[int] = None
    leaked = False
    try:
        proc = runner(cmd, cwd=REPO, env=env, capture_output=True, text=False)
        harness_exit = proc.returncode
        out, err = proc.stdout or b"", proc.stderr or b""
        leaked = leak_scan([out, err], creds)
        # Persist exit code + raw streams BEFORE any display.
        meta.update(stage="harness_finished", harness_finished_at=_now(),
                    harness_exit_code=harness_exit, stdout_bytes=len(out), stderr_bytes=len(err),
                    credential_echo_detected=leaked)
        write_json(meta_path, meta)
        if leaked:
            # Do not persist credential-bearing bytes; record that raw output was withheld.
            for var, v in creds.items():
                out = out.replace(v.encode("utf-8"), b"<REDACTED:" + var.encode() + b">")
                err = err.replace(v.encode("utf-8"), b"<REDACTED:" + var.encode() + b">")
        with open(os.path.join(evidence_dir, "harness_stdout.txt"), "wb") as fh:
            fh.write(out)
        with open(os.path.join(evidence_dir, "harness_stderr.txt"), "wb") as fh:
            fh.write(err)
    finally:
        creds.clear()
        for var, _ in CREDENTIAL_VARS:
            env.pop(var, None)
        
        # 4. Post-run protected checks, even on failure.
        post_qa = None
        post_protected = None
        post_probe = None
        post_run_capture_error = None
        try:
            post_qa = psql_json(QA_STATE_SQL, runner)
            write_json(os.path.join(evidence_dir, "post_run_qa_state.json"), post_qa)
            post_protected = psql_json(PROTECTED_SQL, runner)
            write_json(os.path.join(evidence_dir, "post_run_protected.json"), post_protected)
            post_probe = run_probe(runner)
            with open(os.path.join(evidence_dir, "post_run_transfers_probe.txt"), "wb") as fh:
                fh.write(post_probe)
        except Exception as exc:
            post_run_capture_error = str(exc)[:400]
            meta["post_run_capture_error"] = post_run_capture_error

        # Explicit pre/post protected JSON comparison
        if post_protected is not None and pre_protected is not None:
            protected_identical = (pre_protected == post_protected)
            meta["protected_json_identical"] = protected_identical
            if not protected_identical:
                meta["protected_diff"] = {
                    "pre": pre_protected,
                    "post": post_protected,
                }
        else:
            meta["protected_json_identical"] = False

        # Transfer probe comparison
        if post_probe is not None and pre_probe is not None:
            probe_identical = (hashlib.sha256(pre_probe).digest() == hashlib.sha256(post_probe).digest())
            meta["transfers_probe_byte_identical"] = probe_identical
        else:
            meta["transfers_probe_byte_identical"] = False

        # Evaluate workflow if post_qa is valid
        qa_malformed_err = None
        if post_qa is not None:
            qa_malformed_err = validate_qa_state(post_qa)
            if not qa_malformed_err:
                try:
                    meta["evaluation"] = evaluate_workflow(post_qa, harness_exit)
                except Exception as exc:
                    qa_malformed_err = f"evaluation error: {exc}"
                    meta["qa_state_error"] = qa_malformed_err
            else:
                meta["qa_state_error"] = qa_malformed_err
        else:
            meta["qa_state_error"] = "missing post-run QA state"

        # Determine overall outcome and failure reasons
        failure_reasons = []

        if harness_exit != 0:
            failure_reasons.append(f"harness exited with code {harness_exit}")

        if leaked:
            failure_reasons.append("credential echo detected in harness output")

        if post_run_capture_error is not None:
            failure_reasons.append(f"post-run capture failure: {post_run_capture_error}")

        if not meta.get("protected_json_identical", False):
            failure_reasons.append("protected JSON modified between pre-run and post-run")

        if not meta.get("transfers_probe_byte_identical", False):
            failure_reasons.append("transfers probe output changed between pre-run and post-run")

        if post_qa is None:
            failure_reasons.append("missing post-run QA state")
        elif qa_malformed_err:
            failure_reasons.append(f"malformed post-run QA state: {qa_malformed_err}")
        else:
            ev = meta.get("evaluation") or {}
            if not ev.get("limits_ok"):
                exceeded = [k for k, v in ev.get("limits", {}).items() if not v.get("within")]
                failure_reasons.append(f"exceeded workflow limits: {', '.join(exceeded)}")
            if not ev.get("final_balances_ok"):
                mismatched = [f"{vid} (expected {v['expected']}, actual {v['actual']})"
                              for vid, v in ev.get("final_balances", {}).items() if not v.get("match")]
                failure_reasons.append(f"wrong final balances: {'; '.join(mismatched)}")

        if failure_reasons:
            overall_exit = harness_exit if (harness_exit is not None and harness_exit != 0) else 1
        else:
            overall_exit = 0

        meta["harness_exit_code"] = harness_exit
        meta["overall_exit_code"] = overall_exit
        meta["failure_reasons"] = failure_reasons
        meta["finished_at"] = _now()
        write_json(meta_path, meta)

        # Checksums for every evidence file.
        sums = [f"{sha256_file(os.path.join(evidence_dir, f))}  {f}"
            for f in sorted(os.listdir(evidence_dir)) if f != "SHA256SUMS.txt"]
        with open(os.path.join(evidence_dir, "SHA256SUMS.txt"), "w", encoding="utf-8") as fh:
            fh.write("\n".join(sums) + "\n")

    print(f"Harness exit code: {harness_exit}, Overall exit code: {overall_exit} (recorded in {meta_path})")
    if failure_reasons:
        print(f"Failure reasons: {failure_reasons}", file=sys.stderr)
    return overall_exit


if __name__ == "__main__":
    try:
        sys.exit(run())
    except LauncherAbort as exc:
        print(f"ABORTED: {exc}", file=sys.stderr)
        sys.exit(2)
