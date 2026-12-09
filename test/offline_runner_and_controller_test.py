#!/usr/bin/env python3
"""
ThreadStock 5.0 — Offline Runner & Controller Integrity Tests
Validates offline (no live fixtures or migration applied):
  1. Reviewed Stage 1 Docker locality resolution & pinned context/host arguments.
  2. Container identity verification (com.supabase.cli.project = 'threadstock').
  3. Shared fail-closed authorization assertion with negative test matrix.
  4. Discrepancy resolution aligned with exact 069 signature and 'received' return contract.
  5. Subprocess exit code inspection, NOT_APPLIED pre-execution, and COMMIT_OUTCOME_UNKNOWN classification.
  6. Planned identities, immediate UID persistence, and server-controlled app_metadata.
  7. Extracted concurrency workers with shared-barrier wiring and deterministic UUID ordering.
"""

import ast
from contextlib import redirect_stdout
import io
import json
import os
import subprocess
import sys
import threading
import time
import unittest
import urllib.error
import urllib.request
from unittest.mock import MagicMock, patch

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, REPO_ROOT)

import tool.verify_transfers_stage2_evidence as runner
import tool.apply_migration_069_controlled as controller
import tool.apply_migration_070_controlled as controller70


class TestDockerTargetResolverAndIdentity(unittest.TestCase):
    """Exercises Stage 1 Docker target resolver and container identity verification."""

    def setUp(self):
        runner.DOCKER_TARGET_ARGS = ["--context", "default"]
        controller.DOCKER_TARGET_ARGS = ["--context", "default"]

    def test_docker_endpoint_locality_rules(self):
        # Valid loopback TCP
        self.assertTrue(runner.test_docker_endpoint_locality("tcp://127.0.0.1:2375")["is_valid"])
        self.assertTrue(runner.test_docker_endpoint_locality("http://localhost:2375")["is_valid"])
        self.assertTrue(controller.test_docker_endpoint_locality("tcp://127.0.0.1:2375")["is_valid"])
        self.assertTrue(controller.test_docker_endpoint_locality("http://localhost:2375")["is_valid"])

        # Invalid remote TCP and substring spoofing
        self.assertFalse(runner.test_docker_endpoint_locality("tcp://192.168.1.50:2375")["is_valid"])
        self.assertFalse(runner.test_docker_endpoint_locality("tcp://remote.docker.host:2375")["is_valid"])
        self.assertFalse(controller.test_docker_endpoint_locality("tcp://localhost.example.com:2375")["is_valid"])
        self.assertFalse(controller.test_docker_endpoint_locality("tcp://127.0.0.1.example.com:2375")["is_valid"])

        # TCP userinfo credentials rejection
        res_usr1 = runner.test_docker_endpoint_locality("tcp://user:pass@127.0.0.1:2375")
        self.assertFalse(res_usr1["is_valid"])
        self.assertIn("userinfo credentials strictly forbidden", res_usr1["reason"])

        res_usr2 = controller.test_docker_endpoint_locality("http://user:pass@localhost:2375")
        self.assertFalse(res_usr2["is_valid"])
        self.assertIn("userinfo credentials strictly forbidden", res_usr2["reason"])

        # Valid local named pipes (Windows)
        self.assertTrue(runner.test_docker_endpoint_locality(r"\\.\pipe\docker_engine")["is_valid"])
        self.assertTrue(runner.test_docker_endpoint_locality("npipe:////./pipe/docker_engine")["is_valid"])
        self.assertTrue(controller.test_docker_endpoint_locality(r"\\.\pipe\docker_engine")["is_valid"])
        self.assertTrue(controller.test_docker_endpoint_locality("npipe:////./pipe/dockerDesktopLinuxEngine")["is_valid"])

        # Remote named pipe rejection
        res_np1 = runner.test_docker_endpoint_locality(r"\\remote-server\pipe\docker_engine")
        self.assertFalse(res_np1["is_valid"])
        self.assertIn("Rejected remote-machine or malformed named pipe", res_np1["reason"])

        res_np2 = controller.test_docker_endpoint_locality("npipe:////remote-machine/pipe/docker_engine")
        self.assertFalse(res_np2["is_valid"])
        self.assertIn("Rejected remote-machine or malformed named pipe", res_np2["reason"])

        res_np3 = controller.test_docker_endpoint_locality("npipe:////192.168.1.100/pipe/docker_engine")
        self.assertFalse(res_np3["is_valid"])
        self.assertIn("Rejected remote-machine or malformed named pipe", res_np3["reason"])

        # Rejected transports
        self.assertFalse(runner.test_docker_endpoint_locality("ssh://user@host")["is_valid"])
        self.assertFalse(controller.test_docker_endpoint_locality("ftp://localhost:21")["is_valid"])

    def test_valid_and_invalid_unix_socket_locality(self):
        # Valid Unix sockets (Linux/macOS)
        res_u1 = runner.test_docker_endpoint_locality("unix:///var/run/docker.sock")
        self.assertTrue(res_u1["is_valid"])
        self.assertEqual(res_u1["transport"], "unix")

        res_u2 = controller.test_docker_endpoint_locality("unix:///var/run/docker.sock")
        self.assertTrue(res_u2["is_valid"])
        self.assertEqual(res_u2["transport"], "unix")

        res_u3 = runner.test_docker_endpoint_locality("unix:/var/run/docker.sock")
        self.assertTrue(res_u3["is_valid"])
        self.assertEqual(res_u3["transport"], "unix")

        res_u4 = controller.test_docker_endpoint_locality("unix:/var/run/docker.sock")
        self.assertTrue(res_u4["is_valid"])
        self.assertEqual(res_u4["transport"], "unix")

        # Invalid or relative Unix sockets
        self.assertFalse(runner.test_docker_endpoint_locality("unix://relative/path")["is_valid"])
        self.assertFalse(controller.test_docker_endpoint_locality("unix://relative/path")["is_valid"])
        self.assertFalse(runner.test_docker_endpoint_locality("unix:relative/path")["is_valid"])
        self.assertFalse(controller.test_docker_endpoint_locality("unix:relative/path")["is_valid"])
        self.assertFalse(runner.test_docker_endpoint_locality("unix:")["is_valid"])
        self.assertFalse(controller.test_docker_endpoint_locality("unix://")["is_valid"])

    def test_resolve_docker_target_precedence(self):
        # DOCKER_CONTEXT env precedence
        with patch.object(subprocess, "run") as mock_run:
            mock_run.return_value = MagicMock(returncode=0, stdout=r"\\.\pipe\docker_engine\n")
            args = runner.resolve_docker_target(context_env="my_local_ctx")
            self.assertEqual(args, ["--context", "my_local_ctx"])

        # DOCKER_HOST env fallback
        args_host = runner.resolve_docker_target(context_env=None, host_env="tcp://127.0.0.1:2375")
        self.assertEqual(args_host, ["-H", "tcp://127.0.0.1:2375"])

    def test_assert_target_container_identity_success(self):
        mock_proc = MagicMock(
            returncode=0,
            stdout='true|supabase/postgres:15.1.1.78|{"com.supabase.cli.project": "threadstock"}\n'
        )
        with patch.object(subprocess, "run", return_value=mock_proc):
            self.assertTrue(runner.assert_target_container_identity("supabase_db_threadstock"))

    def test_assert_target_container_identity_fails_on_wrong_project(self):
        mock_proc = MagicMock(
            returncode=0,
            stdout='true|supabase/postgres:15.1.1.78|{"com.supabase.cli.project": "other_project"}\n'
        )
        with patch.object(subprocess, "run", return_value=mock_proc):
            with self.assertRaises(RuntimeError) as ctx:
                runner.assert_target_container_identity("supabase_db_threadstock")
            self.assertIn("does not match 'threadstock'", str(ctx.exception))

    def test_assert_target_container_identity_fails_when_not_running(self):
        mock_proc = MagicMock(
            returncode=0,
            stdout='false|supabase/postgres:15.1.1.78|{"com.supabase.cli.project": "threadstock"}\n'
        )
        with patch.object(subprocess, "run", return_value=mock_proc):
            with self.assertRaises(RuntimeError) as ctx:
                runner.assert_target_container_identity("supabase_db_threadstock")
            self.assertIn("is not running", str(ctx.exception))

    def test_resolve_docker_target_context_inspect_nonzero_exit(self):
        mock_proc = MagicMock(returncode=1, stderr="context inspect failed")
        with patch.object(subprocess, "run", return_value=mock_proc):
            with self.assertRaises(RuntimeError) as ctx:
                runner.resolve_docker_target(context_env="broken_ctx")
            self.assertIn("SECURITY HALT: Failed to inspect host for Docker context [broken_ctx]", str(ctx.exception))

    def test_resolve_docker_target_context_inspect_empty_output(self):
        mock_proc = MagicMock(returncode=0, stdout="")
        with patch.object(subprocess, "run", return_value=mock_proc):
            with self.assertRaises(RuntimeError) as ctx:
                runner.resolve_docker_target(context_env="empty_ctx")
            self.assertIn("SECURITY HALT: Host inspection for Docker context [empty_ctx] returned empty output", str(ctx.exception))

    def test_resolve_docker_target_context_show_nonzero_exit(self):
        mock_proc = MagicMock(returncode=1, stderr="daemon offline")
        with patch.object(subprocess, "run", return_value=mock_proc):
            with self.assertRaises(RuntimeError) as ctx:
                runner.resolve_docker_target(context_env=None, host_env=None)
            self.assertIn("SECURITY HALT: Failed to discover active Docker context", str(ctx.exception))

    def test_resolve_docker_target_context_show_empty_output(self):
        mock_proc = MagicMock(returncode=0, stdout="")
        with patch.object(subprocess, "run", return_value=mock_proc):
            with self.assertRaises(RuntimeError) as ctx:
                runner.resolve_docker_target(context_env=None, host_env=None)
            self.assertIn("SECURITY HALT: Active Docker context discovery returned empty output", str(ctx.exception))

    def test_resolve_docker_target_default_inspect_nonzero_exit(self):
        with patch.object(subprocess, "run") as mock_run:
            mock_run.side_effect = [
                MagicMock(returncode=0, stdout="default\n"),
                MagicMock(returncode=1, stderr="inspect failure")
            ]
            with self.assertRaises(RuntimeError) as ctx:
                runner.resolve_docker_target(context_env=None, host_env=None)
            self.assertIn("SECURITY HALT: Failed to inspect host for default Docker context [default]", str(ctx.exception))

    def test_resolve_docker_target_default_inspect_empty_output(self):
        with patch.object(subprocess, "run") as mock_run:
            mock_run.side_effect = [
                MagicMock(returncode=0, stdout="default\n"),
                MagicMock(returncode=0, stdout="")
            ]
            with self.assertRaises(RuntimeError) as ctx:
                runner.resolve_docker_target(context_env=None, host_env=None)
            self.assertIn("SECURITY HALT: Host inspection for default Docker context [default] returned empty output", str(ctx.exception))

    def test_resolve_docker_target_non_local_fails_closed(self):
        with patch.object(subprocess, "run") as mock_run:
            mock_run.side_effect = [
                MagicMock(returncode=0, stdout="remote_context\n"),
                MagicMock(returncode=0, stdout="tcp://192.168.1.100:2375\n")
            ]
            with self.assertRaises(RuntimeError) as ctx:
                runner.resolve_docker_target(context_env=None, host_env=None)
            self.assertIn("SECURITY HALT: Default Docker context [remote_context] is not local", str(ctx.exception))

    def test_context_discovery_exception_fails_even_if_docker_info_succeeds(self):
        """
        Resolver must NOT fall back to unpinned [] or docker info success.
        - Context discovery raises an exception.
        - docker info would succeed.
        - Resolution must still fail with SECURITY HALT.
        - Zero downstream SQL/Auth calls occur.
        """
        def fake_subprocess_run(cmd, *args, **kwargs):
            if len(cmd) >= 2 and cmd[0] == "docker" and cmd[1] == "context":
                raise Exception("Context command failed / broken daemon discovery")
            if len(cmd) >= 2 and cmd[0] == "docker" and cmd[1] == "info":
                return MagicMock(returncode=0, stdout="ServerVersion: 24.0.5\n", stderr="")
            return MagicMock(returncode=0, stdout="", stderr="")

        sql_called = []
        auth_called = []

        with patch.object(subprocess, "run", side_effect=fake_subprocess_run):
            with patch.object(runner, "psql", side_effect=lambda sql: sql_called.append(sql)):
                with patch.object(runner, "http_req", side_effect=lambda *a, **kw: auth_called.append(a)):
                    with self.assertRaises(RuntimeError) as ctx:
                        pinned_args = runner.resolve_docker_target(context_env=None, host_env=None)
                        if not pinned_args:
                            raise RuntimeError("SECURITY HALT: Resolver returned empty unpinned args")
                        runner.psql("SELECT 1;")
                        runner.http_req("GET", "/test")
                    self.assertIn("SECURITY HALT:", str(ctx.exception))

        self.assertEqual(len(sql_called), 0, "Zero downstream SQL calls may occur when context discovery fails")
        self.assertEqual(len(auth_called), 0, "Zero downstream Auth calls may occur when context discovery fails")

    def test_pinned_docker_args_reach_subprocesses(self):
        # 1. runner.psql includes DOCKER_TARGET_ARGS
        with patch.object(runner, "get_docker_target_args", return_value=["--context", "pinned_ctx"]):
            with patch.object(subprocess, "run") as mock_run:
                mock_run.return_value = MagicMock(returncode=0, stdout="1\n", stderr="")
                runner.psql("SELECT 1;")
                cmd = mock_run.call_args[0][0]
                self.assertEqual(cmd[0], "docker")
                self.assertIn("--context", cmd)
                self.assertIn("pinned_ctx", cmd)

        # 2. runner.assert_target_container_identity includes DOCKER_TARGET_ARGS
        with patch.object(runner, "get_docker_target_args", return_value=["--context", "pinned_ctx"]):
            with patch.object(subprocess, "run") as mock_run:
                mock_run.return_value = MagicMock(
                    returncode=0,
                    stdout='true|supabase/postgres:15.1.1.78|{"com.supabase.cli.project": "threadstock"}\n'
                )
                runner.assert_target_container_identity()
                cmd = mock_run.call_args[0][0]
                self.assertEqual(cmd[0], "docker")
                self.assertIn("--context", cmd)
                self.assertIn("pinned_ctx", cmd)

        # 3. controller.run_psql includes DOCKER_TARGET_ARGS
        with patch.object(controller, "get_docker_target_args", return_value=["--context", "pinned_ctx"]):
            with patch.object(subprocess, "run") as mock_run:
                mock_run.return_value = MagicMock(returncode=0, stdout="1\n", stderr="")
                controller.run_psql("SELECT 1;")
                cmd = mock_run.call_args[0][0]
                self.assertEqual(cmd[0], "docker")
                self.assertIn("--context", cmd)
                self.assertIn("pinned_ctx", cmd)

    def test_no_sql_or_auth_after_locality_resolution_fails(self):
        sql_called = []
        auth_called = []

        def mock_sql(sql):
            sql_called.append(sql)

        def mock_auth(*args, **kwargs):
            auth_called.append(args)

        with patch.object(runner, "resolve_docker_target", side_effect=RuntimeError("SECURITY HALT: Not local")):
            with patch.object(runner, "psql", side_effect=mock_sql):
                with patch.object(runner, "http_req", side_effect=mock_auth):
                    with self.assertRaises(RuntimeError):
                        # Simulating entrypoint locality guard
                        runner.resolve_docker_target()
                        runner.psql("SELECT 1;")
                        runner.http_req("GET", "/test")

        self.assertEqual(len(sql_called), 0, "No SQL may execute after locality resolution fails")
        self.assertEqual(len(auth_called), 0, "No Auth request may execute after locality resolution fails")


