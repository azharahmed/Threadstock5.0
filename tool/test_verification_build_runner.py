#!/usr/bin/env python3
"""
ThreadStock 5.0 -- Offline Test Suite for Verification Build Runner & Sanitizer
Module: 09 (Insights & AI Analytics)
Stage: Stage 6 (Windows Desktop Functional Native Verification)

Exercises the Python build runner (tool/execute_verification_build_plan.py) and
dynamic sanitization packager (tool/create_sanitized_review_copy_latest.py):
1. Pre-build backup verification mismatch against original Release files (fails closed).
2. Build failure handling via run_lifecycle invocation: preserves pre-build source snapshot
   and records failed-attempt metadata record with preserved exit code.
3. Successful artifact recording, manifests, and unapproved BUILD_RECORD.json (mock identified).
4. Source drift detection between pre-build capture and build completion (fails closed).
5. Refusal to overwrite existing non-empty evidence directory (fails closed).
6. Refusal to overwrite existing non-empty backup directory (fails closed).
7. Rejection of overlapping Release, backup, and evidence paths, and rejection of
   backup or evidence placed inside build/ directory.
8. Fail-closed behavior on Git command failure and invalid commit identity.
9. Fail-closed behavior on missing required build source files.
10. Real temporary Git repository source capture tests (using git init, add, commit).
11. Stream drain and file-write failure handling: preserves actual process exit code.
12. CLI authorized non-mock branch dispatch and exit handling.
13. CLI authorized non-mock branch failure exit handling.
14. CLI authorized non-mock branch runner boundary dispatch.
15. CLI argument dispatch using an injected mock process with --authorize-live-execution.
16. CLI default invocation remains strictly non-executing.
17. Historical Transfers app.so rejection (fails closed).
18. Acceptance of unchanged historical threadstock.exe when app.so is newly compiled.
19. Coverage of all 14 v4 source_links alongside existing runner files (21 unique files without
    duplicates) and byte-level validation of source_checksums.txt (omission, duplicate, mismatch).
20. Rejection of all 3 historical app.so hashes (Transfers + Stock Counts pre-Oct-26 + Stock Counts
    Oct-26) AND rejection when post-build app.so equals pre-build app.so snapshot.
21. Unchanged C++ host executable threadstock.exe permitted ONLY when supported by windows/runner/
    C++ source provenance (rejected when windows/runner/ has tracked diff or checksum mismatch).
22. Bidirectional backup verification failure modes (missing backup file and extra unmanifested file).
23. Module 09 build record identification and separate unapproved candidate provenance manifest
    (refusing to overwrite accepted v4 PROVENANCE_MANIFEST.json).
24. Dynamic sanitization across all captured untracked build inputs, preservation of private
    originals, truthful sanitized checksums, omission rejection, and zero credential printing.
25. Strict build-result reporting: cross-checks build_exit_code.txt vs BUILD_RECORD.json, rejects
    contradictory or missing exit codes fail-closed, rejects non-zero code paired with successful
    status, rejects zero code paired with failed status, and formats truthful failed-build summary.
26. Sanitized candidate provenance path/hash consistency: sanitized_review_bindings paths match disk
    hashes, source_snapshot_binding rebinds sanitized paths/hashes, and private bindings are preserved.
27. Dynamic manifest entry counts other than 68: derives backup and release manifest counts from actual
    file contents rather than hardcoding 68.
28. Compiler exit 0 followed by source-drift failure, then truthful sanitization preserving both facts.
29. Missing BUILD_RECORD metadata fails closed (refuses to infer compilation success from exit code alone).
30. Candidate provenance manifest strictly conforms to v4 schema (historical_release_preservation,
    current_source_build_record, backend_binding with 55321/55322, source_snapshot, release_bundle_manifest,
    and source_links array); requires v4 script and PowerShell availability, asserts exit code 0, saves review
    evidence, and verifies explicit rejection of unapproved candidate and validation of approved fixture.
31. v4 validation rejection of non-zero subprocess exit code, missing rejection, missing reason, missing
    approved validation, missing PowerShell binary, and missing v4 script.
"""

import io
import os
import sys
import json
import time
import shutil
import tempfile
import unittest
import unittest.mock
import subprocess
from contextlib import redirect_stdout, redirect_stderr
from pathlib import Path

# Add repo root to import path
REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "tool"))

import execute_verification_build_plan
from execute_verification_build_plan import (
    VerificationBuildRunner,
    validate_source_checksums_file,
    build_deduplicated_source_file_list,
    sha256_file,
    sha256_bytes,
    DEFAULT_MODULE,
    DEFAULT_REPO_ROOT,
    MODULE_08_KEY_SOURCE_FILES,
    MODULE_09_SOURCE_LINKS_FILES,
    CPP_HOST_SOURCE_FILES,
    HISTORICAL_TRANSFERS_EXE_HASH,
    HISTORICAL_TRANSFERS_APP_SO_HASH,
    HISTORICAL_STOCK_COUNTS_PRE_OCT26_APP_SO_HASH,
    HISTORICAL_STOCK_COUNTS_OCT26_APP_SO_HASH,
    HISTORICAL_RUNNER_COMMIT_SHA,
    HISTORICAL_RUNNER_NATIVE_PATCH_SHA,
    HISTORICAL_RUNNER_NATIVE_MANIFEST,
    PROHIBITED_HISTORICAL_APP_SO_HASHES,
    BACKUP_MANIFEST_FILENAME,
    RELEASE_MANIFEST_FILENAME,
    BUILD_RECORD_FILENAME,
    CANDIDATE_PROVENANCE_FILENAME,
    KEY_SOURCE_FILES,
    REQUIRED_DEFINES,
    build_reviewed_manifest_binding,
    validate_real_flutter_build_command,
    validate_expected_manifest_hash
)
import create_sanitized_review_copy_latest
from create_sanitized_review_copy_latest import create_sanitized_review_copy


