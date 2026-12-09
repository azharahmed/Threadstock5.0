#!/usr/bin/env python3
"""
ThreadStock 5.0 -- Stage 6 Verification Build Execution Runner
Module: 09 (Insights & AI Analytics) -- parameterized via --module
Stage: Stage 6 (Windows Desktop Functional Native Verification)

This script implements the concrete verification-build runner:
1. Strict directory validation: rejects overlapping release, backup, and evidence
   paths, and enforces backup and evidence placement strictly outside build/ before writes.
2. Strict source capture: fails closed on Git failures, invalid commit identity,
   missing required source files, or duplicate/mismatched source checksum entries.
   Includes all 14 Module 09 v4 source_links entries alongside existing runner source
   files (21 unique files total, deduplicated) and verifies source_checksums.txt
   against actual file bytes on disk.
3. Pre-build source persistence: persists tracked diff, untracked manifest/patch,
   key checksums, and exact bytes of untracked inputs BEFORE starting the build.
   Preserves source snapshot and records failed-attempt metadata on failure.
4. Pre-build Release backup with bi-directional verification against original Release files.
5. Separate binary stream capture (unmerged build_stdout.log and build_stderr.log)
   with exit code recording. Propagates stream drain and write failures while preserving
   actual process exit code.
6. Detection of source drift between pre-build capture and build completion.
7. Truthful binary provenance: records pre/post binary hashes, rejects all identified
   historical data/app.so snapshots (Transfers + Stock Counts pre-Oct-26 + Stock Counts Oct-26),
   requires post-build data/app.so to differ from the pre-build snapshot, permits an unchanged
   C++ host executable (threadstock.exe) only when supported by its windows/runner/ C++ source
   provenance, and clearly distinguishes mock execution from real Flutter builds.
8. Unapproved BUILD_RECORD.json (all records remain approved: false, identifying Module 09 by default)
   and separate unapproved candidate provenance manifest generation without modifying accepted v4
   or historical approval records.

LIVE BUILD EXECUTION REQUIRES EXPLICIT --authorize-live-execution.
DEFAULT INVOCATION REMAINS STRICTLY NON-EXECUTING.
"""

import os
import sys
import json
import re
import time
import uuid
import shutil
import hashlib
import threading
import subprocess
from pathlib import Path
from typing import Dict, List, Optional, Tuple, Any

DEFAULT_REPO_ROOT = Path(r"d:\Threadstock5.0")
FLUTTER_BAT = Path(r"C:\flutter\bin\flutter.bat")
FLUTTER_EXE = str(FLUTTER_BAT) if FLUTTER_BAT.exists() else "flutter"

DEFAULT_MODULE = "09_insights_and_ai_analytics"

REQUIRED_DEFINES = [
    "--dart-define=THREADSTOCK_VERIFICATION_MODE=true",
    "--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true"
]

DEFAULT_FLUTTER_BUILD_CMD = [
    FLUTTER_EXE,
    "build",
    "windows",
    "--release",
    REQUIRED_DEFINES[0],
    REQUIRED_DEFINES[1]
]

# Existing runner source files from Module 08
MODULE_08_KEY_SOURCE_FILES = [
    "lib/core/config/app_environment.dart",
    "lib/features/inventory/data/stock_count_repository.dart",
    "lib/features/inventory/presentation/pages/inventory_page.dart",
    "lib/features/inventory/presentation/widgets/active_stock_count_view.dart",
    "lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart",
    "windows/runner/main.cpp",
    "windows/runner/win32_window.cpp",
    "pubspec.yaml"
]

# All 14 source_links entries required by Module 09 Stage 6 Tier B readiness revised v4
MODULE_09_SOURCE_LINKS_FILES = [
    "lib/core/config/app_environment.dart",
    "lib/core/network/verification_http_transport.dart",
    "lib/main.dart",
    "lib/features/insights/data/insights_repository.dart",
    "lib/features/insights/presentation/pages/insights_page.dart",
    "lib/features/insights/presentation/widgets/report_studio_view.dart",
    "lib/features/insights/presentation/widgets/schedule_automated_report_dialog.dart",
    "lib/features/insights/presentation/widgets/weekly_sales_summary_view.dart",
    "lib/features/insights/presentation/widgets/profitability_analysis_view.dart",
    "lib/features/insights/presentation/widgets/dead_stock_view.dart",
    "lib/features/inventory/data/stock_ageing_repository.dart",
    "lib/features/ai_studio/data/demand_forecast_repository.dart",
    "lib/features/ai_studio/presentation/pages/ai_studio_page.dart",
    "lib/features/ai_studio/presentation/widgets/demand_forecast_view.dart"
]

CPP_HOST_SOURCE_FILES = [
    "windows/runner/main.cpp",
    "windows/runner/win32_window.cpp"
]


def build_deduplicated_source_file_list(*file_groups: List[str]) -> List[str]:
    """Combines multiple source file lists in order without duplicates, normalizing slashes."""
    seen = set()
    combined: List[str] = []
    for group in file_groups:
        for raw_path in group:
            norm = raw_path.strip().replace("\\", "/")
            if not norm:
                continue
            if norm not in seen:
                seen.add(norm)
                combined.append(norm)
    return combined


KEY_SOURCE_FILES = build_deduplicated_source_file_list(
    MODULE_08_KEY_SOURCE_FILES,
    MODULE_09_SOURCE_LINKS_FILES
)

HISTORICAL_TRANSFERS_EXE_HASH = "df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b"
HISTORICAL_TRANSFERS_APP_SO_HASH = "2fd0b52554c2cba203cc650d845094f22fdecc8d4a498f10878db8c6af09eb18"
HISTORICAL_STOCK_COUNTS_PRE_OCT26_APP_SO_HASH = "9eb34e183a9d95aa7ecbf3d0a060bb6f1c6ccb8e9c0bd948dc9bb59ed51327f2"
HISTORICAL_STOCK_COUNTS_OCT26_APP_SO_HASH = "d9736184900e15c71c8df6e6a443cffd933aec690cb7d60bf88ba210ce27711f"

HISTORICAL_RUNNER_COMMIT_SHA = "24b5c00e4b017495df8cc2b818d2eee5edc6914d"
HISTORICAL_RUNNER_NATIVE_PATCH_SHA = "58c3ec3940db1acf0437c60ed1b2881e9b251f11e07c1ae6625ada00e5b3489f"

HISTORICAL_RUNNER_MODIFIED_FILES = [
    "windows/installer/threadstock_installer.iss",
    "windows/runner/CMakeLists.txt",
    "windows/runner/main.cpp",
    "windows/runner/win32_window.cpp"
]

# Authoritative reviewed native Windows host manifest for historical executable reuse (df78369e0...).
# Derived from the reviewed October 26 historical baseline (build_stage6_tier_b_20261026_124125_0af5ff2b).
# Covers all 19 version-controlled files under windows/ (CMake, runner C++ sources, headers, resources, installer).
HISTORICAL_RUNNER_NATIVE_MANIFEST: Dict[str, str] = {
    "windows/.gitignore": "955e3110cb16494ee76e1cd5df47e2c212309eb94a49a123fe87f718de413cb8",
    "windows/CMakeLists.txt": "8b58bf96c60a41fa7e4b6bba57851e3e932a8448891232cf420bd3419234b676",
    "windows/flutter/CMakeLists.txt": "bd05e3268b2f246bcbafdb778165fe67a7bafdba04eb73599502563a67b8ae7e",
    "windows/flutter/generated_plugin_registrant.cc": "f8970e1fc26d14cc6e2e72e4ef604f6524e1e6cca050a083a3c4c63526c8f25b",
    "windows/flutter/generated_plugin_registrant.h": "dbc11635d7b1ba1887adf40df5b83d634e9c3ab0bee34510c71528bb4d73602a",
    "windows/flutter/generated_plugins.cmake": "62435f48185be2e2bddd0bd3271661a5bca8564cd857479e0ebab41050528a55",
    "windows/installer/threadstock_installer.iss": "f9208555dad909ce8e8f89a96b8e0a2d661cdb857fe21e9831e25bd8d537bb20",
    "windows/runner/CMakeLists.txt": "40118dcdc9a074373219e9cd22aa76e382c4f03c7b80bcfb8dc55c6c111f32f6",
    "windows/runner/Runner.rc": "ece653067f2c19e44a20c3e226c013d4d437eaca824803227c7a8c1a67b2ea58",
    "windows/runner/flutter_window.cpp": "d615eedc06ae37321e59c2c00c7687d1887dcd97904eb7225fafd8dcb5b83da6",
    "windows/runner/flutter_window.h": "0252b804f5da380c7709cbe1daff2b8d18daf6c49d7e6dd43e5af3c99c19f56c",
    "windows/runner/main.cpp": "86ee8140cb8f3012ee50221a53c65b3d707f7769fd6ee8e16a214e6795f6d3ae",
    "windows/runner/resource.h": "d0e8bf7835468b4b6b1f8f0747f2e8f25c19841f2df2ac60aaa584ddae3aa7c6",
    "windows/runner/resources/app_icon.ico": "c098d3fc85cacff98b8e69811b48e9f0d852fcee278132d794411d978869cbf8",
    "windows/runner/runner.exe.manifest": "639a56233fcd8cbcb8bbefcd93e4680ec2664f32d9acfb3d2ec1d8726a96e090",
    "windows/runner/utils.cpp": "a128b67b9f3c2579e2ecef5b0dde2c33f222a097cdfe5da2a3067c73d1485b39",
    "windows/runner/utils.h": "832e246b6758253f89016fb0374b30791242e97ad950d27fc678b3d9feacfdc4",
    "windows/runner/win32_window.cpp": "4e689a9605fa0a0fedf2c57200c742f0c650727f4ef3e362e9c77aac99175feb",
    "windows/runner/win32_window.h": "d154cf89ba85f820631a9b5bedacbe64fc5815e428fe6bc5da579ce649f69841"
}

PROHIBITED_HISTORICAL_APP_SO_HASHES: Dict[str, str] = {
    HISTORICAL_TRANSFERS_APP_SO_HASH: "Module 07 Transfers binary (2fd0b525...)",
    HISTORICAL_STOCK_COUNTS_PRE_OCT26_APP_SO_HASH: "Module 08 Stock Counts pre-Oct-26 binary (9eb34e18...)",
    HISTORICAL_STOCK_COUNTS_OCT26_APP_SO_HASH: "Module 08 Stock Counts Oct-26 binary (d9736184...)"
}

BACKUP_MANIFEST_FILENAME = "RELEASE_BACKUP_MANIFEST.txt"
RELEASE_MANIFEST_FILENAME = "RELEASE_MANIFEST.txt"
BUILD_RECORD_FILENAME = "BUILD_RECORD.json"
CANDIDATE_PROVENANCE_FILENAME = "CANDIDATE_PROVENANCE_MANIFEST.json"