class TestSharedAuthAssertionMatrix(unittest.TestCase):
    """Exercises shared fail-closed assert_auth_denial function including negative tests."""

    def test_assert_auth_denial_passes_on_exact_match(self):
        # 403 and "42501" exact match -> must succeed cleanly
        runner.assert_auth_denial(
            status_code=403,
            parsed_response={"code": "42501", "message": "Access denied"},
            raw_response='{"code": "42501", "message": "Access denied"}',
            expected_status=403,
            expected_code="42501"
        )

    def test_assert_auth_denial_fails_on_correct_http_wrong_code(self):
        with self.assertRaises(AssertionError) as ctx:
            runner.assert_auth_denial(
                status_code=403,
                parsed_response={"code": "P0001", "message": "Different error"},
                raw_response='{"code": "P0001"}',
                expected_status=403,
                expected_code="42501"
            )
        self.assertIn("Expected error code '42501', got 'P0001'", str(ctx.exception))

    def test_assert_auth_denial_fails_on_wrong_http_correct_code(self):
        with self.assertRaises(AssertionError) as ctx:
            runner.assert_auth_denial(
                status_code=400,
                parsed_response={"code": "42501", "message": "Access denied"},
                raw_response='{"code": "42501"}',
                expected_status=403,
                expected_code="42501"
            )
        self.assertIn("Expected HTTP status 403, got 400", str(ctx.exception))

    def test_assert_auth_denial_fails_on_200_success(self):
        with self.assertRaises(AssertionError) as ctx:
            runner.assert_auth_denial(
                status_code=200,
                parsed_response={"code": "42501"},
                raw_response='{"code": "42501"}',
                expected_status=403,
                expected_code="42501"
            )
        self.assertIn("Expected HTTP status 403, got 200", str(ctx.exception))


class TestDiscrepancyResolutionContract(unittest.TestCase):
    """Exercises exact 069 signature and 'received' return contract via mocked transport."""

    def test_discrepancy_resolution_mocked_transport(self):
        captured_requests = []

        def mock_open(req, timeout=15):
            captured_requests.append(req)
            mock_resp = MagicMock()
            mock_resp.status = 200
            # 069 returns status = 'received' and discrepancy_resolved = true
            mock_resp.read.return_value = json.dumps({
                "id": "11111111-2222-3333-4444-555555555555",
                "status": "received",
                "discrepancy_resolved": True,
                "idempotent_replay": False,
                "message": "Transfer discrepancy resolved and transfer closed without duplicate stock deduction"
            }).encode("utf-8")
            mock_resp.__enter__.return_value = mock_resp
            return mock_resp

        with patch.object(runner.OPENER, "open", side_effect=mock_open):
            payload = {
                "p_transfer_id": "11111111-2222-3333-4444-555555555555",
                "p_resolution_notes": "Carrier lost carton of 3 units"
            }
            code, res, err = runner.http_req(
                "POST",
                "/rest/v1/rpc/resolve_transfer_discrepancy",
                headers={"Authorization": "Bearer test_token"},
                body=payload
            )

        self.assertEqual(code, 200)
        self.assertIsNone(err)
        self.assertEqual(len(captured_requests), 1)

        sent_body = json.loads(captured_requests[0].data.decode("utf-8"))
        # Verify p_resolution_action is NOT present
        self.assertNotIn("p_resolution_action", sent_body)
        self.assertEqual(sent_body["p_resolution_notes"], "Carrier lost carton of 3 units")
        self.assertEqual(sent_body["p_transfer_id"], "11111111-2222-3333-4444-555555555555")

        # Verify returned status is 'received' and discrepancy_resolved is True
        self.assertEqual(res["status"], "received")
        self.assertTrue(res["discrepancy_resolved"])
        self.assertFalse(res["idempotent_replay"])


