"""Offline validation for tool/stock_counts_stage2_secure_launcher.py.
No database, no authentication, no Flutter. All subprocess calls are mocked.

Tests cover:
  1. Success path: distinct pre- and post-run workflow states (25/10 -> 30/19),
     harness exit 0, overall exit 0, empty failure reasons, zero credentials leaked.
  2. Failure: wrong final balances (e.g. unmodified initial balances 25/10).
  3. Failure: exceeded workflow limits (e.g. stock_counts > 3).
  4. Failure: missing required field in post-run state.
  5. Failure: protected JSON changes between pre and post.
  6. Failure: transfer-probe changes between pre and post.
  7. Failure: post-run capture failure.
  8. Failure: credential echo in harness output (redaction & nonzero overall exit).
  9. Failure: harness nonzero exit code preserved separately and propagated.
 10. Safeguard: dirty fixture aborts before credentials.
 11. Safeguard: refuses existing non-empty evidence dir & empty credentials.
 12. Safeguard: child environment drops stale inherited credential vars.
 13. Regression: malformed count rejected when boolean (True).
 14. Regression: malformed count rejected when string ("1").
 15. Regression: malformed count rejected when null (None).
 16. Regression: malformed count rejected when negative (-1).
 17. Regression: malformed balances rejected when not a list.
 18. Regression: malformed balance row rejected when not a dict.
 19. Regression: malformed balance row rejected when missing variant_id.
 20. Regression: malformed balance row rejected when missing available_qty.
 21. Regression: malformed balance row rejected when available_qty is a boolean.
"""
import json, os, sys, tempfile
from subprocess import CompletedProcess

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))
import tool.stock_counts_stage2_secure_launcher as L

FAKE = {v: f"fake-secret-{i}-xyz" for i, (v, _) in enumerate(L.CREDENTIAL_VARS)}

# Pre-run fixture state (initial balances 25/10, zero counts, zero ledger)
CLEAN_QA = {
    "stock_counts": 0,
    "stock_count_lines": 0,
    "inventory_ledger": 0,
    "count_ids": [],
    "ledger_rows": [],
    "balances": [
        {"id": "b1", "variant_id": L.VARIANT_A, "available_qty": 25, "committed_qty": 0, "damaged_qty": 0, "version": 1},
        {"id": "b2", "variant_id": L.VARIANT_B, "available_qty": 10, "committed_qty": 0, "damaged_qty": 0, "version": 1},
    ],
}

# Post-run completed workflow state (final balances 30/19, within limits)
COMPLETED_WORKFLOW_QA = {
    "stock_counts": 1,
    "stock_count_lines": 2,
    "inventory_ledger": 2,
    "count_ids": [{"id": "c1", "count_number": "SC-2026-00001", "status": "completed"}],
    "ledger_rows": [
        {"id": "l1", "variant_id": L.VARIANT_A, "event_type": "stock_count_reconciliation", "reference_type": "stock_counts", "quantity_delta": 5},
        {"id": "l2", "variant_id": L.VARIANT_B, "event_type": "stock_count_reconciliation", "reference_type": "stock_counts", "quantity_delta": 9},
    ],
    "balances": [
        {"id": "b1", "variant_id": L.VARIANT_A, "available_qty": 30, "committed_qty": 0, "damaged_qty": 0, "version": 2},
        {"id": "b2", "variant_id": L.VARIANT_B, "available_qty": 19, "committed_qty": 0, "damaged_qty": 0, "version": 2},
    ],
}

PROTECTED = {"historical_counts": [], "pilot_business": {"ledger": 51}}