def sha256_file(file_path: Path) -> str:
    h = hashlib.sha256()
    with open(file_path, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest().lower()


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest().lower()


def validate_source_checksums_file(
    checksums_path: Path,
    repo_root: Path,
    required_files: Optional[List[str]] = None
) -> Dict[str, str]:
    """
    Validates a source_checksums.txt file against actual file bytes on disk.
    Rejects missing file, empty file, malformed lines, invalid SHA-256 hex,
    path traversal, duplicate paths, missing required files, and byte hash mismatches.
    """
    if not checksums_path.is_file():
        raise FileNotFoundError(f"Source checksums file not found: {checksums_path}")

    lines = checksums_path.read_text(encoding="utf-8").splitlines()
    non_empty_lines = [line.strip() for line in lines if line.strip()]
    if not non_empty_lines:
        raise ValueError(f"Source checksums file is empty: {checksums_path}")

    entries: Dict[str, str] = {}
    for line in non_empty_lines:
        parts = line.split(maxsplit=1)
        if len(parts) != 2:
            raise ValueError(f"Malformed line in source_checksums.txt: '{line}'")
        recorded_hash, raw_rel = parts[0].strip().lower(), parts[1].strip()
        if len(recorded_hash) != 64 or not all(c in "0123456789abcdef" for c in recorded_hash):
            raise ValueError(f"Invalid SHA-256 hash '{recorded_hash}' for '{raw_rel}' in source_checksums.txt")

        norm_rel = raw_rel.replace("\\", "/")
        if norm_rel.startswith("/") or ".." in norm_rel.split("/") or ":" in norm_rel:
            raise ValueError(f"Invalid or non-relative path '{raw_rel}' in source_checksums.txt")

        if norm_rel in entries:
            raise ValueError(f"Duplicate source path '{norm_rel}' in source_checksums.txt")

        target_file = (repo_root / norm_rel).resolve()
        try:
            target_file.relative_to(repo_root.resolve())
        except ValueError:
            raise ValueError(f"Path '{norm_rel}' escapes repository root '{repo_root}'")

        if not target_file.is_file():
            raise FileNotFoundError(
                f"Source file listed in source_checksums.txt does not exist on disk: '{norm_rel}'"
            )

        actual_hash = sha256_file(target_file)
        if actual_hash != recorded_hash:
            raise RuntimeError(
                f"Source checksum mismatch for '{norm_rel}': "
                f"recorded={recorded_hash}, actual={actual_hash}"
            )

        entries[norm_rel] = actual_hash

    expected_list = required_files if required_files is not None else KEY_SOURCE_FILES
    for req in expected_list:
        norm_req = req.strip().replace("\\", "/")
        if norm_req not in entries:
            raise RuntimeError(
                f"Required source file '{norm_req}' is missing from source_checksums.txt"
            )

    return entries


def parse_manifest_entries(manifest_path: Path) -> Dict[str, str]:
    """
    Parses a manifest file in standard SHA256SUMS format (<sha256>  <relpath>)
    or JSON format ({"relpath": "<sha256>"}), returning normalized {relpath: sha256_lower}.
    """
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Manifest file not found: {manifest_path}")

    content = manifest_path.read_text(encoding="utf-8").strip()
    if not content:
        return {}

    if content.startswith("{"):
        try:
            data = json.loads(content)
            if isinstance(data, dict):
                return {
                    k.strip().replace("\\", "/"): v.strip().lower()
                    for k, v in data.items()
                    if isinstance(v, str)
                }
        except Exception:
            pass

    entries: Dict[str, str] = {}
    for line in content.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(None, 1)
        if len(parts) == 2:
            h = parts[0].strip().lower()
            rel = parts[1].strip().replace("\\", "/")
            entries[rel] = h
    return entries


def validate_untracked_build_inputs(manifest_path: Path, untracked_dir: Path) -> Dict[str, str]:
    """
    Validates untracked_build_inputs.manifest:
    - Path formatting (rejects absolute paths and path traversal)
    - Valid sha256 format
    - Rejects duplicate relative paths
    - Verifies exact file existence and sha256 match in untracked_dir
    - Verifies completeness: rejects unmanifested extra files in untracked_dir
    """
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Original untracked build inputs manifest not found: {manifest_path}.")
    if not untracked_dir.is_dir():
        raise FileNotFoundError(f"Original untracked inputs directory not found: {untracked_dir}.")

    manifest_entries: Dict[str, str] = {}
    for line in manifest_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        parts = line.split(None, 1)
        if len(parts) != 2:
            raise RuntimeError(f"Malformed line in untracked_build_inputs.manifest: '{line}'")
        u_hash = parts[0].strip().lower()
        u_rel = parts[1].strip().replace("\\", "/")
        if not re.match(r"^[0-9a-f]{64}$", u_hash):
            raise RuntimeError(f"Invalid sha256 hash in untracked_build_inputs.manifest: '{u_hash}'")
        if Path(u_rel).is_absolute() or u_rel.startswith("/") or u_rel.startswith("\\") or ":" in u_rel:
            raise RuntimeError(f"Absolute or invalid path forbidden in untracked_build_inputs.manifest: '{u_rel}'")
        if ".." in Path(u_rel).parts:
            raise RuntimeError(f"Path traversal ('..') forbidden in untracked_build_inputs.manifest: '{u_rel}'")
        if u_rel in manifest_entries:
            raise RuntimeError(f"Duplicate relative path detected in untracked_build_inputs.manifest: '{u_rel}'")
        manifest_entries[u_rel] = u_hash

    # Check that manifested files exist and match hashes
    for u_rel, exp_u_hash in manifest_entries.items():
        u_file = untracked_dir / u_rel
        if not u_file.is_file():
            raise FileNotFoundError(
                f"Required untracked input file '{u_rel}' missing from untracked_inputs/ directory."
            )
        actual_u_hash = sha256_file(u_file)
        if actual_u_hash != exp_u_hash:
            raise RuntimeError(
                f"Untracked input file '{u_rel}' hash mismatch: actual {actual_u_hash} != manifested {exp_u_hash}."
            )

    # Check for unmanifested extra files in untracked_dir
    on_disk_files = {
        f.relative_to(untracked_dir).as_posix()
        for f in untracked_dir.rglob("*")
        if f.is_file()
    }
    extra_files = on_disk_files - set(manifest_entries.keys())
    if extra_files:
        raise RuntimeError(
            f"untracked_inputs directory contains unmanifested extra file(s): {sorted(extra_files)}"
        )

    return manifest_entries


def validate_source_tracked_patch(patch_path: Path) -> None:
    """
    Validates source_tracked_working_tree.patch.
    Must be a valid unified diff (containing '--- ' and '+++ ') when non-empty.
    Rejects trivial dummy content like '// patch'.
    """
    if not patch_path.is_file():
        raise FileNotFoundError(f"Original tracked working tree patch not found: {patch_path}.")
    text = patch_path.read_text(encoding="utf-8", errors="replace").strip()
    if text:
        if "--- " not in text or "+++ " not in text:
            raise RuntimeError(
                "source_tracked_working_tree.patch contains invalid or trivial content "
                "(missing standard unified diff headers '--- ' and '+++ ')."
            )


ALLOWED_REAL_EXECUTION_CLASSIFICATIONS = (
    "Real Flutter release compilation attempt.",
    "Real Flutter release compilation from local source."
)

ALLOWED_FLUTTER_EXECUTABLE_NAMES = ("flutter", "flutter.bat", "flutter.exe")


def validate_real_flutter_build_command(build_cmd_raw: Any, required_defines: List[str]) -> List[str]:
    """
    Validates build_command tokens as an actual 'flutter build windows --release'
    invocation with the required defines as exact tokens, rejecting string commands,
    substring matches, non-flutter executables, wrong subcommand/platform/mode tokens,
    and unexpected or duplicate extra arguments.
    """
    if build_cmd_raw is None or build_cmd_raw == [] or build_cmd_raw == "":
        raise RuntimeError("Original build record missing build_command.")
    if not isinstance(build_cmd_raw, list):
        raise RuntimeError(
            "Original build record build_command must be a list of command tokens; "
            f"got {type(build_cmd_raw).__name__} (string or non-list commands are rejected)."
        )

    for idx, tok in enumerate(build_cmd_raw):
        if not isinstance(tok, str) or not tok or tok.strip() != tok or any(c.isspace() for c in tok):
            raise RuntimeError(
                f"Original build_command token {idx} is invalid or contains embedded whitespace: {tok!r}."
            )

    if len(build_cmd_raw) < 4:
        raise RuntimeError(
            f"Original build_command has insufficient tokens ({len(build_cmd_raw)}); "
            "expected '<flutter> build windows --release' plus required defines."
        )

    exe_norm = build_cmd_raw[0].replace("\\", "/")
    exe_basename = Path(exe_norm).name.lower()
    if exe_basename not in ALLOWED_FLUTTER_EXECUTABLE_NAMES:
        raise RuntimeError(
            f"Original build_command token 0 must be a valid flutter executable "
            f"{ALLOWED_FLUTTER_EXECUTABLE_NAMES}, got '{build_cmd_raw[0]}'."
        )

    if build_cmd_raw[1] != "build":
        raise RuntimeError(
            f"Original build_command token 1 must be 'build', got '{build_cmd_raw[1]}'."
        )

    if build_cmd_raw[2] != "windows":
        raise RuntimeError(
            f"Original build_command token 2 must be 'windows' target platform, got '{build_cmd_raw[2]}'."
        )

    if build_cmd_raw[3] != "--release":
        raise RuntimeError(
            f"Original build_command token 3 must be '--release' mode flag, got '{build_cmd_raw[3]}'."
        )

    define_tokens = build_cmd_raw[4:]
    for req_def in required_defines:
        if req_def not in define_tokens:
            raise RuntimeError(f"Original build_command missing required define token: '{req_def}'.")

    if len(define_tokens) != len(required_defines) or set(define_tokens) != set(required_defines):
        raise RuntimeError(
            f"Original build_command contains unexpected or duplicate arguments beyond required defines: {define_tokens}."
        )

    return list(build_cmd_raw)


def validate_expected_manifest_hash(hash_val: Optional[str], manifest_label: str) -> str:
    """
    Validates that an expected SHA-256 hash was explicitly provided and is a well-formed
    64-character lowercase hexadecimal digest.
    """
    if not hash_val or not isinstance(hash_val, str) or not hash_val.strip():
        raise RuntimeError(
            f"Missing required expected SHA-256 hash for {manifest_label}. "
            "Real compiled-attempt re-verification requires explicit reviewed manifest hash bindings."
        )
    normalized = hash_val.strip().lower()
    if not re.match(r"^[0-9a-f]{64}$", normalized):
        raise RuntimeError(
            f"Malformed expected SHA-256 hash for {manifest_label}: '{hash_val}'. "
            "Must be a 64-character hexadecimal string."
        )
    return normalized


def build_reviewed_manifest_binding(
    manifest_path: Optional[Path],
    actual_sha256: Optional[str],
    expected_sha256: Optional[str],
    content_verified: bool,
    extra_fields: Optional[Dict[str, Any]] = None
) -> Dict[str, Any]:
    """
    Constructs a reviewed manifest binding record.
    Never labels a manifest's review binding verified: True when no expected hash was checked
    or when the expected hash does not match the actual manifest SHA-256.
    """
    norm_expected = (
        expected_sha256.strip().lower()
        if isinstance(expected_sha256, str) and expected_sha256.strip()
        else None
    )
    norm_actual = (
        actual_sha256.strip().lower()
        if isinstance(actual_sha256, str) and actual_sha256.strip()
        else None
    )
    hash_checked = bool(
        norm_expected
        and re.match(r"^[0-9a-f]{64}$", norm_expected)
        and norm_actual
        and norm_actual == norm_expected
    )
    binding: Dict[str, Any] = {
        "path": str(manifest_path) if manifest_path else None,
        "sha256": norm_actual,
        "expected_sha256": norm_expected,
        "hash_checked": hash_checked,
        "verified": bool(hash_checked and content_verified)
    }
    if extra_fields:
        binding.update(extra_fields)
    return binding


class SourceSnapshot:
    def __init__(
        self,
        commit_sha: str,
        tracked_diff: str,
        tracked_diff_hash: str,
        untracked_files: Dict[str, str],
        untracked_bytes: Dict[str, bytes],
        key_checksums: Dict[str, str]
    ):
        self.commit_sha = commit_sha
        self.tracked_diff = tracked_diff
        self.tracked_diff_hash = tracked_diff_hash
        self.untracked_files = untracked_files    # rel_path -> sha256
        self.untracked_bytes = untracked_bytes    # rel_path -> exact bytes
        self.key_checksums = key_checksums        # rel_path -> sha256


class VerificationBuildRunner:
    def __init__(
        self,
        repo_root: Optional[Path] = None,
        release_dir: Optional[Path] = None,
        evidence_dir: Optional[Path] = None,
        backup_dir: Optional[Path] = None,
        flutter_cmd: Optional[List[str]] = None,
        mock_build_cmd: Optional[List[str]] = None,
        authorize_live_execution: bool = False,
        module: str = DEFAULT_MODULE,
        key_source_files: Optional[List[str]] = None
    ):
        self.repo_root = (repo_root or DEFAULT_REPO_ROOT).resolve()
        self.release_dir = (release_dir or (self.repo_root / "build" / "windows" / "x64" / "runner" / "Release")).resolve()
        self.flutter_cmd = flutter_cmd or list(DEFAULT_FLUTTER_BUILD_CMD)
        self.mock_build_cmd = mock_build_cmd
        self.authorize_live_execution = authorize_live_execution
        self.module = module or DEFAULT_MODULE

        if key_source_files is not None:
            normalized = [p.strip().replace("\\", "/") for p in key_source_files]
            if len(normalized) != len(set(normalized)):
                raise ValueError("Duplicate entries detected in key_source_files configuration.")
            self.key_source_files = normalized
        else:
            self.key_source_files = list(KEY_SOURCE_FILES)

        timestamp_str = time.strftime("%Y%m%d_%H%M%S", time.gmtime())
        unique_suffix = f"{timestamp_str}_{uuid.uuid4().hex[:8]}"

        self.evidence_dir = (evidence_dir or (self.repo_root / "build_evidence" / f"build_stage6_tier_b_{unique_suffix}")).resolve()
        self.backup_dir = (backup_dir or (self.repo_root / "build_preservation" / f"release_pre_stage6_tier_b_{unique_suffix}")).resolve()

        self.pre_source_snapshot: Optional[SourceSnapshot] = None
        self.post_source_snapshot: Optional[SourceSnapshot] = None
        self.pre_build_binaries: Dict[str, Dict[str, Any]] = {}
        self.post_build_binaries: Dict[str, Dict[str, Any]] = {}

        self.build_exit_code: Optional[int] = None
        self.stream_drain_error: Optional[str] = None
        self.file_write_error: Optional[str] = None

    def validate_paths_and_guards(self, check_evidence_dir: bool = True) -> None:
        """
        Rejects overlapping Release, backup, and evidence paths.
        Enforces backup and evidence placement strictly outside build/ before any writes.
        Checks overwrite guards on existing directories.
        """
        build_dir = (self.repo_root / "build").resolve()

        # Enforce backup placement outside build/
        try:
            self.backup_dir.relative_to(build_dir)
            inside_build = True
        except ValueError:
            inside_build = False
        if inside_build or self.backup_dir == build_dir:
            raise ValueError(
                f"Backup preservation directory '{self.backup_dir}' must reside strictly outside build/ directory '{build_dir}'."
            )

        # Enforce evidence placement outside build/
        if check_evidence_dir:
            try:
                self.evidence_dir.relative_to(build_dir)
                inside_build = True
            except ValueError:
                inside_build = False
            if inside_build or self.evidence_dir == build_dir:
                raise ValueError(
                    f"Evidence directory '{self.evidence_dir}' must reside strictly outside build/ directory '{build_dir}'."
                )

        # Reject identical or overlapping paths among release, backup, and evidence
        paths = [
            ("release", self.release_dir),
            ("backup", self.backup_dir),
        ]
        if check_evidence_dir:
            paths.append(("evidence", self.evidence_dir))

        for i in range(len(paths)):
            for j in range(i + 1, len(paths)):
                name1, p1 = paths[i]
                name2, p2 = paths[j]
                if p1 == p2:
                    raise ValueError(
                        f"Overlapping paths detected: {name1} and {name2} point to the same directory '{p1}'."
                    )
                try:
                    p1.relative_to(p2)
                    is_sub = True
                except ValueError:
                    is_sub = False
                if is_sub:
                    raise ValueError(
                        f"Overlapping paths detected: {name1} directory '{p1}' is inside {name2} directory '{p2}'."
                    )
                try:
                    p2.relative_to(p1)
                    is_sub = True
                except ValueError:
                    is_sub = False
                if is_sub:
                    raise ValueError(
                        f"Overlapping paths detected: {name2} directory '{p2}' is inside {name1} directory '{p1}'."
                    )

        # Check overwrite guards: refuse to overwrite existing non-empty directories
        if check_evidence_dir and self.evidence_dir.exists():
            entries = list(self.evidence_dir.iterdir())
            if entries:
                raise FileExistsError(
                    f"Evidence directory '{self.evidence_dir}' already exists and is non-empty. "
                    "Refusing to overwrite existing evidence."
                )
        if self.backup_dir.exists():
            entries = list(self.backup_dir.iterdir())
            if entries:
                raise FileExistsError(
                    f"Backup preservation directory '{self.backup_dir}' already exists and is non-empty. "
                    "Refusing to overwrite existing backup."
                )

    def _query_git_commit(self) -> str:
        try:
            res = subprocess.run(
                ["git", "rev-parse", "HEAD"],
                cwd=self.repo_root,
                capture_output=True,
                check=True
            )
            commit = res.stdout.decode("utf-8", errors="replace").strip()
        except Exception as e:
            raise RuntimeError(f"Git commit resolution failed in '{self.repo_root}': {e}")

        if len(commit) != 40 or not all(c in "0123456789abcdefABCDEF" for c in commit):
            raise ValueError(f"Invalid Git commit identity: '{commit}'. Must be a 40-character hex hash.")
        return commit.lower()

    def _query_tracked_diff(self) -> str:
        try:
            res = subprocess.run(
                ["git", "diff", "HEAD"],
                cwd=self.repo_root,
                capture_output=True,
                check=True
            )
            return res.stdout.decode("utf-8", errors="replace")
        except Exception as e:
            raise RuntimeError(f"Git tracked diff query failed in '{self.repo_root}': {e}")

    def _query_untracked_files(self) -> Tuple[Dict[str, str], Dict[str, bytes]]:
        subdirs = ["lib", "windows", "assets", "config"]
        try:
            res = subprocess.run(
                ["git", "ls-files", "--others", "--exclude-standard"] + subdirs,
                cwd=self.repo_root,
                capture_output=True,
                check=True
            )
            raw = res.stdout.decode("utf-8", errors="replace")
        except Exception as e:
            raise RuntimeError(f"Git untracked files query failed in '{self.repo_root}': {e}")

        untracked_hashes: Dict[str, str] = {}
        untracked_bytes: Dict[str, bytes] = {}

        lines = [line.strip().replace("\\", "/") for line in raw.splitlines() if line.strip()]
        for rel in sorted(lines):
            f_path = self.repo_root / rel
            if f_path.is_file():
                data = f_path.read_bytes()
                untracked_hashes[rel] = sha256_bytes(data)
                untracked_bytes[rel] = data

        return untracked_hashes, untracked_bytes

    def _query_key_checksums(self) -> Dict[str, str]:
        if len(self.key_source_files) != len(set(self.key_source_files)):
            raise ValueError("Duplicate source paths found in runner key_source_files list.")

        # Ensure all 14 Module 09 v4 source_links entries are covered
        missing_v4_links = [
            f for f in MODULE_09_SOURCE_LINKS_FILES
            if f not in self.key_source_files
        ]
        if missing_v4_links:
            raise RuntimeError(
                f"Runner key_source_files is missing required Module 09 v4 source_links entries: {missing_v4_links}"
            )

        checksums: Dict[str, str] = {}
        for k in self.key_source_files:
            norm_k = k.strip().replace("\\", "/")
            p = self.repo_root / norm_k
            if not p.is_file():
                raise FileNotFoundError(
                    f"Required build source file missing: '{norm_k}' at '{p}'. Build cannot proceed."
                )
            checksums[norm_k] = sha256_file(p)
        return checksums

    def record_pre_build_binaries(self) -> Dict[str, Dict[str, Any]]:
        """Records initial pre-build binary identity if present in release directory."""
        exe_path = self.release_dir / "threadstock.exe"
        app_so_path = self.release_dir / "data" / "app.so"

        exe_sha = sha256_file(exe_path) if exe_path.is_file() else None
        app_sha = sha256_file(app_so_path) if app_so_path.is_file() else None

        self.pre_build_binaries = {
            "threadstock.exe": {
                "path": "build/windows/x64/runner/Release/threadstock.exe",
                "present": exe_path.is_file(),
                "sha256": exe_sha,
                "historical_match": (exe_sha == HISTORICAL_TRANSFERS_EXE_HASH) if exe_sha else False
            },
            "app.so": {
                "path": "build/windows/x64/runner/Release/data/app.so",
                "present": app_so_path.is_file(),
                "sha256": app_sha,
                "historical_match": (app_sha in PROHIBITED_HISTORICAL_APP_SO_HASHES) if app_sha else False,
                "historical_snapshot": PROHIBITED_HISTORICAL_APP_SO_HASHES.get(app_sha) if app_sha else None
            }
        }
        return self.pre_build_binaries

    def capture_pre_build_source(self) -> SourceSnapshot:
        """Captures Git commit, tracked diff, untracked inputs (with exact bytes), and key checksums."""
        commit = self._query_git_commit()
        diff_text = self._query_tracked_diff()
        diff_hash = sha256_bytes(diff_text.encode("utf-8"))
        untracked_hashes, untracked_bytes = self._query_untracked_files()
        key_sums = self._query_key_checksums()

        snapshot = SourceSnapshot(
            commit_sha=commit,
            tracked_diff=diff_text,
            tracked_diff_hash=diff_hash,
            untracked_files=untracked_hashes,
            untracked_bytes=untracked_bytes,
            key_checksums=key_sums
        )
        self.pre_source_snapshot = snapshot
        return snapshot

    def persist_pre_build_source_snapshot(self) -> None:
        """
        Persists the source snapshot to evidence_dir BEFORE starting the build.
        Includes tracked diff, untracked manifest, untracked patch, key checksums,
        and exact byte copies of every untracked build-input file in untracked_inputs/.
        Immediately verifies source_checksums.txt against actual file bytes on disk.
        """
        if not self.pre_source_snapshot:
            raise RuntimeError("Pre-build source snapshot not captured.")

        self.evidence_dir.mkdir(parents=True, exist_ok=True)

        # 1. Tracked working tree patch
        tracked_patch = self.evidence_dir / "source_tracked_working_tree.patch"
        tracked_patch.write_text(self.pre_source_snapshot.tracked_diff, encoding="utf-8")

        # 2. Untracked build-input manifest
        untracked_manifest = self.evidence_dir / "untracked_build_inputs.manifest"
        manifest_lines = [f"{h}  {f}" for f, h in sorted(self.pre_source_snapshot.untracked_files.items())]
        untracked_manifest.write_text("\n".join(manifest_lines) + "\n", encoding="utf-8")

        # 3. Untracked patch & exact byte persistence
        untracked_patch = self.evidence_dir / "untracked_build_inputs.patch"
        untracked_dir = self.evidence_dir / "untracked_inputs"
        untracked_dir.mkdir(parents=True, exist_ok=True)

        patch_lines: List[str] = []
        for rel, data in sorted(self.pre_source_snapshot.untracked_bytes.items()):
            dest_file = untracked_dir / rel
            dest_file.parent.mkdir(parents=True, exist_ok=True)
            dest_file.write_bytes(data)

            patch_lines.append(f"--- /dev/null\n+++ b/{rel}\n")
            try:
                text_content = data.decode("utf-8", errors="replace")
                for line in text_content.splitlines():
                    patch_lines.append(f"+{line}\n")
            except Exception as e:
                patch_lines.append(f"+# Binary or unreadable: {e}\n")

        untracked_patch.write_text("".join(patch_lines), encoding="utf-8")

        # 4. Key source checksums (all 21 deduplicated files including all 14 v4 source_links)
        checksums_path = self.evidence_dir / "source_checksums.txt"
        sum_lines = [f"{h}  {k}" for k, h in sorted(self.pre_source_snapshot.key_checksums.items())]
        checksums_path.write_text("\n".join(sum_lines) + "\n", encoding="utf-8")

        # 5. Verify written source_checksums.txt against actual file bytes on disk
        validate_source_checksums_file(
            checksums_path=checksums_path,
            repo_root=self.repo_root,
            required_files=self.key_source_files
        )

    def backup_and_verify_release(self) -> Path:
        """
        Creates a complete backup of the Release directory and performs bi-directional
        verification against original Release files and RELEASE_BACKUP_MANIFEST.txt.
        """
        if not self.release_dir.exists():
            raise FileNotFoundError(f"Source Release directory not found: {self.release_dir}")

        release_files = [f for f in self.release_dir.rglob("*") if f.is_file()]
        if not release_files:
            raise RuntimeError(f"Source Release directory contains no files: {self.release_dir}")

        self.backup_dir.mkdir(parents=True, exist_ok=False)

        manifest_lines: List[str] = []
        source_hashes: Dict[str, str] = {}

        for src_file in release_files:
            rel = src_file.relative_to(self.release_dir).as_posix()
            h = sha256_file(src_file)
            source_hashes[rel] = h

            dest_file = self.backup_dir / rel
            dest_file.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src_file, dest_file)
            manifest_lines.append(f"{h}  {rel}")

        manifest_lines.sort()
        manifest_path = self.backup_dir / BACKUP_MANIFEST_FILENAME
        manifest_path.write_text("\n".join(manifest_lines) + "\n", encoding="utf-8")

        # --- BI-DIRECTIONAL VERIFICATION BEFORE PROCEEDING ---
        for rel, orig_hash in source_hashes.items():
            b_file = self.backup_dir / rel
            if not b_file.is_file():
                raise RuntimeError(f"Backup verification failed: file '{rel}' missing from backup directory.")
            b_hash = sha256_file(b_file)
            if b_hash != orig_hash:
                raise RuntimeError(
                    f"Backup verification failed: hash mismatch for '{rel}'. "
                    f"Original: {orig_hash}, Backup: {b_hash}"
                )

        for b_item in self.backup_dir.rglob("*"):
            if b_item.is_file():
                if b_item.name == BACKUP_MANIFEST_FILENAME and b_item.parent == self.backup_dir:
                    continue
                rel_b = b_item.relative_to(self.backup_dir).as_posix()
                if rel_b not in source_hashes:
                    raise RuntimeError(f"Backup verification failed: extra file '{rel_b}' found in backup.")
                if sha256_file(b_item) != source_hashes[rel_b]:
                    raise RuntimeError(f"Backup verification failed: hash mismatch on extra check for '{rel_b}'.")

        manifest_content = manifest_path.read_text(encoding="utf-8").splitlines()
        manifest_entries = {}
        for line in manifest_content:
            line = line.strip()
            if not line:
                continue
            parts = line.split(maxsplit=1)
            if len(parts) != 2:
                raise RuntimeError(f"Malformed line in backup manifest: '{line}'")
            manifest_entries[parts[1].replace("\\", "/")] = parts[0].lower()

        if len(manifest_entries) != len(source_hashes):
            raise RuntimeError(
                f"Backup manifest entry count ({len(manifest_entries)}) does not match source file count ({len(source_hashes)})."
            )

        return manifest_path

    def execute_build(self) -> int:
        """
        Executes the build command, draining stdout and stderr into separate binary logs
        and recording the exit code. Propagates stream drain and write failures to the final result,
        while preserving the actual process exit code separately.
        """
        if not self.mock_build_cmd and not self.authorize_live_execution:
            raise PermissionError(
                "Live build execution is disabled. Operator authorization required via --authorize-live-execution."
            )

        cmd = self.mock_build_cmd if self.mock_build_cmd else self.flutter_cmd
        self.evidence_dir.mkdir(parents=True, exist_ok=True)

        stdout_path = self.evidence_dir / "build_stdout.log"
        stderr_path = self.evidence_dir / "build_stderr.log"
        exit_code_path = self.evidence_dir / "build_exit_code.txt"

        f_out = None
        f_err = None
        drain_exceptions: List[str] = []

        try:
            try:
                f_out = open(stdout_path, "wb")
                f_err = open(stderr_path, "wb")
            except Exception as e:
                self.file_write_error = f"Failed to open log files for binary writing: {e}"
                raise RuntimeError(self.file_write_error)

            proc = subprocess.Popen(
                cmd,
                cwd=self.repo_root,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE
            )

            def drain_stream(src, dst, name):
                try:
                    while True:
                        chunk = src.read(4096)
                        if not chunk:
                            break
                        dst.write(chunk)
                        dst.flush()
                except Exception as ex:
                    drain_exceptions.append(f"{name} drain error: {ex}")
                finally:
                    try:
                        src.close()
                    except Exception:
                        pass

            t_out = threading.Thread(target=drain_stream, args=(proc.stdout, f_out, "stdout"))
            t_err = threading.Thread(target=drain_stream, args=(proc.stderr, f_err, "stderr"))
            t_out.start()
            t_err.start()

            proc.wait()
            t_out.join()
            t_err.join()

            self.build_exit_code = proc.returncode

            try:
                exit_code_path.write_text(f"{self.build_exit_code}\n", encoding="utf-8")
            except Exception as e:
                self.file_write_error = f"Failed to write build_exit_code.txt: {e}"

            if drain_exceptions:
                self.stream_drain_error = "; ".join(drain_exceptions)

        finally:
            if f_out:
                try:
                    f_out.close()
                except Exception:
                    pass
            if f_err:
                try:
                    f_err.close()
                except Exception:
                    pass

        if self.stream_drain_error:
            raise RuntimeError(f"Stream drain failure during build: {self.stream_drain_error}")
        if self.file_write_error:
            raise RuntimeError(f"Log file write failure during build: {self.file_write_error}")

        return self.build_exit_code

    def detect_source_drift(self) -> Tuple[bool, List[str]]:
        """
        Checks whether any tracked or untracked source files changed between
        pre-build capture and build completion, and re-verifies source_checksums.txt.
        """
        if not self.pre_source_snapshot:
            raise RuntimeError("Pre-build source snapshot not captured.")

        current_commit = self._query_git_commit()
        current_diff = self._query_tracked_diff()
        current_diff_hash = sha256_bytes(current_diff.encode("utf-8"))
        current_untracked_hashes, current_untracked_bytes = self._query_untracked_files()
        current_key_sums = self._query_key_checksums()

        self.post_source_snapshot = SourceSnapshot(
            commit_sha=current_commit,
            tracked_diff=current_diff,
            tracked_diff_hash=current_diff_hash,
            untracked_files=current_untracked_hashes,
            untracked_bytes=current_untracked_bytes,
            key_checksums=current_key_sums
        )

        drifts: List[str] = []
        if current_commit != self.pre_source_snapshot.commit_sha:
            drifts.append(
                f"Git commit changed during build: {self.pre_source_snapshot.commit_sha} -> {current_commit}"
            )
        if current_diff_hash != self.pre_source_snapshot.tracked_diff_hash:
            drifts.append(
                f"Tracked working-tree diff changed during build. Pre: {self.pre_source_snapshot.tracked_diff_hash}, Post: {current_diff_hash}"
            )
        if current_untracked_hashes != self.pre_source_snapshot.untracked_files:
            drifts.append(
                f"Untracked build-input files changed during build. Pre: {len(self.pre_source_snapshot.untracked_files)} files, Post: {len(current_untracked_hashes)} files"
            )
        for k, pre_h in self.pre_source_snapshot.key_checksums.items():
            post_h = current_key_sums.get(k, "NOT_FOUND")
            if pre_h != post_h:
                drifts.append(f"Key source file '{k}' modified during build: {pre_h} -> {post_h}")

        checksums_path = self.evidence_dir / "source_checksums.txt"
        if checksums_path.is_file():
            try:
                validate_source_checksums_file(
                    checksums_path=checksums_path,
                    repo_root=self.repo_root,
                    required_files=self.key_source_files
                )
            except Exception as ex:
                drifts.append(f"Persisted source_checksums.txt validation failed after build: {ex}")

        return (len(drifts) > 0, drifts)

    def _verify_cpp_host_source_provenance(self) -> Dict[str, Any]:
        """
        Verifies C++ host runner source provenance when threadstock.exe matches the reviewed
        historical host executable (df78369e0...).
        1. Queries git ls-files windows to verify exact tracked file-set matching against
           HISTORICAL_RUNNER_NATIVE_MANIFEST (rejects added or removed tracked native files).
        2. Validates actual file bytes for every file in the manifest.
        3. Validates historical baseline commit existence and verifies that the CRLF-normalized
           native patch diff against HISTORICAL_RUNNER_COMMIT_SHA matches HISTORICAL_RUNNER_NATIVE_PATCH_SHA.
        4. Queries untracked non-ignored files under windows/ and rejects any unexplained inputs.
        5. Queries ignored files under windows/ and rejects any ignored native inputs outside
           explicitly classified SDK-generated paths (windows/flutter/ephemeral/).
        6. Explicitly isolates windows/flutter/ephemeral/* as unverified generated build artifacts.
        """
        # Step 1: Validate tracked file-set matching
        try:
            res_tracked = subprocess.run(
                ["git", "ls-files", "windows"],
                cwd=self.repo_root,
                capture_output=True,
                check=True
            )
            raw_tracked = res_tracked.stdout.decode("utf-8", errors="replace")
        except Exception as e:
            raise RuntimeError(f"Git tracked native files query failed in '{self.repo_root}': {e}")

        actual_tracked_files = sorted([
            line.strip().replace("\\", "/")
            for line in raw_tracked.splitlines()
            if line.strip()
        ])

        expected_tracked_files = sorted(list(HISTORICAL_RUNNER_NATIVE_MANIFEST.keys()))

        missing_tracked = [f for f in expected_tracked_files if f not in actual_tracked_files]
        if missing_tracked:
            raise RuntimeError(
                f"Unchanged C++ host executable threadstock.exe is not supported by source provenance: "
                f"missing required tracked native file(s) from historical baseline: {missing_tracked}"
            )

        extra_tracked = [f for f in actual_tracked_files if f not in expected_tracked_files]
        if extra_tracked:
            raise RuntimeError(
                f"Unchanged C++ host executable threadstock.exe is not supported by source provenance: "
                f"unexpected tracked native file(s) added relative to historical baseline: {extra_tracked}"
            )

        # Step 2: Validate byte-level checksums for all tracked native files
        cpp_hashes: Dict[str, str] = {}
        for native_rel, expected_hash in HISTORICAL_RUNNER_NATIVE_MANIFEST.items():
            p = self.repo_root / native_rel
            if not p.is_file():
                raise RuntimeError(
                    f"Unchanged C++ host executable threadstock.exe is not supported by source provenance: "
                    f"required native file '{native_rel}' is missing on disk."
                )
            actual_hash = sha256_file(p)
            if actual_hash != expected_hash:
                raise RuntimeError(
                    f"Unchanged C++ host executable threadstock.exe is not supported by source provenance: "
                    f"native file '{native_rel}' checksum ({actual_hash}) does not match reviewed historical baseline ({expected_hash})."
                )
            cpp_hashes[native_rel] = actual_hash

        # Step 3: Validate historical commit existence and native patch SHA-256 against baseline
        try:
            res_commit = subprocess.run(
                ["git", "cat-file", "-t", HISTORICAL_RUNNER_COMMIT_SHA],
                cwd=self.repo_root,
                capture_output=True,
                check=True
            )
            commit_type = res_commit.stdout.decode("utf-8").strip()
            if commit_type != "commit":
                raise RuntimeError(f"Historical commit {HISTORICAL_RUNNER_COMMIT_SHA} is not a commit object: {commit_type}")
        except Exception as e:
            raise RuntimeError(
                f"Unchanged C++ host executable threadstock.exe is not supported by source provenance: "
                f"historical baseline commit {HISTORICAL_RUNNER_COMMIT_SHA} could not be verified in repository '{self.repo_root}': {e}"
            )

        try:
            res_diff = subprocess.run(
                ["git", "diff", HISTORICAL_RUNNER_COMMIT_SHA, "--"] + HISTORICAL_RUNNER_MODIFIED_FILES,
                cwd=self.repo_root,
                capture_output=True,
                check=True
            )
            crlf_diff = res_diff.stdout.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
            actual_patch_hash = hashlib.sha256(crlf_diff).hexdigest().lower()
        except Exception as e:
            raise RuntimeError(
                f"Unchanged C++ host executable threadstock.exe is not supported by source provenance: "
                f"failed to compute native patch diff against {HISTORICAL_RUNNER_COMMIT_SHA}: {e}"
            )

        if actual_patch_hash != HISTORICAL_RUNNER_NATIVE_PATCH_SHA:
            raise RuntimeError(
                f"Unchanged C++ host executable threadstock.exe is not supported by source provenance: "
                f"native patch diff against commit {HISTORICAL_RUNNER_COMMIT_SHA} produced hash '{actual_patch_hash}', "
                f"which does not match verified historical native patch SHA-256 '{HISTORICAL_RUNNER_NATIVE_PATCH_SHA}'."
            )

        # Step 4: Check for unexplained untracked non-ignored native inputs under windows/
        try:
            res_untracked = subprocess.run(
                ["git", "ls-files", "--others", "--exclude-standard", "windows"],
                cwd=self.repo_root,
                capture_output=True,
                check=True
            )
            raw_untracked = res_untracked.stdout.decode("utf-8", errors="replace")
            untracked_native_lines = [
                line.strip().replace("\\", "/")
                for line in raw_untracked.splitlines()
                if line.strip()
            ]
        except Exception as e:
            raise RuntimeError(f"Git untracked native files query failed in '{self.repo_root}': {e}")

        if untracked_native_lines:
            raise RuntimeError(
                f"Unchanged C++ host executable threadstock.exe is not supported by source provenance: "
                f"unexplained untracked native input(s) detected in windows/: {untracked_native_lines}"
            )

        # Step 5: Check for unexplained ignored native inputs outside explicitly classified SDK-generated paths
        try:
            res_ignored = subprocess.run(
                ["git", "ls-files", "--others", "--ignored", "--exclude-standard", "windows"],
                cwd=self.repo_root,
                capture_output=True,
                check=True
            )
            raw_ignored = res_ignored.stdout.decode("utf-8", errors="replace")
            ignored_native_lines = [
                line.strip().replace("\\", "/")
                for line in raw_ignored.splitlines()
                if line.strip()
            ]
        except Exception as e:
            raise RuntimeError(f"Git ignored native files query failed in '{self.repo_root}': {e}")

        CLASSIFIED_SDK_GENERATED_PREFIXES = ("windows/flutter/ephemeral/",)
        unexplained_ignored = [
            p for p in ignored_native_lines
            if not any(p.startswith(prefix) for prefix in CLASSIFIED_SDK_GENERATED_PREFIXES)
        ]
        if unexplained_ignored:
            raise RuntimeError(
                f"Unchanged C++ host executable threadstock.exe is not supported by source provenance: "
                f"unexplained ignored native input(s) detected outside classified SDK-generated paths: {unexplained_ignored}"
            )

        return {
            "historical_host_exe_sha256": HISTORICAL_TRANSFERS_EXE_HASH,
            "historical_commit_sha": HISTORICAL_RUNNER_COMMIT_SHA,
            "historical_native_patch_sha256": HISTORICAL_RUNNER_NATIVE_PATCH_SHA,
            "tracked_native_files_count": len(cpp_hashes),
            "tracked_native_files_manifest": cpp_hashes,
            "untracked_native_inputs_count": 0,
            "unexplained_ignored_native_inputs_count": 0,
            "host_reuse_classification": "trusted_historical_binary_reuse",
            "is_reproducible_native_rebuild": False,
            "ephemeral_build_artifacts_provenance": "unverified (historical generated inputs in windows/flutter/ephemeral/* not preserved)"
        }

    def verify_post_build_binaries(self) -> Dict[str, Dict[str, Any]]:
        """
        Verifies post-build binary existence, computes hashes, and checks app.so provenance.
        1. Rejects all identified historical data/app.so snapshots (Transfers + Stock Counts).
        2. Requires post-build data/app.so to differ from the pre-build data/app.so snapshot.
        3. Permits an unchanged C++ host executable (threadstock.exe) ONLY when supported
           by its windows/runner/ C++ source provenance and matching the reviewed historical host.
        """
        exe_path = self.release_dir / "threadstock.exe"
        app_so_path = self.release_dir / "data" / "app.so"

        if not exe_path.is_file():
            raise FileNotFoundError(f"Target executable not found: {exe_path}")
        if not app_so_path.is_file():
            raise FileNotFoundError(f"Target app.so not found: {app_so_path}")

        exe_hash = sha256_file(exe_path)
        app_so_hash = sha256_file(app_so_path)

        if app_so_hash in PROHIBITED_HISTORICAL_APP_SO_HASHES:
            hist_desc = PROHIBITED_HISTORICAL_APP_SO_HASHES[app_so_hash]
            raise RuntimeError(
                f"Target app.so hash ({app_so_hash}) matches historical {hist_desc}. "
                "Build did not produce fresh Dart AOT snapshot from current source!"
            )

        pre_exe_hash = self.pre_build_binaries.get("threadstock.exe", {}).get("sha256")
        pre_app_hash = self.pre_build_binaries.get("app.so", {}).get("sha256")

        if pre_app_hash and app_so_hash == pre_app_hash:
            raise RuntimeError(
                f"Target app.so hash ({app_so_hash}) did not change from pre-build app.so snapshot ({pre_app_hash}). "
                "Build must produce a new Dart AOT snapshot."
            )

        exe_is_historical = (exe_hash == HISTORICAL_TRANSFERS_EXE_HASH)
        exe_unchanged_from_pre = (pre_exe_hash is not None and exe_hash == pre_exe_hash)

        cpp_provenance_info: Optional[Dict[str, Any]] = None
        if exe_is_historical or exe_unchanged_from_pre:
            if not exe_is_historical:
                raise RuntimeError(
                    f"Unchanged C++ host executable threadstock.exe ({exe_hash}) "
                    f"does not match the reviewed historical host executable ({HISTORICAL_TRANSFERS_EXE_HASH}). "
                    "Only the reviewed historical host executable may be reused when supported by native source provenance."
                )
            cpp_provenance_info = self._verify_cpp_host_source_provenance()

        self.post_build_binaries = {
            "threadstock.exe": {
                "path": "build/windows/x64/runner/Release/threadstock.exe",
                "pre_build_sha256": pre_exe_hash,
                "post_build_sha256": exe_hash,
                "historical_match": exe_is_historical,
                "changed_during_build": (pre_exe_hash != exe_hash) if pre_exe_hash else (not exe_is_historical),
                "cpp_host_source_provenance": cpp_provenance_info,
                "provenance_note": (
                    "Unchanged C++ runner host executable matches historical binary. "
                    "Permitted because C++ source in windows/ was unchanged and verified against source provenance."
                    if (exe_is_historical or exe_unchanged_from_pre)
                    else "Newly compiled runner executable."
                )
            },
            "app.so": {
                "path": "build/windows/x64/runner/Release/data/app.so",
                "pre_build_sha256": pre_app_hash,
                "post_build_sha256": app_so_hash,
                "historical_match": False,
                "changed_during_build": (pre_app_hash != app_so_hash) if pre_app_hash else True,
                "rejected_historical_hashes_checked": list(PROHIBITED_HISTORICAL_APP_SO_HASHES.keys()),
                "provenance_note": (
                    "Newly compiled Dart AOT snapshot from current source. "
                    "Note: A different historical hash alone does not prove fresh compilation; "
                    "compilation is verified through build evidence, logs, and source linkage."
                )
            }
        }
        return self.post_build_binaries

    def write_failed_attempt_record(self, failure_stage: str, failure_error: str) -> Path:
        """
        Writes a failed-attempt metadata record to evidence_dir, preserving captured source
        evidence, process exit code, stream errors, and failure stage.
        Status is strictly unapproved.
        """
        self.evidence_dir.mkdir(parents=True, exist_ok=True)
        record_path = self.evidence_dir / BUILD_RECORD_FILENAME

        is_mock = bool(self.mock_build_cmd)
        exec_type = "mock_execution" if is_mock else "flutter_release_build"

        record_data = {
            "build_record_version": "1.1",
            "module": self.module,
            "stage": "stage6_tier_b",
            "status": "failed_build_attempt",
            "approved": False,
            "execution_type": exec_type,
            "execution_classification": (
                "Mock execution test harness; not a real verified Flutter build."
                if is_mock else "Real Flutter release compilation attempt."
            ),
            "failure_stage": failure_stage,
            "failure_error": failure_error,
            "build_timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "git_commit": self.pre_source_snapshot.commit_sha if self.pre_source_snapshot else None,
            "build_command": self.mock_build_cmd if self.mock_build_cmd else self.flutter_cmd,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": self.pre_build_binaries,
            "post_build_binaries": self.post_build_binaries,
            "process_exit_code": self.build_exit_code,
            "stream_drain_error": self.stream_drain_error,
            "file_write_error": self.file_write_error,
            "source_evidence_preserved": {
                "source_tracked_patch": "source_tracked_working_tree.patch",
                "untracked_manifest": "untracked_build_inputs.manifest",
                "untracked_patch": "untracked_build_inputs.patch",
                "untracked_inputs_dir": "untracked_inputs/",
                "source_checksums": "source_checksums.txt",
                "key_source_files_count": len(self.key_source_files)
            }
        }
        record_path.write_text(json.dumps(record_data, indent=2), encoding="utf-8")
        return record_path

    def write_successful_unapproved_record(self) -> Path:
        """
        Writes release manifest and unapproved BUILD_RECORD.json into evidence directory.
        Status is strictly unreviewed_build_pending_review, approved: False.
        Clearly distinguishes mock execution from real Flutter compilation.
        """
        self.evidence_dir.mkdir(parents=True, exist_ok=True)

        # Release manifest
        rel_manifest_path = self.evidence_dir / RELEASE_MANIFEST_FILENAME
        rel_files = [f for f in self.release_dir.rglob("*") if f.is_file()]
        rel_lines = [f"{sha256_file(f)}  {f.relative_to(self.release_dir).as_posix()}" for f in rel_files]
        rel_lines.sort()
        rel_manifest_path.write_text("\n".join(rel_lines) + "\n", encoding="utf-8")

        backup_manifest_path = self.backup_dir / BACKUP_MANIFEST_FILENAME
        build_record_path = self.evidence_dir / BUILD_RECORD_FILENAME

        is_mock = bool(self.mock_build_cmd)
        exec_type = "mock_execution" if is_mock else "flutter_release_build"

        record_data = {
            "build_record_version": "1.1",
            "module": self.module,
            "stage": "stage6_tier_b",
            "status": "unreviewed_build_pending_review",
            "approved": False,
            "approval_note": "Unreviewed build record generated by build runner. Requires manual operator and security review before any approval.",
            "execution_type": exec_type,
            "execution_classification": (
                "Mock execution test harness; not a real verified Flutter build."
                if is_mock else "Real Flutter release compilation from local source."
            ),
            "build_timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "git_commit": self.pre_source_snapshot.commit_sha,
            "build_command": self.mock_build_cmd if self.mock_build_cmd else self.flutter_cmd,
            "build_defines": REQUIRED_DEFINES,
            "pre_build_binaries": self.pre_build_binaries,
            "post_build_binaries": self.post_build_binaries,
            "evidence": {
                "build_stdout_log": {
                    "path": "build_stdout.log",
                    "sha256": sha256_file(self.evidence_dir / "build_stdout.log") if (self.evidence_dir / "build_stdout.log").is_file() else None
                },
                "build_stderr_log": {
                    "path": "build_stderr.log",
                    "sha256": sha256_file(self.evidence_dir / "build_stderr.log") if (self.evidence_dir / "build_stderr.log").is_file() else None
                },
                "build_exit_code": self.build_exit_code,
                "stream_drain_error": self.stream_drain_error,
                "source_tracked_patch": {
                    "path": "source_tracked_working_tree.patch",
                    "sha256": sha256_file(self.evidence_dir / "source_tracked_working_tree.patch")
                },
                "untracked_manifest": {
                    "path": "untracked_build_inputs.manifest",
                    "sha256": sha256_file(self.evidence_dir / "untracked_build_inputs.manifest")
                },
                "untracked_patch": {
                    "path": "untracked_build_inputs.patch",
                    "sha256": sha256_file(self.evidence_dir / "untracked_build_inputs.patch")
                },
                "source_checksums": {
                    "path": "source_checksums.txt",
                    "sha256": sha256_file(self.evidence_dir / "source_checksums.txt"),
                    "key_source_files_count": len(self.key_source_files),
                    "v4_source_links_count": len(MODULE_09_SOURCE_LINKS_FILES)
                },
                "release_manifest": {
                    "path": RELEASE_MANIFEST_FILENAME,
                    "sha256": sha256_file(rel_manifest_path)
                },
                "release_backup": {
                    "backup_directory": str(self.backup_dir),
                    "backup_manifest": BACKUP_MANIFEST_FILENAME,
                    "backup_manifest_sha256": sha256_file(backup_manifest_path) if backup_manifest_path.is_file() else None
                }
            }
        }
        build_record_path.write_text(json.dumps(record_data, indent=2), encoding="utf-8")
        return build_record_path

    def verify_existing_compiled_attempt(
        self,
        output_addendum_path: Optional[Path] = None,
        expected_release_manifest_path: Optional[Path] = None,
        expected_release_manifest_hash: Optional[str] = None,
        expected_backup_manifest_path: Optional[Path] = None,
        expected_backup_manifest_hash: Optional[str] = None,
        expected_evidence_manifest_path: Optional[Path] = None,
        expected_evidence_manifest_hash: Optional[str] = None
    ) -> Dict[str, Any]:
        """
        Separate bounded re-verification path for an existing compiled build attempt.
        1. Validates and protects the addendum destination BEFORE any processing:
           - Rejects destinations overlapping original evidence files, Release, or backup.
           - Rejects existing destinations and resolved-path aliases.
        2. Validates original saved evidence in evidence_dir:
           - Validates BUILD_RECORD.json: required fields, commit, module, stage, execution classification,
             build command (including required defines), exit code consistency, and valid pre-build binary hashes.
           - Requires and binds build_stdout.log, build_stderr.log, source_checksums.txt,
             source_tracked_working_tree.patch, untracked_build_inputs.manifest, and untracked_build_inputs.patch
             to reviewed evidence hashes (from BUILD_RECORD.json or reviewed evidence manifest). Unbound
             artifacts are never silently marked verified.
           - Validates tracked patch content (rejects trivial dummy content like '// patch').
           - Validates untracked manifest: paths, hashes, duplicate rejection, copy integrity, and completeness.
           - Does NOT run capture_pre_build_source() from today's workspace.
        3. Validates complete existing Release file set and hashes against post-build RELEASE_MANIFEST.txt:
           - Bidirectional matching: every manifested file matches on disk; every on-disk file is in manifest.
           - Validates post-build binary provenance (app.so freshness and reviewed C++ host reuse).
        4. Validates preserved backup against pre-build binary hashes and RELEASE_BACKUP_MANIFEST.txt:
           - Requires both backup threadstock.exe and data/app.so to exist and match original pre-build hashes.
           - Bidirectional matching: every manifested file matches on disk; no unmanifested files.
        5. Reports ACTUAL results truthfully in a separate addendum:
           - Tracked native files verified count (19), manifest binding verified, Release integrity verified,
             backup verification verified, original evidence verified. Failed/skipped checks never recorded as True.
        6. Confirms all protected evidence and binaries remain byte-for-byte unchanged before and after addendum write.
        7. Writes addendum exclusively (refusing overwrite even if destination appears during verification).
        """
        # --- PHASE 1: Protect output path before ANY write or operation ---
        target_path = output_addendum_path or (self.evidence_dir / "BUILD_REVERIFICATION_ADDENDUM.json")
        target_resolved = target_path.resolve()

        # 1. Protected original evidence files in evidence_dir
        protected_evidence_names = {
            BUILD_RECORD_FILENAME,
            "SHA256SUMS.txt",
            "build_exit_code.txt",
            "build_stdout.log",
            "build_stderr.log",
            "source_checksums.txt",
            "source_tracked_working_tree.patch",
            "untracked_build_inputs.manifest",
            "untracked_build_inputs.patch",
            RELEASE_MANIFEST_FILENAME,
            CANDIDATE_PROVENANCE_FILENAME
        }
        for prot_name in protected_evidence_names:
            prot_resolved = (self.evidence_dir / prot_name).resolve()
            if target_resolved == prot_resolved:
                raise ValueError(
                    f"Addendum destination {target_resolved} overlaps with protected original evidence file '{prot_name}'."
                )

        # 2. Reject destination if it overlaps with Release directory
        if self.release_dir:
            rel_dir_resolved = self.release_dir.resolve()
            if target_resolved == rel_dir_resolved or rel_dir_resolved in target_resolved.parents:
                raise ValueError(
                    f"Addendum destination {target_resolved} overlaps with Release directory {rel_dir_resolved}."
                )

        # 3. Reject destination if it overlaps with backup directory
        if self.backup_dir:
            bk_dir_resolved = self.backup_dir.resolve()
            if target_resolved == bk_dir_resolved or bk_dir_resolved in target_resolved.parents:
                raise ValueError(
                    f"Addendum destination {target_resolved} overlaps with backup directory {bk_dir_resolved}."
                )

        # 4. Reject overlap with untracked_inputs directory
        untracked_dir_resolved = (self.evidence_dir / "untracked_inputs").resolve()
        if target_resolved == untracked_dir_resolved or untracked_dir_resolved in target_resolved.parents:
            raise ValueError(
                f"Addendum destination {target_resolved} overlaps with untracked inputs directory {untracked_dir_resolved}."
            )

        # 5. Reject destination if it already exists (aliases or non-evidence existing files)
        if target_resolved.exists():
            raise ValueError(
                f"Addendum destination already exists: {target_resolved}. "
                "Re-verification rejects overwriting existing destinations."
            )

        # --- PHASE 2: Snapshot protected evidence state before verification ---
        if not self.evidence_dir.exists():
            raise FileNotFoundError(f"Evidence directory not found: {self.evidence_dir}")

        pre_evidence_hashes: Dict[str, str] = {}
        for ef in self.evidence_dir.rglob("*"):
            if ef.is_file():
                rel_ef = ef.relative_to(self.evidence_dir).as_posix()
                pre_evidence_hashes[rel_ef] = sha256_file(ef)

        # Initialize tracking of actual verification checks performed
        original_evidence_verified = False
        native_files_verified_count = 0
        native_manifest_binding_verified = False
        release_integrity_verified = False
        backup_verification_verified = False
        evidence_manifest_hash_verified = False
        build_record_manifest_binding_verified = False
        release_manifest_hash_verified = False
        backup_manifest_hash_verified = False

        # --- PHASE 3: Validate original saved evidence & real-build eligibility ---
        record_path = self.evidence_dir / BUILD_RECORD_FILENAME
        if not record_path.is_file():
            raise FileNotFoundError(
                f"Original build record not found in evidence directory: {record_path}."
            )
        original_record_bytes = record_path.read_bytes()
        try:
            original_record = json.loads(original_record_bytes.decode("utf-8"))
        except Exception as e:
            raise RuntimeError(f"Original build record is malformed JSON: {e}")

        # Compiler exit code log existence and zero-exit requirement
        exit_code_path = self.evidence_dir / "build_exit_code.txt"
        if not exit_code_path.is_file():
            raise FileNotFoundError(f"Original compiler exit code log not found: {exit_code_path}.")
        try:
            recorded_exit_code = int(exit_code_path.read_text(encoding="utf-8").strip())
        except Exception as e:
            raise RuntimeError(f"Original compiler exit code log is invalid: {e}")

        if recorded_exit_code != 0:
            raise RuntimeError(
                f"Original compilation failed with process exit code {recorded_exit_code}; "
                "cannot verify failed compilation as successful."
            )

        if self.mock_build_cmd:
            raise RuntimeError(
                "verify_existing_compiled_attempt cannot be invoked with mock_build_cmd configured; "
                "only real Flutter release compilation attempts are eligible."
            )

        # Validate core fields and real-build eligibility of original build record
        rec_module = original_record.get("module")
        if rec_module != self.module:
            raise RuntimeError(
                f"Original build record module mismatch: expected '{self.module}', got '{rec_module}'."
            )

        rec_stage = original_record.get("stage")
        if rec_stage != "stage6_tier_b":
            raise RuntimeError(
                f"Original build record stage mismatch: expected 'stage6_tier_b', got '{rec_stage}'."
            )

        rec_commit = original_record.get("git_commit")
        if not rec_commit or not isinstance(rec_commit, str) or not re.match(r"^[0-9a-f]{40}$", rec_commit.lower()):
            raise RuntimeError(
                f"Original build record missing or invalid git_commit: '{rec_commit}'. Must be a 40-character hex SHA."
            )

        rec_exec_type = original_record.get("execution_type")
        if rec_exec_type == "mock_execution":
            raise RuntimeError(
                "Original build record has execution_type 'mock_execution'; "
                "mock execution records are ineligible for real compiled-attempt re-verification."
            )
        if rec_exec_type != "flutter_release_build":
            raise RuntimeError(
                f"Original build record invalid execution_type: '{rec_exec_type}'. Expected 'flutter_release_build'."
            )

        rec_classification = original_record.get("execution_classification")
        if (
            not rec_classification
            or not isinstance(rec_classification, str)
            or rec_classification not in ALLOWED_REAL_EXECUTION_CLASSIFICATIONS
        ):
            raise RuntimeError(
                f"Original build record invalid or non-real execution_classification: '{rec_classification}'."
            )

        # Strict build_command token validation (actual flutter build windows --release + required defines)
        validate_real_flutter_build_command(original_record.get("build_command"), REQUIRED_DEFINES)

        rec_defines = original_record.get("build_defines")
        if not isinstance(rec_defines, list):
            raise RuntimeError("Original build record build_defines must be a list.")
        for req_def in REQUIRED_DEFINES:
            if req_def not in rec_defines:
                raise RuntimeError(
                    f"Original build record build_defines missing required define: {req_def}."
                )
        if len(rec_defines) != len(REQUIRED_DEFINES) or set(rec_defines) != set(REQUIRED_DEFINES):
            raise RuntimeError(
                f"Original build record build_defines contains unexpected or duplicate entries: {rec_defines}."
            )

        if original_record.get("process_exit_code") != recorded_exit_code:
            raise RuntimeError(
                f"Inconsistent evidence: build_exit_code.txt ({recorded_exit_code}) does not match "
                f"process_exit_code ({original_record.get('process_exit_code')}) in BUILD_RECORD.json."
            )

        # Pre-build binaries validation in original record
        pre_bins = original_record.get("pre_build_binaries")
        if not isinstance(pre_bins, dict):
            raise RuntimeError("Original build record missing pre_build_binaries mapping.")
        exe_info = pre_bins.get("threadstock.exe")
        app_info = pre_bins.get("app.so")
        if not isinstance(exe_info, dict) or not isinstance(app_info, dict):
            raise RuntimeError("Original build record missing pre_build_binaries entries for threadstock.exe or app.so.")

        pre_exe_hash = str(exe_info.get("sha256", "")).lower()
        pre_app_hash = str(app_info.get("sha256", "")).lower()
        if not re.match(r"^[0-9a-f]{64}$", pre_exe_hash):
            raise RuntimeError(f"Original build record contains invalid threadstock.exe pre-build sha256: '{pre_exe_hash}'")
        if not re.match(r"^[0-9a-f]{64}$", pre_app_hash):
            raise RuntimeError(f"Original build record contains invalid app.so pre-build sha256: '{pre_app_hash}'")

        self.pre_build_binaries = dict(pre_bins)

        # Mandatory reviewed manifest hash validation (required whether external or selected through defaults)
        expected_ev_hash_norm = validate_expected_manifest_hash(
            expected_evidence_manifest_hash, "evidence_manifest"
        )
        expected_rel_hash_norm = validate_expected_manifest_hash(
            expected_release_manifest_hash, "release_manifest"
        )
        expected_bk_hash_norm = validate_expected_manifest_hash(
            expected_backup_manifest_hash, "backup_manifest"
        )

        # Verify reviewed evidence manifest and bind original BUILD_RECORD.json through it
        ev_manifest_path = expected_evidence_manifest_path or (self.evidence_dir / "SHA256SUMS.txt")
        if not ev_manifest_path.is_file():
            raise FileNotFoundError(f"Reviewed evidence manifest not found: {ev_manifest_path}")
        evidence_manifest_sha = sha256_file(ev_manifest_path)
        if evidence_manifest_sha != expected_ev_hash_norm:
            raise RuntimeError(
                f"Reviewed evidence manifest hash mismatch: actual {evidence_manifest_sha} != expected {expected_ev_hash_norm}."
            )
        evidence_manifest_hash_verified = True
        ev_manifest_entries = parse_manifest_entries(ev_manifest_path)

        exp_record_sha = ev_manifest_entries.get(BUILD_RECORD_FILENAME)
        if not exp_record_sha or not re.match(r"^[0-9a-f]{64}$", exp_record_sha.lower()):
            raise RuntimeError(
                f"Reviewed evidence manifest ({ev_manifest_path}) missing valid SHA-256 binding for '{BUILD_RECORD_FILENAME}'."
            )
        actual_record_sha = sha256_bytes(original_record_bytes)
        if actual_record_sha != exp_record_sha.lower():
            raise RuntimeError(
                f"Original {BUILD_RECORD_FILENAME} hash mismatch against reviewed evidence manifest: "
                f"actual {actual_record_sha} != expected {exp_record_sha.lower()}."
            )
        build_record_manifest_binding_verified = True

        # Bind original logs, tracked patch, untracked manifest/patch/copies, and source checksums to reviewed hashes
        ev_record_info = original_record.get("evidence", {})
        evidence_file_specs = [
            ("build_stdout.log", "build_stdout_log"),
            ("build_stderr.log", "build_stderr_log"),
            ("source_checksums.txt", "source_checksums"),
            ("source_tracked_working_tree.patch", "source_tracked_patch"),
            ("untracked_build_inputs.manifest", "untracked_manifest"),
            ("untracked_build_inputs.patch", "untracked_patch")
        ]

        for filename, record_key in evidence_file_specs:
            file_path = self.evidence_dir / filename
            if not file_path.is_file():
                raise FileNotFoundError(f"Original evidence file '{filename}' not found in {self.evidence_dir}.")
            act_sha = sha256_file(file_path)

            rec_exp_sha = None
            if record_key in ev_record_info and isinstance(ev_record_info[record_key], dict):
                rec_exp_sha = ev_record_info[record_key].get("sha256")
            man_exp_sha = ev_manifest_entries.get(filename) or ev_manifest_entries.get(f"logs/{filename}")

            if rec_exp_sha and man_exp_sha and rec_exp_sha.lower() != man_exp_sha.lower():
                raise RuntimeError(
                    f"Inconsistent expected hashes for '{filename}': BUILD_RECORD.json specifies {rec_exp_sha.lower()} "
                    f"but reviewed evidence manifest specifies {man_exp_sha.lower()}."
                )

            exp_sha = man_exp_sha or rec_exp_sha
            if not exp_sha or not re.match(r"^[0-9a-f]{64}$", exp_sha.lower()):
                raise RuntimeError(
                    f"Original build record lacks hash for '{filename}' and no reviewed evidence manifest provided an expected hash. "
                    "Unbound artifacts cannot be marked verified."
                )

            if act_sha != exp_sha.lower():
                raise RuntimeError(
                    f"Inconsistent evidence: {filename} hash ({act_sha}) does not match expected hash ({exp_sha.lower()})."
                )

        # Validate source checksums file against repository key source files
        checksums_path = self.evidence_dir / "source_checksums.txt"
        try:
            validate_source_checksums_file(
                checksums_path=checksums_path,
                repo_root=self.repo_root,
                required_files=self.key_source_files
            )
        except Exception as e:
            raise RuntimeError(f"Original source_checksums.txt validation failed: {e}")

        # Validate tracked patch content (reject trivial or invalid diffs)
        tracked_patch_path = self.evidence_dir / "source_tracked_working_tree.patch"
        validate_source_tracked_patch(tracked_patch_path)

        # Validate untracked build inputs: paths, hashes, duplicate rejection, copy integrity, completeness
        untracked_manifest_path = self.evidence_dir / "untracked_build_inputs.manifest"
        untracked_dir = self.evidence_dir / "untracked_inputs"
        validate_untracked_build_inputs(untracked_manifest_path, untracked_dir)

        original_evidence_verified = True

        # --- PHASE 4: Validate complete existing Release against reviewed RELEASE_MANIFEST.txt ---
        rel_manifest_path = expected_release_manifest_path or (self.evidence_dir / RELEASE_MANIFEST_FILENAME)
        if not rel_manifest_path.is_file():
            raise FileNotFoundError(f"Post-build Release manifest not found: {rel_manifest_path}.")

        rel_manifest_sha = sha256_file(rel_manifest_path)
        if rel_manifest_sha != expected_rel_hash_norm:
            raise RuntimeError(
                f"Release manifest hash mismatch: actual {rel_manifest_sha} != expected {expected_rel_hash_norm}."
            )
        release_manifest_hash_verified = True

        manifested_release_files = parse_manifest_entries(rel_manifest_path)
        on_disk_release_files = {
            f.relative_to(self.release_dir).as_posix(): sha256_file(f)
            for f in self.release_dir.rglob("*")
            if f.is_file()
        }

        # Bidirectional check:
        missing_rel = [f for f in manifested_release_files if f not in on_disk_release_files]
        if missing_rel:
            raise RuntimeError(f"Release directory missing manifested file(s): {missing_rel}")
        extra_rel = [f for f in on_disk_release_files if f not in manifested_release_files]
        if extra_rel:
            raise RuntimeError(f"Release directory contains unmanifested extra file(s): {extra_rel}")
        for rel_f, exp_h in manifested_release_files.items():
            act_h = on_disk_release_files[rel_f]
            if act_h != exp_h:
                raise RuntimeError(
                    f"Release file '{rel_f}' hash mismatch: actual {act_h} != manifested {exp_h}."
                )

        release_integrity_verified = True

        # Verify post-build binary provenance (app.so freshness + threadstock.exe historical host reuse)
        bins = self.verify_post_build_binaries()
        cpp_provenance = bins.get("threadstock.exe", {}).get("cpp_host_source_provenance")
        if cpp_provenance:
            native_files_verified_count = cpp_provenance.get("tracked_native_files_count", 0)
            native_manifest_binding_verified = True

        # --- PHASE 5: Validate preserved backup against pre-build hashes and RELEASE_BACKUP_MANIFEST.txt ---
        if not self.backup_dir or not self.backup_dir.is_dir():
            raise FileNotFoundError(f"Preserved backup directory not found: {self.backup_dir}")

        backup_manifest_path = expected_backup_manifest_path or (self.backup_dir / BACKUP_MANIFEST_FILENAME)
        if not backup_manifest_path.is_file():
            raise FileNotFoundError(f"Release backup manifest not found: {backup_manifest_path}.")

        backup_manifest_sha = sha256_file(backup_manifest_path)
        if backup_manifest_sha != expected_bk_hash_norm:
            raise RuntimeError(
                f"Release backup manifest hash mismatch: actual {backup_manifest_sha} != expected {expected_bk_hash_norm}."
            )
        backup_manifest_hash_verified = True

        # Require BOTH threadstock.exe and data/app.so in backup matching pre-build hashes
        bk_exe = self.backup_dir / "threadstock.exe"
        if not bk_exe.is_file():
            raise FileNotFoundError(f"Preserved backup directory missing required executable: {bk_exe}.")
        bk_exe_sha = sha256_file(bk_exe)
        if bk_exe_sha != pre_exe_hash:
            raise RuntimeError(
                f"Backup threadstock.exe hash ({bk_exe_sha}) does not match original pre-build hash ({pre_exe_hash})."
            )

        bk_app = self.backup_dir / "data" / "app.so"
        if not bk_app.is_file():
            raise FileNotFoundError(f"Preserved backup directory missing required AOT snapshot: {bk_app}.")
        bk_app_sha = sha256_file(bk_app)
        if bk_app_sha != pre_app_hash:
            raise RuntimeError(
                f"Backup data/app.so hash ({bk_app_sha}) does not match original pre-build hash ({pre_app_hash})."
            )

        manifested_backup_files = parse_manifest_entries(backup_manifest_path)
        on_disk_backup_files = {
            f.relative_to(self.backup_dir).as_posix(): sha256_file(f)
            for f in self.backup_dir.rglob("*")
            if f.is_file() and f.name != BACKUP_MANIFEST_FILENAME
        }

        # Bidirectional check:
        missing_bk = [f for f in manifested_backup_files if f not in on_disk_backup_files]
        if missing_bk:
            raise RuntimeError(f"Backup directory missing manifested file(s): {missing_bk}")
        extra_bk = [f for f in on_disk_backup_files if f not in manifested_backup_files]
        if extra_bk:
            raise RuntimeError(f"Backup directory contains unmanifested extra file(s): {extra_bk}")
        for bk_f, exp_h in manifested_backup_files.items():
            act_h = on_disk_backup_files[bk_f]
            if act_h != exp_h:
                raise RuntimeError(
                    f"Backup file '{bk_f}' hash mismatch: actual {act_h} != manifested {exp_h}."
                )

        backup_verification_verified = True

        # --- PHASE 6: Confirm immutability of evidence before write ---
        for rel_ef, orig_h in pre_evidence_hashes.items():
            cur_f = self.evidence_dir / rel_ef
            if not cur_f.is_file() or sha256_file(cur_f) != orig_h:
                raise RuntimeError(
                    f"Original evidence file '{rel_ef}' was altered during verification! Invariant violated."
                )

        # --- PHASE 7: Write separate addendum exclusively ---
        addendum_status = "unreviewed_build_pending_review"
        manifest_bindings = {
            "release_manifest": build_reviewed_manifest_binding(
                manifest_path=rel_manifest_path,
                actual_sha256=rel_manifest_sha,
                expected_sha256=expected_rel_hash_norm if release_manifest_hash_verified else None,
                content_verified=release_integrity_verified
            ),
            "backup_manifest": build_reviewed_manifest_binding(
                manifest_path=backup_manifest_path,
                actual_sha256=backup_manifest_sha,
                expected_sha256=expected_bk_hash_norm if backup_manifest_hash_verified else None,
                content_verified=backup_verification_verified
            ),
            "evidence_manifest": build_reviewed_manifest_binding(
                manifest_path=ev_manifest_path,
                actual_sha256=evidence_manifest_sha,
                expected_sha256=expected_ev_hash_norm if evidence_manifest_hash_verified else None,
                content_verified=bool(original_evidence_verified and build_record_manifest_binding_verified),
                extra_fields={"build_record_bound": bool(build_record_manifest_binding_verified)}
            )
        }

        addendum_data = {
            "addendum_schema_version": "2.1",
            "module": self.module,
            "stage": "stage6_tier_b",
            "status": addendum_status,
            "approved": False,
            "approval_authority": "PENDING_INDEPENDENT_OPERATOR_REVIEW",
            "verification_type": "post_compilation_addendum_re_verification",
            "re_verification_timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "original_build_record": {
                "path": str(record_path),
                "sha256": sha256_bytes(original_record_bytes),
                "original_status": original_record.get("status"),
                "original_failure_stage": original_record.get("failure_stage"),
                "original_failure_error": original_record.get("failure_error"),
                "compiler_process_exit_code": recorded_exit_code,
                "compiler_invoked_during_re_verification": False
            },
            "actual_verification_results": {
                "original_evidence_verified": original_evidence_verified,
                "tracked_native_files_verified": native_files_verified_count,
                "native_manifest_binding_verified": native_manifest_binding_verified,
                "release_integrity_verified": release_integrity_verified,
                "backup_verification_verified": backup_verification_verified
            },
            "reviewed_manifest_bindings": manifest_bindings,
            "release_binaries_verification": {
                "passed": True,
                "pre_build_binaries": self.pre_build_binaries,
                "post_build_binaries": self.post_build_binaries
            },
            "native_source_provenance_verification": {
                "tracked_native_files_verified": native_files_verified_count,
                "historical_commit_verified": HISTORICAL_RUNNER_COMMIT_SHA,
                "historical_native_patch_sha256_verified": HISTORICAL_RUNNER_NATIVE_PATCH_SHA,
                "unexplained_untracked_inputs_rejected": True,
                "unexplained_ignored_inputs_rejected": True,
                "ephemeral_build_artifacts_status": "UNVERIFIED_GENERATED_BUILD_ARTIFACTS"
            },
            "preservation_invariants_verified": {
                "original_failed_record_preserved_untouched": True,
                "release_manifest_bidirectionally_verified": release_integrity_verified,
                "backup_manifest_bidirectionally_verified": backup_verification_verified
            }
        }

        target_resolved.parent.mkdir(parents=True, exist_ok=True)
        # Exclusive creation mode 'x' atomically refuses overwrite if destination exists
        try:
            with open(target_resolved, "x", encoding="utf-8") as f:
                f.write(json.dumps(addendum_data, indent=2) + "\n")
        except FileExistsError:
            raise ValueError(
                f"Addendum destination already exists: {target_resolved}. Exclusive creation refused overwrite."
            )

        # --- PHASE 8: Confirm protected evidence remains unchanged after write ---
        for rel_ef, orig_h in pre_evidence_hashes.items():
            cur_f = self.evidence_dir / rel_ef
            if not cur_f.is_file() or sha256_file(cur_f) != orig_h:
                target_resolved.unlink(missing_ok=True)
                raise RuntimeError(
                    f"Original evidence file '{rel_ef}' was altered after addendum write! Invariant violated."
                )

        return {
            "success": True,
            "status": addendum_status,
            "approved": False,
            "addendum_path": str(target_resolved),
            "original_evidence_verified": original_evidence_verified,
            "tracked_native_files_verified": native_files_verified_count,
            "native_manifest_binding_verified": native_manifest_binding_verified,
            "release_integrity_verified": release_integrity_verified,
            "backup_verification_verified": backup_verification_verified,
            "post_build_binaries": self.post_build_binaries,
            "reviewed_manifest_bindings": manifest_bindings
        }

    def write_candidate_provenance_manifest(
        self,
        candidate_output_path: Optional[Path] = None
    ) -> Path:
        """
        Prepares a separate future provenance manifest candidate and leaves it strictly
        unapproved (status: "unapproved_build_required", approved: False).
        Never modifies accepted v4 or historical approval records.
        """
        if not self.pre_source_snapshot:
            self.capture_pre_build_source()

        target_path = candidate_output_path or (self.evidence_dir / CANDIDATE_PROVENANCE_FILENAME)
        target_path.parent.mkdir(parents=True, exist_ok=True)

        # Ensure accepted v4 manifest is never targeted
        v4_manifest = (self.repo_root / "review_packages" / "insights" / "stage6" / "tier_b_readiness_revised_v4" / "PROVENANCE_MANIFEST.json").resolve()
        if target_path.resolve() == v4_manifest:
            raise PermissionError("Refusing to overwrite accepted v4 PROVENANCE_MANIFEST.json.")

        backup_manifest_path = self.backup_dir / BACKUP_MANIFEST_FILENAME
        rel_manifest_path = self.evidence_dir / RELEASE_MANIFEST_FILENAME
        tracked_patch_path = self.evidence_dir / "source_tracked_working_tree.patch"
        untracked_manifest_path = self.evidence_dir / "untracked_build_inputs.manifest"
        untracked_patch_path = self.evidence_dir / "untracked_build_inputs.patch"
        checksums_path = self.evidence_dir / "source_checksums.txt"

        preview_candidates = [
            self.evidence_dir.parent / "source_checksums_preview.txt",
            self.repo_root / "review_packages" / "insights" / "stage6" / "verification_build_prep_v3" / "source_checksums_preview.txt",
            self.repo_root / "review_packages" / "insights" / "stage6" / "verification_build_prep_v2" / "source_checksums_preview.txt",
            self.repo_root / "review_packages" / "insights" / "stage6" / "verification_build_prep_v1" / "source_checksums_preview.txt",
            self.repo_root / "source_checksums_preview.txt"
        ]
        preview_sha: Optional[str] = None
        for cand_prev in preview_candidates:
            if cand_prev.is_file():
                preview_sha = sha256_file(cand_prev)
                break

        computed_checksums_sha256 = (
            preview_sha or (
                sha256_bytes(
                    ("\n".join(f"{h}  {k}" for k, h in sorted(self.pre_source_snapshot.key_checksums.items())) + "\n").encode("utf-8")
                )
                if (self.pre_source_snapshot and self.pre_source_snapshot.key_checksums)
                else None
            )
        )

        backup_entries_count = (
            len([l for l in backup_manifest_path.read_text(encoding="utf-8").splitlines() if l.strip()])
            if backup_manifest_path.is_file()
            else (
                len([f for f in self.release_dir.rglob("*") if f.is_file()])
                if self.release_dir.exists()
                else None
            )
        )
        rel_entries_count = (
            len([l for l in rel_manifest_path.read_text(encoding="utf-8").splitlines() if l.strip()])
            if rel_manifest_path.is_file()
            else (
                len([f for f in self.release_dir.rglob("*") if f.is_file()])
                if self.release_dir.exists()
                else None
            )
        )

        source_links_list = [
            {
                "path": rel,
                "sha256": self.pre_source_snapshot.key_checksums[rel]
            }
            for rel in MODULE_09_SOURCE_LINKS_FILES
            if rel in self.pre_source_snapshot.key_checksums
        ]

        exe_post = self.post_build_binaries.get("threadstock.exe", {}).get("post_build_sha256")
        app_post = self.post_build_binaries.get("app.so", {}).get("post_build_sha256")
        exe_pre = self.pre_build_binaries.get("threadstock.exe", {}).get("sha256")
        app_pre = self.pre_build_binaries.get("app.so", {}).get("sha256")

        hist_exe = exe_pre or (
            sha256_file(self.backup_dir / "threadstock.exe")
            if (self.backup_dir / "threadstock.exe").is_file()
            else (
                sha256_file(self.release_dir / "threadstock.exe")
                if (self.release_dir / "threadstock.exe").is_file()
                else HISTORICAL_TRANSFERS_EXE_HASH
            )
        )
        hist_app_so = app_pre or (
            sha256_file(self.backup_dir / "data" / "app.so")
            if (self.backup_dir / "data" / "app.so").is_file()
            else (
                sha256_file(self.release_dir / "data" / "app.so")
                if (self.release_dir / "data" / "app.so").is_file()
                else HISTORICAL_STOCK_COUNTS_OCT26_APP_SO_HASH
            )
        )

        candidate_data = {
            "manifest_version": "4.0-candidate",
            "module": self.module,
            "stage": "stage6_tier_b",
            "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "ledger_progress_preserved": "53/66",
            "status": "unapproved_build_required",
            "approved": False,
            "approval_authority": "PENDING_INDEPENDENT_OPERATOR_REVIEW",
            "provenance_classification": "SEPARATE_UNAPPROVED_CANDIDATE_PROVENANCE_MANIFEST",
            "note": (
                "Separate unapproved provenance candidate prepared for Module 09 Stage 6 Windows verification build. "
                "Accepted v4 PROVENANCE_MANIFEST.json and all historical approval records remain untouched."
            ),
            "historical_release_preservation": {
                "description": (
                    "Pre-existing historical Release bundle preserved untouched prior to any Stage 6 Tier B build activity. "
                    "Validated bidirectionally (every manifested file must match its SHA-256 hash and any unmanifested file "
                    "in the backup directory is rejected)."
                ),
                "preserved_backup_path": str(self.backup_dir),
                "manifest_file": str(backup_manifest_path),
                "manifest_sha256": sha256_file(backup_manifest_path) if backup_manifest_path.is_file() else None,
                "manifest_entry_count": backup_entries_count,
                "historical_binaries": {
                    "threadstock_exe_sha256": hist_exe,
                    "app_so_sha256": hist_app_so
                }
            },
            "current_source_build_record": {
                "status": "unapproved_build_required",
                "approved": False,
                "reviewed_record": "UNBUILT_OR_UNREVIEWED_AWAITING_INDEPENDENT_OPERATOR_REVIEW",
                "description": (
                    "Real build remains unapproved (approved=false, status=unapproved_build_required). "
                    "All current-build fields remain explicitly pending until an authorized Module 09 Windows Release build "
                    "is executed and independently reviewed."
                ),
                "expected_binaries": {
                    "threadstock_exe": {
                        "path": "build/windows/x64/runner/Release/threadstock.exe",
                        "sha256": exe_post,
                        "status": "pending_authorized_module_09_release_build" if not exe_post else "compiled_awaiting_review"
                    },
                    "app_so": {
                        "path": "build/windows/x64/runner/Release/data/app.so",
                        "sha256": app_post,
                        "status": "pending_authorized_module_09_release_build" if not app_post else "compiled_awaiting_review"
                    }
                },
                "required_compiler_defines": REQUIRED_DEFINES,
                "backend_binding": {
                    "target_api_url": "http://127.0.0.1:55321",
                    "target_db_host": "127.0.0.1",
                    "target_db_port": 55322,
                    "database": "postgres",
                    "enforce_read_only": True,
                    "exact_startup_banner": "[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321)."
                },
                "source_snapshot": {
                    "git_commit": self.pre_source_snapshot.commit_sha if self.pre_source_snapshot else None,
                    "working_tree_state": "dirty_documented",
                    "dirty_tree_clean": False,
                    "accepted_tier_a_manifest_path": "review_packages/insights/stage6/tier_a_repairs_revised_bundle/SHA256SUMS.txt",
                    "accepted_tier_a_manifest_sha256": "08b852ebe9c2dd77f14819104735e45320c63de768a5367a3be41a3ed4299479",
                    "source_checksums_path": str(checksums_path) if checksums_path.is_file() else "build_evidence/source_checksums.txt",
                    "source_checksums_sha256": sha256_file(checksums_path) if checksums_path.is_file() else computed_checksums_sha256,
                    "source_tracked_patch_path": str(tracked_patch_path) if tracked_patch_path.is_file() else "build_evidence/source_tracked_working_tree.patch",
                    "source_tracked_patch_sha256": sha256_file(tracked_patch_path) if tracked_patch_path.is_file() else (self.pre_source_snapshot.tracked_diff_hash if self.pre_source_snapshot else None),
                    "untracked_manifest_path": str(untracked_manifest_path) if untracked_manifest_path.is_file() else "build_evidence/untracked_build_inputs.manifest",
                    "untracked_manifest_sha256": sha256_file(untracked_manifest_path) if untracked_manifest_path.is_file() else None,
                    "untracked_patch_path": str(untracked_patch_path) if untracked_patch_path.is_file() else "build_evidence/untracked_build_inputs.patch",
                    "untracked_patch_sha256": sha256_file(untracked_patch_path) if untracked_patch_path.is_file() else None,
                    "untracked_inputs_count": len(self.pre_source_snapshot.untracked_files) if self.pre_source_snapshot else 0
                },
                "release_bundle_manifest": {
                    "manifest_path": str(rel_manifest_path) if rel_manifest_path.is_file() else None,
                    "manifest_sha256": sha256_file(rel_manifest_path) if rel_manifest_path.is_file() else None,
                    "release_directory": "build/windows/x64/runner/Release",
                    "entry_count": rel_entries_count,
                    "expected_file_count": backup_entries_count,
                    "require_direct_full_bundle_match_without_overrides": True,
                    "status": "pending_authorized_module_09_release_build" if not rel_manifest_path.is_file() else "compiled_awaiting_review"
                }
            },
            "preserved_release_backup": {
                "backup_directory": str(self.backup_dir),
                "backup_manifest_path": str(backup_manifest_path),
                "backup_manifest_sha256": sha256_file(backup_manifest_path) if backup_manifest_path.is_file() else None,
                "manifest_entry_count": backup_entries_count,
                "expected_file_count": backup_entries_count
            },
            "current_release_manifest": {
                "release_directory": str(self.release_dir),
                "release_manifest_path": str(rel_manifest_path) if rel_manifest_path.is_file() else "PENDING_POST_BUILD_RELEASE_MANIFEST",
                "release_manifest_sha256": sha256_file(rel_manifest_path) if rel_manifest_path.is_file() else None,
                "manifest_entry_count": rel_entries_count,
                "expected_file_count": backup_entries_count
            },
            "sanitized_review_bindings": {
                "source_tracked_patch": {
                    "path": "build_evidence/source_tracked_working_tree.patch",
                    "sha256": sha256_file(tracked_patch_path) if tracked_patch_path.is_file() else (self.pre_source_snapshot.tracked_diff_hash if self.pre_source_snapshot else None)
                },
                "source_checksums": {
                    "path": "build_evidence/source_checksums.txt",
                    "sha256": sha256_file(checksums_path) if checksums_path.is_file() else computed_checksums_sha256
                },
                "backup_manifest": {
                    "path": "build_preservation/RELEASE_BACKUP_MANIFEST.txt",
                    "sha256": sha256_file(backup_manifest_path) if backup_manifest_path.is_file() else None,
                    "entry_count": backup_entries_count
                },
                "release_manifest": {
                    "path": "build_evidence/RELEASE_MANIFEST.txt",
                    "sha256": sha256_file(rel_manifest_path) if rel_manifest_path.is_file() else None,
                    "entry_count": rel_entries_count
                }
            },
            "source_links": source_links_list
        }

        target_path.write_text(json.dumps(candidate_data, indent=2) + "\n", encoding="utf-8")
        return target_path

    def run_lifecycle(self) -> Dict[str, Any]:
        """
        Executes the full build plan lifecycle:
        1. Validates paths (no overlaps, strictly outside build/) and overwrite guards.
        2. Records pre-build binary identity.
        3. Captures pre-build source snapshot (commit, diff, untracked inputs with exact bytes, 21 key sums).
        4. Persists source snapshot to evidence_dir and verifies source_checksums.txt BEFORE starting the build.
        5. Backs up and verifies Release directory outside build/.
        6. Executes build command, draining separate binary streams.
        7. Detects source drift.
        8. Verifies post-build binary provenance (rejects historical/unchanged app.so, checks C++ host provenance).
        9. Writes unapproved BUILD_RECORD.json and separate CANDIDATE_PROVENANCE_MANIFEST.json.
        Preserves source snapshot and records failed-attempt metadata on any failure.
        """
        # Step 1: Validate paths & guards before any writes
        self.validate_paths_and_guards()

        # Step 2: Record initial pre-build binary state
        self.record_pre_build_binaries()

        # Step 3: Capture pre-build source snapshot
        self.capture_pre_build_source()

        # Step 4: Persist source snapshot to evidence_dir BEFORE starting the build
        self.persist_pre_build_source_snapshot()

        # Step 5: Verified Release backup
        try:
            self.backup_and_verify_release()
        except Exception as e:
            self.write_failed_attempt_record("backup_and_verification", str(e))
            raise

        # Step 6: Build execution with separate binary streams
        try:
            exit_code = self.execute_build()
            if exit_code != 0:
                raise RuntimeError(f"Build command failed with non-zero exit code: {exit_code}")
        except Exception as e:
            self.write_failed_attempt_record("build_execution", str(e))
            raise

        # Step 7: Detect source drift
        try:
            has_drift, drift_details = self.detect_source_drift()
            if has_drift:
                raise RuntimeError(
                    f"Source drift detected between pre-build capture and build completion:\n" +
                    "\n".join(f" - {d}" for d in drift_details)
                )
        except Exception as e:
            self.write_failed_attempt_record("source_drift_detection", str(e))
            raise

        # Step 8: Post-build binary verification
        try:
            self.verify_post_build_binaries()
        except Exception as e:
            self.write_failed_attempt_record("binary_provenance_verification", str(e))
            raise

        # Step 9: Output manifests, unapproved build record, and separate unapproved candidate provenance
        record_path = self.write_successful_unapproved_record()
        candidate_path = self.write_candidate_provenance_manifest()

        return {
            "success": True,
            "module": self.module,
            "exit_code": self.build_exit_code,
            "evidence_dir": str(self.evidence_dir),
            "backup_dir": str(self.backup_dir),
            "build_record": str(record_path),
            "candidate_provenance_manifest": str(candidate_path),
            "status": "unreviewed_build_pending_review",
            "approved": False
        }