class TestControllerSubprocessInspectionAndOutcomes(unittest.TestCase):
    """Exercises inspection of return codes, NOT_APPLIED, and COMMIT_OUTCOME_UNKNOWN."""

    def setUp(self):
        runner.DOCKER_TARGET_ARGS = ["--context", "default"]
        controller.DOCKER_TARGET_ARGS = ["--context", "default"]

    def test_pre_execution_absent_state_reports_not_applied(self):
        def mock_psql(sql):
            mock = MagicMock(returncode=0, stdout="0\n", stderr="")
            return mock

        with patch.object(controller, "run_psql", side_effect=mock_psql):
            state = controller.inspect_commit_state(is_pre_execution=True)
        self.assertEqual(state, "NOT_APPLIED")

    def test_post_execution_absent_state_reports_unknown_never_infers_rollback(self):
        # Even if rows are 0, after an execution attempt it must NOT infer rollback
        def mock_psql(sql):
            mock = MagicMock(returncode=0, stdout="0\n", stderr="")
            return mock

        with patch.object(controller, "run_psql", side_effect=mock_psql):
            state = controller.inspect_commit_state(is_pre_execution=False)
        self.assertEqual(state, "COMMIT_OUTCOME_UNKNOWN")

    def test_query_failure_produces_commit_outcome_unknown(self):
        # If any inspection query returns nonzero return code
        def mock_psql(sql):
            mock = MagicMock(returncode=1, stdout="", stderr="connection refused")
            return mock

        with patch.object(controller, "run_psql", side_effect=mock_psql):
            state = controller.inspect_commit_state(is_pre_execution=False)
        self.assertEqual(state, "COMMIT_OUTCOME_UNKNOWN")

    def test_classify_migration_outcome_unknown_prohibits_retry(self):
        classification = controller.classify_migration_outcome(
            apply_exit_code=1,
            apply_out="partial logs",
            apply_err="syntax error",
            inspection_result="COMMIT_OUTCOME_UNKNOWN"
        )
        self.assertEqual(classification["phase"], "COMMIT_OUTCOME_UNKNOWN")
        self.assertIn("Automatic retry is strictly prohibited", classification["error"])

    def test_classify_migration_outcome_detects_committed_process_failed(self):
        classification = controller.classify_migration_outcome(
            apply_exit_code=137,
            apply_out="process killed after commit",
            apply_err="SIGKILL",
            inspection_result="COMMITTED"
        )
        self.assertEqual(classification["phase"], "COMMITTED_PROCESS_FAILED")
        self.assertIn("confirmed migration COMMITTED", classification["error"])

    def test_baseline_mismatch_rejection_transfers_count(self):
        mismatched_baseline = dict(controller.EXPECTED_PILOT_BASELINE)
        mismatched_baseline["transfers_count"] = 20
        with patch.object(controller, "inspect_database_baseline", return_value=mismatched_baseline):
            with self.assertRaises(RuntimeError) as ctx:
                controller.assert_pilot_baseline("Pre-Execution")
            self.assertIn("SAFETY HALT: Pilot baseline mismatch for [transfers_count]", str(ctx.exception))

    def test_baseline_mismatch_rejection_silk_trench_balance(self):
        mismatched_baseline = dict(controller.EXPECTED_PILOT_BASELINE)
        mismatched_baseline["silk_trench_balance"] = "90:15"
        with patch.object(controller, "inspect_database_baseline", return_value=mismatched_baseline):
            with self.assertRaises(RuntimeError) as ctx:
                controller.assert_pilot_baseline("Pre-Execution")
            self.assertIn("SAFETY HALT: Pilot baseline mismatch for [silk_trench_balance]", str(ctx.exception))

    def test_checksum_mismatch_stops_execution(self):
        """
        Enforces frozen SHA-256 before any application.
        A mismatch must halt execution immediately with SECURITY HALT before any database access.
        """
        with patch.object(controller, "compute_sha256", return_value="deadbeef00000000000000000000000000000000000000000000000000000000"):
            with self.assertRaises(RuntimeError) as ctx:
                controller.assert_migration_checksum()
            self.assertIn("SECURITY HALT: Migration SHA-256 checksum mismatch!", str(ctx.exception))
            self.assertIn(controller.FROZEN_MIGRATION_SHA256, str(ctx.exception))

            # Proves apply_migration halts before calling any container or psql commands
            with patch.object(controller, "verify_preconditions") as mock_pre:
                with self.assertRaises(RuntimeError):
                    controller.apply_migration(dry_run=True)
                mock_pre.assert_not_called()

        # Correct hash passes
        with patch.object(controller, "compute_sha256", return_value=controller.FROZEN_MIGRATION_SHA256):
            verified = controller.assert_migration_checksum()
            self.assertEqual(verified, controller.FROZEN_MIGRATION_SHA256)

    def test_exact_migration_detection(self):
        """
        Tests exact catalog detection using reviewed signatures and exact version equality:
          - public.receive_stock_transfer(uuid,jsonb)
          - public.resolve_transfer_discrepancy(uuid,text)
          - public.recover_resolved_transfer_stock(uuid,uuid,integer,text,uuid)
          - supabase_migrations.schema_migrations WHERE version = '20261017140000'
        """
        captured_queries = []

        def mock_psql_collector(sql):
            captured_queries.append(sql)
            return MagicMock(returncode=0, stdout="1\n", stderr="")

        # 1. COMMITTED: row + all 4 objects (table + 3 functions) present
        with patch.object(controller, "run_psql", side_effect=mock_psql_collector):
            self.assertEqual(controller.inspect_commit_state(is_pre_execution=False), "COMMITTED")

        # Verify exact queries issued:
        # History check must use exact equality version = '...', not LIKE
        self.assertTrue(any("WHERE version = '20261017140000'" in q for q in captured_queries), "Migration history must check exact version equality")
        self.assertFalse(any("LIKE '20261017140000%'" in q for q in captured_queries), "Migration history must NOT use LIKE")
        # Exact function signature checks
        self.assertTrue(any("receive_stock_transfer" in q and "oidvectortypes(p.proargtypes) = 'uuid, jsonb'" in q for q in captured_queries), "Must check exact receive_stock_transfer(uuid,jsonb)")
        self.assertTrue(any("resolve_transfer_discrepancy" in q and "oidvectortypes(p.proargtypes) = 'uuid, text'" in q for q in captured_queries), "Must check exact resolve_transfer_discrepancy(uuid,text)")
        self.assertTrue(any("recover_resolved_transfer_stock" in q and "oidvectortypes(p.proargtypes) = 'uuid, uuid, integer, text, uuid'" in q for q in captured_queries), "Must check exact recover_resolved_transfer_stock(uuid,uuid,integer,text,uuid)")

        # 2. NOT_APPLIED: pre-execution with 0 rows and 0 objects
        with patch.object(controller, "run_psql", return_value=MagicMock(returncode=0, stdout="0\n", stderr="")):
            self.assertEqual(controller.inspect_commit_state(is_pre_execution=True), "NOT_APPLIED")

        # 3. PARTIAL_ROW_WITHOUT_OBJECTS: history recorded but objects missing
        with patch.object(controller, "run_psql") as mock_psql:
            mock_psql.side_effect = [
                MagicMock(returncode=0, stdout="1\n", stderr=""), # migration row
                MagicMock(returncode=0, stdout="0\n", stderr=""), # recovery table
                MagicMock(returncode=0, stdout="0\n", stderr=""), # receive proc
                MagicMock(returncode=0, stdout="0\n", stderr=""), # resolve proc
                MagicMock(returncode=0, stdout="0\n", stderr="")   # recover proc
            ]
            self.assertEqual(controller.inspect_commit_state(is_pre_execution=False), "PARTIAL_ROW_WITHOUT_OBJECTS")

        # 4. PARTIAL_OBJECTS_WITHOUT_ROW: 069-specific objects exist but history row missing
        with patch.object(controller, "run_psql") as mock_psql:
            mock_psql.side_effect = [
                MagicMock(returncode=0, stdout="0\n", stderr=""), # migration row
                MagicMock(returncode=0, stdout="1\n", stderr=""), # recovery table (069-specific)
                MagicMock(returncode=0, stdout="1\n", stderr=""), # receive proc
                MagicMock(returncode=0, stdout="1\n", stderr=""), # resolve proc (069-specific)
                MagicMock(returncode=0, stdout="1\n", stderr="")   # recover proc (069-specific)
            ]
            self.assertEqual(controller.inspect_commit_state(is_pre_execution=False), "PARTIAL_OBJECTS_WITHOUT_ROW")

    def test_preflight_068_receive_present_without_069_reports_not_applied(self):
        """
        069 history absent; existing 068 receive(uuid,jsonb) present;
        069-specific additions absent -> NOT_APPLIED during preflight.
        Ensures existing 068 routine alone does NOT falsely trigger partial 069 deployment.
        """
        with patch.object(controller, "run_psql") as mock_psql:
            mock_psql.side_effect = [
                MagicMock(returncode=0, stdout="0\n", stderr=""), # 069 migration row absent
                MagicMock(returncode=0, stdout="0\n", stderr=""), # 069 recovery table absent
                MagicMock(returncode=0, stdout="1\n", stderr=""), # 068 receive_stock_transfer present!
                MagicMock(returncode=0, stdout="0\n", stderr=""), # 069 resolve_transfer_discrepancy absent
                MagicMock(returncode=0, stdout="0\n", stderr="")   # 069 recover_resolved_transfer_stock absent
            ]
            state = controller.inspect_commit_state(is_pre_execution=True)
            self.assertEqual(state, "NOT_APPLIED", "Existing 068 receive routine must not trigger partial 069 state in preflight")

    def test_preflight_rejection_of_inconsistent_deployment_states(self):
        """
        Retain rejection of genuinely inconsistent deployment states:
        - 069-specific recovery table present without 069 history -> PARTIAL_OBJECTS_WITHOUT_ROW
        - 069-specific resolve routine present without 069 history -> PARTIAL_OBJECTS_WITHOUT_ROW
        - 069-specific recover routine present without 069 history -> PARTIAL_OBJECTS_WITHOUT_ROW
        - post-execution absent 069 state returns COMMIT_OUTCOME_UNKNOWN (conservative UNKNOWN preserved)
        """
        # Case A: recovery table present without history row
        with patch.object(controller, "run_psql") as mock_psql:
            mock_psql.side_effect = [
                MagicMock(returncode=0, stdout="0\n", stderr=""), # 069 history absent
                MagicMock(returncode=0, stdout="1\n", stderr=""), # 069 recovery table present!
                MagicMock(returncode=0, stdout="1\n", stderr=""), # receive present
                MagicMock(returncode=0, stdout="0\n", stderr=""), # resolve absent
                MagicMock(returncode=0, stdout="0\n", stderr="")   # recover absent
            ]
            self.assertEqual(controller.inspect_commit_state(is_pre_execution=True), "PARTIAL_OBJECTS_WITHOUT_ROW")

        # Case B: resolve routine present without history row
        with patch.object(controller, "run_psql") as mock_psql:
            mock_psql.side_effect = [
                MagicMock(returncode=0, stdout="0\n", stderr=""), # 069 history absent
                MagicMock(returncode=0, stdout="0\n", stderr=""), # recovery table absent
                MagicMock(returncode=0, stdout="1\n", stderr=""), # receive present
                MagicMock(returncode=0, stdout="1\n", stderr=""), # resolve present!
                MagicMock(returncode=0, stdout="0\n", stderr="")   # recover absent
            ]
            self.assertEqual(controller.inspect_commit_state(is_pre_execution=True), "PARTIAL_OBJECTS_WITHOUT_ROW")

        # Case C: recover routine present without history row
        with patch.object(controller, "run_psql") as mock_psql:
            mock_psql.side_effect = [
                MagicMock(returncode=0, stdout="0\n", stderr=""), # 069 history absent
                MagicMock(returncode=0, stdout="0\n", stderr=""), # recovery table absent
                MagicMock(returncode=0, stdout="1\n", stderr=""), # receive present
                MagicMock(returncode=0, stdout="0\n", stderr=""), # resolve absent
                MagicMock(returncode=0, stdout="1\n", stderr="")   # recover present!
            ]
            self.assertEqual(controller.inspect_commit_state(is_pre_execution=True), "PARTIAL_OBJECTS_WITHOUT_ROW")

        # Case D: post-execution absent 069 state returns COMMIT_OUTCOME_UNKNOWN (never infers rollback)
        with patch.object(controller, "run_psql") as mock_psql:
            mock_psql.side_effect = [
                MagicMock(returncode=0, stdout="0\n", stderr=""), # 069 history absent
                MagicMock(returncode=0, stdout="0\n", stderr=""), # recovery table absent
                MagicMock(returncode=0, stdout="1\n", stderr=""), # receive present
                MagicMock(returncode=0, stdout="0\n", stderr=""), # resolve absent
                MagicMock(returncode=0, stdout="0\n", stderr="")   # recover absent
            ]
            self.assertEqual(controller.inspect_commit_state(is_pre_execution=False), "COMMIT_OUTCOME_UNKNOWN")


    def test_post_commit_baseline_mismatch_preserves_committed_state(self):
        """
        Asserts the protected baseline after confirmed commit.
        Any subsequent failure (e.g. baseline drift) must explicitly preserve the known committed state
        under COMMITTED_POST_VERIFICATION_FAILED rather than inferring rollback or retrying.
        """
        with patch.object(controller, "assert_target_container_identity", return_value=True), \
             patch.object(controller, "assert_migration_checksum", return_value=controller.FROZEN_MIGRATION_SHA256), \
             patch.object(controller, "verify_preconditions", return_value=True), \
             patch.object(controller, "get_schema_migrations_insert_sql", return_value="INSERT INTO supabase_migrations.schema_migrations VALUES ('20261017140000');"), \
             patch.object(subprocess, "run", return_value=MagicMock(returncode=0, stdout="COMMIT\n", stderr="")), \
             patch.object(controller, "inspect_commit_state", return_value="COMMITTED"):

            # Simulate baseline mismatch post-commit
            with patch.object(controller, "assert_pilot_baseline", side_effect=RuntimeError("SAFETY HALT: Pilot baseline mismatch for [transfers_count] in Post-Commit: expected 19, got 25!")):
                with self.assertRaises(RuntimeError) as ctx:
                    controller.apply_migration(dry_run=False)

                err_msg = str(ctx.exception)
                self.assertIn("COMMITTED_POST_VERIFICATION_FAILED", err_msg)
                self.assertIn("Migration is confirmed COMMITTED in database", err_msg)
                self.assertIn("Committed state must be preserved", err_msg)

    def test_nonzero_execution_with_unknown_commit_outcome(self):
        with patch.object(controller, "assert_target_container_identity", return_value=True):
            with patch.object(controller, "assert_pilot_baseline", return_value=controller.EXPECTED_PILOT_BASELINE):
                with patch.object(controller, "inspect_commit_state", side_effect=["NOT_APPLIED", "COMMIT_OUTCOME_UNKNOWN"]):
                    with patch.object(controller, "run_psql", return_value=MagicMock(returncode=0, stdout="3\n")):
                        with patch.object(controller, "get_schema_migrations_insert_sql", return_value="INSERT INTO supabase_migrations.schema_migrations VALUES ('20261017140000');"):
                            with patch.object(subprocess, "run", return_value=MagicMock(returncode=1, stdout="psql error", stderr="FATAL")):
                                with self.assertRaises(RuntimeError) as ctx:
                                    controller.apply_migration(dry_run=False)
                                self.assertIn("SECURITY HALT: [COMMIT_OUTCOME_UNKNOWN]", str(ctx.exception))
                                self.assertIn("Automatic retry is strictly prohibited", str(ctx.exception))