def make_runner(
    qa_pre=None,
    qa_post=None,
    harness_rc=0,
    harness_out=b"00:01 +12: All tests passed!\n",
    protected_pre=None,
    protected_post=None,
    probe_pre=b"probe-baseline-v1\n",
    probe_post=b"probe-baseline-v1\n",
    post_error=False,
    calls=None,
):
    qa_pre = qa_pre if qa_pre is not None else CLEAN_QA
    qa_post = qa_post if qa_post is not None else COMPLETED_WORKFLOW_QA
    protected_pre = protected_pre if protected_pre is not None else PROTECTED
    protected_post = protected_post if protected_post is not None else PROTECTED

    calls = calls if calls is not None else []
    qa_calls = {"n": 0}
    protected_calls = {"n": 0}
    probe_calls = {"n": 0}
    harness_called = {"ran": False}

    def runner(cmd, **kw):
        env_copy = dict(kw["env"]) if kw.get("env") is not None else None
        calls.append({"cmd": list(cmd), "env": env_copy, "input": kw.get("input"), "text": kw.get("text")})
        if cmd[0] == "docker":
            if post_error and harness_called["ran"]:
                return CompletedProcess(cmd, 1, b"", b"database connection error in post-run check\n")
            sql = (kw.get("input") or b"").decode("utf-8", "replace")
            if "count_ids" in sql:
                call_idx = qa_calls["n"]
                qa_calls["n"] += 1
                curr_qa = qa_pre if call_idx == 0 else qa_post
                return CompletedProcess(cmd, 0, json.dumps(curr_qa).encode(), b"")
            if "historical_counts" in sql:
                call_idx = protected_calls["n"]
                protected_calls["n"] += 1
                curr_prot = protected_pre if call_idx == 0 else protected_post
                return CompletedProcess(cmd, 0, json.dumps(curr_prot).encode(), b"")
            call_idx = probe_calls["n"]
            probe_calls["n"] += 1
            curr_probe = probe_pre if call_idx == 0 else probe_post
            return CompletedProcess(cmd, 0, curr_probe, b"")
        harness_called["ran"] = True
        return CompletedProcess(cmd, harness_rc, harness_out, b"")
    return runner, calls


def prompt_factory():
    vals = iter(FAKE[v] for v, _ in L.CREDENTIAL_VARS)
    return lambda _msg: next(vals)


def test_success_path_completed_workflow():
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, calls = make_runner()
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc == 0, f"expected overall exit 0, got {rc}"
        harness = [c for c in calls if c["cmd"][0] == "flutter"]
        assert len(harness) == 1, "harness must run exactly once"
        assert harness[0]["cmd"][-1] == "--fail-fast"
        for c in calls:  # no credential on any command line
            assert not any(s in " ".join(c["cmd"]) for s in FAKE.values())
        for v in FAKE:   # credentials delivered via child env only
            assert harness[0]["env"][v] == FAKE[v]
        for c in calls:
            if c["cmd"][0] == "docker":
                assert not c["env"], "DB queries must not receive credentials"
                assert c["text"] is False
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] == 0
        assert meta["failure_reasons"] == []
        assert meta["credential_echo_detected"] is False
        assert meta["protected_json_identical"] is True
        assert meta["transfers_probe_byte_identical"] is True
        assert meta["evaluation"]["limits_ok"] is True
        assert meta["evaluation"]["final_balances_ok"] is True
        assert meta["evaluation"]["final_balances"][L.VARIANT_A]["match"] is True
        assert meta["evaluation"]["final_balances"][L.VARIANT_B]["match"] is True
        for f in os.listdir(ev):  # nothing on disk contains a credential
            blob = open(os.path.join(ev, f), "rb").read()
            assert not any(s.encode() in blob for s in FAKE.values()), f
        assert os.path.exists(os.path.join(ev, "SHA256SUMS.txt"))
    print("PASS: test_success_path_completed_workflow")


def test_failure_wrong_final_balances():
    """Initial balances 25/10 must not qualify as successful final balances (expected 30/19)."""
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=CLEAN_QA)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0, "overall exit must be nonzero when final balances are wrong"
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0, "harness exit code must be preserved separately"
        assert meta["overall_exit_code"] != 0
        assert any("wrong final balances" in r for r in meta["failure_reasons"]), meta["failure_reasons"]
    print("PASS: test_failure_wrong_final_balances")


def test_failure_exceeded_workflow_limits():
    """Stock counts count 4 exceeds limit 3."""
    over_limits = dict(COMPLETED_WORKFLOW_QA, stock_counts=4)
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=over_limits)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0, "overall exit must be nonzero when workflow limits exceeded"
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("exceeded workflow limits" in r for r in meta["failure_reasons"]), meta["failure_reasons"]
    print("PASS: test_failure_exceeded_workflow_limits")


def test_failure_missing_or_malformed_state():
    """Post-run state missing required fields."""
    malformed = {"stock_counts": 1}
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=malformed)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0, "overall exit must be nonzero on malformed QA state"
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("malformed post-run QA state" in r for r in meta["failure_reasons"]), meta["failure_reasons"]
        assert os.path.exists(os.path.join(ev, "SHA256SUMS.txt"))
    print("PASS: test_failure_missing_or_malformed_state")


def test_failure_protected_json_modified():
    """Changes to protected business state must fail overall execution."""
    tampered = {"historical_counts": [], "pilot_business": {"ledger": 52}}
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(protected_post=tampered)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0, "overall exit must be nonzero on protected JSON change"
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert meta["protected_json_identical"] is False
        assert any("protected JSON modified" in r for r in meta["failure_reasons"]), meta["failure_reasons"]
    print("PASS: test_failure_protected_json_modified")