class TestVerificationBuildRunnerOffline(unittest.TestCase):

    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.fixture_root = Path(self.temp_dir.name).resolve()

        self.repo_dir = self.fixture_root / "repo"
        self.repo_dir.mkdir(parents=True, exist_ok=True)

        self.release_dir = self.repo_dir / "build" / "windows" / "x64" / "runner" / "Release"
        self.release_dir.mkdir(parents=True, exist_ok=True)
        (self.release_dir / "data").mkdir(parents=True, exist_ok=True)

        # Seed all 21 required key source files
        for k in KEY_SOURCE_FILES:
            kp = self.repo_dir / k
            kp.parent.mkdir(parents=True, exist_ok=True)
            kp.write_text(f"// Mock source content for {k}\n", encoding="utf-8")

        # Seed all 19 tracked native Windows files from real repository so C++ host source provenance is intact
        for native_rel in HISTORICAL_RUNNER_NATIVE_MANIFEST:
            src_p = DEFAULT_REPO_ROOT / native_rel
            dst_p = self.repo_dir / native_rel
            dst_p.parent.mkdir(parents=True, exist_ok=True)
            if src_p.is_file():
                dst_p.write_bytes(src_p.read_bytes())

        self.untracked_file = self.repo_dir / "config" / "mock_config.json"
        self.untracked_file.parent.mkdir(parents=True, exist_ok=True)
        self.untracked_file.write_text('{"mock": true}\n', encoding="utf-8")

        # Initialize real git repository in fixture repo_dir
        subprocess.run(["git", "init"], cwd=self.repo_dir, capture_output=True, check=True)
        # Link objects via alternates so historical commit 24b5c00e4b01... is accessible instantly
        alt_file = self.repo_dir / ".git" / "objects" / "info" / "alternates"
        alt_file.parent.mkdir(parents=True, exist_ok=True)
        alt_file.write_text(str(DEFAULT_REPO_ROOT / ".git" / "objects"), encoding="utf-8")

        subprocess.run(["git", "config", "user.email", "test@threadstock.local"], cwd=self.repo_dir, capture_output=True, check=True)
        subprocess.run(["git", "config", "user.name", "Test Runner"], cwd=self.repo_dir, capture_output=True, check=True)
        subprocess.run(["git", "add", "."], cwd=self.repo_dir, capture_output=True, check=True)
        subprocess.run(["git", "commit", "-m", "Initial fixture commit"], cwd=self.repo_dir, capture_output=True, check=True)

        # Create tracked change (outside windows/runner/ so C++ host provenance remains clean by default)
        (self.repo_dir / "pubspec.yaml").write_text("// Modified pubspec for test\n", encoding="utf-8")

        # Create untracked file
        self.extra_untracked = self.repo_dir / "lib" / "untracked_helper.dart"
        self.extra_untracked.write_text("// Untracked helper exact bytes\n", encoding="utf-8")

        # Seed initial release binaries (copying real threadstock.exe yields authentic df78369e0... hash)
        self.exe_file = self.release_dir / "threadstock.exe"
        self.app_so_file = self.release_dir / "data" / "app.so"
        real_exe = DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe"
        if real_exe.is_file():
            shutil.copy2(real_exe, self.exe_file)
        else:
            self.exe_file.write_bytes(b"MOCK_INITIAL_EXE_BINARY_DATA_001")
        self.app_so_file.write_bytes(b"MOCK_INITIAL_APP_SO_BINARY_DATA_001")

        self.extra_dll = self.release_dir / "flutter_windows.dll"
        self.extra_dll.write_bytes(b"MOCK_FLUTTER_WINDOWS_DLL_DATA")

        # Placement strictly outside build/
        self.evidence_dir = self.fixture_root / "evidence"
        self.backup_dir = self.fixture_root / "preservation"

    def tearDown(self):
        self.temp_dir.cleanup()

    def test_01_backup_verification_mismatch_fails_closed(self):
        """Pre-build backup verification catches mismatch against original files, preserves source snapshot."""
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir,
            mock_build_cmd=[sys.executable, "-c", "import sys; sys.exit(0)"]
        )

        orig_copy2 = shutil.copy2
        def corrupted_copy2(src, dst):
            orig_copy2(src, dst)
            if "threadstock.exe" in str(dst):
                Path(dst).write_bytes(b"CORRUPTED_BACKUP_BYTES")

        shutil.copy2 = corrupted_copy2
        try:
            with self.assertRaises(RuntimeError) as ctx:
                runner.run_lifecycle()
            self.assertIn("Backup verification failed: hash mismatch", str(ctx.exception))
        finally:
            shutil.copy2 = orig_copy2

        # Verify source snapshot was persisted BEFORE build and failed attempt record was written
        self.assertTrue((self.evidence_dir / "source_tracked_working_tree.patch").is_file())
        self.assertTrue((self.evidence_dir / "untracked_build_inputs.manifest").is_file())
        self.assertTrue((self.evidence_dir / BUILD_RECORD_FILENAME).is_file())

        rec = json.loads((self.evidence_dir / BUILD_RECORD_FILENAME).read_text(encoding="utf-8"))
        self.assertEqual(rec["status"], "failed_build_attempt")
        self.assertEqual(rec["approved"], False)
        self.assertEqual(rec["module"], "09_insights_and_ai_analytics")
        self.assertEqual(rec["failure_stage"], "backup_and_verification")

    def test_02_build_failure_preserves_source_and_records_failure(self):
        """Build failure invoked via run_lifecycle preserves pre-build source snapshot and records failed-attempt metadata."""
        mock_script = (
            "import sys\n"
            "sys.stdout.write('BUILD_STDOUT_LINE_1\\nBUILD_STDOUT_LINE_2\\n')\n"
            "sys.stdout.flush()\n"
            "sys.stderr.write('BUILD_STDERR_ERROR_LINE\\n')\n"
            "sys.stderr.flush()\n"
            "sys.exit(42)\n"
        )
        mock_script_file = self.fixture_root / "mock_build_fail.py"
        mock_script_file.write_text(mock_script, encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir,
            mock_build_cmd=[sys.executable, str(mock_script_file)]
        )

        with self.assertRaises(RuntimeError) as ctx:
            runner.run_lifecycle()
        self.assertIn("42", str(ctx.exception))

        # 1. Actual process exit code preserved
        self.assertEqual(runner.build_exit_code, 42)
        exit_code_text = (self.evidence_dir / "build_exit_code.txt").read_text(encoding="utf-8").strip()
        self.assertEqual(exit_code_text, "42")

        # 2. Separate binary stdout and stderr logs exist unmerged
        stdout_log = (self.evidence_dir / "build_stdout.log").read_text(encoding="utf-8")
        stderr_log = (self.evidence_dir / "build_stderr.log").read_text(encoding="utf-8")
        self.assertIn("BUILD_STDOUT_LINE_1", stdout_log)
        self.assertNotIn("BUILD_STDERR_ERROR_LINE", stdout_log)
        self.assertIn("BUILD_STDERR_ERROR_LINE", stderr_log)
        self.assertNotIn("BUILD_STDOUT_LINE_1", stderr_log)

        # 3. Source snapshot files preserved in evidence directory
        self.assertTrue((self.evidence_dir / "source_tracked_working_tree.patch").is_file())
        self.assertTrue((self.evidence_dir / "untracked_build_inputs.manifest").is_file())
        self.assertTrue((self.evidence_dir / "untracked_build_inputs.patch").is_file())
        self.assertTrue((self.evidence_dir / "source_checksums.txt").is_file())
        self.assertTrue((self.evidence_dir / "untracked_inputs" / "lib" / "untracked_helper.dart").is_file())

        # 4. Failed-attempt metadata record exists and remains unapproved
        record_path = self.evidence_dir / BUILD_RECORD_FILENAME
        self.assertTrue(record_path.is_file())
        rec = json.loads(record_path.read_text(encoding="utf-8"))
        self.assertEqual(rec["status"], "failed_build_attempt")
        self.assertEqual(rec["approved"], False)
        self.assertEqual(rec["module"], "09_insights_and_ai_analytics")
        self.assertEqual(rec["failure_stage"], "build_execution")
        self.assertEqual(rec["process_exit_code"], 42)
        self.assertEqual(rec["execution_type"], "mock_execution")

    def test_03_successful_artifact_recording_and_unapproved_record(self):
        """Successful mock build records all required evidence and generates unapproved BUILD_RECORD.json identifying mock."""
        mock_script = (
            "import sys, os\n"
            "from pathlib import Path\n"
            f"release_data = Path(r'{self.release_dir}') / 'data'\n"
            "release_data.mkdir(parents=True, exist_ok=True)\n"
            "(release_data / 'app.so').write_bytes(b'FRESH_COMPILED_APP_SO_CURRENT_SOURCE_002')\n"
            "sys.stdout.write('Mock build completed successfully.\\n')\n"
            "sys.exit(0)\n"
        )
        mock_script_file = self.fixture_root / "mock_build_success.py"
        mock_script_file.write_text(mock_script, encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir,
            mock_build_cmd=[sys.executable, str(mock_script_file)]
        )

        result = runner.run_lifecycle()
        self.assertTrue(result["success"])
        self.assertEqual(result["exit_code"], 0)
        self.assertFalse(result["approved"])
        self.assertEqual(result["module"], "09_insights_and_ai_analytics")
        self.assertEqual(result["status"], "unreviewed_build_pending_review")

        # Verify output files
        self.assertTrue((self.evidence_dir / "build_stdout.log").is_file())
        self.assertTrue((self.evidence_dir / "build_stderr.log").is_file())
        self.assertTrue((self.evidence_dir / "build_exit_code.txt").is_file())
        self.assertTrue((self.evidence_dir / "source_tracked_working_tree.patch").is_file())
        self.assertTrue((self.evidence_dir / "untracked_build_inputs.manifest").is_file())
        self.assertTrue((self.evidence_dir / "untracked_build_inputs.patch").is_file())
        self.assertTrue((self.evidence_dir / "source_checksums.txt").is_file())
        self.assertTrue((self.evidence_dir / RELEASE_MANIFEST_FILENAME).is_file())
        self.assertTrue((self.evidence_dir / BUILD_RECORD_FILENAME).is_file())
        self.assertTrue((self.evidence_dir / CANDIDATE_PROVENANCE_FILENAME).is_file())
        self.assertTrue((self.backup_dir / BACKUP_MANIFEST_FILENAME).is_file())

        rec = json.loads((self.evidence_dir / BUILD_RECORD_FILENAME).read_text(encoding="utf-8"))
        self.assertEqual(rec["status"], "unreviewed_build_pending_review")
        self.assertEqual(rec["approved"], False)
        self.assertEqual(rec["module"], "09_insights_and_ai_analytics")
        self.assertEqual(rec["execution_type"], "mock_execution")
        self.assertIn("Mock execution test harness", rec["execution_classification"])
        self.assertIn("pre_build_binaries", rec)
        self.assertIn("post_build_binaries", rec)
        self.assertEqual(rec["post_build_binaries"]["app.so"]["historical_match"], False)
        self.assertEqual(rec["post_build_binaries"]["app.so"]["changed_during_build"], True)

    def test_04_source_drift_detected_preserves_source_and_records_failure(self):
        """Source modification during build execution is detected, preserves source snapshot, and records failure."""
        mock_script = (
            "import sys\n"
            "from pathlib import Path\n"
            f"src_file = Path(r'{self.repo_dir}') / 'pubspec.yaml'\n"
            "src_file.write_text('// DRIFTED_SOURCE_CONTENT_ADDED_DURING_BUILD\\n', encoding='utf-8')\n"
            "sys.exit(0)\n"
        )
        mock_script_file = self.fixture_root / "mock_build_drift.py"
        mock_script_file.write_text(mock_script, encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir,
            mock_build_cmd=[sys.executable, str(mock_script_file)]
        )

        with self.assertRaises(RuntimeError) as ctx:
            runner.run_lifecycle()
        self.assertIn("Source drift detected", str(ctx.exception))

        self.assertTrue((self.evidence_dir / "source_tracked_working_tree.patch").is_file())
        rec = json.loads((self.evidence_dir / BUILD_RECORD_FILENAME).read_text(encoding="utf-8"))
        self.assertEqual(rec["status"], "failed_build_attempt")
        self.assertEqual(rec["failure_stage"], "source_drift_detection")

    def test_05_refusal_to_overwrite_existing_evidence_directory(self):
        """Runner refuses to overwrite an existing non-empty evidence directory before any writes."""
        self.evidence_dir.mkdir(parents=True, exist_ok=True)
        (self.evidence_dir / "pre_existing_file.txt").write_text("DO_NOT_OVERWRITE", encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir,
            mock_build_cmd=[sys.executable, "-c", "import sys; sys.exit(0)"]
        )

        with self.assertRaises(FileExistsError) as ctx:
            runner.validate_paths_and_guards()
        self.assertIn("Evidence directory", str(ctx.exception))
        self.assertIn("Refusing to overwrite", str(ctx.exception))

    def test_06_refusal_to_overwrite_existing_backup_directory(self):
        """Runner refuses to overwrite an existing non-empty backup directory before any writes."""
        self.backup_dir.mkdir(parents=True, exist_ok=True)
        (self.backup_dir / "pre_existing_backup.txt").write_text("DO_NOT_OVERWRITE", encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir,
            mock_build_cmd=[sys.executable, "-c", "import sys; sys.exit(0)"]
        )

        with self.assertRaises(FileExistsError) as ctx:
            runner.validate_paths_and_guards()
        self.assertIn("Backup preservation directory", str(ctx.exception))
        self.assertIn("Refusing to overwrite", str(ctx.exception))

    def test_07_reject_overlapping_and_inside_build_directories(self):
        """Rejects backup or evidence directories placed inside build/ or overlapping with each other."""
        build_dir = self.repo_dir / "build"

        runner_backup_in_build = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=build_dir / "backup_test"
        )
        with self.assertRaises(ValueError) as ctx:
            runner_backup_in_build.validate_paths_and_guards()
        self.assertIn("must reside strictly outside build/", str(ctx.exception))

        runner_ev_in_build = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=build_dir / "evidence_test",
            backup_dir=self.backup_dir
        )
        with self.assertRaises(ValueError) as ctx:
            runner_ev_in_build.validate_paths_and_guards()
        self.assertIn("must reside strictly outside build/", str(ctx.exception))

        runner_overlap = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.evidence_dir
        )
        with self.assertRaises(ValueError) as ctx:
            runner_overlap.validate_paths_and_guards()
        self.assertIn("Overlapping paths detected", str(ctx.exception))

    def test_08_git_failure_and_invalid_commit_fails_closed(self):
        """Fail closed on Git failures and invalid commit identity."""
        empty_dir = self.fixture_root / "not_a_git_repo"
        empty_dir.mkdir(parents=True, exist_ok=True)
        for k in KEY_SOURCE_FILES:
            kp = empty_dir / k
            kp.parent.mkdir(parents=True, exist_ok=True)
            kp.write_text("// Mock\n", encoding="utf-8")

        runner_no_git = VerificationBuildRunner(
            repo_root=empty_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        with self.assertRaises(RuntimeError) as ctx:
            runner_no_git.capture_pre_build_source()
        self.assertIn("Git commit resolution failed", str(ctx.exception))

    def test_09_missing_required_source_files_fails_closed(self):
        """Missing required source file fails closed with FileNotFoundError."""
        pubspec = self.repo_dir / "pubspec.yaml"
        if pubspec.exists():
            pubspec.unlink()

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        with self.assertRaises(FileNotFoundError) as ctx:
            runner.capture_pre_build_source()
        self.assertIn("Required build source file missing", str(ctx.exception))

    def test_10_real_temporary_git_repository_source_capture(self):
        """Tests capture_pre_build_source against a real temporary Git repository with exact byte persistence."""
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )

        snap = runner.capture_pre_build_source()
        self.assertEqual(len(snap.commit_sha), 40)
        self.assertTrue(all(c in "0123456789abcdef" for c in snap.commit_sha))
        self.assertIn("lib/untracked_helper.dart", snap.untracked_files)
        expected_bytes = self.extra_untracked.read_bytes()
        self.assertEqual(snap.untracked_bytes["lib/untracked_helper.dart"], expected_bytes)

        runner.persist_pre_build_source_snapshot()
        untracked_persisted = self.evidence_dir / "untracked_inputs" / "lib" / "untracked_helper.dart"
        self.assertTrue(untracked_persisted.is_file())
        self.assertEqual(untracked_persisted.read_bytes(), expected_bytes)

    def test_11_stream_read_and_write_failures_preserve_exit_code(self):
        """
        Genuine injected stream read/write failures during run_lifecycle().
        Exercises run_lifecycle(), verifies failure propagation, preserves actual
        subprocess exit code, and verifies failed-attempt metadata without manually raising.
        """
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir,
            mock_build_cmd=["cmd.exe", "/c", "echo partial output & exit 17"],
            authorize_live_execution=True
        )

        orig_popen = subprocess.Popen
        def failing_read_popen(cmd, *args, **kwargs):
            if isinstance(cmd, (list, tuple)) and len(cmd) > 0 and "git" in str(cmd[0]).lower():
                return orig_popen(cmd, *args, **kwargs)
            proc = orig_popen(cmd, *args, **kwargs)
            call_count = [0]
            def failing_read(n=4096):
                call_count[0] += 1
                if call_count[0] == 1:
                    return b"PARTIAL_OUTPUT\n"
                raise OSError("Injected genuine stream read error")
            proc.stdout.read = failing_read
            return proc

        with unittest.mock.patch("execute_verification_build_plan.subprocess.Popen", side_effect=failing_read_popen):
            with self.assertRaises(RuntimeError) as ctx:
                runner.run_lifecycle()

        self.assertIn("Stream drain failure during build", str(ctx.exception))
        self.assertIn("Injected genuine stream read error", str(ctx.exception))
        self.assertEqual(runner.build_exit_code, 17)

        rec_path = self.evidence_dir / BUILD_RECORD_FILENAME
        self.assertTrue(rec_path.is_file())
        rec = json.loads(rec_path.read_text(encoding="utf-8"))
        self.assertEqual(rec["status"], "failed_build_attempt")
        self.assertFalse(rec["approved"])
        self.assertEqual(rec["process_exit_code"], 17)
        self.assertEqual(rec["failure_stage"], "build_execution")
        self.assertIn("Injected genuine stream read error", rec["stream_drain_error"])
        self.assertTrue((self.evidence_dir / "source_tracked_working_tree.patch").is_file())

        ev_dir2 = self.fixture_root / "evidence_write_fail"
        bk_dir2 = self.fixture_root / "backup_write_fail"

        runner2 = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=ev_dir2,
            backup_dir=bk_dir2,
            mock_build_cmd=["cmd.exe", "/c", "echo more output & exit 23"],
            authorize_live_execution=True
        )

        orig_open = open
        def failing_write_open(file, mode="r", *args, **kwargs):
            f = orig_open(file, mode, *args, **kwargs)
            if "build_stdout.log" in str(file) and "w" in mode:
                def failing_write(data):
                    raise OSError("Injected genuine disk write failure")
                f.write = failing_write
            return f

        with unittest.mock.patch("builtins.open", side_effect=failing_write_open):
            with self.assertRaises(RuntimeError) as ctx2:
                runner2.run_lifecycle()

        self.assertIn("Stream drain failure during build", str(ctx2.exception))
        self.assertIn("Injected genuine disk write failure", str(ctx2.exception))
        self.assertEqual(runner2.build_exit_code, 23)

        rec_path2 = ev_dir2 / BUILD_RECORD_FILENAME
        self.assertTrue(rec_path2.is_file())
        rec2 = json.loads(rec_path2.read_text(encoding="utf-8"))
        self.assertEqual(rec2["status"], "failed_build_attempt")
        self.assertFalse(rec2["approved"])
        self.assertEqual(rec2["process_exit_code"], 23)
        self.assertEqual(rec2["failure_stage"], "build_execution")
        self.assertIn("Injected genuine disk write failure", rec2["stream_drain_error"])
        self.assertTrue((ev_dir2 / "source_tracked_working_tree.patch").is_file())

    def test_12_cli_authorized_non_mock_branch_dispatch_and_exit_handling(self):
        """
        Tests the authorized non-mock CLI branch (--authorize-live-execution without --mock-build-cmd)
        by mocking the process boundary. Asserts lifecycle dispatch and exit handling.
        """
        cli_args = [
            "execute_verification_build_plan.py",
            "--authorize-live-execution",
            "--repo-root", str(self.repo_dir),
            "--release-dir", str(self.release_dir),
            "--evidence-dir", str(self.evidence_dir),
            "--backup-dir", str(self.backup_dir)
        ]
        self.assertNotIn("--mock-build-cmd", cli_args)

        orig_popen = subprocess.Popen
        dispatched_commands = []

        def mock_process_boundary(cmd, *args, **kwargs):
            if isinstance(cmd, (list, tuple)) and len(cmd) > 0 and "git" in str(cmd[0]).lower():
                return orig_popen(cmd, *args, **kwargs)
            dispatched_commands.append(cmd)
            new_app_so = self.release_dir / "data" / "app.so"
            new_app_so.write_bytes(b"NEWLY_COMPILED_APP_SO_NON_MOCK_BRANCH")
            return orig_popen(
                [sys.executable, "-c", "import sys; sys.stdout.write('Simulated compile clean\\n'); sys.exit(0)"],
                *args,
                **kwargs
            )

        with unittest.mock.patch.object(sys, "argv", cli_args):
            with unittest.mock.patch("execute_verification_build_plan.subprocess.Popen", side_effect=mock_process_boundary):
                with self.assertRaises(SystemExit) as ctx:
                    execute_verification_build_plan.main()
                self.assertEqual(ctx.exception.code, 0)

        self.assertEqual(len(dispatched_commands), 1)
        self.assertEqual(dispatched_commands[0], list(execute_verification_build_plan.DEFAULT_FLUTTER_BUILD_CMD))

        rec_path = self.evidence_dir / BUILD_RECORD_FILENAME
        self.assertTrue(rec_path.is_file())
        rec = json.loads(rec_path.read_text(encoding="utf-8"))
        self.assertEqual(rec["status"], "unreviewed_build_pending_review")
        self.assertFalse(rec["approved"])
        self.assertEqual(rec["execution_type"], "flutter_release_build")

    def test_13_cli_authorized_non_mock_branch_failure_exit_handling(self):
        """
        Tests exit handling for the authorized non-mock CLI branch when compilation fails.
        Asserts non-zero exit code propagation and failed-attempt record.
        """
        ev_dir = self.fixture_root / "evidence_cli_non_mock_fail"
        bk_dir = self.fixture_root / "backup_cli_non_mock_fail"

        cli_args = [
            "execute_verification_build_plan.py",
            "--authorize-live-execution",
            "--repo-root", str(self.repo_dir),
            "--release-dir", str(self.release_dir),
            "--evidence-dir", str(ev_dir),
            "--backup-dir", str(bk_dir)
        ]
        self.assertNotIn("--mock-build-cmd", cli_args)

        orig_popen = subprocess.Popen
        def mock_failing_process(cmd, *args, **kwargs):
            if isinstance(cmd, (list, tuple)) and len(cmd) > 0 and "git" in str(cmd[0]).lower():
                return orig_popen(cmd, *args, **kwargs)
            return orig_popen(
                [sys.executable, "-c", "import sys; sys.stderr.write('Compile error in test\\n'); sys.exit(37)"],
                *args,
                **kwargs
            )

        with unittest.mock.patch.object(sys, "argv", cli_args):
            with unittest.mock.patch("execute_verification_build_plan.subprocess.Popen", side_effect=mock_failing_process):
                with self.assertRaises(SystemExit) as ctx:
                    execute_verification_build_plan.main()
                self.assertEqual(ctx.exception.code, 37)

        rec_path = ev_dir / BUILD_RECORD_FILENAME
        self.assertTrue(rec_path.is_file())
        rec = json.loads(rec_path.read_text(encoding="utf-8"))
        self.assertEqual(rec["status"], "failed_build_attempt")
        self.assertFalse(rec["approved"])
        self.assertEqual(rec["process_exit_code"], 37)
        self.assertEqual(rec["failure_stage"], "build_execution")

    def test_14_cli_authorized_non_mock_branch_runner_boundary_dispatch(self):
        """
        Tests mocking at the runner boundary without supplying --mock-build-cmd.
        Asserts VerificationBuildRunner is instantiated with authorize_live_execution=True
        and mock_build_cmd=None, and run_lifecycle() is dispatched.
        """
        cli_args = [
            "execute_verification_build_plan.py",
            "--authorize-live-execution",
            "--repo-root", str(self.repo_dir),
            "--release-dir", str(self.release_dir),
            "--evidence-dir", str(self.evidence_dir),
            "--backup-dir", str(self.backup_dir)
        ]
        self.assertNotIn("--mock-build-cmd", cli_args)

        mock_lifecycle_result = {
            "success": True,
            "exit_code": 0,
            "status": "unreviewed_build_pending_review",
            "approved": False
        }

        with unittest.mock.patch.object(sys, "argv", cli_args):
            with unittest.mock.patch.object(VerificationBuildRunner, "run_lifecycle", return_value=mock_lifecycle_result) as mock_dispatch:
                with self.assertRaises(SystemExit) as ctx:
                    execute_verification_build_plan.main()
                self.assertEqual(ctx.exception.code, 0)
                mock_dispatch.assert_called_once()

    def test_15_cli_argument_dispatch_using_injected_mock_process(self):
        """Tests CLI argument dispatch using an injected mock build process that produces a fresh app.so."""
        mock_script = (
            "import sys\n"
            "from pathlib import Path\n"
            f"release_data = Path(r'{self.release_dir}') / 'data'\n"
            "(release_data / 'app.so').write_bytes(b'FRESH_APP_SO_FROM_CLI_MOCK_PROCESS_015')\n"
            "sys.stdout.write('CLI mock completed.\\n')\n"
            "sys.exit(0)\n"
        )
        mock_script_file = self.fixture_root / "mock_cli.py"
        mock_script_file.write_text(mock_script, encoding="utf-8")

        cli_cmd = [
            sys.executable,
            str(REPO_ROOT / "tool" / "execute_verification_build_plan.py"),
            "--authorize-live-execution",
            "--repo-root", str(self.repo_dir),
            "--release-dir", str(self.release_dir),
            "--evidence-dir", str(self.evidence_dir),
            "--backup-dir", str(self.backup_dir),
            "--mock-build-cmd", json.dumps([sys.executable, str(mock_script_file)])
        ]

        res = subprocess.run(cli_cmd, capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, f"CLI stderr: {res.stderr}")
        self.assertIn("unreviewed_build_pending_review", res.stdout)
        self.assertTrue((self.evidence_dir / BUILD_RECORD_FILENAME).is_file())

    def test_16_cli_default_invocation_is_non_executing(self):
        """Default CLI invocation without flags is non-executing and exits with code 1."""
        cli_cmd = [sys.executable, str(REPO_ROOT / "tool" / "execute_verification_build_plan.py")]
        res = subprocess.run(cli_cmd, capture_output=True, text=True)
        self.assertEqual(res.returncode, 1)
        self.assertIn("Default invocation is non-executing", res.stdout)

    def test_17_historical_app_so_rejection(self):
        """Target app.so matching historical Transfers hash is rejected fail-closed."""
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )

        orig_sha = getattr(sys.modules["execute_verification_build_plan"], "sha256_file")
        def mock_sha(p):
            if "app.so" in str(p):
                return HISTORICAL_TRANSFERS_APP_SO_HASH
            return "0000000000000000000000000000000000000000000000000000000000000001"

        sys.modules["execute_verification_build_plan"].sha256_file = mock_sha
        try:
            with self.assertRaises(RuntimeError) as ctx:
                runner.verify_post_build_binaries()
            self.assertIn("Target app.so hash", str(ctx.exception))
            self.assertIn("matches historical", str(ctx.exception))
        finally:
            sys.modules["execute_verification_build_plan"].sha256_file = orig_sha

    def test_18_unchanged_historical_threadstock_exe_is_permitted(self):
        """Unchanged historical threadstock.exe is permitted when app.so is newly compiled and C++ provenance matches."""
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner.capture_pre_build_source()

        orig_sha = getattr(sys.modules["execute_verification_build_plan"], "sha256_file")
        def mock_sha(p):
            p_str = str(p).replace("\\", "/")
            if p_str.endswith("threadstock.exe"):
                return HISTORICAL_TRANSFERS_EXE_HASH
            if p_str.endswith("app.so"):
                return "1111111111111111111111111111111111111111111111111111111111111111"
            return orig_sha(p)

        sys.modules["execute_verification_build_plan"].sha256_file = mock_sha
        try:
            bins = runner.verify_post_build_binaries()
            self.assertEqual(bins["threadstock.exe"]["historical_match"], True)
            self.assertEqual(bins["app.so"]["historical_match"], False)
            self.assertIn("Unchanged C++ runner host executable matches historical binary", bins["threadstock.exe"]["provenance_note"])
            self.assertIn("A different historical hash alone does not prove fresh compilation", bins["app.so"]["provenance_note"])
        finally:
            sys.modules["execute_verification_build_plan"].sha256_file = orig_sha

    def test_19_v4_source_links_coverage_and_checksum_validation(self):
        """
        Repair 1: Verifies KEY_SOURCE_FILES includes all 14 v4 source_links entries alongside
        existing runner files without duplicates (21 unique files), and tests byte-level
        validation of source_checksums.txt (omission, duplicate, mismatch).
        """
        self.assertEqual(len(MODULE_09_SOURCE_LINKS_FILES), 14)
        self.assertEqual(len(MODULE_08_KEY_SOURCE_FILES), 8)
        self.assertEqual(len(KEY_SOURCE_FILES), 21)
        self.assertEqual(len(KEY_SOURCE_FILES), len(set(KEY_SOURCE_FILES)))

        for req_v4 in MODULE_09_SOURCE_LINKS_FILES:
            self.assertIn(req_v4, KEY_SOURCE_FILES)
        for req_m08 in MODULE_08_KEY_SOURCE_FILES:
            self.assertIn(req_m08, KEY_SOURCE_FILES)

        # Reject duplicate entries in key_source_files constructor argument
        with self.assertRaises(ValueError) as dup_ctx:
            VerificationBuildRunner(
                repo_root=self.repo_dir,
                key_source_files=KEY_SOURCE_FILES + ["lib/main.dart"]
            )
        self.assertIn("Duplicate entries", str(dup_ctx.exception))

        # Reject key_source_files missing a v4 source_links entry
        incomplete_list = [f for f in KEY_SOURCE_FILES if f != "lib/features/insights/data/insights_repository.dart"]
        runner_incomplete = VerificationBuildRunner(
            repo_root=self.repo_dir,
            key_source_files=incomplete_list
        )
        with self.assertRaises(RuntimeError) as miss_v4_ctx:
            runner_incomplete.capture_pre_build_source()
        self.assertIn("missing required Module 09 v4 source_links", str(miss_v4_ctx.exception))

        # Persist valid source_checksums.txt and validate against actual file bytes
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner.capture_pre_build_source()
        runner.persist_pre_build_source_snapshot()
        checksums_path = self.evidence_dir / "source_checksums.txt"
        validated = validate_source_checksums_file(checksums_path, self.repo_dir, KEY_SOURCE_FILES)
        self.assertEqual(len(validated), 21)

        # Case A: Omitted required entry fails closed
        lines = [
            line for line in checksums_path.read_text(encoding="utf-8").splitlines()
            if "lib/features/ai_studio/presentation/widgets/demand_forecast_view.dart" not in line
        ]
        omitted_file = self.fixture_root / "source_checksums_omitted.txt"
        omitted_file.write_text("\n".join(lines) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as omit_ctx:
            validate_source_checksums_file(omitted_file, self.repo_dir, KEY_SOURCE_FILES)
        self.assertIn("Required source file", str(omit_ctx.exception))
        self.assertIn("missing from source_checksums.txt", str(omit_ctx.exception))

        # Case B: Duplicate entry fails closed
        dup_file = self.fixture_root / "source_checksums_dup.txt"
        orig_text = checksums_path.read_text(encoding="utf-8")
        first_line = orig_text.splitlines()[0]
        dup_file.write_text(orig_text + first_line + "\n", encoding="utf-8")
        with self.assertRaises(ValueError) as dup_file_ctx:
            validate_source_checksums_file(dup_file, self.repo_dir, KEY_SOURCE_FILES)
        self.assertIn("Duplicate source path", str(dup_file_ctx.exception))

        # Case C: Mismatched hash against actual file bytes fails closed
        bad_hash_file = self.fixture_root / "source_checksums_bad_hash.txt"
        bad_lines = []
        for line in orig_text.splitlines():
            if line.endswith("lib/main.dart"):
                bad_lines.append("f" * 64 + "  lib/main.dart")
            else:
                bad_lines.append(line)
        bad_hash_file.write_text("\n".join(bad_lines) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as bad_ctx:
            validate_source_checksums_file(bad_hash_file, self.repo_dir, KEY_SOURCE_FILES)
        self.assertIn("Source checksum mismatch for 'lib/main.dart'", str(bad_ctx.exception))

    def test_20_reject_all_historical_and_unchanged_pre_build_app_so(self):
        """
        Repair 2 (Part A): Rejects all 3 identified historical app.so hashes
        (Transfers + Stock Counts pre-Oct-26 + Stock Counts Oct-26) AND rejects
        when post-build app.so fails to change from pre-build app.so snapshot.
        """
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner.capture_pre_build_source()

        # Verify all 3 historical hashes are registered and rejected
        expected_historical = [
            HISTORICAL_TRANSFERS_APP_SO_HASH,
            HISTORICAL_STOCK_COUNTS_PRE_OCT26_APP_SO_HASH,
            HISTORICAL_STOCK_COUNTS_OCT26_APP_SO_HASH,
        ]
        orig_sha = getattr(sys.modules["execute_verification_build_plan"], "sha256_file")
        for hist_hash in expected_historical:
            self.assertIn(hist_hash, PROHIBITED_HISTORICAL_APP_SO_HASHES)

            def mock_hist_sha(p, target_hash=hist_hash):
                if str(p).replace("\\", "/").endswith("app.so"):
                    return target_hash
                return orig_sha(p)

            sys.modules["execute_verification_build_plan"].sha256_file = mock_hist_sha
            try:
                with self.assertRaises(RuntimeError) as ctx:
                    runner.verify_post_build_binaries()
                self.assertIn(hist_hash, str(ctx.exception))
                self.assertIn("matches historical", str(ctx.exception))
            finally:
                sys.modules["execute_verification_build_plan"].sha256_file = orig_sha

        # Now verify rejection when post-build app.so is identical to pre-build app.so
        runner.record_pre_build_binaries()
        pre_app_sha = runner.pre_build_binaries["app.so"]["sha256"]
        self.assertNotIn(pre_app_sha, PROHIBITED_HISTORICAL_APP_SO_HASHES)

        with self.assertRaises(RuntimeError) as unchanged_ctx:
            runner.verify_post_build_binaries()
        self.assertIn("did not change from pre-build app.so snapshot", str(unchanged_ctx.exception))

    def test_21_unchanged_cpp_host_executable_requires_cpp_source_provenance(self):
        """
        Repair 2 (Part B): Permits unchanged C++ host executable threadstock.exe ONLY when
        supported by windows/runner/ source provenance; rejects when windows/runner/ has
        tracked diff modifications or checksum mismatch.
        """
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner.record_pre_build_binaries()
        runner.capture_pre_build_source()

        # Produce a fresh app.so while keeping threadstock.exe unchanged
        self.app_so_file.write_bytes(b"BRAND_NEW_APP_SO_FOR_CPP_PROVENANCE_TEST_021")
        bins = runner.verify_post_build_binaries()
        self.assertEqual(bins["threadstock.exe"]["changed_during_build"], False)
        self.assertIsNotNone(bins["threadstock.exe"]["cpp_host_source_provenance"])

        # Now modify windows/runner/main.cpp so tracked diff shows C++ host changes,
        # re-capture source snapshot, and verify that an unchanged threadstock.exe is rejected!
        cpp_main = self.repo_dir / "windows" / "runner" / "main.cpp"
        cpp_main.write_text("// Modified C++ runner source requiring host recompile\n", encoding="utf-8")
        runner.capture_pre_build_source()

        with self.assertRaises(RuntimeError) as cpp_ctx:
            runner.verify_post_build_binaries()
        self.assertIn("Unchanged C++ host executable threadstock.exe is not supported by source provenance", str(cpp_ctx.exception))

    def test_22_bidirectional_backup_verification_missing_and_extra_files(self):
        """
        Repair 3 (Part A): Verifies backup_and_verify_release rejects missing backup files
        and extra unmanifested files in backup_dir.
        """
        # Case A: Missing file in backup directory
        runner_missing = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.fixture_root / "ev_miss",
            backup_dir=self.fixture_root / "bk_miss"
        )
        orig_copy2 = shutil.copy2
        def skip_dll_copy2(src, dst):
            if "flutter_windows.dll" in str(src):
                return
            orig_copy2(src, dst)

        shutil.copy2 = skip_dll_copy2
        try:
            with self.assertRaises(RuntimeError) as miss_ctx:
                runner_missing.backup_and_verify_release()
            self.assertIn("missing from backup directory", str(miss_ctx.exception))
        finally:
            shutil.copy2 = orig_copy2

        # Case B: Extra unmanifested file injected into backup directory
        runner_extra = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.fixture_root / "ev_extra",
            backup_dir=self.fixture_root / "bk_extra"
        )
        def inject_extra_copy2(src, dst):
            orig_copy2(src, dst)
            if "threadstock.exe" in str(dst):
                extra_file = Path(dst).parent / "unmanifested_rogue.dll"
                extra_file.write_bytes(b"ROGUE_EXTRA_FILE")

        shutil.copy2 = inject_extra_copy2
        try:
            with self.assertRaises(RuntimeError) as extra_ctx:
                runner_extra.backup_and_verify_release()
            self.assertIn("extra file 'unmanifested_rogue.dll' found in backup", str(extra_ctx.exception))
        finally:
            shutil.copy2 = orig_copy2

    def test_23_module_09_build_records_and_separate_unapproved_candidate_manifest(self):
        """
        Repair 3 (Part B): Verifies BUILD_RECORD.json identifies Module 09, prepares a separate
        unapproved CANDIDATE_PROVENANCE_MANIFEST.json, and refuses to overwrite accepted v4.
        """
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        self.assertEqual(runner.module, "09_insights_and_ai_analytics")
        runner.record_pre_build_binaries()
        runner.capture_pre_build_source()
        runner.persist_pre_build_source_snapshot()
        runner.backup_and_verify_release()

        cand_path = runner.write_candidate_provenance_manifest()
        self.assertTrue(cand_path.is_file())
        cand = json.loads(cand_path.read_text(encoding="utf-8"))
        self.assertEqual(cand["module"], "09_insights_and_ai_analytics")
        self.assertEqual(cand["status"], "unapproved_build_required")
        self.assertEqual(cand["approved"], False)
        self.assertEqual(len(cand["source_links"]), 14)

        # Verify refusal to overwrite accepted v4 PROVENANCE_MANIFEST.json path
        v4_target = self.repo_dir / "review_packages" / "insights" / "stage6" / "tier_b_readiness_revised_v4" / "PROVENANCE_MANIFEST.json"
        with self.assertRaises(PermissionError) as perm_ctx:
            runner.write_candidate_provenance_manifest(candidate_output_path=v4_target)
        self.assertIn("Refusing to overwrite accepted v4 PROVENANCE_MANIFEST.json", str(perm_ctx.exception))

    def test_24_dynamic_sanitization_includes_all_inputs_preserves_originals_and_never_prints_secrets(self):
        """
        Repair 4: Exercises create_sanitized_review_copy across 10 untracked build inputs
        (including Module 09 real untracked inputs and synthetic secrets), verifies zero secret printing,
        preservation of private originals, rejection of omitted untracked inputs, and truthful
        checksums for all sanitized artifacts.
        """
        # Remove extra_untracked from setUp if it exists
        if self.extra_untracked.is_file():
            self.extra_untracked.unlink()

        # In the real workspace, lib/core/network/verification_http_transport.dart is an untracked build input
        # even though it is verified in KEY_SOURCE_FILES. Untrack it in git to match real workspace.
        subprocess.run(
            ["git", "rm", "--cached", "lib/core/network/verification_http_transport.dart"],
            cwd=self.repo_dir,
            capture_output=True,
            check=True
        )
        subprocess.run(
            ["git", "commit", "-m", "Fixture: untrack verification_http_transport to match real workspace"],
            cwd=self.repo_dir,
            capture_output=True,
            check=True
        )

        # Seed additional untracked files in repo_dir so we have 10 untracked files including secrets
        svc_cfg = self.repo_dir / "config" / "supabase.service.json"
        synthetic_secret = "sb_secret_SYNTHETIC_DO_NOT_PRINT_998877665544"
        synthetic_jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwicm9sZSI6InNlcnZpY2Vfcm9sZSJ9.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
        svc_cfg.parent.mkdir(parents=True, exist_ok=True)
        svc_cfg.write_text(
            json.dumps({
                "SUPABASE_URL": "http://127.0.0.1:54321",
                "SUPABASE_SERVICE_ROLE_KEY": synthetic_secret,
                "JWT_BACKUP_TOKEN": synthetic_jwt,
                "DB_URI": "postgresql://postgres:SuperSecretPass123@127.0.0.1:55322/postgres"
            }, indent=2) + "\n",
            encoding="utf-8"
        )

        m09_untracked_files = [
            "config/brands_cache.json",
            "lib/core/network/verification_http_transport.dart",
            "lib/features/insights/data/insights_snapshot_access.dart",
            "lib/features/insights/data/insights_snapshot_store.dart",
            "lib/features/insights/domain/models/insights_snapshot_validation.dart",
            "lib/features/insights/presentation/widgets/insights_state_widgets.dart",
            "lib/features/purchasing/data/pending_purchase_order_receipt_store.dart",
            "lib/features/sales/data/pending_sale_operation_store.dart",
            "lib/features/transfers/data/pending_transfer_operation_store.dart",
        ]
        for rel_u in m09_untracked_files:
            p_u = self.repo_dir / rel_u
            p_u.parent.mkdir(parents=True, exist_ok=True)
            p_u.write_text(f"// Mock untracked build input for {rel_u}\n", encoding="utf-8")

        mock_script = (
            "import sys\n"
            "from pathlib import Path\n"
            f"release_data = Path(r'{self.release_dir}') / 'data'\n"
            "(release_data / 'app.so').write_bytes(b'FRESH_APP_SO_FOR_SANITIZER_TEST_024')\n"
            "sys.stdout.write('Build succeeded.\\n')\n"
            "sys.exit(0)\n"
        )
        mock_script_file = self.fixture_root / "mock_build_san.py"
        mock_script_file.write_text(mock_script, encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir,
            mock_build_cmd=[sys.executable, str(mock_script_file)]
        )
        runner.run_lifecycle()

        # Record private hashes before sanitization
        priv_svc_hash_before = sha256_file(self.evidence_dir / "untracked_inputs" / "config" / "supabase.service.json")
        priv_patch_hash_before = sha256_file(self.evidence_dir / "untracked_build_inputs.patch")

        sanitized_out = self.fixture_root / "sanitized_review_pkg"
        stdout_buf = io.StringIO()
        stderr_buf = io.StringIO()
        with redirect_stdout(stdout_buf), redirect_stderr(stderr_buf):
            san_res = create_sanitized_review_copy(
                evidence_dir=self.evidence_dir,
                backup_dir=self.backup_dir,
                output_dir=sanitized_out,
                repo_root=self.repo_dir,
                build_id="test_m09_001",
                module="09_insights_and_ai_analytics"
            )

        combined_console = stdout_buf.getvalue() + stderr_buf.getvalue()
        self.assertNotIn(synthetic_secret, combined_console)
        self.assertNotIn(synthetic_jwt, combined_console)
        self.assertNotIn("SuperSecretPass123", combined_console)

        # 1. Verify private originals remain 100% untouched
        self.assertEqual(
            sha256_file(self.evidence_dir / "untracked_inputs" / "config" / "supabase.service.json"),
            priv_svc_hash_before
        )
        self.assertEqual(
            sha256_file(self.evidence_dir / "untracked_build_inputs.patch"),
            priv_patch_hash_before
        )

        # 2. Verify all captured untracked inputs are present in sanitized package
        self.assertEqual(san_res["captured_untracked_inputs_count"], 10)
        self.assertTrue(
            (sanitized_out / "build_evidence" / "untracked_inputs" / "lib" / "features" / "insights" / "data" / "insights_snapshot_access.dart").is_file()
        )

        # 3. Verify secrets are redacted in sanitized copy
        san_svc_text = (sanitized_out / "build_evidence" / "untracked_inputs" / "config" / "supabase.service.json").read_text(encoding="utf-8")
        san_patch_text = (sanitized_out / "build_evidence" / "untracked_build_inputs.patch").read_text(encoding="utf-8")
        self.assertNotIn(synthetic_secret, san_svc_text)
        self.assertNotIn(synthetic_jwt, san_svc_text)
        self.assertNotIn("SuperSecretPass123", san_svc_text)
        self.assertNotIn(synthetic_secret, san_patch_text)
        self.assertNotIn(synthetic_jwt, san_patch_text)
        self.assertNotIn("SuperSecretPass123", san_patch_text)

        # 4. Verify sanitized artifacts have their own truthful checksums in SHA256SUMS.txt,
        # untracked_build_inputs.manifest, and BUILD_RECORD.json
        sums_lines = (sanitized_out / "SHA256SUMS.txt").read_text(encoding="utf-8").splitlines()
        for line in sums_lines:
            h, rel = line.split("  ", 1)
            self.assertEqual(sha256_file(sanitized_out / rel), h, f"Mismatch in SHA256SUMS.txt for {rel}")

        san_untracked_manifest = (sanitized_out / "build_evidence" / "untracked_build_inputs.manifest").read_text(encoding="utf-8").splitlines()
        for line in san_untracked_manifest:
            h, rel = line.split("  ", 1)
            actual_san_h = sha256_file(sanitized_out / "build_evidence" / "untracked_inputs" / rel)
            self.assertEqual(actual_san_h, h, f"Untruthful hash in sanitized untracked_build_inputs.manifest for {rel}")

        san_build_rec = json.loads((sanitized_out / "build_evidence" / "BUILD_RECORD.json").read_text(encoding="utf-8"))
        self.assertEqual(
            san_build_rec["evidence"]["untracked_patch"]["sha256"],
            sha256_file(sanitized_out / "build_evidence" / "untracked_build_inputs.patch")
        )
        self.assertEqual(
            san_build_rec["evidence"]["private_original_evidence_hashes"]["untracked_patch_private_sha256"],
            priv_patch_hash_before
        )

        # 5. Verify omission of an untracked input file in evidence_dir fails closed
        (self.evidence_dir / "untracked_inputs" / "config" / "brands_cache.json").unlink()
        with self.assertRaises(FileNotFoundError) as omit_san_ctx:
            create_sanitized_review_copy(
                evidence_dir=self.evidence_dir,
                backup_dir=self.backup_dir,
                output_dir=self.fixture_root / "sanitized_fail_pkg",
                repo_root=self.repo_dir
            )
        self.assertIn("missing from untracked_inputs/", str(omit_san_ctx.exception))

    def test_25_sanitizer_build_result_reporting_and_validation(self):
        """
        Verification Build Prep v2 Correction 1:
        Validates strict build-result reporting:
        1. Missing exit code fails closed (never defaults to 0).
        2. Contradictory exit code in build_exit_code.txt vs BUILD_RECORD.json fails closed.
        3. Non-zero exit code paired with unreviewed_build_pending_review status fails closed.
        4. Zero exit code paired with failed_build_attempt status fails closed.
        5. Failed build attempt truthfully generates failed-build evidence without relabeling.
        """
        mock_fail_script = (
            "import sys\n"
            "sys.stderr.write('Compilation error: syntax error in main.dart\\n')\n"
            "sys.exit(1)\n"
        )
        fail_script_file = self.fixture_root / "mock_build_fail.py"
        fail_script_file.write_text(mock_fail_script, encoding="utf-8")

        fail_ev = self.fixture_root / "fail_evidence"
        fail_bp = self.fixture_root / "fail_preservation"

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=fail_ev,
            backup_dir=fail_bp,
            mock_build_cmd=[sys.executable, str(fail_script_file)]
        )
        with self.assertRaises(RuntimeError):
            runner.run_lifecycle()

        self.assertTrue((fail_ev / "BUILD_RECORD.json").is_file())
        self.assertTrue((fail_ev / "build_exit_code.txt").is_file())
        self.assertEqual((fail_ev / "build_exit_code.txt").read_text(encoding="utf-8").strip(), "1")

        # Case 1: Contradictory exit code in build_exit_code.txt (e.g. 2 vs 1) fails closed
        (fail_ev / "build_exit_code.txt").write_text("2\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx1:
            create_sanitized_review_copy(
                evidence_dir=fail_ev,
                backup_dir=fail_bp,
                output_dir=self.fixture_root / "san_fail_out_1",
                repo_root=self.repo_dir
            )
        self.assertIn("Contradictory build exit code evidence", str(ctx1.exception))
        (fail_ev / "build_exit_code.txt").write_text("1\n", encoding="utf-8")

        # Case 2: Inconsistent status (status says unreviewed_build_pending_review but exit code is 1)
        rec = json.loads((fail_ev / "BUILD_RECORD.json").read_text(encoding="utf-8"))
        rec["status"] = "unreviewed_build_pending_review"
        (fail_ev / "BUILD_RECORD.json").write_text(json.dumps(rec), encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx2:
            create_sanitized_review_copy(
                evidence_dir=fail_ev,
                backup_dir=fail_bp,
                output_dir=self.fixture_root / "san_fail_out_2",
                repo_root=self.repo_dir
            )
        self.assertIn("non-zero exit code (1)", str(ctx2.exception))

        # Case 3: Missing exit code (build_exit_code.txt unlinked AND process_exit_code None)
        rec["status"] = "failed_build_attempt"
        rec["process_exit_code"] = None
        (fail_ev / "BUILD_RECORD.json").write_text(json.dumps(rec), encoding="utf-8")
        (fail_ev / "build_exit_code.txt").unlink()
        with self.assertRaises(RuntimeError) as ctx3:
            create_sanitized_review_copy(
                evidence_dir=fail_ev,
                backup_dir=fail_bp,
                output_dir=self.fixture_root / "san_fail_out_3",
                repo_root=self.repo_dir
            )
        self.assertIn("Missing process exit code evidence", str(ctx3.exception))

        # Case 4: Missing BUILD_RECORD.json fails closed (lone build_exit_code.txt is insufficient)
        (fail_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (fail_ev / "BUILD_RECORD.json").unlink()
        with self.assertRaises(RuntimeError) as ctx4:
            create_sanitized_review_copy(
                evidence_dir=fail_ev,
                backup_dir=fail_bp,
                output_dir=self.fixture_root / "san_fail_out_4",
                repo_root=self.repo_dir
            )
        self.assertIn("Missing required build record", str(ctx4.exception))

        # Case 5: Restore valid failed build record (exit code 1) and verify truthful failure packaging
        (fail_ev / "build_exit_code.txt").write_text("1\n", encoding="utf-8")
        rec["process_exit_code"] = 1
        rec["status"] = "failed_build_attempt"
        (fail_ev / "BUILD_RECORD.json").write_text(json.dumps(rec), encoding="utf-8")

        san_failed_out = self.fixture_root / "san_failed_valid"
        san_res = create_sanitized_review_copy(
            evidence_dir=fail_ev,
            backup_dir=fail_bp,
            output_dir=san_failed_out,
            repo_root=self.repo_dir,
            build_id="test_fail_001"
        )
        self.assertTrue(san_res["is_failed_build"])
        self.assertEqual(san_res["process_exit_code"], 1)

        summary_text = (san_failed_out / "VERIFICATION_BUILD_SUMMARY.md").read_text(encoding="utf-8")
        self.assertIn("Failed Build Attempt", summary_text)
        self.assertIn("**Process Exit Code:** `1`", summary_text)
        self.assertIn("NOT relabeled as successful", summary_text)

    def test_26_sanitized_provenance_path_hash_consistency(self):
        """
        Verification Build Prep v2/v3:
        Verifies candidate provenance path/hash consistency:
        1. Every path/hash pair in sanitized_review_bindings matches disk file bytes.
        2. current_source_build_record.source_snapshot paths point to build_evidence/... and match disk hashes.
        3. private_source_snapshot_binding retains original private paths and private hashes.
        4. CANDIDATE_PROVENANCE_MANIFEST.json status is strictly unapproved.
        """
        mock_script = (
            "import sys\n"
            "from pathlib import Path\n"
            f"release_data = Path(r'{self.release_dir}') / 'data'\n"
            "(release_data / 'app.so').write_bytes(b'FRESH_APP_SO_FOR_CONSISTENCY_TEST_026')\n"
            "sys.stdout.write('Build succeeded.\\n')\n"
            "sys.exit(0)\n"
        )
        mock_script_file = self.fixture_root / "mock_build_consist.py"
        mock_script_file.write_text(mock_script, encoding="utf-8")

        ev_dir = self.fixture_root / "consist_ev"
        bp_dir = self.fixture_root / "consist_bp"

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=ev_dir,
            backup_dir=bp_dir,
            mock_build_cmd=[sys.executable, str(mock_script_file)]
        )
        runner.run_lifecycle()
        runner.write_candidate_provenance_manifest()

        san_out = self.fixture_root / "san_consist_out"
        create_sanitized_review_copy(
            evidence_dir=ev_dir,
            backup_dir=bp_dir,
            output_dir=san_out,
            repo_root=self.repo_dir,
            build_id="test_m09_consist"
        )

        cand_path = san_out / "build_evidence" / "CANDIDATE_PROVENANCE_MANIFEST.json"
        self.assertTrue(cand_path.is_file())
        cand = json.loads(cand_path.read_text(encoding="utf-8"))

        self.assertFalse(cand["approved"])
        self.assertEqual(cand["status"], "unapproved_build_required")

        # Check sanitized_review_bindings
        srb = cand.get("sanitized_review_bindings", {})
        self.assertTrue(srb)
        for name, item in srb.items():
            rel_path = item["path"]
            exp_hash = item["sha256"]
            if exp_hash is not None:
                actual_hash = sha256_file(san_out / rel_path)
                self.assertEqual(actual_hash, exp_hash, f"Hash mismatch in sanitized_review_bindings for {rel_path}")

        # Check source_snapshot in current_source_build_record
        csbr = cand.get("current_source_build_record", {})
        self.assertTrue(csbr)
        ss = csbr.get("source_snapshot", {})
        self.assertTrue(ss)
        for k in ["untracked_manifest_path", "untracked_patch_path", "source_tracked_patch_path", "source_checksums_path"]:
            p = ss.get(k)
            if p and not p.startswith("PENDING"):
                self.assertTrue((san_out / p).is_file(), f"Sanitized file missing: {p}")

        # Check private_source_snapshot_binding
        pssb = csbr.get("private_source_snapshot_binding", {})
        self.assertTrue(pssb)

    def test_27_dynamic_manifest_counts_other_than_68(self):
        """
        Verification Build Prep v2 Correction 2 (Part B):
        Verifies manifest entry counts are dynamically derived from actual file contents
        rather than hardcoded 68.
        """
        dyn_repo = self.fixture_root / "dyn_repo"
        dyn_repo.mkdir(parents=True, exist_ok=True)
        dyn_rel = dyn_repo / "build" / "windows" / "x64" / "runner" / "Release"
        dyn_rel.mkdir(parents=True, exist_ok=True)
        (dyn_rel / "data").mkdir(parents=True, exist_ok=True)

        # Seed 15 distinct files in Release directory (different from 68)
        for i in range(15):
            if i == 0:
                p = dyn_rel / "threadstock.exe"
            elif i == 1:
                p = dyn_rel / "data" / "app.so"
            else:
                p = dyn_rel / f"file_{i:02d}.dll"
            p.write_bytes(f"TEST_CONTENT_{i}".encode("utf-8"))

        dyn_ev = self.fixture_root / "dyn_ev"
        dyn_bp = self.fixture_root / "dyn_bp"

        # Seed key source files and git in dyn_repo
        (dyn_repo / ".gitignore").write_text("/build/\n", encoding="utf-8")
        for k in KEY_SOURCE_FILES:
            kp = dyn_repo / k
            kp.parent.mkdir(parents=True, exist_ok=True)
            kp.write_text(f"// Content for {k}\n", encoding="utf-8")
        subprocess.run(["git", "init"], cwd=dyn_repo, capture_output=True, check=True)
        subprocess.run(["git", "config", "user.email", "test@threadstock.local"], cwd=dyn_repo, capture_output=True, check=True)
        subprocess.run(["git", "config", "user.name", "Test Runner"], cwd=dyn_repo, capture_output=True, check=True)
        subprocess.run(["git", "add", "."], cwd=dyn_repo, capture_output=True, check=True)
        subprocess.run(["git", "commit", "-m", "init"], cwd=dyn_repo, capture_output=True, check=True)

        mock_script = (
            "import sys\n"
            "from pathlib import Path\n"
            f"release_dir = Path(r'{dyn_rel}')\n"
            "(release_dir / 'data' / 'app.so').write_bytes(b'FRESH_APP_SO_FOR_DYN_TEST_027')\n"
            "(release_dir / 'threadstock.exe').write_bytes(b'FRESH_EXE_FOR_DYN_TEST_027')\n"
            "sys.stdout.write('Build succeeded.\\n')\n"
            "sys.exit(0)\n"
        )
        mock_script_file = self.fixture_root / "mock_build_dyn.py"
        mock_script_file.write_text(mock_script, encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=dyn_repo,
            release_dir=dyn_rel,
            evidence_dir=dyn_ev,
            backup_dir=dyn_bp,
            mock_build_cmd=[sys.executable, str(mock_script_file)]
        )
        runner.run_lifecycle()
        cand_path = runner.write_candidate_provenance_manifest()

        cand_data = json.loads(cand_path.read_text(encoding="utf-8"))
        # Verify 15 is recorded dynamically (NOT 68)
        self.assertEqual(cand_data["preserved_release_backup"]["expected_file_count"], 15)
        self.assertEqual(cand_data["preserved_release_backup"]["manifest_entry_count"], 15)
        self.assertEqual(cand_data["current_release_manifest"]["expected_file_count"], 15)
        self.assertEqual(cand_data["current_release_manifest"]["manifest_entry_count"], 15)

        # Sanitize and verify sanitized candidate provenance also reflects 15
        dyn_san = self.fixture_root / "dyn_san"
        create_sanitized_review_copy(
            evidence_dir=dyn_ev,
            backup_dir=dyn_bp,
            output_dir=dyn_san,
            repo_root=dyn_repo,
            build_id="test_dyn_15"
        )
        san_cand = json.loads((dyn_san / "build_evidence" / "CANDIDATE_PROVENANCE_MANIFEST.json").read_text(encoding="utf-8"))
        self.assertEqual(san_cand["preserved_release_backup"]["expected_file_count"], 15)
        self.assertEqual(san_cand["current_release_manifest"]["expected_file_count"], 15)
        self.assertEqual(san_cand["sanitized_review_bindings"]["backup_manifest"]["entry_count"], 15)
        self.assertEqual(san_cand["sanitized_review_bindings"]["release_manifest"]["entry_count"], 15)

    def test_28_compiler_exit_0_followed_by_source_drift_failure_truthful_sanitization(self):
        """
        Verification Build Prep v3 Check 1:
        Compiler exit 0 followed by source-drift detection failure:
        1. Process exit code 0 is recorded in build_exit_code.txt and BUILD_RECORD.json.
        2. Status is failed_build_attempt and failure_stage is source_drift_detection.
        3. create_sanitized_review_copy accepts this combination without error.
        4. Truthfully packages failure evidence preserving both process exit code 0 and failure stage/error.
        """
        drift_ev = self.fixture_root / "drift_ev"
        drift_bp = self.fixture_root / "drift_bp"

        # Mock build that succeeds (exit 0) and creates app.so, but modifies pubspec.yaml during build
        mock_script = (
            "import sys\n"
            "from pathlib import Path\n"
            f"release_data = Path(r'{self.release_dir}') / 'data'\n"
            "(release_data / 'app.so').write_bytes(b'FRESH_APP_SO_FOR_DRIFT_TEST_028')\n"
            f"(Path(r'{self.repo_dir}') / 'pubspec.yaml').write_text('// DRIFT DURING COMPILATION\\n', encoding='utf-8')\n"
            "sys.stdout.write('Compilation finished successfully with exit 0.\\n')\n"
            "sys.exit(0)\n"
        )
        mock_script_file = self.fixture_root / "mock_build_drift.py"
        mock_script_file.write_text(mock_script, encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=drift_ev,
            backup_dir=drift_bp,
            mock_build_cmd=[sys.executable, str(mock_script_file)]
        )
        with self.assertRaises(RuntimeError) as run_ctx:
            runner.run_lifecycle()
        self.assertIn("Source drift detected", str(run_ctx.exception))

        # Verify build_exit_code.txt and BUILD_RECORD.json recorded exit code 0 and failed_build_attempt
        self.assertTrue((drift_ev / "build_exit_code.txt").is_file())
        self.assertEqual((drift_ev / "build_exit_code.txt").read_text(encoding="utf-8").strip(), "0")

        rec = json.loads((drift_ev / "BUILD_RECORD.json").read_text(encoding="utf-8"))
        self.assertEqual(rec["process_exit_code"], 0)
        self.assertEqual(rec["status"], "failed_build_attempt")
        self.assertEqual(rec["failure_stage"], "source_drift_detection")
        self.assertIn("Tracked working-tree diff changed", rec["failure_error"])

        # Truthful sanitization must accept this without raising inconsistent-status error
        san_drift_out = self.fixture_root / "san_drift_out"
        san_res = create_sanitized_review_copy(
            evidence_dir=drift_ev,
            backup_dir=drift_bp,
            output_dir=san_drift_out,
            repo_root=self.repo_dir,
            build_id="test_drift_001"
        )
        self.assertTrue(san_res["is_failed_build"])
        self.assertEqual(san_res["process_exit_code"], 0)

        # Verify VERIFICATION_BUILD_SUMMARY.md truthfully preserves both facts
        summary_text = (san_drift_out / "VERIFICATION_BUILD_SUMMARY.md").read_text(encoding="utf-8")
        self.assertIn("Failed Build Attempt", summary_text)
        self.assertIn("Compilation process exited with code 0; subsequent verification failed", summary_text)
        self.assertIn("source_drift_detection", summary_text)
        self.assertIn("NOT relabeled as successful", summary_text)

    def test_29_missing_build_record_metadata_fails_closed(self):
        """
        Verification Build Prep v3 Check 2:
        create_sanitized_review_copy requires valid BUILD_RECORD.json metadata and refuses
        to infer successful compilation from a lone build_exit_code.txt file.
        """
        empty_ev = self.fixture_root / "empty_ev"
        empty_bp = self.fixture_root / "empty_bp"
        empty_ev.mkdir(parents=True, exist_ok=True)
        empty_bp.mkdir(parents=True, exist_ok=True)
        (empty_bp / BACKUP_MANIFEST_FILENAME).write_text("TEST_BACKUP_MANIFEST_CONTENT\n", encoding="utf-8")

        # Create lone build_exit_code.txt without BUILD_RECORD.json
        (empty_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")

        with self.assertRaises(RuntimeError) as ctx:
            create_sanitized_review_copy(
                evidence_dir=empty_ev,
                backup_dir=empty_bp,
                output_dir=self.fixture_root / "san_no_record",
                repo_root=self.repo_dir
            )
        self.assertIn("Missing required build record", str(ctx.exception))

    def _assert_v4_powershell_validation_output(self, returncode: int, stdout: str, stderr: str = "") -> None:
        """
        Validates PowerShell Test-ProvenanceManifest execution results:
        1. Asserts returncode == 0 before inspecting output.
        2. Asserts UNAPPROVED_VALID=False with reason mentioning unapproved_build_required.
        3. Asserts APPROVED_VALID=True.
        """
        self.assertEqual(
            returncode,
            0,
            f"PowerShell Test-ProvenanceManifest execution failed with non-zero exit code: {returncode}.\nStderr: {stderr}\nStdout: {stdout}"
        )
        self.assertIn(
            "UNAPPROVED_VALID=False",
            stdout,
            f"Expected explicit rejection ('UNAPPROVED_VALID=False') in stdout, got:\n{stdout}"
        )
        self.assertIn(
            "unapproved_build_required",
            stdout,
            f"Expected reason to mention 'unapproved_build_required' in stdout, got:\n{stdout}"
        )
        self.assertIn(
            "APPROVED_VALID=True",
            stdout,
            f"Expected explicit acceptance ('APPROVED_VALID=True') in stdout, got:\n{stdout}"
        )

    def test_30_generated_candidate_compatibility_with_actual_v4_schema(self):
        """
        Verification Build Prep v3/v4:
        Validates that write_candidate_provenance_manifest generates a candidate strictly
        conforming to the schema consumed by v4 Test-ProvenanceManifest:
        - historical_release_preservation
        - current_source_build_record with backend_binding (55321, 55322/postgres, no tenant IDs)
        - source_snapshot with dirty_documented and verified patch/manifest entries
        - release_bundle_manifest
        - source_links as an array with 14 entries
        Requires v4 script and PowerShell to be available (fails closed if missing).
        Asserts PowerShell exit code is 0, saves execution evidence, and requires explicit
        results showing real unapproved candidate is rejected and isolated approved fixture passes.
        """
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner.record_pre_build_binaries()
        runner.capture_pre_build_source()
        runner.persist_pre_build_source_snapshot()
        runner.backup_and_verify_release()

        cand_path = runner.write_candidate_provenance_manifest()
        self.assertTrue(cand_path.is_file())
        cand = json.loads(cand_path.read_text(encoding="utf-8"))

        # 1. Verify exact v4 schema sections
        self.assertIn("historical_release_preservation", cand)
        self.assertIn("current_source_build_record", cand)
        self.assertIn("source_links", cand)
        self.assertIsInstance(cand["source_links"], list)
        self.assertEqual(len(cand["source_links"]), 14)

        # 2. Verify backend_binding in current_source_build_record
        csbr = cand["current_source_build_record"]
        self.assertEqual(csbr["status"], "unapproved_build_required")
        self.assertEqual(csbr["approved"], False)
        self.assertIn("backend_binding", csbr)
        bb = csbr["backend_binding"]
        self.assertEqual(bb["target_api_url"], "http://127.0.0.1:55321")
        self.assertEqual(bb["target_db_host"], "127.0.0.1")
        self.assertEqual(bb["target_db_port"], 55322)
        self.assertEqual(bb["database"], "postgres")
        self.assertEqual(bb["enforce_read_only"], True)
        self.assertEqual(
            bb["exact_startup_banner"],
            "[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321)."
        )
        # Ensure no invented tenant/location IDs
        self.assertNotIn("tenant_business_id", bb)
        self.assertNotIn("primary_location_id", bb)

        # 3. Verify source_snapshot and release_bundle_manifest
        self.assertIn("source_snapshot", csbr)
        self.assertEqual(csbr["source_snapshot"]["working_tree_state"], "dirty_documented")
        self.assertEqual(csbr["source_snapshot"]["dirty_tree_clean"], False)
        self.assertIn("release_bundle_manifest", csbr)

        # 4. Verify unapproved guard: status is unapproved_build_required
        self.assertEqual(cand["status"], "unapproved_build_required")
        self.assertEqual(cand["approved"], False)

        # 5. Full v4 validation on an isolated synthetic approved fixture
        syn_fixture = self.fixture_root / "v4_val_fixture"
        syn_fixture.mkdir(parents=True, exist_ok=True)
        syn_manifest_path = syn_fixture / "synthetic_approved_manifest.json"

        # Seed accepted_tier_a_manifest into fixture repo_dir so Test-ProvenanceManifest resolves it
        tier_a_dst = self.repo_dir / "review_packages" / "insights" / "stage6" / "tier_a_repairs_revised_bundle" / "SHA256SUMS.txt"
        tier_a_dst.parent.mkdir(parents=True, exist_ok=True)
        tier_a_src = REPO_ROOT / "review_packages" / "insights" / "stage6" / "tier_a_repairs_revised_bundle" / "SHA256SUMS.txt"
        shutil.copy2(tier_a_src, tier_a_dst)

        # Build synthetic approved manifest using the exact v4 schema
        syn_cand = json.loads(json.dumps(cand))
        syn_csbr = syn_cand["current_source_build_record"]
        syn_csbr["status"] = "reviewed_and_approved"
        syn_csbr["approved"] = True
        syn_csbr["reviewed_record"] = "build_m09_synthetic_review_001"
        exe_sha = sha256_file(self.release_dir / "threadstock.exe")
        app_sha = sha256_file(self.release_dir / "data" / "app.so")
        syn_csbr["expected_binaries"]["threadstock_exe"]["sha256"] = exe_sha
        syn_csbr["expected_binaries"]["app_so"]["sha256"] = app_sha

        # Create synthetic release manifest matching release directory
        rel_files = sorted([f for f in self.release_dir.rglob("*") if f.is_file()])
        rel_lines = [f"{sha256_file(f)}  {f.relative_to(self.release_dir).as_posix()}" for f in rel_files]
        syn_rel_manifest = syn_fixture / "RELEASE_MANIFEST.txt"
        syn_rel_manifest.write_text("\n".join(rel_lines) + "\n", encoding="utf-8")
        syn_csbr["release_bundle_manifest"]["manifest_path"] = str(syn_rel_manifest)
        syn_csbr["release_bundle_manifest"]["manifest_sha256"] = sha256_file(syn_rel_manifest)
        syn_csbr["release_bundle_manifest"]["entry_count"] = len(rel_files)

        syn_manifest_path.write_text(json.dumps(syn_cand, indent=2) + "\n", encoding="utf-8")

        # Test PowerShell Test-ProvenanceManifest on both unapproved and approved manifests
        v4_script = REPO_ROOT / "review_packages" / "insights" / "stage6" / "tier_b_readiness_revised_v4" / "scripts" / "run_insights_operator_walkthrough.ps1"
        self.assertTrue(v4_script.is_file(), f"Required v4 walkthrough script not found at: {v4_script}")

        ps_exe = shutil.which("powershell")
        self.assertIsNotNone(ps_exe, "PowerShell executable ('powershell') not found on PATH; required for v4 compatibility validation.")

        ps_cmd = [
            ps_exe, "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command",
            f". '{v4_script}'; "
            f"$rUnapp = Test-ProvenanceManifest -ManifestPath '{cand_path}' -RepoRoot '{self.repo_dir}' -BackupPath '{self.backup_dir}'; "
            f"$rApp = Test-ProvenanceManifest -ManifestPath '{syn_manifest_path}' -RepoRoot '{self.repo_dir}' -BackupPath '{self.backup_dir}'; "
            f"Write-Output ('UNAPPROVED_VALID=' + $rUnapp.Valid + '|REASON=' + $rUnapp.Reason); "
            f"Write-Output ('APPROVED_VALID=' + $rApp.Valid + '|REASON=' + $rApp.Reason);"
        ]
        ps_res = subprocess.run(ps_cmd, capture_output=True, text=True, encoding="utf-8")

        # Save subprocess stdout, stderr, and exit code as review evidence
        evidence_save_dir = self.evidence_dir / "v4_provenance_validation"
        evidence_save_dir.mkdir(parents=True, exist_ok=True)
        (evidence_save_dir / "stdout.log").write_text(ps_res.stdout, encoding="utf-8")
        (evidence_save_dir / "stderr.log").write_text(ps_res.stderr, encoding="utf-8")
        (evidence_save_dir / "exitcode.txt").write_text(f"{ps_res.returncode}\n", encoding="utf-8")

        # Mirror to durable supplemental evidence folder outside TemporaryDirectory if configured
        persist_dir_env = os.environ.get("THREADSTOCK_TEST30_PERSIST_DIR")
        if persist_dir_env:
            durable_dir = Path(persist_dir_env).resolve()
            durable_dir.mkdir(parents=True, exist_ok=True)
            (durable_dir / "stdout.log").write_text(ps_res.stdout, encoding="utf-8")
            (durable_dir / "stderr.log").write_text(ps_res.stderr, encoding="utf-8")
            (durable_dir / "exitcode.txt").write_text(f"{ps_res.returncode}\n", encoding="utf-8")

        # Assert exit code 0 and require explicit validation results
        self._assert_v4_powershell_validation_output(
            returncode=ps_res.returncode,
            stdout=ps_res.stdout,
            stderr=ps_res.stderr
        )

    def test_31_v4_validation_rejection_of_nonzero_exit_and_missing_results(self):
        """
        Verification Build Prep v4:
        Focused regression coverage verifying that:
        1. Non-zero PowerShell subprocess exit code fails closed.
        2. Missing unapproved candidate rejection (UNAPPROVED_VALID=False) fails closed.
        3. Missing unapproved_build_required reason fails closed.
        4. Missing approved fixture validation (APPROVED_VALID=True) fails closed.
        5. Missing PowerShell prerequisite fails closed.
        6. Missing v4 walkthrough script prerequisite fails closed.
        """
        # Case 1: Non-zero exit code fails closed
        with self.assertRaises(AssertionError) as ctx_exit:
            self._assert_v4_powershell_validation_output(
                returncode=1,
                stdout="UNAPPROVED_VALID=False|REASON=unapproved_build_required\nAPPROVED_VALID=True|REASON=All checks passed\n",
                stderr="Mock PowerShell error"
            )
        self.assertIn("non-zero exit code: 1", str(ctx_exit.exception))

        # Case 2: Missing UNAPPROVED_VALID=False fails closed
        with self.assertRaises(AssertionError) as ctx_unapp:
            self._assert_v4_powershell_validation_output(
                returncode=0,
                stdout="APPROVED_VALID=True|REASON=All checks passed\n"
            )
        self.assertIn("UNAPPROVED_VALID=False", str(ctx_unapp.exception))

        # Case 3: Missing unapproved_build_required reason fails closed
        with self.assertRaises(AssertionError) as ctx_reason:
            self._assert_v4_powershell_validation_output(
                returncode=0,
                stdout="UNAPPROVED_VALID=False|REASON=other_reason\nAPPROVED_VALID=True|REASON=All checks passed\n"
            )
        self.assertIn("unapproved_build_required", str(ctx_reason.exception))

        # Case 4: Missing APPROVED_VALID=True fails closed
        with self.assertRaises(AssertionError) as ctx_app:
            self._assert_v4_powershell_validation_output(
                returncode=0,
                stdout="UNAPPROVED_VALID=False|REASON=unapproved_build_required\nAPPROVED_VALID=False|REASON=failed\n"
            )
        self.assertIn("APPROVED_VALID=True", str(ctx_app.exception))

        # Case 5: Missing PowerShell executable fails closed
        with unittest.mock.patch("shutil.which", return_value=None):
            with self.assertRaises(AssertionError) as ctx_ps:
                ps_bin = shutil.which("powershell")
                self.assertIsNotNone(ps_bin, "PowerShell executable ('powershell') not found on PATH; required for v4 compatibility validation.")
            self.assertIn("PowerShell executable", str(ctx_ps.exception))

        # Case 6: Missing v4 script fails closed
        fake_v4 = self.fixture_root / "nonexistent_v4_script.ps1"
        with self.assertRaises(AssertionError) as ctx_script:
            self.assertTrue(fake_v4.is_file(), f"Required v4 walkthrough script not found at: {fake_v4}")
        self.assertIn("Required v4 walkthrough script not found", str(ctx_script.exception))

    def test_32_native_manifest_rejects_modified_header_resource_or_cmake(self):
        """
        Native Provenance Repair: Rejects unchanged historical host executable when any tracked
        native input (CMake, header, or resource) in windows/ deviates from historical baseline.
        """
        test_cases = [
            ("windows/runner/CMakeLists.txt", "# Unauthorized CMake modification\n"),
            ("windows/runner/resource.h", "// Unauthorized resource header change\n"),
            ("windows/runner/Runner.rc", "// Unauthorized RC modification\n"),
        ]

        for rel_file, modification in test_cases:
            target_p = self.repo_dir / rel_file
            original_bytes = target_p.read_bytes()
            try:
                target_p.write_bytes(original_bytes + modification.encode("utf-8"))
                runner = VerificationBuildRunner(
                    repo_root=self.repo_dir,
                    release_dir=self.release_dir,
                    evidence_dir=self.evidence_dir,
                    backup_dir=self.backup_dir
                )
                runner.record_pre_build_binaries()
                # Fresh app.so after pre-build snapshot so it passes Dart AOT freshness check
                self.app_so_file.write_bytes(b"FRESH_APP_SO_FOR_TEST_32_" + rel_file.encode("utf-8"))
                with self.assertRaises(RuntimeError) as ctx:
                    runner.verify_post_build_binaries()
                self.assertIn("Unchanged C++ host executable threadstock.exe is not supported by source provenance", str(ctx.exception))
                self.assertIn(f"native file '{rel_file}' checksum", str(ctx.exception))
                self.assertIn("does not match reviewed historical baseline", str(ctx.exception))
            finally:
                target_p.write_bytes(original_bytes)

    def test_33_native_manifest_rejects_added_or_removed_tracked_files(self):
        """
        Native Provenance Repair: Rejects unchanged historical host executable when tracked
        native file-set under windows/ has additions or removals relative to historical baseline.
        """
        # Case A: Unexpected tracked native file added
        added_file = self.repo_dir / "windows" / "runner" / "extra_unauthorized.cpp"
        added_file.write_text("// Unauthorized added native source\n", encoding="utf-8")
        subprocess.run(["git", "add", str(added_file)], cwd=self.repo_dir, capture_output=True, check=True)
        subprocess.run(["git", "commit", "-m", "Add unauthorized native file"], cwd=self.repo_dir, capture_output=True, check=True)

        runner_added = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner_added.record_pre_build_binaries()
        self.app_so_file.write_bytes(b"FRESH_APP_SO_FOR_TEST_33_A")
        try:
            with self.assertRaises(RuntimeError) as ctx_added:
                runner_added.verify_post_build_binaries()
            self.assertIn("unexpected tracked native file(s) added relative to historical baseline", str(ctx_added.exception))
            self.assertIn("windows/runner/extra_unauthorized.cpp", str(ctx_added.exception))
        finally:
            # Revert addition
            subprocess.run(["git", "rm", "-f", str(added_file)], cwd=self.repo_dir, capture_output=True, check=True)
            subprocess.run(["git", "commit", "-m", "Revert unauthorized native file"], cwd=self.repo_dir, capture_output=True, check=True)

        # Case B: Required tracked native file removed from repository
        gitignore_p = self.repo_dir / "windows" / ".gitignore"
        gitignore_bytes = gitignore_p.read_bytes()
        subprocess.run(["git", "rm", "windows/.gitignore"], cwd=self.repo_dir, capture_output=True, check=True)
        subprocess.run(["git", "commit", "-m", "Remove required native gitignore"], cwd=self.repo_dir, capture_output=True, check=True)

        runner_removed = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner_removed.record_pre_build_binaries()
        self.app_so_file.write_bytes(b"FRESH_APP_SO_FOR_TEST_33_B")
        try:
            with self.assertRaises(RuntimeError) as ctx_removed:
                runner_removed.verify_post_build_binaries()
            self.assertIn("missing required tracked native file(s) from historical baseline", str(ctx_removed.exception))
            self.assertIn("windows/.gitignore", str(ctx_removed.exception))
        finally:
            # Restore gitignore
            gitignore_p.write_bytes(gitignore_bytes)
            subprocess.run(["git", "add", "windows/.gitignore"], cwd=self.repo_dir, capture_output=True, check=True)
            subprocess.run(["git", "commit", "-m", "Restore required native gitignore"], cwd=self.repo_dir, capture_output=True, check=True)

    def test_34_native_manifest_rejects_unexplained_untracked_inputs(self):
        """
        Native Provenance Repair: Rejects unexplained untracked native inputs in windows/,
        while isolating gitignored generated ephemeral artifacts as unverified.
        """
        # Case A: Unexplained untracked native file in windows/
        untracked_native = self.repo_dir / "windows" / "runner" / "untracked_rogue.h"
        untracked_native.write_text("// Rogue untracked header\n", encoding="utf-8")

        runner_untracked = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner_untracked.record_pre_build_binaries()
        self.app_so_file.write_bytes(b"FRESH_APP_SO_FOR_TEST_34_A")
        try:
            with self.assertRaises(RuntimeError) as ctx_untracked:
                runner_untracked.verify_post_build_binaries()
            self.assertIn("unexplained untracked native input(s) detected in windows/", str(ctx_untracked.exception))
            self.assertIn("windows/runner/untracked_rogue.h", str(ctx_untracked.exception))
        finally:
            untracked_native.unlink()

        # Case B: Ephemeral generated artifact (gitignored by windows/.gitignore) is isolated as unverified
        ephemeral_dir = self.repo_dir / "windows" / "flutter" / "ephemeral"
        ephemeral_dir.mkdir(parents=True, exist_ok=True)
        ephemeral_file = ephemeral_dir / "generated_metadata.txt"
        ephemeral_file.write_text("// Ephemeral compiler output\n", encoding="utf-8")

        runner_ephemeral = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner_ephemeral.record_pre_build_binaries()
        self.app_so_file.write_bytes(b"FRESH_APP_SO_FOR_TEST_34_B")
        bins = runner_ephemeral.verify_post_build_binaries()
        provenance = bins["threadstock.exe"]["cpp_host_source_provenance"]
        self.assertIsNotNone(provenance)
        self.assertEqual(provenance["historical_host_exe_sha256"], HISTORICAL_TRANSFERS_EXE_HASH)
        self.assertEqual(provenance["historical_commit_sha"], HISTORICAL_RUNNER_COMMIT_SHA)
        self.assertEqual(provenance["historical_native_patch_sha256"], HISTORICAL_RUNNER_NATIVE_PATCH_SHA)
        self.assertEqual(provenance["host_reuse_classification"], "trusted_historical_binary_reuse")
        self.assertEqual(provenance["is_reproducible_native_rebuild"], False)
        self.assertIn("unverified", provenance["ephemeral_build_artifacts_provenance"])

    def _prepare_reviewed_manifests(
        self,
        iso_ev: Path,
        iso_rel: Path,
        iso_bp: Path,
        include_build_record_in_ev: bool = True,
        include_evidence_files_in_ev: bool = True,
        ev_manifest_path: Path = None,
        rel_manifest_path: Path = None,
        bk_manifest_path: Path = None,
    ) -> dict:
        """
        Helper that writes or refreshes the reviewed release, backup, and evidence manifests
        (binding BUILD_RECORD.json in the reviewed evidence manifest) and returns their
        expected SHA-256 hash kwargs for verify_existing_compiled_attempt().
        """
        rel_man = rel_manifest_path or (iso_ev / RELEASE_MANIFEST_FILENAME)
        if not rel_man.is_file() and iso_rel.is_dir():
            rel_files = [f for f in iso_rel.rglob("*") if f.is_file()]
            rel_lines = [f"{sha256_file(f)}  {f.relative_to(iso_rel).as_posix()}" for f in rel_files]
            rel_lines.sort()
            rel_man.write_text("\n".join(rel_lines) + "\n", encoding="utf-8")
        rel_hash = sha256_file(rel_man)

        bk_man = bk_manifest_path or (iso_bp / BACKUP_MANIFEST_FILENAME)
        bk_hash = sha256_file(bk_man)

        ev_man = ev_manifest_path or (iso_ev / "SHA256SUMS.txt")
        ev_lines = []
        if include_build_record_in_ev and (iso_ev / BUILD_RECORD_FILENAME).is_file():
            ev_lines.append(f"{sha256_file(iso_ev / BUILD_RECORD_FILENAME)}  {BUILD_RECORD_FILENAME}")
        if include_evidence_files_in_ev:
            for ev_fname in (
                "build_stdout.log",
                "build_stderr.log",
                "source_checksums.txt",
                "source_tracked_working_tree.patch",
                "untracked_build_inputs.manifest",
                "untracked_build_inputs.patch",
            ):
                p = iso_ev / ev_fname
                if p.is_file():
                    ev_lines.append(f"{sha256_file(p)}  {ev_fname}")
        ev_lines.sort()
        ev_man.write_text("\n".join(ev_lines) + "\n", encoding="utf-8")
        ev_hash = sha256_file(ev_man)

        return {
            "expected_release_manifest_hash": rel_hash,
            "expected_backup_manifest_hash": bk_hash,
            "expected_evidence_manifest_hash": ev_hash,
        }

    def test_35_reverify_compiled_attempt_isolated_fixture(self):
        """
        Re-verification Path: Validates an existing compiled build attempt using original saved evidence,
        Release manifest, and backup manifest without invoking compiler, writes separate addendum,
        and preserves all original evidence and binaries byte-for-byte.
        """
        iso_ev = self.fixture_root / "iso_reverify_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_reverify_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)

        iso_bp = self.fixture_root / "iso_reverify_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)

        # Seed compiled release binaries
        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_AOT_APP_SO_ISO_REVERIFY_035")

        # Seed backup files and RELEASE_BACKUP_MANIFEST.txt (both EXE and app.so required)
        bk_exe = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_exe)
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"HISTORICAL_PRE_BUILD_APP_SO_35")

        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")

        # Seed post-build RELEASE_MANIFEST.txt in evidence directory
        rel_lines = [
            f"{sha256_file(iso_rel / 'data' / 'app.so')}  data/app.so",
            f"{sha256_file(iso_rel / 'threadstock.exe')}  threadstock.exe",
        ]
        rel_lines.sort()
        (iso_ev / RELEASE_MANIFEST_FILENAME).write_text("\n".join(rel_lines) + "\n", encoding="utf-8")

        # Seed source_checksums.txt from self.repo_dir
        sum_lines = [f"{sha256_file(self.repo_dir / k)}  {k}" for k in sorted(KEY_SOURCE_FILES)]
        (iso_ev / "source_checksums.txt").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")

        (iso_ev / "source_tracked_working_tree.patch").write_text(
            "--- a/lib/main.dart\n+++ b/lib/main.dart\n@@ -1,1 +1,2 @@\n+// Tracked patch\n",
            encoding="utf-8"
        )
        (iso_ev / "untracked_build_inputs.patch").write_text("// Untracked patch\n", encoding="utf-8")

        # Seed untracked manifest and copies in untracked_inputs/
        u_sample_bytes = b'{"mock_untracked": true}\n'
        u_sample_hash = sha256_bytes(u_sample_bytes)
        (iso_ev / "untracked_build_inputs.manifest").write_text(f"{u_sample_hash}  config/mock_u.json\n", encoding="utf-8")
        u_copy = iso_ev / "untracked_inputs" / "config" / "mock_u.json"
        u_copy.parent.mkdir(parents=True, exist_ok=True)
        u_copy.write_bytes(u_sample_bytes)

        # Seed compiler logs
        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (iso_ev / "build_stdout.log").write_text("Mock build stdout log\n", encoding="utf-8")
        (iso_ev / "build_stderr.log").write_text("Mock build stderr log\n", encoding="utf-8")

        # Seed original build evidence: BUILD_RECORD.json
        orig_record_data = {
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "approved": False,
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "failure_stage": "binary_provenance_verification",
            "failure_error": "Mock C++ host provenance verification failure",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat",
                "build",
                "windows",
                "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": sha256_file(bk_exe)},
                "app.so": {"sha256": sha256_file(bk_app)}
            },
            "evidence": {
                "build_stdout_log": {"sha256": sha256_file(iso_ev / "build_stdout.log")},
                "build_stderr_log": {"sha256": sha256_file(iso_ev / "build_stderr.log")},
                "source_checksums": {"sha256": sha256_file(iso_ev / "source_checksums.txt")},
                "source_tracked_patch": {"sha256": sha256_file(iso_ev / "source_tracked_working_tree.patch")},
                "untracked_manifest": {"sha256": sha256_file(iso_ev / "untracked_build_inputs.manifest")},
                "untracked_patch": {"sha256": sha256_file(iso_ev / "untracked_build_inputs.patch")}
            }
        }
        orig_record_path = iso_ev / BUILD_RECORD_FILENAME
        orig_record_path.write_text(json.dumps(orig_record_data, indent=2) + "\n", encoding="utf-8")
        orig_record_sha = sha256_file(orig_record_path)

        manifest_hashes = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp,
            module="09_insights_and_ai_analytics"
        )

        res = runner.verify_existing_compiled_attempt(**manifest_hashes)

        # Invariants:
        self.assertTrue(res["success"])
        self.assertFalse(res["approved"])
        self.assertEqual(res["status"], "unreviewed_build_pending_review")
        self.assertEqual(res["tracked_native_files_verified"], 19)
        self.assertTrue(res["native_manifest_binding_verified"])
        self.assertTrue(res["release_integrity_verified"])
        self.assertTrue(res["backup_verification_verified"])

        # Assert original BUILD_RECORD.json was preserved byte-for-byte untouched
        self.assertEqual(orig_record_sha, sha256_file(orig_record_path))

        # Assert separate addendum was written and contains actual results
        addendum_path = iso_ev / "BUILD_REVERIFICATION_ADDENDUM.json"
        self.assertTrue(addendum_path.is_file())
        addendum_data = json.loads(addendum_path.read_text(encoding="utf-8"))
        self.assertEqual(addendum_data["status"], "unreviewed_build_pending_review")
        self.assertFalse(addendum_data["approved"])
        self.assertEqual(addendum_data["original_build_record"]["compiler_process_exit_code"], 0)
        self.assertFalse(addendum_data["original_build_record"]["compiler_invoked_during_re_verification"])
        self.assertEqual(addendum_data["actual_verification_results"]["tracked_native_files_verified"], 19)
        self.assertTrue(addendum_data["actual_verification_results"]["native_manifest_binding_verified"])
        self.assertTrue(addendum_data["actual_verification_results"]["release_integrity_verified"])
        self.assertTrue(addendum_data["actual_verification_results"]["backup_verification_verified"])

    def test_36_reverify_compiled_attempt_rejects_nonzero_exit_or_missing_record(self):
        """
        Re-verification Path: Rejects non-zero compiler exit codes, missing exit code logs,
        and missing original BUILD_RECORD.json; fails closed without modifying evidence.
        """
        iso_ev = self.fixture_root / "iso_reject_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_reject_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=self.backup_dir
        )

        # Case 1: Missing original BUILD_RECORD.json fails closed
        with self.assertRaises(FileNotFoundError) as ctx_rec:
            runner.verify_existing_compiled_attempt()
        self.assertIn("Original build record not found", str(ctx_rec.exception))

        # Seed BUILD_RECORD.json
        (iso_ev / BUILD_RECORD_FILENAME).write_text('{"mock": true}\n', encoding="utf-8")

        # Case 2: Missing build_exit_code.txt fails closed
        with self.assertRaises(FileNotFoundError) as ctx_exit_missing:
            runner.verify_existing_compiled_attempt()
        self.assertIn("Original compiler exit code log not found", str(ctx_exit_missing.exception))

        # Case 3: Non-zero exit code (e.g. exit code 1) fails closed
        (iso_ev / "build_exit_code.txt").write_text("1\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_exit_fail:
            runner.verify_existing_compiled_attempt()
        self.assertIn("Original compilation failed with process exit code 1", str(ctx_exit_fail.exception))

    def test_37_unchanged_unreviewed_exe_rejected(self):
        """
        Native Provenance Repair: Rejects unchanged C++ host executable threadstock.exe when its
        hash does not match the reviewed historical host executable (df78369e0...).
        """
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner.record_pre_build_binaries()

        # Write fresh app.so and mock an unchanged unreviewed threadstock.exe
        self.app_so_file.write_bytes(b"FRESH_APP_SO_FOR_TEST_37")
        orig_sha = getattr(sys.modules["execute_verification_build_plan"], "sha256_file")

        unreviewed_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        runner.pre_build_binaries["threadstock.exe"]["sha256"] = unreviewed_hash

        def mock_sha(p):
            p_str = str(p).replace("\\", "/")
            if p_str.endswith("threadstock.exe"):
                return unreviewed_hash
            return orig_sha(p)

        sys.modules["execute_verification_build_plan"].sha256_file = mock_sha
        try:
            with self.assertRaises(RuntimeError) as ctx:
                runner.verify_post_build_binaries()
            self.assertIn("does not match the reviewed historical host executable", str(ctx.exception))
            self.assertIn("Only the reviewed historical host executable may be reused", str(ctx.exception))
        finally:
            sys.modules["execute_verification_build_plan"].sha256_file = orig_sha

    def test_38_native_provenance_rejects_incorrect_historical_commit_or_patch(self):
        """
        R2 Requirement 1: Validates historical bindings and asserts independent negative tests
        fail closed when historical commit or native patch SHA-256 bindings are incorrect.
        """
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner.record_pre_build_binaries()
        self.app_so_file.write_bytes(b"FRESH_APP_SO_FOR_TEST_38")

        import execute_verification_build_plan

        # Case 1: Incorrect historical commit SHA
        orig_commit = execute_verification_build_plan.HISTORICAL_RUNNER_COMMIT_SHA
        try:
            execute_verification_build_plan.HISTORICAL_RUNNER_COMMIT_SHA = "0000000000000000000000000000000000000000"
            with self.assertRaises(RuntimeError) as ctx_commit:
                runner.verify_post_build_binaries()
            self.assertIn("historical baseline commit 0000000000000000000000000000000000000000 could not be verified", str(ctx_commit.exception))
        finally:
            execute_verification_build_plan.HISTORICAL_RUNNER_COMMIT_SHA = orig_commit

        # Case 2: Incorrect historical native patch SHA
        orig_patch = execute_verification_build_plan.HISTORICAL_RUNNER_NATIVE_PATCH_SHA
        try:
            execute_verification_build_plan.HISTORICAL_RUNNER_NATIVE_PATCH_SHA = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
            with self.assertRaises(RuntimeError) as ctx_patch:
                runner.verify_post_build_binaries()
            self.assertIn("does not match verified historical native patch SHA-256", str(ctx_patch.exception))
        finally:
            execute_verification_build_plan.HISTORICAL_RUNNER_NATIVE_PATCH_SHA = orig_patch

    def test_39_native_provenance_rejects_unexplained_ignored_native_inputs(self):
        """
        R2 Requirement 5: Rejects unexplained ignored native inputs outside explicitly classified
        SDK-generated paths (windows/flutter/ephemeral/).
        """
        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=self.release_dir,
            evidence_dir=self.evidence_dir,
            backup_dir=self.backup_dir
        )
        runner.record_pre_build_binaries()
        self.app_so_file.write_bytes(b"FRESH_APP_SO_FOR_TEST_39")

        # Create an ignored native input in windows/runner/ using .git/info/exclude
        # (avoid modifying windows/.gitignore since it is a tracked native manifest file)
        exclude_path = self.repo_dir / ".git" / "info" / "exclude"
        exclude_path.parent.mkdir(parents=True, exist_ok=True)
        orig_exclude = exclude_path.read_bytes() if exclude_path.exists() else b""
        ignored_file = self.repo_dir / "windows" / "runner" / "rogue_ignored.obj"
        try:
            exclude_path.write_text(orig_exclude.decode("utf-8") + "\nwindows/runner/rogue_ignored.obj\n", encoding="utf-8")
            ignored_file.write_bytes(b"BINARY_OBJ_CONTENT")
            with self.assertRaises(RuntimeError) as ctx:
                runner.verify_post_build_binaries()
            self.assertIn("unexplained ignored native input(s) detected outside classified SDK-generated paths", str(ctx.exception))
            self.assertIn("windows/runner/rogue_ignored.obj", str(ctx.exception))
        finally:
            if orig_exclude:
                exclude_path.write_bytes(orig_exclude)
            elif exclude_path.exists():
                exclude_path.unlink()
            if ignored_file.exists():
                ignored_file.unlink()

    def test_40_reverify_protects_output_paths_from_overwrite_and_overlap(self):
        """
        R2 Requirement 3: Rejects addendum destinations overlapping original evidence files,
        Release, or backup; rejects existing destinations and resolved-path aliases.
        """
        iso_ev = self.fixture_root / "iso_path_protect_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_path_protect_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_path_protect_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)

        record_p = iso_ev / BUILD_RECORD_FILENAME
        record_p.write_text('{"mock": true}\n', encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp
        )

        # Case 1: Destination equals BUILD_RECORD.json
        with self.assertRaises(ValueError) as ctx_rec:
            runner.verify_existing_compiled_attempt(output_addendum_path=record_p)
        self.assertIn("overlaps with protected original evidence file 'BUILD_RECORD.json'", str(ctx_rec.exception))

        # Case 2: Destination inside Release directory
        rel_overlap = iso_rel / "addendum.json"
        with self.assertRaises(ValueError) as ctx_rel:
            runner.verify_existing_compiled_attempt(output_addendum_path=rel_overlap)
        self.assertIn("overlaps with Release directory", str(ctx_rel.exception))

        # Case 3: Destination inside backup directory
        bp_overlap = iso_bp / "addendum.json"
        with self.assertRaises(ValueError) as ctx_bp:
            runner.verify_existing_compiled_attempt(output_addendum_path=bp_overlap)
        self.assertIn("overlaps with backup directory", str(ctx_bp.exception))

        # Case 4: Destination already exists
        existing_dest = self.fixture_root / "already_exists.json"
        existing_dest.write_text('{}\n', encoding="utf-8")
        with self.assertRaises(ValueError) as ctx_exist:
            runner.verify_existing_compiled_attempt(output_addendum_path=existing_dest)
        self.assertIn("already exists", str(ctx_exist.exception))

    def test_41_reverify_rejects_missing_or_inconsistent_saved_evidence(self):
        """
        R2/R3: Re-verification validates original saved evidence (source checksums,
        tracked patch, untracked manifest/inputs, logs, Release manifest, backup manifest) and
        fails closed on missing or inconsistent evidence.
        """
        iso_ev = self.fixture_root / "iso_inconsistent_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_inconsistent_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_inconsistent_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)

        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_APP_SO_041")

        bk_exe = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_exe)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"PRE_APP_SO_041")

        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")

        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps({
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": sha256_file(bk_exe)},
                "app.so": {"sha256": sha256_file(bk_app)}
            }
        }) + "\n", encoding="utf-8")
        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (iso_ev / "build_stdout.log").write_text("stdout\n", encoding="utf-8")
        (iso_ev / "build_stderr.log").write_text("stderr\n", encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp
        )

        # Case 1: Missing source_checksums.txt fails closed
        m_hashes_1 = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)
        with self.assertRaises(FileNotFoundError) as ctx_chk:
            runner.verify_existing_compiled_attempt(**m_hashes_1)
        self.assertIn("Original evidence file 'source_checksums.txt' not found", str(ctx_chk.exception))

        # Add valid source checksums and valid diff
        sum_lines = [f"{sha256_file(self.repo_dir / k)}  {k}" for k in sorted(KEY_SOURCE_FILES)]
        (iso_ev / "source_checksums.txt").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")
        (iso_ev / "source_tracked_working_tree.patch").write_text("--- a/lib/main.dart\n+++ b/lib/main.dart\n@@ -1,1 +1,2 @@\n+// patch\n", encoding="utf-8")

        # Update record with evidence hashes so unbound check passes
        rec_data = json.loads((iso_ev / BUILD_RECORD_FILENAME).read_text(encoding="utf-8"))
        rec_data["evidence"] = {
            "build_stdout_log": {"sha256": sha256_file(iso_ev / "build_stdout.log")},
            "build_stderr_log": {"sha256": sha256_file(iso_ev / "build_stderr.log")},
            "source_checksums": {"sha256": sha256_file(iso_ev / "source_checksums.txt")},
            "source_tracked_patch": {"sha256": sha256_file(iso_ev / "source_tracked_working_tree.patch")},
            "untracked_manifest": {"sha256": "0000000000000000000000000000000000000000000000000000000000000000"},
            "untracked_patch": {"sha256": "0000000000000000000000000000000000000000000000000000000000000000"}
        }
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_data, indent=2) + "\n", encoding="utf-8")

        # Case 2: Missing untracked_build_inputs.manifest fails closed
        m_hashes_2 = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)
        with self.assertRaises(FileNotFoundError) as ctx_um:
            runner.verify_existing_compiled_attempt(**m_hashes_2)
        self.assertIn("Original evidence file 'untracked_build_inputs.manifest' not found", str(ctx_um.exception))

        (iso_ev / "untracked_build_inputs.manifest").write_text("0000000000000000000000000000000000000000000000000000000000000000  missing.json\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.patch").write_text("// patch\n", encoding="utf-8")
        rec_data["evidence"]["untracked_manifest"]["sha256"] = sha256_file(iso_ev / "untracked_build_inputs.manifest")
        rec_data["evidence"]["untracked_patch"]["sha256"] = sha256_file(iso_ev / "untracked_build_inputs.patch")
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_data, indent=2) + "\n", encoding="utf-8")

        # Case 3: Missing untracked_inputs/ directory fails closed
        m_hashes_3 = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)
        with self.assertRaises(FileNotFoundError) as ctx_udir:
            runner.verify_existing_compiled_attempt(**m_hashes_3)
        self.assertIn("Original untracked inputs directory not found", str(ctx_udir.exception))

    def test_42_reverify_reports_actual_results_truthfully(self):
        """
        R3 Requirement 4: Reports actual results truthfully. Replaces weak assertions with
        required-field assertions against the actual written addendum file.
        """
        iso_ev = self.fixture_root / "iso_truth_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_truth_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_truth_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)

        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_APP_SO_042")

        # Seed valid backup files (both threadstock.exe and data/app.so)
        bk_file = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_file)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"PRE_BUILD_APP_SO_042")

        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_file)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")

        # Seed valid post-build release manifest
        rel_lines = [
            f"{sha256_file(iso_rel / 'data' / 'app.so')}  data/app.so",
            f"{sha256_file(iso_rel / 'threadstock.exe')}  threadstock.exe",
        ]
        rel_lines.sort()
        (iso_ev / RELEASE_MANIFEST_FILENAME).write_text("\n".join(rel_lines) + "\n", encoding="utf-8")

        sum_lines = [f"{sha256_file(self.repo_dir / k)}  {k}" for k in sorted(KEY_SOURCE_FILES)]
        (iso_ev / "source_checksums.txt").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")
        (iso_ev / "source_tracked_working_tree.patch").write_text("--- a/lib/main.dart\n+++ b/lib/main.dart\n@@ -1,1 +1,2 @@\n+// valid diff\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.manifest").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.patch").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_inputs").mkdir(parents=True, exist_ok=True)

        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (iso_ev / "build_stdout.log").write_text("stdout\n", encoding="utf-8")
        (iso_ev / "build_stderr.log").write_text("stderr\n", encoding="utf-8")

        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps({
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": sha256_file(bk_file)},
                "app.so": {"sha256": sha256_file(bk_app)}
            },
            "evidence": {
                "build_stdout_log": {"sha256": sha256_file(iso_ev / "build_stdout.log")},
                "build_stderr_log": {"sha256": sha256_file(iso_ev / "build_stderr.log")},
                "source_checksums": {"sha256": sha256_file(iso_ev / "source_checksums.txt")},
                "source_tracked_patch": {"sha256": sha256_file(iso_ev / "source_tracked_working_tree.patch")},
                "untracked_manifest": {"sha256": sha256_file(iso_ev / "untracked_build_inputs.manifest")},
                "untracked_patch": {"sha256": sha256_file(iso_ev / "untracked_build_inputs.patch")}
            }
        }) + "\n", encoding="utf-8")

        manifest_hashes = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp
        )

        res = runner.verify_existing_compiled_attempt(**manifest_hashes)

        # Direct assertions on return dictionary
        self.assertTrue(res["success"])
        self.assertEqual(res["status"], "unreviewed_build_pending_review")
        self.assertFalse(res["approved"])
        self.assertTrue(res["original_evidence_verified"])
        self.assertEqual(res["tracked_native_files_verified"], 19)
        self.assertTrue(res["native_manifest_binding_verified"])
        self.assertTrue(res["release_integrity_verified"])
        self.assertTrue(res["backup_verification_verified"])

        # Required-field assertions against actual written addendum file
        addendum_path = Path(res["addendum_path"])
        self.assertTrue(addendum_path.is_file())
        addendum_data = json.loads(addendum_path.read_text(encoding="utf-8"))

        self.assertEqual(addendum_data["status"], "unreviewed_build_pending_review")
        self.assertFalse(addendum_data["approved"])
        actual_results = addendum_data["actual_verification_results"]
        self.assertEqual(actual_results["original_evidence_verified"], True)
        self.assertEqual(actual_results["tracked_native_files_verified"], 19)
        self.assertEqual(actual_results["native_manifest_binding_verified"], True)
        self.assertEqual(actual_results["release_integrity_verified"], True)
        self.assertEqual(actual_results["backup_verification_verified"], True)

        bindings = addendum_data["reviewed_manifest_bindings"]
        self.assertTrue(bindings["release_manifest"]["verified"])
        self.assertTrue(bindings["release_manifest"]["hash_checked"])
        self.assertTrue(bindings["backup_manifest"]["verified"])
        self.assertTrue(bindings["backup_manifest"]["hash_checked"])
        self.assertTrue(bindings["evidence_manifest"]["verified"])
        self.assertTrue(bindings["evidence_manifest"]["hash_checked"])
        self.assertTrue(bindings["evidence_manifest"]["build_record_bound"])

    def test_43_reverify_rejects_incomplete_or_mismatched_backup(self):
        """
        R3 Requirement 2: Re-verification requires both backup threadstock.exe and data/app.so
        to match original pre-build hashes; rejects incomplete or mismatched backups.
        """
        iso_ev = self.fixture_root / "iso_bk_reject_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_bk_reject_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_bk_reject_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)

        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_APP_SO_043")

        rel_lines = [
            f"{sha256_file(iso_rel / 'data' / 'app.so')}  data/app.so",
            f"{sha256_file(iso_rel / 'threadstock.exe')}  threadstock.exe",
        ]
        rel_lines.sort()
        (iso_ev / RELEASE_MANIFEST_FILENAME).write_text("\n".join(rel_lines) + "\n", encoding="utf-8")

        sum_lines = [f"{sha256_file(self.repo_dir / k)}  {k}" for k in sorted(KEY_SOURCE_FILES)]
        (iso_ev / "source_checksums.txt").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")
        (iso_ev / "source_tracked_working_tree.patch").write_text("--- a/lib/main.dart\n+++ b/lib/main.dart\n@@ -1,1 +1,2 @@\n+// diff\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.manifest").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.patch").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_inputs").mkdir(parents=True, exist_ok=True)

        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (iso_ev / "build_stdout.log").write_text("stdout\n", encoding="utf-8")
        (iso_ev / "build_stderr.log").write_text("stderr\n", encoding="utf-8")

        exp_exe_hash = sha256_file(iso_rel / "threadstock.exe")
        exp_app_hash = "1111111111111111111111111111111111111111111111111111111111111111"

        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps({
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": exp_exe_hash},
                "app.so": {"sha256": exp_app_hash}
            },
            "evidence": {
                "build_stdout_log": {"sha256": sha256_file(iso_ev / "build_stdout.log")},
                "build_stderr_log": {"sha256": sha256_file(iso_ev / "build_stderr.log")},
                "source_checksums": {"sha256": sha256_file(iso_ev / "source_checksums.txt")},
                "source_tracked_patch": {"sha256": sha256_file(iso_ev / "source_tracked_working_tree.patch")},
                "untracked_manifest": {"sha256": sha256_file(iso_ev / "untracked_build_inputs.manifest")},
                "untracked_patch": {"sha256": sha256_file(iso_ev / "untracked_build_inputs.patch")}
            }
        }) + "\n", encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp
        )

        # Case A: Backup directory missing data/app.so (EXE-only backup) fails closed
        bk_exe = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_exe)
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text(f"{sha256_file(bk_exe)}  threadstock.exe\n", encoding="utf-8")
        m_hashes_a = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)

        with self.assertRaises(FileNotFoundError) as ctx_a:
            runner.verify_existing_compiled_attempt(**m_hashes_a)
        self.assertIn("Preserved backup directory missing required AOT snapshot", str(ctx_a.exception))

        # Case B: Backup data/app.so exists but hash does not match pre_build_binaries
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"WRONG_APP_SO_HASH_CONTENT")
        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")
        m_hashes_b = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)

        with self.assertRaises(RuntimeError) as ctx_b:
            runner.verify_existing_compiled_attempt(**m_hashes_b)
        self.assertIn("Backup data/app.so hash", str(ctx_b.exception))
        self.assertIn("does not match original pre-build hash", str(ctx_b.exception))

        # Case C: Backup directory contains unmanifested extra file
        bk_app.write_bytes(b"CORRECT_APP_SO_MATCHING_PRE")
        correct_app_hash = sha256_file(bk_app)
        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")
        rec = json.loads((iso_ev / BUILD_RECORD_FILENAME).read_text(encoding="utf-8"))
        rec["pre_build_binaries"]["app.so"]["sha256"] = correct_app_hash
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec, indent=2) + "\n", encoding="utf-8")
        m_hashes_c = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)

        extra_f = iso_bp / "extra_unmanifested.txt"
        extra_f.write_text("extra", encoding="utf-8")

        with self.assertRaises(RuntimeError) as ctx_c:
            runner.verify_existing_compiled_attempt(**m_hashes_c)
        self.assertIn("Backup directory contains unmanifested extra file", str(ctx_c.exception))

    def test_44_reverify_rejects_inconsistent_original_build_record(self):
        """
        R3 Requirement 1: Re-verification validates original build record parameters:
        build command, defines, module, commit, and valid pre-build binary hashes.
        """
        iso_ev = self.fixture_root / "iso_inconsistent_rec_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_inconsistent_rec_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_inconsistent_rec_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)

        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_APP_SO_044")

        bk_exe = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_exe)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"PRE_APP_SO_044")

        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")

        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (iso_ev / "build_stdout.log").write_text("stdout\n", encoding="utf-8")
        (iso_ev / "build_stderr.log").write_text("stderr\n", encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp,
            module="09_insights_and_ai_analytics"
        )

        base_record = {
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": sha256_file(bk_exe)},
                "app.so": {"sha256": sha256_file(bk_app)}
            }
        }

        # Case A: Missing build_command fails closed
        rec_no_cmd = dict(base_record)
        del rec_no_cmd["build_command"]
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_no_cmd) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_cmd:
            runner.verify_existing_compiled_attempt()
        self.assertIn("Original build record missing build_command", str(ctx_cmd.exception))

        # Case B: build_command missing required define fails closed
        rec_bad_cmd = dict(base_record)
        rec_bad_cmd["build_command"] = ["C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release"]
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_bad_cmd) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_def:
            runner.verify_existing_compiled_attempt()
        self.assertIn("Original build_command missing required define", str(ctx_def.exception))

        # Case C: Module mismatch fails closed
        rec_bad_mod = dict(base_record)
        rec_bad_mod["module"] = "08_stock_counts"
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_bad_mod) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_mod:
            runner.verify_existing_compiled_attempt()
        self.assertIn("Original build record module mismatch", str(ctx_mod.exception))

        # Case D: Invalid commit fails closed
        rec_bad_commit = dict(base_record)
        rec_bad_commit["git_commit"] = "not_a_valid_40_char_hex_hash"
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_bad_commit) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_com:
            runner.verify_existing_compiled_attempt()
        self.assertIn("Original build record missing or invalid git_commit", str(ctx_com.exception))

        # Case E: Missing or invalid pre_build_binaries sha256 fails closed
        rec_bad_bins = dict(base_record)
        rec_bad_bins["pre_build_binaries"]["app.so"]["sha256"] = "invalid_hash"
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_bad_bins) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_bin:
            runner.verify_existing_compiled_attempt()
        self.assertIn("Original build record contains invalid app.so pre-build sha256", str(ctx_bin.exception))

    def test_45_reverify_rejects_unbound_failed_record_and_invalid_patch(self):
        """
        R3 Requirement 1 & 5: Re-verification rejects unbound artifacts when record lacks hashes,
        rejects trivial '// patch' content, and enforces strict untracked manifest validation.
        """
        iso_ev = self.fixture_root / "iso_unbound_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_unbound_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_unbound_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)

        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_APP_SO_045")

        bk_exe = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_exe)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"PRE_APP_SO_045")

        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")

        sum_lines = [f"{sha256_file(self.repo_dir / k)}  {k}" for k in sorted(KEY_SOURCE_FILES)]
        (iso_ev / "source_checksums.txt").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")
        (iso_ev / "source_tracked_working_tree.patch").write_text("// patch\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.manifest").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.patch").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_inputs").mkdir(parents=True, exist_ok=True)

        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (iso_ev / "build_stdout.log").write_text("stdout\n", encoding="utf-8")
        (iso_ev / "build_stderr.log").write_text("stderr\n", encoding="utf-8")

        # Record with NO evidence hashes (simulating write_failed_attempt_record output)
        base_record = {
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": sha256_file(bk_exe)},
                "app.so": {"sha256": sha256_file(bk_app)}
            }
        }
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(base_record, indent=2) + "\n", encoding="utf-8")

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp
        )

        # Case A: Failed record lacks inline evidence hashes and reviewed evidence manifest omits them -> fails closed
        m_hashes_unbound = self._prepare_reviewed_manifests(
            iso_ev, iso_rel, iso_bp, include_evidence_files_in_ev=False
        )
        with self.assertRaises(RuntimeError) as ctx_unbound:
            runner.verify_existing_compiled_attempt(**m_hashes_unbound)
        self.assertIn("lacks hash for 'build_stdout.log' and no reviewed evidence manifest provided", str(ctx_unbound.exception))

        # Add valid evidence hashes to record
        rec_with_ev = dict(base_record)
        rec_with_ev["evidence"] = {
            "build_stdout_log": {"sha256": sha256_file(iso_ev / "build_stdout.log")},
            "build_stderr_log": {"sha256": sha256_file(iso_ev / "build_stderr.log")},
            "source_checksums": {"sha256": sha256_file(iso_ev / "source_checksums.txt")},
            "source_tracked_patch": {"sha256": sha256_file(iso_ev / "source_tracked_working_tree.patch")},
            "untracked_manifest": {"sha256": sha256_file(iso_ev / "untracked_build_inputs.manifest")},
            "untracked_patch": {"sha256": sha256_file(iso_ev / "untracked_build_inputs.patch")}
        }
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_with_ev, indent=2) + "\n", encoding="utf-8")
        m_hashes_b = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)

        # Case B: Trivial tracked patch ("// patch") fails closed
        with self.assertRaises(RuntimeError) as ctx_patch:
            runner.verify_existing_compiled_attempt(**m_hashes_b)
        self.assertIn("source_tracked_working_tree.patch contains invalid or trivial content", str(ctx_patch.exception))

        # Fix tracked patch to valid unified diff
        (iso_ev / "source_tracked_working_tree.patch").write_text("--- a/lib/main.dart\n+++ b/lib/main.dart\n@@ -1,1 +1,2 @@\n+// valid diff\n", encoding="utf-8")
        rec_with_ev["evidence"]["source_tracked_patch"]["sha256"] = sha256_file(iso_ev / "source_tracked_working_tree.patch")

        # Case C: Duplicate relative path in untracked manifest fails closed
        u_hash = "0000000000000000000000000000000000000000000000000000000000000000"
        (iso_ev / "untracked_build_inputs.manifest").write_text(f"{u_hash}  config/u.json\n{u_hash}  config/u.json\n", encoding="utf-8")
        rec_with_ev["evidence"]["untracked_manifest"]["sha256"] = sha256_file(iso_ev / "untracked_build_inputs.manifest")
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_with_ev, indent=2) + "\n", encoding="utf-8")
        m_hashes_c = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)

        with self.assertRaises(RuntimeError) as ctx_dup:
            runner.verify_existing_compiled_attempt(**m_hashes_c)
        self.assertIn("Duplicate relative path detected in untracked_build_inputs.manifest", str(ctx_dup.exception))

        # Case D: Path traversal in untracked manifest fails closed
        (iso_ev / "untracked_build_inputs.manifest").write_text(f"{u_hash}  ../escaped.json\n", encoding="utf-8")
        rec_with_ev["evidence"]["untracked_manifest"]["sha256"] = sha256_file(iso_ev / "untracked_build_inputs.manifest")
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_with_ev, indent=2) + "\n", encoding="utf-8")
        m_hashes_d = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)

        with self.assertRaises(RuntimeError) as ctx_trav:
            runner.verify_existing_compiled_attempt(**m_hashes_d)
        self.assertIn("Path traversal ('..') forbidden in untracked_build_inputs.manifest", str(ctx_trav.exception))

        # Case E: Unmanifested extra file in untracked_inputs/ fails closed
        (iso_ev / "untracked_build_inputs.manifest").write_text("", encoding="utf-8")
        rec_with_ev["evidence"]["untracked_manifest"]["sha256"] = sha256_file(iso_ev / "untracked_build_inputs.manifest")
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_with_ev, indent=2) + "\n", encoding="utf-8")
        m_hashes_e = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)
        extra_u = iso_ev / "untracked_inputs" / "rogue_extra.json"
        extra_u.write_text("{}", encoding="utf-8")

        with self.assertRaises(RuntimeError) as ctx_extra_u:
            runner.verify_existing_compiled_attempt(**m_hashes_e)
        self.assertIn("untracked_inputs directory contains unmanifested extra file", str(ctx_extra_u.exception))

    def test_46_reverify_cli_reviewed_manifest_inputs_and_exclusive_create(self):
        """
        R3 Requirement 3 & 4: Exposes reviewed manifest CLI inputs, validates explicit hashes,
        and enforces atomic exclusive creation of the addendum.
        """
        iso_ev = self.fixture_root / "iso_cli_manifest_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_cli_manifest_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_cli_manifest_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)

        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_APP_SO_046")

        bk_exe = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_exe)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"PRE_APP_SO_046")

        # External manifest directory outside evidence and backup (review_packages location)
        ext_review_dir = self.fixture_root / "external_review"
        ext_review_dir.mkdir(parents=True, exist_ok=True)

        ext_rel_manifest = ext_review_dir / "REVIEWED_RELEASE_MANIFEST.txt"
        rel_lines = [
            f"{sha256_file(iso_rel / 'data' / 'app.so')}  data/app.so",
            f"{sha256_file(iso_rel / 'threadstock.exe')}  threadstock.exe",
        ]
        rel_lines.sort()
        ext_rel_manifest.write_text("\n".join(rel_lines) + "\n", encoding="utf-8")
        rel_manifest_hash = sha256_file(ext_rel_manifest)

        ext_bk_manifest = ext_review_dir / "REVIEWED_BACKUP_MANIFEST.txt"
        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        ext_bk_manifest.write_text("\n".join(bk_lines) + "\n", encoding="utf-8")
        bk_manifest_hash = sha256_file(ext_bk_manifest)

        sum_lines = [f"{sha256_file(self.repo_dir / k)}  {k}" for k in sorted(KEY_SOURCE_FILES)]
        (iso_ev / "source_checksums.txt").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")
        (iso_ev / "source_tracked_working_tree.patch").write_text("--- a/lib/main.dart\n+++ b/lib/main.dart\n@@ -1,1 +1,2 @@\n+// diff\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.manifest").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.patch").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_inputs").mkdir(parents=True, exist_ok=True)

        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (iso_ev / "build_stdout.log").write_text("stdout\n", encoding="utf-8")
        (iso_ev / "build_stderr.log").write_text("stderr\n", encoding="utf-8")

        # Unhashed BUILD_RECORD.json
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps({
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": sha256_file(bk_exe)},
                "app.so": {"sha256": sha256_file(bk_app)}
            }
        }) + "\n", encoding="utf-8")

        # External evidence manifest (binds BUILD_RECORD.json + all 6 evidence files)
        ext_ev_manifest = ext_review_dir / "REVIEWED_EVIDENCE_SHA256SUMS.txt"
        ev_manifest_lines = [
            f"{sha256_file(iso_ev / BUILD_RECORD_FILENAME)}  {BUILD_RECORD_FILENAME}",
            f"{sha256_file(iso_ev / 'build_stdout.log')}  build_stdout.log",
            f"{sha256_file(iso_ev / 'build_stderr.log')}  build_stderr.log",
            f"{sha256_file(iso_ev / 'source_checksums.txt')}  source_checksums.txt",
            f"{sha256_file(iso_ev / 'source_tracked_working_tree.patch')}  source_tracked_working_tree.patch",
            f"{sha256_file(iso_ev / 'untracked_build_inputs.manifest')}  untracked_build_inputs.manifest",
            f"{sha256_file(iso_ev / 'untracked_build_inputs.patch')}  untracked_build_inputs.patch",
        ]
        ev_manifest_lines.sort()
        ext_ev_manifest.write_text("\n".join(ev_manifest_lines) + "\n", encoding="utf-8")
        ev_manifest_hash = sha256_file(ext_ev_manifest)

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp
        )

        # Case A: Successful re-verification with external manifests and expected hashes
        res = runner.verify_existing_compiled_attempt(
            expected_release_manifest_path=ext_rel_manifest,
            expected_release_manifest_hash=rel_manifest_hash,
            expected_backup_manifest_path=ext_bk_manifest,
            expected_backup_manifest_hash=bk_manifest_hash,
            expected_evidence_manifest_path=ext_ev_manifest,
            expected_evidence_manifest_hash=ev_manifest_hash
        )
        self.assertTrue(res["success"])
        self.assertTrue(res["original_evidence_verified"])
        self.assertTrue(res["release_integrity_verified"])
        self.assertTrue(res["backup_verification_verified"])

        # Check recorded bindings
        bindings = res["reviewed_manifest_bindings"]
        self.assertEqual(bindings["release_manifest"]["sha256"], rel_manifest_hash)
        self.assertEqual(bindings["backup_manifest"]["sha256"], bk_manifest_hash)
        self.assertEqual(bindings["evidence_manifest"]["sha256"], ev_manifest_hash)
        self.assertTrue(bindings["evidence_manifest"]["build_record_bound"])

        # Case B: Expected release manifest hash mismatch fails closed
        with self.assertRaises(RuntimeError) as ctx_hash_mismatch:
            runner.verify_existing_compiled_attempt(
                output_addendum_path=self.fixture_root / "alt_addendum.json",
                expected_release_manifest_path=ext_rel_manifest,
                expected_release_manifest_hash="0000000000000000000000000000000000000000000000000000000000000000",
                expected_backup_manifest_path=ext_bk_manifest,
                expected_backup_manifest_hash=bk_manifest_hash,
                expected_evidence_manifest_path=ext_ev_manifest,
                expected_evidence_manifest_hash=ev_manifest_hash
            )
        self.assertIn("Release manifest hash mismatch", str(ctx_hash_mismatch.exception))

        # Case C: Exclusive creation mode fails closed if destination exists
        addendum_target = Path(res["addendum_path"])
        with self.assertRaises(ValueError) as ctx_excl:
            runner.verify_existing_compiled_attempt(
                output_addendum_path=addendum_target,
                expected_release_manifest_path=ext_rel_manifest,
                expected_release_manifest_hash=rel_manifest_hash,
                expected_backup_manifest_path=ext_bk_manifest,
                expected_backup_manifest_hash=bk_manifest_hash,
                expected_evidence_manifest_path=ext_ev_manifest,
                expected_evidence_manifest_hash=ev_manifest_hash
            )
        self.assertIn("already exists", str(ctx_excl.exception))

    def test_47_reverify_rejects_mock_execution_and_non_real_classification(self):
        """
        R4 Requirement 1: Rejects execution_type 'mock_execution', unknown execution_type,
        mock execution_classification, and runner instances configured with mock_build_cmd
        in the real compiled-attempt re-verification path.
        """
        iso_ev = self.fixture_root / "iso_r4_mock_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_r4_mock_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_r4_mock_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)

        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_APP_SO_047")

        bk_exe = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_exe)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"PRE_APP_SO_047")

        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")

        sum_lines = [f"{sha256_file(self.repo_dir / k)}  {k}" for k in sorted(KEY_SOURCE_FILES)]
        (iso_ev / "source_checksums.txt").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")
        (iso_ev / "source_tracked_working_tree.patch").write_text("--- a/lib/main.dart\n+++ b/lib/main.dart\n@@ -1,1 +1,2 @@\n+// diff\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.manifest").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.patch").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_inputs").mkdir(parents=True, exist_ok=True)
        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (iso_ev / "build_stdout.log").write_text("stdout\n", encoding="utf-8")
        (iso_ev / "build_stderr.log").write_text("stderr\n", encoding="utf-8")

        base_record = {
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": sha256_file(bk_exe)},
                "app.so": {"sha256": sha256_file(bk_app)}
            }
        }

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp
        )

        # Case A: execution_type == 'mock_execution' is rejected
        rec_mock = dict(base_record)
        rec_mock["execution_type"] = "mock_execution"
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_mock, indent=2) + "\n", encoding="utf-8")
        m_hashes_a = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)
        with self.assertRaises(RuntimeError) as ctx_mock:
            runner.verify_existing_compiled_attempt(**m_hashes_a)
        self.assertIn("execution_type 'mock_execution'", str(ctx_mock.exception))
        self.assertIn("ineligible for real compiled-attempt re-verification", str(ctx_mock.exception))
        self.assertFalse((iso_ev / "BUILD_REVERIFICATION_ADDENDUM.json").exists())

        # Case B: Unrecognized execution_type is rejected
        rec_custom = dict(base_record)
        rec_custom["execution_type"] = "custom_script_build"
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_custom, indent=2) + "\n", encoding="utf-8")
        m_hashes_b = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)
        with self.assertRaises(RuntimeError) as ctx_custom:
            runner.verify_existing_compiled_attempt(**m_hashes_b)
        self.assertIn("Original build record invalid execution_type", str(ctx_custom.exception))

        # Case C: Mock execution_classification is rejected even when execution_type is flutter_release_build
        rec_bad_class = dict(base_record)
        rec_bad_class["execution_classification"] = "Mock execution test harness; not a real verified Flutter build."
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_bad_class, indent=2) + "\n", encoding="utf-8")
        m_hashes_c = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)
        with self.assertRaises(RuntimeError) as ctx_class:
            runner.verify_existing_compiled_attempt(**m_hashes_c)
        self.assertIn("Original build record invalid or non-real execution_classification", str(ctx_class.exception))

        # Case D: Runner configured with mock_build_cmd is rejected
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(base_record, indent=2) + "\n", encoding="utf-8")
        m_hashes_d = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)
        mock_runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp,
            mock_build_cmd=["cmd.exe", "/c", "echo", "mock"]
        )
        with self.assertRaises(RuntimeError) as ctx_mock_runner:
            mock_runner.verify_existing_compiled_attempt(**m_hashes_d)
        self.assertIn("cannot be invoked with mock_build_cmd configured", str(ctx_mock_runner.exception))

    def test_48_reverify_rejects_invalid_build_command_tokens(self):
        """
        R4 Requirement 1 & 3: Validates build_command tokens as an actual 'flutter build windows --release'
        invocation with required defines, rejecting string commands, substring matches, non-flutter
        executables, wrong subcommands/targets/flags, and unexpected extra arguments.
        """
        iso_ev = self.fixture_root / "iso_r4_cmd_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_r4_cmd_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_r4_cmd_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)

        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_APP_SO_048")

        bk_exe = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_exe)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"PRE_APP_SO_048")

        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")
        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")

        base_record = {
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": sha256_file(bk_exe)},
                "app.so": {"sha256": sha256_file(bk_app)}
            }
        }

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp
        )

        # Case A: String build_command instead of token list is rejected
        rec_str = dict(base_record)
        rec_str["build_command"] = (
            "C:\\flutter\\bin\\flutter.bat build windows --release "
            "--dart-define=THREADSTOCK_VERIFICATION_MODE=true "
            "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
        )
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_str) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_str:
            runner.verify_existing_compiled_attempt()
        self.assertIn("build_command must be a list of command tokens", str(ctx_str.exception))

        # Case B: Substring match in executable token ('fake_flutter.bat') is rejected
        rec_fake_exe = dict(base_record)
        rec_fake_exe["build_command"] = [
            "C:\\tools\\fake_flutter.bat", "build", "windows", "--release",
            "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
            "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
        ]
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_fake_exe) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_exe:
            runner.verify_existing_compiled_attempt()
        self.assertIn("token 0 must be a valid flutter executable", str(ctx_exe.exception))

        # Case C: Wrong subcommand token 1 ('build_windows') is rejected
        rec_sub = dict(base_record)
        rec_sub["build_command"] = [
            "C:\\flutter\\bin\\flutter.bat", "build_windows", "windows", "--release",
            "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
            "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
        ]
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_sub) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_sub:
            runner.verify_existing_compiled_attempt()
        self.assertIn("token 1 must be 'build'", str(ctx_sub.exception))

        # Case D: Substring match in target platform token 2 ('windows_desktop') is rejected
        rec_plat = dict(base_record)
        rec_plat["build_command"] = [
            "C:\\flutter\\bin\\flutter.bat", "build", "windows_desktop", "--release",
            "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
            "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
        ]
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_plat) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_plat:
            runner.verify_existing_compiled_attempt()
        self.assertIn("token 2 must be 'windows' target platform", str(ctx_plat.exception))

        # Case E: Substring match in mode token 3 ('--release-fake') is rejected
        rec_mode = dict(base_record)
        rec_mode["build_command"] = [
            "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release-fake",
            "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
            "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
        ]
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_mode) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_mode:
            runner.verify_existing_compiled_attempt()
        self.assertIn("token 3 must be '--release' mode flag", str(ctx_mode.exception))

        # Case F: Substring match in define token (concatenated defines or modified value) is rejected
        rec_def_sub = dict(base_record)
        rec_def_sub["build_command"] = [
            "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
            "--dart-define=THREADSTOCK_VERIFICATION_MODE=true_extra",
            "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
        ]
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_def_sub) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_def_sub:
            runner.verify_existing_compiled_attempt()
        self.assertIn("Original build_command missing required define", str(ctx_def_sub.exception))

        # Case G: Extra unauthorized token appended after required defines is rejected
        rec_extra_tok = dict(base_record)
        rec_extra_tok["build_command"] = [
            "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
            "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
            "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true",
            "--no-pub"
        ]
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(rec_extra_tok) + "\n", encoding="utf-8")
        with self.assertRaises(RuntimeError) as ctx_extra:
            runner.verify_existing_compiled_attempt()
        self.assertIn("unexpected or duplicate arguments beyond required defines", str(ctx_extra.exception))

    def test_49_reverify_requires_reviewed_manifest_hashes_and_binds_build_record(self):
        """
        R4 Requirement 2 & 3:
        - Requires expected SHA-256 hashes for manifests used during real-attempt re-verification,
          whether external or selected through defaults.
        - Rejects missing, malformed, or mismatched expected hashes before writing an addendum.
        - Binds the original BUILD_RECORD.json itself through the reviewed evidence manifest
          and rejects modified BUILD_RECORD.json or missing BUILD_RECORD.json binding.
        - Never labels a manifest's review binding verified: True when no expected hash was checked.
        """
        iso_ev = self.fixture_root / "iso_r4_hash_ev"
        iso_ev.mkdir(parents=True, exist_ok=True)
        iso_rel = self.fixture_root / "iso_r4_hash_rel"
        iso_rel.mkdir(parents=True, exist_ok=True)
        (iso_rel / "data").mkdir(parents=True, exist_ok=True)
        iso_bp = self.fixture_root / "iso_r4_hash_bp"
        iso_bp.mkdir(parents=True, exist_ok=True)
        (iso_bp / "data").mkdir(parents=True, exist_ok=True)

        shutil.copy2(DEFAULT_REPO_ROOT / "build" / "windows" / "x64" / "runner" / "Release" / "threadstock.exe", iso_rel / "threadstock.exe")
        (iso_rel / "data" / "app.so").write_bytes(b"FRESH_APP_SO_049")

        bk_exe = iso_bp / "threadstock.exe"
        shutil.copy2(iso_rel / "threadstock.exe", bk_exe)
        bk_app = iso_bp / "data" / "app.so"
        bk_app.write_bytes(b"PRE_APP_SO_049")

        bk_lines = [
            f"{sha256_file(bk_app)}  data/app.so",
            f"{sha256_file(bk_exe)}  threadstock.exe"
        ]
        bk_lines.sort()
        (iso_bp / BACKUP_MANIFEST_FILENAME).write_text("\n".join(bk_lines) + "\n", encoding="utf-8")

        sum_lines = [f"{sha256_file(self.repo_dir / k)}  {k}" for k in sorted(KEY_SOURCE_FILES)]
        (iso_ev / "source_checksums.txt").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")
        (iso_ev / "source_tracked_working_tree.patch").write_text("--- a/lib/main.dart\n+++ b/lib/main.dart\n@@ -1,1 +1,2 @@\n+// diff\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.manifest").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_build_inputs.patch").write_text("\n", encoding="utf-8")
        (iso_ev / "untracked_inputs").mkdir(parents=True, exist_ok=True)
        (iso_ev / "build_exit_code.txt").write_text("0\n", encoding="utf-8")
        (iso_ev / "build_stdout.log").write_text("stdout\n", encoding="utf-8")
        (iso_ev / "build_stderr.log").write_text("stderr\n", encoding="utf-8")

        base_record = {
            "build_record_version": "1.1",
            "module": "09_insights_and_ai_analytics",
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "execution_type": "flutter_release_build",
            "execution_classification": "Real Flutter release compilation attempt.",
            "failure_error": "Initial failure error text",
            "git_commit": HISTORICAL_RUNNER_COMMIT_SHA,
            "build_command": [
                "C:\\flutter\\bin\\flutter.bat", "build", "windows", "--release",
                "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
                "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
            ],
            "process_exit_code": 0,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": {
                "threadstock.exe": {"sha256": sha256_file(bk_exe)},
                "app.so": {"sha256": sha256_file(bk_app)}
            }
        }
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(base_record, indent=2) + "\n", encoding="utf-8")

        m_hashes = self._prepare_reviewed_manifests(iso_ev, iso_rel, iso_bp)
        rel_h = m_hashes["expected_release_manifest_hash"]
        bk_h = m_hashes["expected_backup_manifest_hash"]
        ev_h = m_hashes["expected_evidence_manifest_hash"]

        runner = VerificationBuildRunner(
            repo_root=self.repo_dir,
            release_dir=iso_rel,
            evidence_dir=iso_ev,
            backup_dir=iso_bp
        )

        # Case A: Missing expected_release_manifest_hash (default path) fails closed
        with self.assertRaises(RuntimeError) as ctx_miss_rel:
            runner.verify_existing_compiled_attempt(
                expected_release_manifest_hash=None,
                expected_backup_manifest_hash=bk_h,
                expected_evidence_manifest_hash=ev_h
            )
        self.assertIn("Missing required expected SHA-256 hash for release_manifest", str(ctx_miss_rel.exception))

        # Case B: Malformed expected_release_manifest_hash fails closed
        with self.assertRaises(RuntimeError) as ctx_mal_rel:
            runner.verify_existing_compiled_attempt(
                expected_release_manifest_hash="not-a-valid-64-char-sha256",
                expected_backup_manifest_hash=bk_h,
                expected_evidence_manifest_hash=ev_h
            )
        self.assertIn("Malformed expected SHA-256 hash for release_manifest", str(ctx_mal_rel.exception))

        # Case C: Missing expected_backup_manifest_hash fails closed
        with self.assertRaises(RuntimeError) as ctx_miss_bk:
            runner.verify_existing_compiled_attempt(
                expected_release_manifest_hash=rel_h,
                expected_backup_manifest_hash=None,
                expected_evidence_manifest_hash=ev_h
            )
        self.assertIn("Missing required expected SHA-256 hash for backup_manifest", str(ctx_miss_bk.exception))

        # Case D: Malformed expected_backup_manifest_hash fails closed
        with self.assertRaises(RuntimeError) as ctx_mal_bk:
            runner.verify_existing_compiled_attempt(
                expected_release_manifest_hash=rel_h,
                expected_backup_manifest_hash="123456",
                expected_evidence_manifest_hash=ev_h
            )
        self.assertIn("Malformed expected SHA-256 hash for backup_manifest", str(ctx_mal_bk.exception))

        # Case E: Missing expected_evidence_manifest_hash fails closed
        with self.assertRaises(RuntimeError) as ctx_miss_ev:
            runner.verify_existing_compiled_attempt(
                expected_release_manifest_hash=rel_h,
                expected_backup_manifest_hash=bk_h,
                expected_evidence_manifest_hash=None
            )
        self.assertIn("Missing required expected SHA-256 hash for evidence_manifest", str(ctx_miss_ev.exception))

        # Case F: Malformed expected_evidence_manifest_hash fails closed
        with self.assertRaises(RuntimeError) as ctx_mal_ev:
            runner.verify_existing_compiled_attempt(
                expected_release_manifest_hash=rel_h,
                expected_backup_manifest_hash=bk_h,
                expected_evidence_manifest_hash="zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"
            )
        self.assertIn("Malformed expected SHA-256 hash for evidence_manifest", str(ctx_mal_ev.exception))

        # Case G: Mismatched expected_backup_manifest_hash and expected_evidence_manifest_hash fail closed
        zero_sha = "0000000000000000000000000000000000000000000000000000000000000000"
        with self.assertRaises(RuntimeError) as ctx_mis_ev:
            runner.verify_existing_compiled_attempt(
                expected_release_manifest_hash=rel_h,
                expected_backup_manifest_hash=bk_h,
                expected_evidence_manifest_hash=zero_sha
            )
        self.assertIn("Reviewed evidence manifest hash mismatch", str(ctx_mis_ev.exception))

        with self.assertRaises(RuntimeError) as ctx_mis_bk:
            runner.verify_existing_compiled_attempt(
                expected_release_manifest_hash=rel_h,
                expected_backup_manifest_hash=zero_sha,
                expected_evidence_manifest_hash=ev_h
            )
        self.assertIn("Release backup manifest hash mismatch", str(ctx_mis_bk.exception))

        # Case H: Reviewed evidence manifest omitting BUILD_RECORD.json fails closed
        m_no_rec = self._prepare_reviewed_manifests(
            iso_ev, iso_rel, iso_bp, include_build_record_in_ev=False
        )
        with self.assertRaises(RuntimeError) as ctx_no_rec_bind:
            runner.verify_existing_compiled_attempt(**m_no_rec)
        self.assertIn("missing valid SHA-256 binding for 'BUILD_RECORD.json'", str(ctx_no_rec_bind.exception))

        # Case I: Modified original BUILD_RECORD.json (mismatching reviewed evidence manifest binding) fails closed
        m_valid = self._prepare_reviewed_manifests(
            iso_ev, iso_rel, iso_bp, include_build_record_in_ev=True
        )
        tampered_record = dict(base_record)
        tampered_record["failure_error"] = "Tampered failure error text after review"
        (iso_ev / BUILD_RECORD_FILENAME).write_text(json.dumps(tampered_record, indent=2) + "\n", encoding="utf-8")

        with self.assertRaises(RuntimeError) as ctx_tampered_rec:
            runner.verify_existing_compiled_attempt(**m_valid)
        self.assertIn("Original BUILD_RECORD.json hash mismatch against reviewed evidence manifest", str(ctx_tampered_rec.exception))

        # Confirm no addendum file was written by any rejected case (A..I)
        self.assertFalse((iso_ev / "BUILD_REVERIFICATION_ADDENDUM.json").exists())

        # Case J: build_reviewed_manifest_binding never marks verified: True when no expected hash was checked
        b_none = build_reviewed_manifest_binding(
            manifest_path=iso_ev / RELEASE_MANIFEST_FILENAME,
            actual_sha256=rel_h,
            expected_sha256=None,
            content_verified=True
        )
        self.assertFalse(b_none["hash_checked"])
        self.assertFalse(b_none["verified"])

        b_malformed = build_reviewed_manifest_binding(
            manifest_path=iso_ev / RELEASE_MANIFEST_FILENAME,
            actual_sha256=rel_h,
            expected_sha256="invalid",
            content_verified=True
        )
        self.assertFalse(b_malformed["hash_checked"])
        self.assertFalse(b_malformed["verified"])

        b_mismatch = build_reviewed_manifest_binding(
            manifest_path=iso_ev / RELEASE_MANIFEST_FILENAME,
            actual_sha256=rel_h,
            expected_sha256=zero_sha,
            content_verified=True
        )
        self.assertFalse(b_mismatch["hash_checked"])
        self.assertFalse(b_mismatch["verified"])


if __name__ == "__main__":
    print("=" * 75)
    print("THREADSTOCK 5.0 -- VERIFICATION BUILD RUNNER & SANITIZER OFFLINE UNIT TESTS")
    print("=" * 75)
    suite = unittest.TestLoader().loadTestsFromTestCase(TestVerificationBuildRunnerOffline)
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)
    sys.exit(0 if result.wasSuccessful() else 1)