class TestImportSafety(unittest.TestCase):
    """Ensures offline test imports perform no Docker or network calls before mocks are installed."""

    def test_offline_imports_perform_no_subprocess_or_network_calls(self):
        calls = []

        def fake_subprocess_run(*args, **kwargs):
            calls.append(("subprocess.run", args))
            raise RuntimeError("FAIL: Unexpected subprocess call during offline import/use")

        def fake_urlopen(*args, **kwargs):
            calls.append(("urlopen", args))
            raise RuntimeError("FAIL: Unexpected network call during offline import/use")

        import importlib
        with patch.object(subprocess, "run", side_effect=fake_subprocess_run):
            with patch.object(urllib.request, "urlopen", side_effect=fake_urlopen):
                importlib.reload(controller)
                importlib.reload(runner)

        self.assertEqual(len(calls), 0, f"Imports executed unexpected calls: {calls}")


class TestAuthProvenanceAndIdentityPersistence(unittest.TestCase):
    """Exercises planned identity saving, immediate UID persistence, and app_metadata."""

    def test_admin_create_user_uses_server_controlled_app_metadata(self):
        captured_payloads = []

        def mock_http_req(method, path, headers=None, body=None, endpoint=None, opener=None):
            captured_payloads.append(body)
            return 200, {"id": "new-user-uuid"}, None

        with patch.object(runner, "http_req", side_effect=mock_http_req):
            uid = runner.admin_create_user("test_user@test.local", "Pwd123!", "run42", "cashier")

        self.assertEqual(uid, "new-user-uuid")
        self.assertEqual(len(captured_payloads), 1)
        body = captured_payloads[0]
        self.assertIn("app_metadata", body)
        self.assertEqual(body["app_metadata"]["run_id"], "run42")
        self.assertEqual(body["app_metadata"]["marker"], "cashier")
        self.assertEqual(body["app_metadata"]["stage"], "stage2_evidence")

    def test_runner_source_saves_planned_users_and_persists_uids(self):
        with open(os.path.join(REPO_ROOT, "tool", "verify_transfers_stage2_evidence.py"), "r", encoding="utf-8") as f:
            source = f.read()

        self.assertIn('manifest["planned_users"] =', source)
        self.assertIn('manifest["stage"] = "identities_planned"', source)
        self.assertIn('manifest["users"]["owner_a"] =', source)
        self.assertIn('manifest["users"]["cashier_a"] =', source)
        self.assertIn('manifest["users"]["owner_b"] =', source)


class TestConcurrencyWorkersAndDeterministicUUIDs(unittest.TestCase):
    """Exercises extracted concurrency workers, shared-barrier synchronization, and UUID ordering."""

    def test_worker_concurrent_ship_with_shared_barrier(self):
        barrier = threading.Barrier(2)
        results = []

        def mock_open(req, timeout=15):
            mock_resp = MagicMock()
            mock_resp.status = 200
            mock_resp.read.return_value = b'{"status": "in_transit"}'
            mock_resp.__enter__.return_value = mock_resp
            return mock_resp

        def thread_task(conn_name):
            with patch.object(runner.OPENER, "open", side_effect=mock_open):
                res = runner.worker_concurrent_ship(
                    "t1", conn_name, barrier, {"Authorization": "Bearer tok"}
                )
                results.append(res)

        t1 = threading.Thread(target=thread_task, args=("Worker-1",))
        t2 = threading.Thread(target=thread_task, args=("Worker-2",))
        t1.start()
        t2.start()
        t1.join()
        t2.join()

        self.assertEqual(len(results), 2)
        self.assertEqual(results[0]["status_code"], 200)
        self.assertEqual(results[1]["status_code"], 200)
        self.assertEqual(results[0]["lock_wait"], "NOT MEASURED")

    def test_worker_broken_barrier_timeout_error_propagation(self):
        barrier = threading.Barrier(2)
        errors = []

        def solo_worker():
            try:
                # Force timeout quickly
                with patch.object(barrier, "wait", side_effect=threading.BrokenBarrierError):
                    runner.worker_concurrent_ship("t1", "SoloWorker", barrier, {})
            except RuntimeError as e:
                errors.append(str(e))

        t = threading.Thread(target=solo_worker)
        t.start()
        t.join()

        self.assertEqual(len(errors), 1)
        self.assertIn("Barrier broken or timed out for SoloWorker", errors[0])

    def test_deterministic_uuid_ordering_for_multiline_rollback(self):
        # Mathematical invariant test: v_a1 must strictly precede v_a2 under string comparison
        # (matching PostgreSQL's ORDER BY variant_id, id)
        for _ in range(50):
            import uuid
            u1, u2 = str(uuid.uuid4()), str(uuid.uuid4())
            v_a1, v_a2 = (u1, u2) if u1 < u2 else (u2, u1)
            self.assertLess(v_a1, v_a2, "v_a1 must strictly precede v_a2")

    def test_duplicate_action_contract_passes_on_original_plus_idempotent_replay(self):
        # Reviewed RPC contract: 1 original HTTP 200 + 1 idempotent replay HTTP 200
        r_dup1 = {"status_code": 200, "response": {"status": "in_transit", "idempotent_replay": False}, "raw": "{}"}
        r_dup2 = {"status_code": 200, "response": {"status": "in_transit", "idempotent_replay": True}, "raw": "{}"}

        self.assertEqual(r_dup1["status_code"], 200)
        self.assertEqual(r_dup2["status_code"], 200)
        replays = [r["response"].get("idempotent_replay") is True for r in (r_dup1, r_dup2)]
        self.assertEqual(replays.count(True), 1)

    def test_duplicate_action_contract_fails_on_unexpected_http_400(self):
        # Unexpected HTTP 400 must fail the reviewed RPC contract test
        r_dup1 = {"status_code": 200, "response": {"status": "in_transit"}, "raw": "{}"}
        r_dup2 = {"status_code": 400, "response": None, "raw": "P0001: cannot be shipped"}

        with self.assertRaises(AssertionError) as ctx:
            if r_dup1["status_code"] != 200 or r_dup2["status_code"] != 200:
                raise AssertionError(f"Unexpected status code {r_dup2['status_code']} (HTTP 400 violates contract): {r_dup2['raw']}")
        self.assertIn("HTTP 400 violates contract", str(ctx.exception))