def test_failure_transfers_probe_changed():
    """Transfer probe byte drift must fail overall execution."""
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(probe_post=b"probe-mutated-bytes\n")
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0, "overall exit must be nonzero on transfers probe change"
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert meta["transfers_probe_byte_identical"] is False
        assert any("transfers probe output changed" in r for r in meta["failure_reasons"]), meta["failure_reasons"]
    print("PASS: test_failure_transfers_probe_changed")


def test_failure_post_run_capture_error():
    """Failure during post-run capture must be recorded and fail overall without crashing finalization."""
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(post_error=True)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0, "overall exit must be nonzero on post-run capture error"
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("post-run capture failure" in r for r in meta["failure_reasons"]), meta["failure_reasons"]
        assert os.path.exists(os.path.join(ev, "SHA256SUMS.txt"))
    print("PASS: test_failure_post_run_capture_error")


def test_failure_credential_echo_detected():
    """Verbatim secret in harness stdout must be redacted on disk and fail overall."""
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        echo = ("leaked " + FAKE["TEST_STAFF_PASSWORD"]).encode()
        runner, _ = make_runner(harness_rc=0, harness_out=echo)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0, "overall exit must be nonzero when credentials leak into output"
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert meta["credential_echo_detected"] is True
        assert any("credential echo detected" in r for r in meta["failure_reasons"]), meta["failure_reasons"]
        out = open(os.path.join(ev, "harness_stdout.txt"), "rb").read()
        assert FAKE["TEST_STAFF_PASSWORD"].encode() not in out
        assert b"<REDACTED:TEST_STAFF_PASSWORD>" in out
    print("PASS: test_failure_credential_echo_detected")


def test_failure_harness_failed():
    """Harness failure exit code is preserved and propagates to overall exit."""
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, calls = make_runner(harness_rc=1, harness_out=b"[E] failure\n")
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc == 1
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 1
        assert meta["overall_exit_code"] == 1
        assert any("harness exited with code 1" in r for r in meta["failure_reasons"])
        assert os.path.exists(os.path.join(ev, "post_run_qa_state.json"))
        assert os.path.exists(os.path.join(ev, "post_run_protected.json"))
        assert len([c for c in calls if c["cmd"][0] == "flutter"]) == 1, "no retry"
    print("PASS: test_failure_harness_failed")


def test_dirty_fixtures_abort_before_credentials():
    dirty = dict(CLEAN_QA, stock_counts=1)
    with tempfile.TemporaryDirectory() as d:
        runner, calls = make_runner(qa_pre=dirty)
        asked = []
        try:
            L.run(evidence_dir=os.path.join(d, "a4"), runner=runner, prompt=lambda m: asked.append(m) or "x", flutter_bin="flutter")
            assert False, "expected abort"
        except L.LauncherAbort as e:
            assert "stock_counts expected 0" in str(e)
        assert not asked, "must not prompt for credentials when preconditions fail"
        assert not [c for c in calls if c["cmd"][0] == "flutter"]
    print("PASS: test_dirty_fixtures_abort_before_credentials")


def test_refuses_existing_evidence_dir_and_empty_credential():
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "a4"); os.makedirs(ev); open(os.path.join(ev, "x"), "w").close()
        runner, _ = make_runner()
        try:
            L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter"); assert False
        except L.LauncherAbort as e:
            assert "refusing to overwrite" in str(e)
        runner2, calls2 = make_runner()
        try:
            L.run(evidence_dir=os.path.join(d, "b4"), runner=runner2, prompt=lambda m: "", flutter_bin="flutter"); assert False
        except L.LauncherAbort as e:
            assert "empty credential" in str(e)
        assert not [c for c in calls2 if c["cmd"][0] == "flutter"]
    print("PASS: test_refuses_existing_evidence_dir_and_empty_credential")


def test_child_env_drops_inherited_values():
    env = L.build_child_env({"TEST_STAFF_PASSWORD": "new"}, base={"TEST_OWNER_PASSWORD": "stale", "PATH": "p"})
    assert "TEST_OWNER_PASSWORD" not in env and env["TEST_STAFF_PASSWORD"] == "new" and env["PATH"] == "p"
    print("PASS: test_child_env_drops_inherited_values")


# =========================================================================
# Regression tests for strengthened validate_qa_state and balance rows
# =========================================================================

def test_failure_malformed_count_boolean():
    """Booleans must be explicitly rejected as integer workflow counts."""
    state = dict(COMPLETED_WORKFLOW_QA, stock_counts=True)
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=state)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("stock_counts' must be a non-negative integer" in r for r in meta["failure_reasons"])
        assert os.path.exists(os.path.join(ev, "SHA256SUMS.txt"))
    print("PASS: test_failure_malformed_count_boolean")