def run_plan_dry_run():
    print("=" * 75)
    print("THREADSTOCK 5.0 -- VERIFICATION BUILD EXECUTION RUNNER (DRY-RUN / REVIEW)")
    print("=" * 75)
    runner = VerificationBuildRunner()
    runner.record_pre_build_binaries()
    snap = runner.capture_pre_build_source()
    print(f"0. Target Module: {runner.module}")
    print(f"1. Git Source Revision: {snap.commit_sha}")
    print(f"2. Untracked Build-Input Files Found: {len(snap.untracked_files)}")
    for u, h in snap.untracked_files.items():
        print(f"   - {h}  {u}")

    print(f"3. Key Source Checksums ({len(snap.key_checksums)} unique files, including all 14 v4 source_links):")
    for k, h in sorted(snap.key_checksums.items()):
        v4_tag = " [v4 source_link]" if k in MODULE_09_SOURCE_LINKS_FILES else ""
        print(f"   - {h}  {k}{v4_tag}")

    print(f"4. Required Build Defines:")
    for d in REQUIRED_DEFINES:
        print(f"   - {d}")

    print(f"5. Backup Manifest Specification:")
    print(f"   - Filename: {BACKUP_MANIFEST_FILENAME} (enforced for Test-PreservedReleaseBundle)")
    print(f"   - Target Backup Path: {runner.backup_dir}")

    print(f"6. Target Evidence Directory:")
    print(f"   - Path: {runner.evidence_dir}")

    print(f"7. Binary Compilation Invariants:")
    print(f"   - threadstock.exe: Host runner executable. Unchanged historical hash permitted ONLY when windows/runner/ C++ source provenance is verified unchanged.")
    print(f"   - data/app.so: Dart AOT snapshot. MUST be compiled from current source, MUST differ from pre-build snapshot, and MUST NOT match any prohibited historical hash:")
    for h_hash, h_desc in PROHIBITED_HISTORICAL_APP_SO_HASHES.items():
        print(f"     * Reject {h_hash} ({h_desc})")

    print(f"8. Build Record & Candidate Provenance Status:")
    print(f"   - Module: '{runner.module}'")
    print(f"   - Status: 'unreviewed_build_pending_review' (remains unapproved until evidence is reviewed).")
    print(f"   - Approved flag: False (enforced).")
    print("=" * 75)
    print("DRY-RUN COMPLETE: Build execution was NOT triggered. All files and archives preserved.")
    print("=" * 75)