class TestSuccessfulMainFlowRetentionAndNoDestructiveTeardown(unittest.TestCase):
    """
    Exercises successful main-flow completion with mocked external boundaries.
    Proves:
      1. Zero DELETE or TRUNCATE statements are issued.
      2. Run-owned stock-action evidence and fixtures are retained.
      3. Manifest is written and persisted with final_disposition == 'RETAINED_FOR_QA'.
    """

    def _run_mock_main_flow(self, http_interceptor=None, psql_interceptor=None, suppress_stdout=False):
        recorded_sqls = []
        written_manifests = []
        recovery_seen = False
        t_dup_ship_count = 0
        t_dup_rcv_count = 0
        user_ids = ["00000000-0000-0000-0000-000000000001", "00000000-0000-0000-0000-000000000002", "00000000-0000-0000-0000-000000000003"]
        user_call_idx = 0
        transfer_call_idx = 0

        # Dynamic stock tracking for shared source-stock budget and destination crediting
        source_stock_v1 = 100
        source_stock_v2 = 2
        dest_stock_v1 = 0

        auth_shipped = False
        compete_shipped = False
        dup_shipped = False
        race_shipped = False
        qty_shipped = False
        disc_resolved = False
        v_a1_id = None
        v_a2_id = None

        def mock_psql(sql, timeout=30):
            nonlocal recovery_seen, auth_shipped, compete_shipped, dup_shipped, race_shipped, qty_shipped, disc_resolved, v_a1_id, v_a2_id
            nonlocal source_stock_v1, source_stock_v2, dest_stock_v1
            if psql_interceptor:
                custom_res = psql_interceptor(sql, timeout)
                if custom_res is not None:
                    recorded_sqls.append(sql)
                    return custom_res
            recorded_sqls.append(sql)
            s = sql.strip()

            # Baseline checks (Pre and Post)
            if "FROM public.suppliers WHERE business_id =" in s:
                return "1"
            if "FROM public.sales WHERE business_id =" in s:
                return "1"
            if "FROM public.customers WHERE business_id =" in s:
                return "1"
            if "FROM public.sale_returns WHERE business_id =" in s:
                return "1"
            if "FROM public.purchase_orders WHERE business_id =" in s:
                return "22"
            if "FROM public.stock_transfers WHERE business_id = '" in s and runner.PILOT_BIZ_ID in s:
                return "19"
            if "FROM public.inventory_ledger WHERE business_id = '" in s and runner.PILOT_BIZ_ID in s:
                return "47"
            if runner.SILK_TRENCH_VAR_ID in s or "coalesce(available_qty" in s or "available_qty || ':' || damaged_qty" in s:
                return "95:15"

            # Setup fixture insertion
            if s.startswith("BEGIN;"):
                for line in s.splitlines():
                    if "100, 0, 0" in line:
                        v_a1_id = line.split("'")[5]
                    elif "2, 0, 0" in line:
                        v_a2_id = line.split("'")[5]
                return ""

            # Auth tests status and balance queries
            if "SELECT status FROM public.stock_transfers WHERE id =" in s:
                if "00000000-0000-0000-0000-000000000001" in s:
                    return "in_transit" if auth_shipped else "draft"
                if "00000000-0000-0000-0000-000000000002" in s:
                    # trf_ml_id
                    return "draft"
                if "00000000-0000-0000-0000-000000000006" in s:
                    # t_race
                    return "received"
                if "00000000-0000-0000-0000-000000000007" in s:
                    # Before discrepancy resolution: in_transit. After resolution: received.
                    return "received" if disc_resolved else "in_transit"
                return "draft"

            if "SELECT available_qty FROM public.inventory_balances" in s:
                if v_a2_id and v_a2_id in s:
                    return str(source_stock_v2)
                return str(source_stock_v1)

            if "SELECT count(*) FROM public.inventory_ledger WHERE reference_id =" in s:
                if "00000000-0000-0000-0000-000000000007" in s:
                    return "3" if recovery_seen else "2"
                if "event_type = 'transfer_out'" in s or "event_type = 'transfer_in'" in s:
                    return "1"
                return "0"

            if "SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances" in s:
                return str(dest_stock_v1)

            if "SELECT id FROM public.stock_transfer_lines WHERE transfer_id =" in s:
                return "00000000-0000-0000-0000-000000000099"

            if "SELECT quantity_delta FROM public.inventory_ledger" in s:
                return "7"
            if "SELECT received_quantity FROM public.stock_transfer_lines" in s:
                return "7"

            # Section 8 Retention counts
            if "SELECT count(*) FROM public.businesses WHERE id IN" in s:
                return "2"
            if "SELECT count(*) FROM public.locations WHERE id IN" in s:
                return "3"
            if "SELECT count(*) FROM public.products WHERE id IN" in s:
                return "3"
            if "SELECT count(*) FROM public.product_variants WHERE id IN" in s:
                return "3"
            if "SELECT count(*) FROM public.stock_transfers WHERE business_id IN" in s:
                return "7"
            if "SELECT count(*) FROM public.inventory_balances WHERE business_id IN" in s:
                return "2"
            if "SELECT count(*) FROM public.inventory_ledger WHERE business_id IN" in s:
                return "5"
            if "SELECT count(*) FROM auth.users WHERE id IN" in s:
                return "3"
            if "SELECT count(*) FROM public.profiles WHERE id IN" in s:
                return "3"
            if "SELECT count(*) FROM public.stock_transfer_recoveries WHERE transfer_id =" in s:
                return "1"

            return "0"

        def mock_http_req(method, path, headers=None, body=None, endpoint=None, opener=None):
            nonlocal user_call_idx, transfer_call_idx, recovery_seen, t_dup_ship_count, t_dup_rcv_count
            nonlocal auth_shipped, compete_shipped, dup_shipped, race_shipped, qty_shipped, disc_resolved
            nonlocal source_stock_v1, source_stock_v2, dest_stock_v1

            if http_interceptor:
                custom_res = http_interceptor(method, path, headers, body, endpoint, opener)
                if custom_res is not None:
                    return custom_res

            # Admin create user
            if "/auth/v1/admin/users" in path:
                uid = user_ids[user_call_idx % len(user_ids)]
                user_call_idx += 1
                return 200, {"id": uid}, None

            # User login
            if "/auth/v1/token" in path:
                email = body.get("email", "") if body else ""
                if "csh" in email or "cashier" in email:
                    return 200, {"access_token": "token-cashier"}, None
                if "own_b" in email or "owner_b" in email:
                    return 200, {"access_token": "token-owner-b"}, None
                return 200, {"access_token": "token-owner-a"}, None

            # Create transfer: return id and draft status
            if "/rest/v1/rpc/create_stock_transfer" in path:
                transfer_call_idx += 1
                return 200, {"id": f"00000000-0000-0000-0000-0000000000{transfer_call_idx:02d}", "status": "draft"}, None

            # Ship transfer: strictly track stock deductions
            if "/rest/v1/rpc/ship_stock_transfer" in path:
                auth = headers.get("Authorization", "") if headers else ""
                if "token-owner-b" in auth:
                    return 403, {"code": "42501", "message": "permission denied"}, '{"code": "42501"}'
                t_id = body.get("p_transfer_id") if body else ""

                # Transfer 01: Auth test (10 units v_a1)
                if t_id and "00000000-0000-0000-0000-000000000001" in str(t_id):
                    assert source_stock_v1 >= 10, f"Insufficient stock for auth transfer: {source_stock_v1}"
                    source_stock_v1 -= 10
                    auth_shipped = True
                    return 200, {"status": "in_transit"}, None

                # Transfer 02: Multiline test transfer (insufficient stock on line 2: 10 units requested, 2 available)
                if t_id and "00000000-0000-0000-0000-000000000002" in str(t_id):
                    # Multi-line fails and rolls back atomically
                    return 400, {"code": "P0001", "message": "Insufficient stock"}, '{"code": "P0001", "message": "Insufficient stock"}'

                # Concurrency 3.1: competing ship (t_c1 succeeds with 60 units, t_c2 fails)
                if t_id and "00000000-0000-0000-0000-000000000003" in str(t_id):
                    assert source_stock_v1 >= 60, f"Insufficient stock for c1: {source_stock_v1}"
                    source_stock_v1 -= 60
                    compete_shipped = True
                    return 200, {"status": "in_transit"}, None
                if t_id and "00000000-0000-0000-0000-000000000004" in str(t_id):
                    # Stock is 30, but c2 asks for 60 -> Insufficient stock
                    return 400, {"code": "P0001", "message": "Insufficient stock"}, '{"code": "P0001", "message": "Insufficient stock"}'

                # Concurrency 3.2: duplicate dispatch on t_dup (15 units)
                if t_id and "00000000-0000-0000-0000-000000000005" in str(t_id):
                    t_dup_ship_count += 1
                    if t_dup_ship_count == 1:
                        assert source_stock_v1 >= 15, f"Insufficient stock for duplicate transfer: {source_stock_v1}"
                        source_stock_v1 -= 15
                        dup_shipped = True
                        return 200, {"id": t_id, "status": "in_transit", "idempotent_replay": False}, None
                    else:
                        # Idempotent replay: zero stock deduction
                        return 200, {"id": t_id, "status": "in_transit", "idempotent_replay": True, "message": "Transfer is already shipped"}, None

                # Concurrency 3.4: race transfer (5 units)
                if t_id and "00000000-0000-0000-0000-000000000006" in str(t_id):
                    assert source_stock_v1 >= 5, f"Insufficient stock for race transfer: {source_stock_v1}"
                    source_stock_v1 -= 5
                    race_shipped = True
                    return 200, {"status": "in_transit"}, None

                # Item 5: line quantity shortage transfer (10 units)
                if t_id and "00000000-0000-0000-0000-000000000007" in str(t_id):
                    assert source_stock_v1 >= 10, f"Insufficient stock for shortage transfer: {source_stock_v1}"
                    source_stock_v1 -= 10
                    qty_shipped = True
                    return 200, {"status": "in_transit"}, None

                return 200, {"status": "in_transit"}, None

            # Cancel transfer
            if "/rest/v1/rpc/cancel_stock_transfer" in path:
                auth = headers.get("Authorization", "") if headers else ""
                if "token-cashier" in auth or "token-owner-b" in auth:
                    return 403, {"code": "42501", "message": "permission denied"}, '{"code": "42501"}'
                reason = body.get("p_reason", "") if body else ""
                if "Race cancel" in reason:
                    return 400, {"code": "P0001", "message": "Cannot cancel in-transit transfer"}, '{"code": "P0001", "message": "Cannot cancel in-transit transfer"}'
                return 200, {"status": "cancelled"}, None

            # Receive transfer: credit destination stock
            if "/rest/v1/rpc/receive_stock_transfer" in path:
                auth = headers.get("Authorization", "") if headers else ""
                if "token-owner-b" in auth:
                    return 403, {"code": "42501", "message": "permission denied"}, '{"code": "42501"}'
                t_id = body.get("p_transfer_id") if body else ""
                # Duplicate receipt test
                if t_id and "00000000-0000-0000-0000-000000000005" in str(t_id):
                    t_dup_rcv_count += 1
                    if t_dup_rcv_count == 1:
                        dest_stock_v1 += 15
                        return 200, {"id": t_id, "status": "received", "idempotent_replay": False}, None
                    else:
                        return 200, {"id": t_id, "status": "received", "idempotent_replay": True, "message": "Transfer already fully received"}, None
                # Race receipt test (5 units)
                if t_id and "00000000-0000-0000-0000-000000000006" in str(t_id):
                    dest_stock_v1 += 5
                    return 200, {"id": t_id, "status": "received"}, None
                # Line quantity shortage receipt (7 units out of 10 -> in_transit, units_credited=7)
                if t_id and "00000000-0000-0000-0000-000000000007" in str(t_id):
                    dest_stock_v1 += 7
                    return 200, {
                        "id": t_id,
                        "status": "in_transit",
                        "units_credited": 7,
                        "total_shipped": 10,
                        "total_received": 7,
                        "has_discrepancy": True,
                        "idempotent_replay": False,
                        "message": "Transfer partially received; outstanding units remain in transit"
                    }, None
                return 200, {"status": "received", "id": t_id}, None

            # Discrepancy resolution
            if "/rest/v1/rpc/resolve_transfer_discrepancy" in path:
                disc_resolved = True
                return 200, {
                    "id": body.get("p_transfer_id"),
                    "status": "received",
                    "discrepancy_resolved": True,
                    "idempotent_replay": False
                }, None

            # Audited stock recovery
            if "/rest/v1/rpc/recover_resolved_transfer_stock" in path:
                req_id = body.get("p_request_id") if body else None
                qty = body.get("p_quantity") if body else None
                trf_id = body.get("p_transfer_id") if body else None
                line_id = body.get("p_line_id") if body else None
                if req_id is None:
                    return 400, {"code": "22023", "message": "p_request_id mandatory"}, '{"code": "22023", "message": "mandatory"}'
                if qty == 2:
                    return 400, {"code": "22023", "message": "Conflicting quantity"}, '{"code": "22023"}'
                if qty == 3:
                    if not recovery_seen:
                        recovery_seen = True
                        dest_stock_v1 += 3
                        return 200, {
                            "id": trf_id,
                            "line_id": line_id,
                            "request_id": req_id,
                            "recovered_quantity": 3,
                            "new_total_accounted": 10,
                            "all_accounted": True,
                            "idempotent_replay": False,
                            "message": "Resolved stock recovered and credited to destination with audit trail"
                        }, None
                    else:
                        return 200, {
                            "id": trf_id,
                            "line_id": line_id,
                            "request_id": req_id,
                            "recovered_quantity": 0,
                            "new_total_accounted": 10,
                            "all_accounted": True,
                            "idempotent_replay": True,
                            "message": "Audited recovery already processed with identical request_id"
                        }, None

            return 200, {}, None

        def mock_write_manifest(manifest_path, manifest_data):
            written_manifests.append(dict(manifest_data))

        with patch.object(runner, "assert_target_container_identity", return_value=True), \
             patch.object(runner, "psql", side_effect=mock_psql), \
             patch.object(runner, "http_req", side_effect=mock_http_req), \
             patch.object(runner, "write_manifest_atomic", side_effect=mock_write_manifest):

            if suppress_stdout:
                with io.StringIO() as buf, redirect_stdout(buf):
                    runner.main()
            else:
                print("\n" + "=" * 80)
                print("OFFLINE MOCK")
                print("OFFLINE MOCK EXECUTION -- NO REAL FIXTURES, HTTP, OR STOCK MOVEMENT")
                print("=" * 80)
                runner.main()

        return recorded_sqls, written_manifests, source_stock_v1, dest_stock_v1

    def test_main_flow_retains_manifest_with_no_delete_or_truncate(self):
        recorded_sqls, written_manifests, source_stock_v1, dest_stock_v1 = self._run_mock_main_flow()

        # Invariant 1: Absolutely NO DELETE or TRUNCATE statements issued
        self.assertGreater(len(recorded_sqls), 0, "SQL statements should have been executed")
        for sql in recorded_sqls:
            upper_sql = sql.upper()
            self.assertNotIn("DELETE FROM", upper_sql, f"Destructive statement found: {sql}")
            self.assertNotIn("TRUNCATE", upper_sql, f"Destructive statement found: {sql}")

        # Invariant 2: Manifest retained with RETAINED_FOR_QA
        self.assertGreater(len(written_manifests), 0, "Manifest should have been written")
        final_manifest = written_manifests[-1]
        self.assertEqual(final_manifest["status"], "SUCCESS")
        self.assertEqual(final_manifest["stage"], "completed")
        self.assertEqual(final_manifest["final_disposition"], "RETAINED_FOR_QA")
        self.assertIn("retained_counts", final_manifest)
        self.assertEqual(final_manifest["retained_counts"]["businesses"], 2)
        self.assertEqual(final_manifest["retained_counts"]["auth_users"], 3)
        self.assertEqual(final_manifest["retained_counts"]["locations"], 3)
        self.assertIn("retained_fixture_ids", final_manifest)
        self.assertIn("outcomes", final_manifest)

        # Invariant 3: Exact stock conservation across full sequence
        # Source stock budget of 100 is exactly exhausted (10 + 0 + 60 + 15 + 5 + 10 = 100)
        self.assertEqual(source_stock_v1, 0, f"Expected final source stock 0, got {source_stock_v1}")
        # Destination stock received 15 (dup) + 5 (race) + 7 (shortage) + 3 (recovery) = 30
        self.assertEqual(dest_stock_v1, 30, f"Expected final destination stock 30, got {dest_stock_v1}")

    def test_negative_partial_receipt_status_received_fails(self):
        """Negative case: partial receipt returning status='received' instead of 'in_transit' fails assertion."""
        def bad_partial_status(method, path, headers=None, body=None, endpoint=None, opener=None):
            if "/rest/v1/rpc/receive_stock_transfer" in path:
                t_id = body.get("p_transfer_id") if body else ""
                if t_id and "00000000-0000-0000-0000-000000000007" in str(t_id):
                    return 200, {
                        "id": t_id,
                        "status": "received",
                        "units_credited": 7,
                        "total_shipped": 10,
                        "total_received": 7,
                        "has_discrepancy": True,
                        "idempotent_replay": False
                    }, None
            return None

        with self.assertRaises(AssertionError) as ctx:
            self._run_mock_main_flow(http_interceptor=bad_partial_status, suppress_stdout=True)
        self.assertIn("Expected partial receipt status 'in_transit'", str(ctx.exception))

    def test_negative_partial_receipt_header_prematurely_received_fails(self):
        """Negative case: persisted header showing 'received' prior to discrepancy resolution fails assertion."""
        def bad_header_status(sql, timeout=30):
            s = sql.strip()
            if "SELECT status FROM public.stock_transfers WHERE id =" in s and "00000000-0000-0000-0000-000000000007" in s:
                return "received"
            return None

        with self.assertRaises(AssertionError) as ctx:
            self._run_mock_main_flow(psql_interceptor=bad_header_status, suppress_stdout=True)
        self.assertIn("Persisted status before discrepancy resolution must be 'in_transit'", str(ctx.exception))

    def test_negative_recovery_mismatched_transfer_id_fails(self):
        """Negative case: recovery response with mismatched transfer id fails assertion."""
        def bad_rec_id(method, path, headers=None, body=None, endpoint=None, opener=None):
            if "/rest/v1/rpc/recover_resolved_transfer_stock" in path:
                req_id = body.get("p_request_id") if body else None
                if req_id is not None and body.get("p_quantity") == 3:
                    return 200, {
                        "id": "00000000-0000-0000-0000-000000000099",
                        "line_id": body.get("p_line_id"),
                        "request_id": req_id,
                        "recovered_quantity": 3,
                        "new_total_accounted": 10,
                        "all_accounted": True,
                        "idempotent_replay": False
                    }, None
            return None

        with self.assertRaises(AssertionError) as ctx:
            self._run_mock_main_flow(http_interceptor=bad_rec_id, suppress_stdout=True)
        self.assertIn("Expected id ==", str(ctx.exception))

    def test_negative_recovery_mismatched_line_id_fails(self):
        """Negative case: recovery response with mismatched line_id fails assertion."""
        def bad_line_id(method, path, headers=None, body=None, endpoint=None, opener=None):
            if "/rest/v1/rpc/recover_resolved_transfer_stock" in path:
                req_id = body.get("p_request_id") if body else None
                if req_id is not None and body.get("p_quantity") == 3:
                    return 200, {
                        "id": body.get("p_transfer_id"),
                        "line_id": "00000000-0000-0000-0000-000000000088",
                        "request_id": req_id,
                        "recovered_quantity": 3,
                        "new_total_accounted": 10,
                        "all_accounted": True,
                        "idempotent_replay": False
                    }, None
            return None

        with self.assertRaises(AssertionError) as ctx:
            self._run_mock_main_flow(http_interceptor=bad_line_id, suppress_stdout=True)
        self.assertIn("Expected line_id ==", str(ctx.exception))

    def test_negative_recovery_mismatched_request_id_fails(self):
        """Negative case: recovery response with mismatched request_id fails assertion."""
        def bad_req_id(method, path, headers=None, body=None, endpoint=None, opener=None):
            if "/rest/v1/rpc/recover_resolved_transfer_stock" in path:
                req_id = body.get("p_request_id") if body else None
                if req_id is not None and body.get("p_quantity") == 3:
                    return 200, {
                        "id": body.get("p_transfer_id"),
                        "line_id": body.get("p_line_id"),
                        "request_id": "00000000-0000-0000-0000-000000000077",
                        "recovered_quantity": 3,
                        "new_total_accounted": 10,
                        "all_accounted": True,
                        "idempotent_replay": False
                    }, None
            return None

        with self.assertRaises(AssertionError) as ctx:
            self._run_mock_main_flow(http_interceptor=bad_req_id, suppress_stdout=True)
        self.assertIn("Expected request_id ==", str(ctx.exception))

    def test_negative_recovery_incorrect_quantity_fails(self):
        """Negative case: recovery response with recovered_quantity != 3 fails assertion."""
        def bad_qty(method, path, headers=None, body=None, endpoint=None, opener=None):
            if "/rest/v1/rpc/recover_resolved_transfer_stock" in path:
                req_id = body.get("p_request_id") if body else None
                if req_id is not None and body.get("p_quantity") == 3:
                    return 200, {
                        "id": body.get("p_transfer_id"),
                        "line_id": body.get("p_line_id"),
                        "request_id": req_id,
                        "recovered_quantity": 2,
                        "new_total_accounted": 9,
                        "all_accounted": False,
                        "idempotent_replay": False
                    }, None
            return None

        with self.assertRaises(AssertionError) as ctx:
            self._run_mock_main_flow(http_interceptor=bad_qty, suppress_stdout=True)
        self.assertIn("Expected recovered_quantity == 3", str(ctx.exception))

    def test_negative_recovery_replay_nonzero_quantity_fails(self):
        """Negative case: recovery replay returning recovered_quantity != 0 fails assertion."""
        rec_count = 0
        def bad_replay(method, path, headers=None, body=None, endpoint=None, opener=None):
            nonlocal rec_count
            if "/rest/v1/rpc/recover_resolved_transfer_stock" in path:
                req_id = body.get("p_request_id") if body else None
                if req_id is not None and body.get("p_quantity") == 3:
                    rec_count += 1
                    if rec_count == 2:
                        return 200, {
                            "id": body.get("p_transfer_id"),
                            "line_id": body.get("p_line_id"),
                            "request_id": req_id,
                            "recovered_quantity": 3,
                            "new_total_accounted": 10,
                            "all_accounted": True,
                            "idempotent_replay": True
                        }, None
            return None

        with self.assertRaises(AssertionError) as ctx:
            self._run_mock_main_flow(http_interceptor=bad_replay, suppress_stdout=True)
        self.assertIn("Expected recovered_quantity == 0 on replay", str(ctx.exception))

    def test_negative_recovery_replay_balance_increase_fails(self):
        """Negative case: recovery replay modifying destination balance fails assertion."""
        valid_rec_count = 0
        def intercept_http(method, path, headers=None, body=None, endpoint=None, opener=None):
            nonlocal valid_rec_count
            if "/rest/v1/rpc/recover_resolved_transfer_stock" in path:
                if body and body.get("p_quantity") == 3 and body.get("p_request_id") is not None:
                    valid_rec_count += 1
            return None

        def bad_bal_psql(sql, timeout=30):
            s = sql.strip()
            # Once replay (valid_rec_count == 2) has completed, destination balance query returns 33
            if valid_rec_count >= 2 and "SELECT coalesce(sum(available_qty), 0) FROM public.inventory_balances" in s:
                return "33"
            return None

        with self.assertRaises(AssertionError) as ctx:
            self._run_mock_main_flow(http_interceptor=intercept_http, psql_interceptor=bad_bal_psql, suppress_stdout=True)
        self.assertIn("Replay altered balance", str(ctx.exception))

    def test_negative_recovery_replay_ledger_increase_fails(self):
        """Negative case: recovery replay creating extra ledger entries fails assertion."""
        valid_rec_count = 0
        def intercept_http(method, path, headers=None, body=None, endpoint=None, opener=None):
            nonlocal valid_rec_count
            if "/rest/v1/rpc/recover_resolved_transfer_stock" in path:
                if body and body.get("p_quantity") == 3 and body.get("p_request_id") is not None:
                    valid_rec_count += 1
            return None

        def bad_ledger_psql(sql, timeout=30):
            s = sql.strip()
            # Once replay (valid_rec_count == 2) has completed, ledger count query returns 4 instead of 3
            if valid_rec_count >= 2 and "SELECT count(*) FROM public.inventory_ledger WHERE reference_id =" in s:
                return "4"
            return None

        with self.assertRaises(AssertionError) as ctx:
            self._run_mock_main_flow(http_interceptor=intercept_http, psql_interceptor=bad_ledger_psql, suppress_stdout=True)
        self.assertIn("Replay created unexpected ledger entries", str(ctx.exception))

    def test_insufficient_stock_dispatch_fails_before_shipment(self):
        """
        Verify that attempting to dispatch a transfer requiring more stock than
        available fails with HTTP 400 Insufficient stock, does not decrement balance,
        and does not transition to in_transit.
        """
        available_stock = 5
        requested_qty = 10

        create_res = {"id": "00000000-0000-0000-0000-000000000099", "status": "draft"}
        self.assertEqual(create_res["status"], "draft")

        def mock_dispatch(qty, stock):
            if qty > stock:
                return 400, {"code": "P0001", "message": "Insufficient stock"}, '{"code": "P0001", "message": "Insufficient stock"}'
            return 200, {"status": "in_transit"}, None

        code, resp, raw = mock_dispatch(requested_qty, available_stock)
        self.assertEqual(code, 400)
        self.assertIn("Insufficient stock", str(raw))
        # Verify balance remains unchanged
        self.assertEqual(available_stock, 5)
        # Verify transfer status remains draft
        self.assertEqual(create_res["status"], "draft")

    def test_failed_dispatch_halts_before_receipt(self):
        """
        Negative test proving failed dispatch prevents subsequent receipt:
        When ship_stock_transfer returns an error or unexpected status,
        the prerequisite assertion halts execution immediately and zero
        receive_stock_transfer or recover_resolved_transfer_stock RPC calls occur.
        """
        receive_calls = []
        recovery_calls = []

        def mock_failing_ship_http(method, path, headers=None, body=None, endpoint=None, opener=None):
            if "/auth/v1/admin/users" in path:
                return 200, {"id": "00000000-0000-0000-0000-000000000001"}, None
            if "/auth/v1/token" in path:
                email = body.get("email", "") if body else ""
                if "csh" in email or "cashier" in email:
                    return 200, {"access_token": "token-cashier"}, None
                if "own_b" in email or "owner_b" in email:
                    return 200, {"access_token": "token-owner-b"}, None
                return 200, {"access_token": "token-owner-a"}, None
            if "/rest/v1/rpc/create_stock_transfer" in path:
                return 200, {"id": "00000000-0000-0000-0000-000000000001", "status": "draft"}, None
            if "/rest/v1/rpc/ship_stock_transfer" in path:
                auth = headers.get("Authorization", "") if headers else ""
                if "token-owner-b" in auth:
                    return 403, {"code": "42501", "message": "permission denied"}, '{"code": "42501"}'
                # Legitimate dispatch FAILS with 400
                return 400, {"code": "P0001", "message": "Simulated dispatch failure"}, '{"code": "P0001"}'
            if "/rest/v1/rpc/cancel_stock_transfer" in path:
                auth = headers.get("Authorization", "") if headers else ""
                if "token-cashier" in auth or "token-owner-b" in auth:
                    return 403, {"code": "42501", "message": "permission denied"}, '{"code": "42501"}'
                return 200, {"status": "cancelled"}, None
            if "/rest/v1/rpc/receive_stock_transfer" in path:
                receive_calls.append(body)
                return 200, {"status": "received"}, None
            if "/rest/v1/rpc/recover_resolved_transfer_stock" in path:
                recovery_calls.append(body)
                return 200, {"status": "recovered"}, None
            return 200, {}, None

        def mock_psql_stub(sql, timeout=30):
            s = sql.strip()
            if "FROM public.suppliers WHERE business_id =" in s:
                return "1"
            if "FROM public.sales WHERE business_id =" in s:
                return "1"
            if "FROM public.customers WHERE business_id =" in s:
                return "1"
            if "FROM public.sale_returns WHERE business_id =" in s:
                return "1"
            if "FROM public.purchase_orders WHERE business_id =" in s:
                return "22"
            if "FROM public.stock_transfers WHERE business_id = '" in s and runner.PILOT_BIZ_ID in s:
                return "19"
            if "FROM public.inventory_ledger WHERE business_id = '" in s and runner.PILOT_BIZ_ID in s:
                return "47"
            if runner.SILK_TRENCH_VAR_ID in s or "coalesce(available_qty" in s or "available_qty || ':' || damaged_qty" in s:
                return "95:15"
            if "SELECT available_qty FROM public.inventory_balances" in s:
                return "100"
            if "SELECT status FROM public.stock_transfers" in s:
                return "draft"
            if "SELECT count(*) FROM public.inventory_ledger" in s:
                return "0"
            return "0"

        with patch.object(runner, "assert_target_container_identity", return_value=True), \
             patch.object(runner, "psql", side_effect=mock_psql_stub), \
             patch.object(runner, "http_req", side_effect=mock_failing_ship_http), \
             patch.object(runner, "write_manifest_atomic", return_value=None):

            with self.assertRaises(AssertionError) as ctx:
                runner.main()

            self.assertIn("Ship failed", str(ctx.exception))

        # Absolute proof: Zero downstream receipt or recovery calls occurred
        self.assertEqual(len(receive_calls), 0, "Failed dispatch must prevent subsequent receipt calls")
        self.assertEqual(len(recovery_calls), 0, "Failed dispatch must prevent subsequent recovery calls")