def test_failure_malformed_count_string():
    """String representations must be rejected for count fields."""
    state = dict(COMPLETED_WORKFLOW_QA, stock_count_lines="2")
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=state)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("stock_count_lines' must be a non-negative integer" in r for r in meta["failure_reasons"])
    print("PASS: test_failure_malformed_count_string")


def test_failure_malformed_count_null():
    """Null values must be rejected for count fields."""
    state = dict(COMPLETED_WORKFLOW_QA, inventory_ledger=None)
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=state)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("inventory_ledger' must be a non-negative integer" in r for r in meta["failure_reasons"])
    print("PASS: test_failure_malformed_count_null")


def test_failure_malformed_count_negative():
    """Negative values must be rejected for count fields."""
    state = dict(COMPLETED_WORKFLOW_QA, stock_counts=-1)
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=state)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("stock_counts' must be a non-negative integer" in r for r in meta["failure_reasons"])
    print("PASS: test_failure_malformed_count_negative")


def test_failure_malformed_balances_not_a_list():
    """Balances field must be rejected if not a list."""
    state = dict(COMPLETED_WORKFLOW_QA, balances="not-a-list")
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=state)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("balances must be a list" in r for r in meta["failure_reasons"])
    print("PASS: test_failure_malformed_balances_not_a_list")


def test_failure_malformed_balance_row_not_dict():
    """Balance rows must be dictionaries."""
    state = dict(COMPLETED_WORKFLOW_QA, balances=["invalid-row-string"])
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=state)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("balance row at index 0 is not a dictionary" in r for r in meta["failure_reasons"])
    print("PASS: test_failure_malformed_balance_row_not_dict")


def test_failure_malformed_balance_row_missing_variant():
    """Balance rows must have a valid string variant_id."""
    state = dict(COMPLETED_WORKFLOW_QA, balances=[{"available_qty": 30}])
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=state)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("missing valid string 'variant_id'" in r for r in meta["failure_reasons"])
    print("PASS: test_failure_malformed_balance_row_missing_variant")


def test_failure_malformed_balance_row_missing_qty():
    """Balance rows must have available_qty."""
    state = dict(COMPLETED_WORKFLOW_QA, balances=[{"variant_id": L.VARIANT_A}])
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=state)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("missing 'available_qty'" in r for r in meta["failure_reasons"])
    print("PASS: test_failure_malformed_balance_row_missing_qty")


def test_failure_malformed_balance_row_boolean_qty():
    """Booleans must be rejected as balance available_qty."""
    state = dict(COMPLETED_WORKFLOW_QA, balances=[{"variant_id": L.VARIANT_A, "available_qty": True}])
    with tempfile.TemporaryDirectory() as d:
        ev = os.path.join(d, "attempt4")
        runner, _ = make_runner(qa_post=state)
        rc = L.run(evidence_dir=ev, runner=runner, prompt=prompt_factory(), flutter_bin="flutter")
        assert rc != 0
        meta = json.load(open(os.path.join(ev, "launcher_metadata.json")))
        assert meta["harness_exit_code"] == 0
        assert meta["overall_exit_code"] != 0
        assert any("'available_qty' must be an integer (got bool" in r for r in meta["failure_reasons"])
        assert os.path.exists(os.path.join(ev, "SHA256SUMS.txt")), "finalization must not crash"
    print("PASS: test_failure_malformed_balance_row_boolean_qty")


if __name__ == "__main__":
    test_success_path_completed_workflow()
    test_failure_wrong_final_balances()
    test_failure_exceeded_workflow_limits()
    test_failure_missing_or_malformed_state()
    test_failure_protected_json_modified()
    test_failure_transfers_probe_changed()
    test_failure_post_run_capture_error()
    test_failure_credential_echo_detected()
    test_failure_harness_failed()
    test_dirty_fixtures_abort_before_credentials()
    test_refuses_existing_evidence_dir_and_empty_credential()
    test_child_env_drops_inherited_values()

    # Regression checks for validate_qa_state
    test_failure_malformed_count_boolean()
    test_failure_malformed_count_string()
    test_failure_malformed_count_null()
    test_failure_malformed_count_negative()
    test_failure_malformed_balances_not_a_list()
    test_failure_malformed_balance_row_not_dict()
    test_failure_malformed_balance_row_missing_variant()
    test_failure_malformed_balance_row_missing_qty()
    test_failure_malformed_balance_row_boolean_qty()

    print("\nALL 21 OFFLINE LAUNCHER CHECKS PASSED")