def main():
    import argparse
    parser = argparse.ArgumentParser(description="ThreadStock 5.0 Verification Build Runner")
    parser.add_argument("--dry-run", action="store_true", help="Print verification plan parameters and exit")
    parser.add_argument("--preserve-release-only", action="store_true", help="Preserve current Release bundle outside build/ with bidirectional verification and exit without building")
    parser.add_argument("--authorize-live-execution", action="store_true", help="Authorize live build execution branch")
    parser.add_argument("--module", type=str, default=DEFAULT_MODULE, help="Module identifier for build records")
    parser.add_argument("--repo-root", type=str, default=None, help="Repository root path")
    parser.add_argument("--release-dir", type=str, default=None, help="Release directory path")
    parser.add_argument("--evidence-dir", type=str, default=None, help="Evidence directory path")
    parser.add_argument("--backup-dir", type=str, default=None, help="Backup preservation directory path")
    parser.add_argument("--candidate-manifest-out", type=str, default=None, help="Optional output path for separate unapproved candidate provenance manifest")
    parser.add_argument("--reverify-compiled-attempt", action="store_true", help="Re-verify an existing compiled attempt using original build evidence without recompilation")
    parser.add_argument("--addendum-out", type=str, default=None, help="Output path for verification addendum record")
    parser.add_argument("--reviewed-release-manifest", type=str, default=None, help="Explicit path to reviewed post-build Release manifest")
    parser.add_argument("--expected-release-manifest-hash", type=str, default=None, help="Expected SHA-256 hash of reviewed Release manifest")
    parser.add_argument("--reviewed-backup-manifest", type=str, default=None, help="Explicit path to reviewed backup manifest")
    parser.add_argument("--expected-backup-manifest-hash", type=str, default=None, help="Expected SHA-256 hash of reviewed backup manifest")
    parser.add_argument("--reviewed-evidence-manifest", type=str, default=None, help="Explicit path to reviewed evidence manifest for failed records")
    parser.add_argument("--expected-evidence-manifest-hash", type=str, default=None, help="Expected SHA-256 hash of reviewed evidence manifest")
    parser.add_argument("--mock-build-cmd", type=str, default=None, help="Injected mock build command (JSON list or string)")

    args = parser.parse_args()

    if args.dry_run:
        run_plan_dry_run()
        sys.exit(0)

    repo_root = Path(args.repo_root) if args.repo_root else None
    release_dir = Path(args.release_dir) if args.release_dir else None
    evidence_dir = Path(args.evidence_dir) if args.evidence_dir else None
    backup_dir = Path(args.backup_dir) if args.backup_dir else None

    if args.reverify_compiled_attempt:
        runner = VerificationBuildRunner(
            repo_root=repo_root,
            release_dir=release_dir,
            evidence_dir=evidence_dir,
            backup_dir=backup_dir,
            module=args.module,
            authorize_live_execution=False
        )
        addendum_p = Path(args.addendum_out) if args.addendum_out else None
        rel_man_p = Path(args.reviewed_release_manifest) if args.reviewed_release_manifest else None
        bk_man_p = Path(args.reviewed_backup_manifest) if args.reviewed_backup_manifest else None
        ev_man_p = Path(args.reviewed_evidence_manifest) if args.reviewed_evidence_manifest else None
        try:
            res = runner.verify_existing_compiled_attempt(
                output_addendum_path=addendum_p,
                expected_release_manifest_path=rel_man_p,
                expected_release_manifest_hash=args.expected_release_manifest_hash,
                expected_backup_manifest_path=bk_man_p,
                expected_backup_manifest_hash=args.expected_backup_manifest_hash,
                expected_evidence_manifest_path=ev_man_p,
                expected_evidence_manifest_hash=args.expected_evidence_manifest_hash
            )
            print(json.dumps(res, indent=2))
            sys.exit(0 if res.get("success") else 1)
        except Exception as e:
            print(f"Re-verification of compiled attempt failed: {e}", file=sys.stderr)
            sys.exit(1)

    if args.preserve_release_only:
        runner = VerificationBuildRunner(
            repo_root=repo_root,
            release_dir=release_dir,
            evidence_dir=evidence_dir,
            backup_dir=backup_dir,
            module=args.module,
            authorize_live_execution=False
        )
        runner.validate_paths_and_guards(check_evidence_dir=False)
        runner.record_pre_build_binaries()
        runner.capture_pre_build_source()
        manifest_path = runner.backup_and_verify_release()
        candidate_out = Path(args.candidate_manifest_out) if args.candidate_manifest_out else None
        candidate_written = None
        if candidate_out:
            candidate_written = str(runner.write_candidate_provenance_manifest(candidate_out))
        out = {
            "preserved": True,
            "module": runner.module,
            "backup_dir": str(runner.backup_dir),
            "backup_manifest": str(manifest_path),
            "backup_manifest_sha256": sha256_file(manifest_path),
            "pre_build_binaries": runner.pre_build_binaries,
            "candidate_provenance_manifest": candidate_written,
            "approved": False
        }
        print(json.dumps(out, indent=2))
        sys.exit(0)

    mock_cmd = None
    if args.mock_build_cmd:
        try:
            mock_cmd = json.loads(args.mock_build_cmd)
        except Exception:
            mock_cmd = args.mock_build_cmd.split()

    if args.authorize_live_execution:
        runner = VerificationBuildRunner(
            repo_root=repo_root,
            release_dir=release_dir,
            evidence_dir=evidence_dir,
            backup_dir=backup_dir,
            mock_build_cmd=mock_cmd,
            authorize_live_execution=True,
            module=args.module
        )
        try:
            result = runner.run_lifecycle()
            print(json.dumps(result, indent=2))
            sys.exit(0)
        except Exception as e:
            print(f"Verification build execution failed: {e}", file=sys.stderr)
            sys.exit(runner.build_exit_code if runner.build_exit_code not in (None, 0) else 1)

    # Default invocation remains strictly non-executing
    print("=" * 75)
    print("THREADSTOCK 5.0 -- VERIFICATION BUILD EXECUTION RUNNER")
    print("=" * 75)
    print("NOTICE: Default invocation is non-executing.")
    print("Run with --dry-run to inspect the plan parameters.")
    print("Use --authorize-live-execution to authorize build execution.")
    print("=" * 75)
    sys.exit(1)


if __name__ == "__main__":
    main()