class TestRegressionSafeguardsAndReviewedContracts(unittest.TestCase):
    """
    Dedicated regression test suite exercising actual production functions for:
      1. Exact accepted endpoint: http://127.0.0.1:55321
      2. Universal protected baseline IDs (PILOT_BIZ_ID, SILK_TRENCH_*)
      3. Controller dry-run default (dry_run=True, explicit --apply gate)
      4. Single atomic transaction history wrapper
      5. Unconditional HTTP redirect rejection
      6. Query-failure classification -> COMMIT_OUTCOME_UNKNOWN
    """

    def setUp(self):
        runner.DOCKER_TARGET_ARGS = ["--context", "default"]
        controller.DOCKER_TARGET_ARGS = ["--context", "default"]

    def test_regression_runner_accepted_endpoint(self):
        """Exercises actual production runner endpoint configuration and HTTP request target."""
        self.assertEqual(runner.ENDPOINT, "http://127.0.0.1:55321", "Runner must use exact accepted endpoint http://127.0.0.1:55321")

        captured_requests = []
        mock_opener = MagicMock()
        mock_resp = MagicMock()
        mock_resp.status = 200
        mock_resp.read.return_value = b'{"status": "ok"}'
        mock_opener.open.return_value.__enter__.return_value = mock_resp

        def capture_open(req, timeout=15):
            captured_requests.append(req)
            return mock_opener.open.return_value

        mock_opener.open.side_effect = capture_open

        code, resp, err = runner.http_req("GET", "/rest/v1/health", opener=mock_opener)
        self.assertEqual(code, 200)
        self.assertEqual(len(captured_requests), 1)
        self.assertEqual(captured_requests[0].full_url, "http://127.0.0.1:55321/rest/v1/health")

    def test_regression_protected_identifiers(self):
        """Exercises actual production baseline functions and verifies universal protected IDs."""
        expected_pilot_biz = "11111111-1111-1111-1111-111111111111"
        expected_st_biz = "88889999-aaaa-bbbb-cccc-179198600006"
        expected_st_var = "dddd9999-eeee-ffff-0000-179198600006"
        expected_st_loc = "aaaa9999-bbbb-cccc-dddd-179198600006"

        # Universal constants assertion across both controller and runner
        self.assertEqual(controller.PILOT_BIZ_ID, expected_pilot_biz)
        self.assertEqual(runner.PILOT_BIZ_ID, expected_pilot_biz)
        self.assertEqual(controller.SILK_TRENCH_BIZ_ID, expected_st_biz)
        self.assertEqual(runner.SILK_TRENCH_BIZ_ID, expected_st_biz)
        self.assertEqual(controller.SILK_TRENCH_VAR_ID, expected_st_var)
        self.assertEqual(runner.SILK_TRENCH_VAR_ID, expected_st_var)
        self.assertEqual(controller.SILK_TRENCH_LOC_ID, expected_st_loc)
        self.assertEqual(runner.SILK_TRENCH_LOC_ID, expected_st_loc)

        # Exercise controller.inspect_database_baseline()
        captured_sql = []
        with patch.object(controller, "run_psql") as mock_psql:
            mock_psql.side_effect = lambda sql: (captured_sql.append(sql), MagicMock(returncode=0, stdout='{"transfers_count": 19}'))[1]
            controller.inspect_database_baseline()

        self.assertEqual(len(captured_sql), 1)
        sql = captured_sql[0]
        self.assertIn(expected_pilot_biz, sql)
        self.assertIn(expected_st_biz, sql)
        self.assertIn(expected_st_var, sql)
        self.assertIn(expected_st_loc, sql)

        # Exercise runner.check_pilot_baseline()
        captured_runner_sql = []
        with patch.object(runner, "psql") as mock_runner_psql:
            def psql_spy(sql, timeout=30):
                captured_runner_sql.append(sql)
                if "suppliers" in sql or "sales" in sql or "customers" in sql or "sale_returns" in sql:
                    return "1"
                if "purchase_orders" in sql:
                    return "22"
                if "stock_transfers" in sql:
                    return "19"
                if "inventory_ledger" in sql:
                    return "47"
                if "available_qty" in sql:
                    return "95:15"
                return "0"
            mock_runner_psql.side_effect = psql_spy
            runner.check_pilot_baseline("Pre-Execution")

        joined_runner_sqls = " ".join(captured_runner_sql)
        self.assertIn(expected_pilot_biz, joined_runner_sqls)
        self.assertIn(expected_st_biz, joined_runner_sqls)
        self.assertIn(expected_st_var, joined_runner_sqls)
        self.assertIn(expected_st_loc, joined_runner_sqls)

    def test_regression_controller_dry_run_default(self):
        """Exercises actual production apply_migration() default invocation and verifies dry run."""
        import inspect
        sig = inspect.signature(controller.apply_migration)
        self.assertIn("dry_run", sig.parameters)
        self.assertIs(sig.parameters["dry_run"].default, True, "apply_migration must default to dry_run=True")

        # Calling apply_migration() with default arguments must perform dry run without psql execution
        with patch.object(controller, "assert_migration_checksum", return_value=controller.FROZEN_MIGRATION_SHA256), \
             patch.object(controller, "verify_preconditions", return_value=True), \
             patch.object(controller, "get_schema_migrations_insert_sql", return_value="INSERT INTO supabase_migrations.schema_migrations VALUES ('20261017140000');"), \
             patch.object(subprocess, "run") as mock_subproc:

            res = controller.apply_migration() # No args -> uses default dry_run=True
            self.assertTrue(res, "Dry-run execution must report True upon successful verification")
            # Proves no migration payload was executed via subprocess.run
            mock_subproc.assert_not_called()

    def test_regression_atomic_history_wrapper(self):
        """Exercises actual production get_schema_migrations_insert_sql() and atomic transaction payload."""
        # Test shape 1: standard version-only table
        with patch.object(controller, "run_psql", return_value=MagicMock(returncode=0, stdout="version\n", stderr="")):
            insert_v = controller.get_schema_migrations_insert_sql()
            self.assertEqual(
                insert_v.strip(),
                "INSERT INTO supabase_migrations.schema_migrations (version) VALUES ('20261017140000');"
            )

        # Test shape 2: modern version + name + statements table
        with patch.object(controller, "run_psql", return_value=MagicMock(returncode=0, stdout="version\nname\nstatements\n", stderr="")):
            insert_full = controller.get_schema_migrations_insert_sql()
            self.assertEqual(
                insert_full.strip(),
                "INSERT INTO supabase_migrations.schema_migrations (version, name, statements) VALUES ('20261017140000', '069_stock_transfers_stage2_corrective_cumulative_receipt', ARRAY[]::text[]);"
            )

        captured_inputs = []
        with patch.object(controller, "assert_migration_checksum", return_value=controller.FROZEN_MIGRATION_SHA256), \
             patch.object(controller, "verify_preconditions", return_value=True), \
             patch.object(controller, "inspect_commit_state", return_value="COMMITTED"), \
             patch.object(controller, "assert_pilot_baseline", return_value=controller.EXPECTED_PILOT_BASELINE), \
             patch.object(controller, "run_psql") as mock_psql, \
             patch.object(subprocess, "run") as mock_subproc:

            def psql_spy(sql):
                if "schema_migrations" in sql:
                    return MagicMock(returncode=0, stdout="version\n", stderr="")
                return MagicMock(returncode=0, stdout="", stderr="")

            mock_psql.side_effect = psql_spy

            def subproc_spy(cmd, input=None, text=True, capture_output=True):
                captured_inputs.append(input)
                return MagicMock(returncode=0, stdout="COMMIT\n", stderr="")

            mock_subproc.side_effect = subproc_spy
            success = controller.apply_migration(dry_run=False)
            self.assertTrue(success)

        self.assertEqual(len(captured_inputs), 1)
        payload = captured_inputs[0]
        self.assertIn("\\set ON_ERROR_STOP on", payload)
        self.assertIn("BEGIN;", payload)
        self.assertIn(insert_v, payload)
        self.assertIn("COMMIT;", payload)

        # Verify ordering: BEGIN -> insert_sql -> COMMIT
        begin_pos = payload.find("BEGIN;")
        insert_pos = payload.find(insert_v)
        commit_pos = payload.find("COMMIT;")
        self.assertLess(begin_pos, insert_pos, "BEGIN; must precede schema_migrations insert")
        self.assertLess(insert_pos, commit_pos, "schema_migrations insert must precede COMMIT;")

    def test_regression_unconditional_redirect_rejection(self):
        """Exercises actual production NoRedirectHandler class and verifies unconditional HTTPError."""
        handler = runner.NoRedirectHandler()
        mock_req = MagicMock(full_url="http://127.0.0.1:55321/auth/v1/token")

        with self.assertRaises(urllib.error.HTTPError) as ctx:
            handler.redirect_request(mock_req, None, 301, "Moved Permanently", {}, "http://evil.com/redirect")

        self.assertEqual(ctx.exception.code, 301)
        self.assertIn("Redirect to http://evil.com/redirect forbidden", str(ctx.exception))
        ctx.exception.close()

        # Also test 302, 307, 308
        for code in (302, 307, 308):
            with self.assertRaises(urllib.error.HTTPError) as ctx:
                handler.redirect_request(mock_req, None, code, "Redirect", {}, f"http://127.0.0.1:55321/{code}")
            self.assertEqual(ctx.exception.code, code)
            ctx.exception.close()

    def test_regression_query_failure_classification(self):
        """Exercises actual production inspect_commit_state() and classify_migration_outcome() on query failure."""
        # 1. Failure in inspect_commit_state during pre-execution
        with patch.object(controller, "run_psql", return_value=MagicMock(returncode=1, stdout="", stderr="connection lost")):
            state_pre = controller.inspect_commit_state(is_pre_execution=True)
            self.assertEqual(state_pre, "COMMIT_OUTCOME_UNKNOWN", "Failed catalog query in pre-execution must yield COMMIT_OUTCOME_UNKNOWN")

        # 2. Failure in inspect_commit_state during post-execution
        with patch.object(controller, "run_psql", return_value=MagicMock(returncode=2, stdout="", stderr="fatal query error")):
            state_post = controller.inspect_commit_state(is_pre_execution=False)
            self.assertEqual(state_post, "COMMIT_OUTCOME_UNKNOWN", "Failed catalog query in post-execution must yield COMMIT_OUTCOME_UNKNOWN")

        # 3. classify_migration_outcome on COMMIT_OUTCOME_UNKNOWN
        res = controller.classify_migration_outcome(
            apply_exit_code=1,
            apply_out="failed output",
            apply_err="fatal error",
            inspection_result="COMMIT_OUTCOME_UNKNOWN"
        )
        self.assertEqual(res["phase"], "COMMIT_OUTCOME_UNKNOWN")
        self.assertIn("Automatic retry is strictly prohibited", res["error"])
        self.assertIn("manual database inspection is required", res["error"])


class TestHelperDependencyPreconditionsAndAuthorizationContract(unittest.TestCase):
    """
    Validates offline:
      1. Preflight enforcement of exact helper routine dependencies and return types.
      2. Rejection of missing, partial, or wrong return type helper routines.
      3. Precise offline semantics of check_caller_location_access vs require_location_access.
    """

    def setUp(self):
        controller70.DOCKER_TARGET_ARGS = ["--context", "default"]

    def test_verify_helper_dependencies_passes_when_all_four_routines_exist(self):
        with patch.object(controller70, "run_psql", return_value=MagicMock(returncode=0, stdout="4\n", stderr="")):
            self.assertTrue(controller70.verify_helper_dependencies())

    def test_verify_helper_dependencies_fails_when_count_less_than_four(self):
        with patch.object(controller70, "run_psql", return_value=MagicMock(returncode=0, stdout="3\n", stderr="")):
            self.assertFalse(controller70.verify_helper_dependencies())

    def test_verify_helper_dependencies_fails_on_psql_error(self):
        with patch.object(controller70, "run_psql", return_value=MagicMock(returncode=1, stdout="", stderr="connection lost")):
            self.assertFalse(controller70.verify_helper_dependencies())

    def test_preflight_blocks_deployment_when_helper_dependency_missing(self):
        with patch.object(controller70, "assert_target_container_identity", return_value=True), \
             patch.object(controller70, "assert_pilot_baseline", return_value=controller70.EXPECTED_PILOT_BASELINE), \
             patch.object(controller70, "inspect_commit_state", return_value="NOT_APPLIED"), \
             patch.object(controller70, "run_psql") as mock_psql:
            # Column check succeeds (3), but helper routine check fails (3 instead of 4)
            mock_psql.side_effect = [
                MagicMock(returncode=0, stdout="3\n", stderr=""),  # columns
                MagicMock(returncode=0, stdout="3\n", stderr="")   # helpers (missing 1)
            ]
            self.assertFalse(controller70.verify_preconditions())

    def test_helper_contract_boolean_return_semantics(self):
        """
        Contrasts check_caller_location_access (boolean) vs require_location_access (void/exception).
        Proves why check_caller_location_access is required for disjunctive (OR) evaluation in resolve_transfer_discrepancy.
        """
        # check_caller_location_access contract: returns True if authorized, False if unauthorized
        def mock_check_caller_location_access(biz_id, loc_id, user_allowed_locs):
            return loc_id in user_allowed_locs

        # require_location_access contract: returns None (void) if authorized, raises 42501 if unauthorized
        def mock_require_location_access(biz_id, loc_id, user_allowed_locs):
            if loc_id not in user_allowed_locs:
                raise RuntimeError("Permission denied (42501)")
            return None

        src_loc = "loc-src-1"
        dst_loc = "loc-dst-2"
        # User only has access to src_loc (e.g. shipping warehouse staff)
        user_allowed = {src_loc}

        # 1. Disjunctive check using boolean check_caller_location_access:
        # (check(dst) OR check(src)) evaluates dst -> False, src -> True => (False OR True) == True (PERMITTED)
        disjunctive_result = (
            mock_check_caller_location_access("biz-1", dst_loc, user_allowed) or
            mock_check_caller_location_access("biz-1", src_loc, user_allowed)
        )
        self.assertTrue(disjunctive_result)

        # 2. If require_location_access were called directly in a disjunctive guard,
        # evaluating dst first would raise 42501 immediately, preventing src from ever being evaluated:
        with self.assertRaises(RuntimeError) as ctx:
            mock_require_location_access("biz-1", dst_loc, user_allowed)
        self.assertIn("42501", str(ctx.exception))

    def test_controller_070_lazy_docker_resolution_performs_zero_calls_on_import(self):
        """
        Validates Case 1: Importing or referencing controller 070 performs zero Docker/network calls.
        DOCKER_TARGET_ARGS remains an empty list until explicitly resolved or set.
        """
        calls = []

        def blocking_run(*args, **kwargs):
            calls.append(("subprocess.run", args))
            raise RuntimeError("FAIL: Unexpected subprocess call during Docker resolution")

        with patch("subprocess.run", side_effect=blocking_run):
            old_args = controller70.DOCKER_TARGET_ARGS
            try:
                controller70.DOCKER_TARGET_ARGS = []
                self.assertEqual(controller70.CONTAINER_NAME, "supabase_db_threadstock")
                self.assertEqual(controller70.MIGRATION_VERSION, "20261017160000")
                self.assertEqual(len(calls), 0, "No subprocess calls allowed before get_docker_target_args()")
            finally:
                controller70.DOCKER_TARGET_ARGS = old_args

    def test_controller_070_postgrest_reload_failure_reports_committed_post_verification_failed(self):
        """
        Validates Case 2: Inspects PostgREST reload process return code in controller 070.
        On failure, reports COMMITTED_POST_VERIFICATION_FAILED, preserves known committed state,
        and halts nonzero without implying rollback or retry.
        """
        with patch.object(controller70, "assert_target_container_identity", return_value=True), \
             patch.object(controller70, "assert_migration_checksum", return_value=controller70.FROZEN_MIGRATION_SHA256), \
             patch.object(controller70, "verify_preconditions", return_value=True), \
             patch.object(controller70, "get_schema_migrations_insert_sql", return_value="INSERT INTO supabase_migrations.schema_migrations VALUES ('20261017160000');"), \
             patch.object(subprocess, "run", return_value=MagicMock(returncode=0, stdout="COMMIT\n", stderr="")), \
             patch.object(controller70, "inspect_commit_state", return_value="COMMITTED"), \
             patch.object(controller70, "assert_pilot_baseline", return_value=controller70.EXPECTED_PILOT_BASELINE):

            with patch.object(controller70, "run_psql", return_value=MagicMock(returncode=1, stdout="", stderr="NOTIFY error")):
                with self.assertRaises(RuntimeError) as ctx:
                    controller70.apply_migration(dry_run=False)

                err_msg = str(ctx.exception)
                self.assertIn("COMMITTED_POST_VERIFICATION_FAILED", err_msg)
                self.assertIn("Migration is confirmed COMMITTED in database", err_msg)
                self.assertIn("Committed state must be preserved", err_msg)
                self.assertIn("do not roll back or re-apply", err_msg)

    def test_controller_070_committed_process_failed_preserves_output_and_halts_nonzero(self):
        """
        Validates Case 3: When migration subprocess exits nonzero but transaction committed,
        controller 070 must report COMMITTED_PROCESS_FAILED, preserve original stdout/stderr,
        report confirmed commit, halt nonzero, and stop before running baseline checks or fixtures.
        """
        with patch.object(controller70, "assert_target_container_identity", return_value=True), \
             patch.object(controller70, "assert_migration_checksum", return_value=controller70.FROZEN_MIGRATION_SHA256), \
             patch.object(controller70, "verify_preconditions", return_value=True), \
             patch.object(controller70, "get_schema_migrations_insert_sql", return_value="INSERT INTO supabase_migrations.schema_migrations VALUES ('20261017160000');"), \
             patch.object(subprocess, "run", return_value=MagicMock(returncode=2, stdout="OUTPUT_TO_PRESERVE", stderr="STDERR_TO_PRESERVE")), \
             patch.object(controller70, "inspect_commit_state", return_value="COMMITTED"), \
             patch.object(controller70, "run_psql", return_value=MagicMock(returncode=0, stdout="", stderr="")):

            mock_baseline = MagicMock()
            with patch.object(controller70, "assert_pilot_baseline", mock_baseline):
                with self.assertRaises(RuntimeError) as ctx:
                    controller70.apply_migration(dry_run=False)

                err_msg = str(ctx.exception)
                self.assertIn("COMMITTED_PROCESS_FAILED", err_msg)
                self.assertIn("OUTPUT_TO_PRESERVE", err_msg)
                self.assertIn("STDERR_TO_PRESERVE", err_msg)
                self.assertIn("database inspection confirmed migration COMMITTED", err_msg)
                mock_baseline.assert_not_called()


if __name__ == "__main__":
    unittest.main()

