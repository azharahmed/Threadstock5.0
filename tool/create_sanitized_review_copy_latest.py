#!/usr/bin/env python3
"""
ThreadStock 5.0 -- Dynamic Sanitized Verification Build Evidence Packager
Module: Parameterized (defaults to 09_insights_and_ai_analytics)

Repairs implemented:
1. Strict build-result reporting:
   - Reads actual status, execution classification, and recorded process exit code.
   - Cross-checks build_exit_code.txt against BUILD_RECORD.json when available.
   - Rejects inconsistent or contradictory evidence fail-closed.
   - Never defaults missing evidence to exit code 0 or relabels a failed build
     as a successful pending-review build; produces explicitly truthful failure evidence.
2. Provenance consistency:
   - Ensures every path/hash pair in candidate provenance refers to the same actual artifact.
   - Retains private bindings unchanged in private_source_snapshot_binding with exact
     private paths and matching private file hashes.
   - Provides consistent sanitized_review_bindings where all relative paths
     (build_evidence/...) match their actual sanitized artifact hashes on disk.
   - Derives backup and Release manifest entry counts dynamically from actual file contents
     rather than hardcoding 68.
   - Enforces approved: false and status: unapproved_build_required on all candidates.
3. Untracked build-input capture and private preservation:
   - Dynamically discovers and includes EVERY captured build input from
     untracked_build_inputs.manifest and untracked_inputs/.
   - Preserves private originals in build_evidence/ and build_preservation/ completely
     untouched, verifying their SHA-256 hashes before and after sanitization.
   - Redacts sensitive values (SUPABASE_SERVICE_ROLE_KEY, sensitive config keys,
     sb_secret_*, JWT tokens, private keys, PostgreSQL password URIs) without
     ever printing credentials to stdout, stderr, or logs.
   - Computes truthful SHA-256 checksums for all sanitized artifacts
     (updating the sanitized copy's untracked_build_inputs.manifest, BUILD_RECORD.json,
     SANITIZED_ARTIFACTS_RECORD.json, VERIFICATION_BUILD_SUMMARY.md, SHA256SUMS.txt,
     and SHA256SUMS_SANITIZED.txt).
"""

import os
import re
import sys
import json
import shutil
import hashlib
import argparse
from pathlib import Path
from typing import Dict, List, Optional, Tuple, Any

DEFAULT_REPO_ROOT = Path(r"d:\Threadstock5.0")
DEFAULT_MODULE = "09_insights_and_ai_analytics"

SENSITIVE_JSON_KEY_MARKERS = (
    "SERVICE_ROLE_KEY",
    "SECRET_KEY",
    "PRIVATE_KEY",
    "ACCESS_TOKEN",
    "REFRESH_TOKEN",
    "PASSWORD",
    "API_SECRET",
)

REGEX_SECRET_PATTERNS: List[Tuple[re.Pattern, str]] = [
    (re.compile(r"sb_secret_[A-Za-z0-9_\-]{8,}"), "[REDACTED_SUPABASE_SECRET_KEY_FOR_REVIEW]"),
    (re.compile(r"eyJ[A-Za-z0-9_\-]{10,}\.eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}"), "[REDACTED_JWT_TOKEN_FOR_REVIEW]"),
    (re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"), "[REDACTED_PRIVATE_KEY_BLOCK_FOR_REVIEW]"),
    (re.compile(r"(postgres(?:ql)?://[^:\s/]+:)(?!\[REDACTED_)([^@\s]+)(@)"), r"\1[REDACTED_DB_PASSWORD_FOR_REVIEW]\3"),
]


def sha256_file(file_path: Path) -> str:
    h = hashlib.sha256()
    with open(file_path, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest().lower()


def _snapshot_directory_hashes(root_dir: Path) -> Dict[str, str]:
    hashes: Dict[str, str] = {}
    for p in sorted(root_dir.rglob("*")):
        if p.is_file():
            rel = p.relative_to(root_dir).as_posix()
            hashes[rel] = sha256_file(p)
    return hashes


def _parse_manifest_file(manifest_path: Path) -> Dict[str, str]:
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Required manifest file not found: {manifest_path}")
    entries: Dict[str, str] = {}
    for raw_line in manifest_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line:
            continue
        parts = line.split(maxsplit=1)
        if len(parts) != 2:
            raise ValueError(f"Malformed manifest line in '{manifest_path}': '{line}'")
        h, rel = parts[0].strip().lower(), parts[1].strip().replace("\\", "/")
        if rel in entries:
            raise ValueError(f"Duplicate entry '{rel}' in manifest '{manifest_path}'")
        entries[rel] = h
    return entries


def _count_manifest_entries(manifest_path: Path) -> Optional[int]:
    if not manifest_path.is_file():
        return None
    return len([line for line in manifest_path.read_text(encoding="utf-8").splitlines() if line.strip()])


def _validate_non_overlapping_paths(evidence_dir: Path, backup_dir: Path, output_dir: Path) -> None:
    ev = evidence_dir.resolve()
    bp = backup_dir.resolve()
    out = output_dir.resolve()

    for label, src in (("evidence_dir", ev), ("backup_dir", bp)):
        if out == src:
            raise ValueError(f"Sanitized output_dir '{out}' must not equal private {label} '{src}'.")
        try:
            out.relative_to(src)
            raise ValueError(f"Sanitized output_dir '{out}' must not be inside private {label} '{src}'.")
        except ValueError as e:
            if "must not" in str(e):
                raise
        try:
            src.relative_to(out)
            raise ValueError(f"Private {label} '{src}' must not be inside sanitized output_dir '{out}'.")
        except ValueError as e:
            if "must not" in str(e):
                raise


def _extract_and_redact_json_secrets(json_file: Path) -> Tuple[List[str], int]:
    raw_secrets: List[str] = []
    redacted_count = 0

    try:
        data = json.loads(json_file.read_text(encoding="utf-8"))
    except Exception:
        return raw_secrets, 0

    def walk_obj(obj: Any) -> Any:
        nonlocal redacted_count
        if isinstance(obj, dict):
            new_dict = {}
            for k, v in obj.items():
                k_upper = str(k).upper()
                if isinstance(v, str) and v and not v.startswith("[REDACTED_"):
                    if k_upper == "SUPABASE_SERVICE_ROLE_KEY":
                        raw_secrets.append(v)
                        new_dict[k] = "[REDACTED_SUPABASE_SERVICE_ROLE_KEY_FOR_REVIEW]"
                        redacted_count += 1
                        continue
                    if any(marker in k_upper for marker in SENSITIVE_JSON_KEY_MARKERS):
                        raw_secrets.append(v)
                        new_dict[k] = f"[REDACTED_{k_upper}_FOR_REVIEW]"
                        redacted_count += 1
                        continue
                new_dict[k] = walk_obj(v)
            return new_dict
        elif isinstance(obj, list):
            return [walk_obj(item) for item in obj]
        return obj

    sanitized_data = walk_obj(data)
    if redacted_count > 0:
        json_file.write_text(json.dumps(sanitized_data, indent=2) + "\n", encoding="utf-8")

    return raw_secrets, redacted_count


def _scrub_text_file(file_path: Path, exact_secrets: List[str]) -> bool:
    try:
        raw_bytes = file_path.read_bytes()
        text = raw_bytes.decode("utf-8")
    except UnicodeDecodeError:
        return False

    original_text = text
    for secret_val in exact_secrets:
        if secret_val and secret_val in text:
            text = text.replace(secret_val, "[REDACTED_SUPABASE_SERVICE_ROLE_KEY_FOR_REVIEW]")

    for pattern, replacement in REGEX_SECRET_PATTERNS:
        text = pattern.sub(replacement, text)

    if text != original_text:
        file_path.write_text(text, encoding="utf-8")
        return True
    return False


def _verify_no_residual_secrets(root_dir: Path, exact_secrets: List[str]) -> None:
    for p in sorted(root_dir.rglob("*")):
        if not p.is_file():
            continue
        try:
            text = p.read_bytes().decode("utf-8")
        except UnicodeDecodeError:
            continue
        rel = p.relative_to(root_dir).as_posix()
        for s in exact_secrets:
            if s and s in text:
                raise RuntimeError(f"Sanitization verification failed: residual secret value found in '{rel}'.")
        for pattern, _ in REGEX_SECRET_PATTERNS:
            if pattern.search(text):
                raise RuntimeError(f"Sanitization verification failed: residual secret pattern matched in '{rel}'.")


def create_sanitized_review_copy(
    evidence_dir: Path,
    backup_dir: Path,
    output_dir: Path,
    repo_root: Optional[Path] = None,
    build_id: Optional[str] = None,
    module: str = DEFAULT_MODULE,
    overwrite_output: bool = False
) -> Dict[str, Any]:
    """
    Creates a sanitized review copy of build evidence and backup manifest:
    1. Cross-checks build_exit_code.txt against BUILD_RECORD.json, rejecting inconsistent evidence.
    2. Never defaults missing exit code to 0; truthfully reports failed builds.
    3. Rebinds sanitized candidate provenance consistently while retaining private bindings.
    4. Derives backup and Release manifest entry counts from actual file contents.
    5. Redacts credentials without printing secrets and computes truthful sanitized hashes.
    """
    evidence_dir = Path(evidence_dir).resolve()
    backup_dir = Path(backup_dir).resolve()
    output_dir = Path(output_dir).resolve()
    repo_root = (Path(repo_root) if repo_root else DEFAULT_REPO_ROOT).resolve()

    if not evidence_dir.is_dir():
        raise FileNotFoundError(f"Source evidence directory not found: {evidence_dir}")
    if not backup_dir.is_dir():
        raise FileNotFoundError(f"Source backup preservation directory not found: {backup_dir}")

    _validate_non_overlapping_paths(evidence_dir, backup_dir, output_dir)

    if output_dir.exists():
        if overwrite_output:
            shutil.rmtree(output_dir)
        elif any(output_dir.iterdir()):
            raise FileExistsError(
                f"Sanitized output directory '{output_dir}' already exists and is non-empty. "
                "Pass overwrite_output=True or --overwrite to replace it."
            )

    # 1. Snapshot private original hashes BEFORE any copy/sanitization
    private_evidence_hashes_before = _snapshot_directory_hashes(evidence_dir)
    backup_manifest_src = backup_dir / "RELEASE_BACKUP_MANIFEST.txt"
    if not backup_manifest_src.is_file():
        raise FileNotFoundError(f"Backup manifest missing from backup_dir: {backup_manifest_src}")
    private_backup_manifest_hash_before = sha256_file(backup_manifest_src)
    actual_backup_entry_count = _count_manifest_entries(backup_manifest_src)

    # Verification Build Prep v3 Check 2: Require valid build record metadata upfront.
    # Refuse to infer compilation status from a lone build_exit_code.txt file or absent record.
    build_record_src_file = evidence_dir / "BUILD_RECORD.json"
    if not build_record_src_file.is_file():
        raise RuntimeError(
            f"Missing required build record: {build_record_src_file} does not exist. "
            "Valid build-result metadata in BUILD_RECORD.json is required before sanitization. "
            "Refusing to infer successful real compilation from a lone exit-code file or absent record."
        )

    # 2. Verify all captured untracked build inputs in evidence_dir
    untracked_manifest_src = evidence_dir / "untracked_build_inputs.manifest"
    untracked_inputs_src_dir = evidence_dir / "untracked_inputs"
    private_untracked_manifest_entries = _parse_manifest_file(untracked_manifest_src)

    if not untracked_inputs_src_dir.is_dir():
        raise FileNotFoundError(f"untracked_inputs directory missing in evidence_dir: {untracked_inputs_src_dir}")

    actual_untracked_files_on_disk = _snapshot_directory_hashes(untracked_inputs_src_dir)
    for rel_path, expected_priv_hash in private_untracked_manifest_entries.items():
        if rel_path not in actual_untracked_files_on_disk:
            raise FileNotFoundError(
                f"Untracked build input '{rel_path}' listed in untracked_build_inputs.manifest is missing from untracked_inputs/."
            )
        if actual_untracked_files_on_disk[rel_path] != expected_priv_hash:
            raise RuntimeError(
                f"Private untracked build input hash mismatch for '{rel_path}': "
                f"manifest={expected_priv_hash}, file={actual_untracked_files_on_disk[rel_path]}"
            )

    for rel_disk in actual_untracked_files_on_disk:
        if rel_disk not in private_untracked_manifest_entries:
            raise RuntimeError(
                f"Unmanifested file '{rel_disk}' found in untracked_inputs/ not listed in untracked_build_inputs.manifest."
            )

    # 3. Read and cross-check build result evidence (exit code, status, classification)
    file_exit_code: Optional[int] = None
    exit_code_src_file = evidence_dir / "build_exit_code.txt"
    if exit_code_src_file.is_file():
        raw_code = exit_code_src_file.read_text(encoding="utf-8").strip()
        try:
            file_exit_code = int(raw_code)
        except ValueError:
            raise ValueError(f"Malformed build_exit_code.txt: '{raw_code}' is not an integer.")

    # build_record_src_file already validated exists above

    build_record_raw_data: Optional[Dict[str, Any]] = None
    record_exit_code: Optional[int] = None
    record_status: Optional[str] = None
    record_classification: Optional[str] = None

    try:
        build_record_raw_data = json.loads(build_record_src_file.read_text(encoding="utf-8"))
    except Exception as ex:
        raise ValueError(f"Malformed BUILD_RECORD.json: {ex}")

    if not isinstance(build_record_raw_data, dict):
        raise ValueError("BUILD_RECORD.json must contain a JSON object.")

    if "process_exit_code" in build_record_raw_data and build_record_raw_data["process_exit_code"] is not None:
        record_exit_code = int(build_record_raw_data["process_exit_code"])
    elif "evidence" in build_record_raw_data and isinstance(build_record_raw_data["evidence"], dict):
        ev_sub = build_record_raw_data["evidence"]
        if "build_exit_code" in ev_sub and ev_sub["build_exit_code"] is not None:
            record_exit_code = int(ev_sub["build_exit_code"])

    record_status = build_record_raw_data.get("status")
    record_classification = build_record_raw_data.get("execution_classification")

    # Reject inconsistent or contradictory exit code evidence
    if file_exit_code is not None and record_exit_code is not None and file_exit_code != record_exit_code:
        raise RuntimeError(
            f"Contradictory build exit code evidence: build_exit_code.txt has {file_exit_code}, "
            f"but BUILD_RECORD.json has {record_exit_code}."
        )

    # Determine compiler process exit code
    actual_exit_code = record_exit_code if record_exit_code is not None else file_exit_code
    if actual_exit_code is None:
        raise RuntimeError(
            "Missing process exit code evidence: neither BUILD_RECORD.json nor build_exit_code.txt "
            "provided a compiler process exit code. Cannot default to 0."
        )

    # Require valid build status in BUILD_RECORD.json
    actual_status = record_status
    if not actual_status:
        raise RuntimeError("Missing build status in BUILD_RECORD.json.")

    # Reject contradictory compiler exit code and status:
    # A non-zero compiler exit code cannot be labeled as a successful pending-review build.
    if actual_exit_code != 0 and actual_status == "unreviewed_build_pending_review":
        raise RuntimeError(
            f"Inconsistent build result evidence: non-zero exit code ({actual_exit_code}) cannot "
            f"be labeled as status '{actual_status}'."
        )

    # Note: actual_exit_code == 0 paired with actual_status == "failed_build_attempt" IS VALID:
    # it represents a compiler execution that returned exit code 0 followed by post-compilation
    # verification failure (e.g. source-drift detection, stream capture, or binary verification).
    is_failed_build = (actual_status == "failed_build_attempt" or actual_exit_code != 0)

    actual_classification = record_classification
    if not actual_classification:
        is_mock = build_record_raw_data.get("execution_type") == "mock_execution" if build_record_raw_data else False
        actual_classification = (
            "Mock execution test harness; not a real verified Flutter build."
            if is_mock else "Real Flutter release compilation from local source."
        )

    # Derive build_id dynamically from directory name or BUILD_RECORD.json if not supplied
    if not build_id:
        ev_name = evidence_dir.name
        if ev_name.startswith("build_stage6_tier_b_"):
            build_id = ev_name[len("build_stage6_tier_b_"):]
        else:
            build_id = ev_name

    # 4. Copy evidence and backup manifest to output_dir
    dest_ev = output_dir / "build_evidence"
    dest_bp = output_dir / "build_preservation"
    output_dir.mkdir(parents=True, exist_ok=True)
    shutil.copytree(evidence_dir, dest_ev)
    dest_bp.mkdir(parents=True, exist_ok=True)
    shutil.copy2(backup_manifest_src, dest_bp / "RELEASE_BACKUP_MANIFEST.txt")

    # 5. Extract secrets from JSON files in dest_ev and redact them in-place
    discovered_raw_secrets: List[str] = []
    redacted_files_rel: List[str] = []

    for json_candidate in sorted(dest_ev.rglob("*.json")):
        if json_candidate.name in ("BUILD_RECORD.json", "CANDIDATE_PROVENANCE_MANIFEST.json"):
            continue
        secrets_found, count = _extract_and_redact_json_secrets(json_candidate)
        if count > 0:
            discovered_raw_secrets.extend(secrets_found)
            redacted_files_rel.append(json_candidate.relative_to(output_dir).as_posix())

    # 6. Scrub exact secrets and regex patterns across all text files in dest_ev
    for f_candidate in sorted(dest_ev.rglob("*")):
        if f_candidate.is_file():
            modified = _scrub_text_file(f_candidate, discovered_raw_secrets)
            rel_out = f_candidate.relative_to(output_dir).as_posix()
            if modified and rel_out not in redacted_files_rel:
                redacted_files_rel.append(rel_out)

    # 7. Verify zero residual secrets exist anywhere in output_dir
    _verify_no_residual_secrets(output_dir, discovered_raw_secrets)

    # 8. Update sanitized untracked_build_inputs.manifest with truthful sanitized hashes
    dest_untracked_dir = dest_ev / "untracked_inputs"
    dest_untracked_manifest = dest_ev / "untracked_build_inputs.manifest"
    sanitized_untracked_hashes: Dict[str, str] = {}
    untracked_comparison_records: List[Dict[str, Any]] = []

    manifest_lines: List[str] = []
    for rel_path in sorted(private_untracked_manifest_entries.keys()):
        priv_hash = private_untracked_manifest_entries[rel_path]
        san_file = dest_untracked_dir / rel_path
        san_hash = sha256_file(san_file)
        sanitized_untracked_hashes[rel_path] = san_hash
        manifest_lines.append(f"{san_hash}  {rel_path}")
        untracked_comparison_records.append({
            "path": rel_path,
            "private_original_sha256": priv_hash,
            "sanitized_sha256": san_hash,
            "redacted": (priv_hash != san_hash)
        })

    dest_untracked_manifest.write_text("\n".join(manifest_lines) + "\n", encoding="utf-8")

    # 9. Update sanitized BUILD_RECORD.json so evidence hashes match the sanitized files truthfully
    dest_build_record_path = dest_ev / "BUILD_RECORD.json"
    build_record_data: Dict[str, Any] = {}
    if dest_build_record_path.is_file():
        build_record_data = json.loads(dest_build_record_path.read_text(encoding="utf-8"))
        if "module" in build_record_data and not module:
            module = build_record_data["module"]
        elif module:
            build_record_data["module"] = module

        build_record_data["status"] = actual_status
        build_record_data["process_exit_code"] = actual_exit_code
        build_record_data["approved"] = False
        build_record_data["sanitized_review_copy"] = True

        if "evidence" in build_record_data and isinstance(build_record_data["evidence"], dict):
            ev_block = build_record_data["evidence"]
            ev_block["build_exit_code"] = actual_exit_code

            priv_untracked_manifest_sha = ev_block.get("untracked_manifest", {}).get("sha256")
            priv_untracked_patch_sha = ev_block.get("untracked_patch", {}).get("sha256")

            san_manifest_sha = sha256_file(dest_untracked_manifest)
            san_patch_path = dest_ev / "untracked_build_inputs.patch"
            san_patch_sha = sha256_file(san_patch_path) if san_patch_path.is_file() else None

            ev_block["private_original_evidence_hashes"] = {
                "untracked_manifest_private_sha256": priv_untracked_manifest_sha,
                "untracked_patch_private_sha256": priv_untracked_patch_sha
            }
            if "untracked_manifest" in ev_block and isinstance(ev_block["untracked_manifest"], dict):
                ev_block["untracked_manifest"]["sha256"] = san_manifest_sha
                ev_block["untracked_manifest"]["sanitized"] = (san_manifest_sha != priv_untracked_manifest_sha)
            if "untracked_patch" in ev_block and isinstance(ev_block["untracked_patch"], dict) and san_patch_sha:
                ev_block["untracked_patch"]["sha256"] = san_patch_sha
                ev_block["untracked_patch"]["sanitized"] = (san_patch_sha != priv_untracked_patch_sha)

        dest_build_record_path.write_text(json.dumps(build_record_data, indent=2) + "\n", encoding="utf-8")

    # 10. Rebind CANDIDATE_PROVENANCE_MANIFEST.json with path/hash consistency and derived entry counts
    dest_candidate_prov = dest_ev / "CANDIDATE_PROVENANCE_MANIFEST.json"
    rel_manifest_dest = dest_ev / "RELEASE_MANIFEST.txt"
    actual_release_entry_count = _count_manifest_entries(rel_manifest_dest)

    if dest_candidate_prov.is_file():
        cand_data = json.loads(dest_candidate_prov.read_text(encoding="utf-8"))
        cand_data["approved"] = False
        cand_data["status"] = "unapproved_build_required"

        # Dynamically derive manifest entry counts from actual file contents
        if "historical_release_preservation" in cand_data and isinstance(cand_data["historical_release_preservation"], dict):
            cand_data["historical_release_preservation"]["manifest_entry_count"] = actual_backup_entry_count
        if "preserved_release_backup" in cand_data and isinstance(cand_data["preserved_release_backup"], dict):
            cand_data["preserved_release_backup"]["expected_file_count"] = actual_backup_entry_count
            cand_data["preserved_release_backup"]["manifest_entry_count"] = actual_backup_entry_count

        if "current_source_build_record" in cand_data and isinstance(cand_data["current_source_build_record"], dict):
            csbr = cand_data["current_source_build_record"]
            csbr["approved"] = False
            csbr["status"] = "unapproved_build_required"
            if "release_bundle_manifest" in csbr and isinstance(csbr["release_bundle_manifest"], dict):
                csbr["release_bundle_manifest"]["entry_count"] = actual_release_entry_count

        if "current_release_manifest" in cand_data and isinstance(cand_data["current_release_manifest"], dict):
            cand_data["current_release_manifest"]["expected_file_count"] = actual_release_entry_count
            cand_data["current_release_manifest"]["entry_count"] = actual_release_entry_count

        # Retain private bindings unchanged in private_source_snapshot_binding
        # and provide consistent sanitized_review_bindings where every path matches its actual artifact hash
        dest_patch = dest_ev / "untracked_build_inputs.patch"
        dest_tracked_patch = dest_ev / "source_tracked_working_tree.patch"
        dest_checksums = dest_ev / "source_checksums.txt"

        sanitized_bindings = {
            "source_tracked_patch": {
                "path": "build_evidence/source_tracked_working_tree.patch",
                "sha256": sha256_file(dest_tracked_patch) if dest_tracked_patch.is_file() else None
            },
            "untracked_manifest": {
                "path": "build_evidence/untracked_build_inputs.manifest",
                "sha256": sha256_file(dest_untracked_manifest)
            },
            "untracked_patch": {
                "path": "build_evidence/untracked_build_inputs.patch",
                "sha256": sha256_file(dest_patch) if dest_patch.is_file() else None
            },
            "source_checksums": {
                "path": "build_evidence/source_checksums.txt",
                "sha256": sha256_file(dest_checksums) if dest_checksums.is_file() else None
            },
            "backup_manifest": {
                "path": "build_preservation/RELEASE_BACKUP_MANIFEST.txt",
                "sha256": sha256_file(dest_bp / "RELEASE_BACKUP_MANIFEST.txt"),
                "entry_count": actual_backup_entry_count
            },
            "release_manifest": {
                "path": "build_evidence/RELEASE_MANIFEST.txt",
                "sha256": sha256_file(rel_manifest_dest) if rel_manifest_dest.is_file() else None,
                "entry_count": actual_release_entry_count
            }
        }

        # If source_snapshot_binding is present in candidate data, preserve private bindings
        # and rebind sanitized paths and hashes consistently so no path/hash contradiction exists
        if "source_snapshot_binding" in cand_data and isinstance(cand_data["source_snapshot_binding"], dict):
            cand_data["private_source_snapshot_binding"] = dict(cand_data["source_snapshot_binding"])
            ssb = cand_data["source_snapshot_binding"]
            ssb["evidence_directory"] = "build_evidence"
            if "untracked_build_inputs_manifest" in ssb and isinstance(ssb["untracked_build_inputs_manifest"], dict):
                ssb["untracked_build_inputs_manifest"]["path"] = "build_evidence/untracked_build_inputs.manifest"
                ssb["untracked_build_inputs_manifest"]["sha256"] = sha256_file(dest_untracked_manifest)
            if "untracked_build_inputs_patch" in ssb and isinstance(ssb["untracked_build_inputs_patch"], dict) and dest_patch.is_file():
                ssb["untracked_build_inputs_patch"]["path"] = "build_evidence/untracked_build_inputs.patch"
                ssb["untracked_build_inputs_patch"]["sha256"] = sha256_file(dest_patch)
            if "source_tracked_working_tree_patch" in ssb and isinstance(ssb["source_tracked_working_tree_patch"], dict) and dest_tracked_patch.is_file():
                ssb["source_tracked_working_tree_patch"]["path"] = "build_evidence/source_tracked_working_tree.patch"
                ssb["source_tracked_working_tree_patch"]["sha256"] = sha256_file(dest_tracked_patch)
            if "source_checksums" in ssb and isinstance(ssb["source_checksums"], dict) and dest_checksums.is_file():
                ssb["source_checksums"]["path"] = "build_evidence/source_checksums.txt"
                ssb["source_checksums"]["sha256"] = sha256_file(dest_checksums)

        if "current_source_build_record" in cand_data and isinstance(cand_data["current_source_build_record"], dict):
            csbr = cand_data["current_source_build_record"]
            if "source_snapshot" in csbr and isinstance(csbr["source_snapshot"], dict):
                csbr["private_source_snapshot_binding"] = dict(csbr["source_snapshot"])
                ss = csbr["source_snapshot"]
                ss["untracked_manifest_path"] = "build_evidence/untracked_build_inputs.manifest"
                ss["untracked_manifest_sha256"] = sha256_file(dest_untracked_manifest)
                if dest_patch.is_file():
                    ss["untracked_patch_path"] = "build_evidence/untracked_build_inputs.patch"
                    ss["untracked_patch_sha256"] = sha256_file(dest_patch)

        cand_data["sanitized_review_bindings"] = sanitized_bindings
        dest_candidate_prov.write_text(json.dumps(cand_data, indent=2) + "\n", encoding="utf-8")

    # 11. Dynamically generate VERIFICATION_BUILD_SUMMARY.md with truthful build results
    git_commit = build_record_data.get("git_commit", "UNKNOWN")
    build_ts = build_record_data.get("build_timestamp_utc", "UNKNOWN")
    stdout_sha = sha256_file(dest_ev / "build_stdout.log") if (dest_ev / "build_stdout.log").is_file() else "N/A"
    stderr_sha = sha256_file(dest_ev / "build_stderr.log") if (dest_ev / "build_stderr.log").is_file() else "N/A"
    tracked_patch_sha = sha256_file(dest_ev / "source_tracked_working_tree.patch") if (dest_ev / "source_tracked_working_tree.patch").is_file() else "N/A"
    san_untracked_manifest_sha = sha256_file(dest_untracked_manifest)
    san_untracked_patch_sha = sha256_file(dest_ev / "untracked_build_inputs.patch") if (dest_ev / "untracked_build_inputs.patch").is_file() else "N/A"
    source_checksums_sha = sha256_file(dest_ev / "source_checksums.txt") if (dest_ev / "source_checksums.txt").is_file() else "N/A"
    rel_manifest_sha = sha256_file(rel_manifest_dest) if rel_manifest_dest.is_file() else "N/A"
    bp_manifest_sha = sha256_file(dest_bp / "RELEASE_BACKUP_MANIFEST.txt")

    untracked_md_lines = []
    for item in untracked_comparison_records:
        red_tag = f" *(sanitized; private original SHA-256: `{item['private_original_sha256']}`)*" if item["redacted"] else ""
        untracked_md_lines.append(f"  - `{item['path']}` (`{item['sanitized_sha256']}`){red_tag}")

    summary_title = (
        "ThreadStock 5.0 — Stage 6 Windows Native Verification Build Evidence Summary (Failed Build Attempt)"
        if is_failed_build
        else "ThreadStock 5.0 — Stage 6 Windows Native Verification Build Evidence Summary (Sanitized Review Copy)"
    )

    failure_diagnostic_section = ""
    if is_failed_build:
        comp_exit_detail = (
            f"`0` (Compilation process exited with code 0; subsequent verification failed)"
            if actual_exit_code == 0
            else f"`{actual_exit_code}` (Non-zero compiler exit code; compilation process failed)"
        )
        failure_diagnostic_section = f"""
---

## Failure Diagnosis & Preserved Failure Evidence

- **Failure Classification:** Failed build attempt recorded truthfully; NOT relabeled as successful.
- **Failure Stage:** `{build_record_data.get('failure_stage', 'build_execution')}`
- **Failure Error:** `{build_record_data.get('failure_error', 'Build verification failed.')}`
- **Compiler Process Exit Code:** {comp_exit_detail}
- **Stream Drain Error:** `{build_record_data.get('stream_drain_error', 'None')}`
- **File Write Error:** `{build_record_data.get('file_write_error', 'None')}`
"""

    summary_md = f"""# {summary_title}

> [!IMPORTANT]
> **Module:** `{module}`
> **Status:** `{actual_status}`
> **Approved Flag:** `false` (enforced)
> **Build Identifier:** `build_stage6_tier_b_{build_id}`
> **Execution Classification:** `{actual_classification}`
> **Process Exit Code:** `{actual_exit_code}`
> **Private Originals Preserved Untouched:** `true`{failure_diagnostic_section}

---

## 1. Build Invocation & Environment

- **Build Identifier:** `build_stage6_tier_b_{build_id}`
- **Module:** `{module}`
- **Status:** `{actual_status}`
- **Timestamp (UTC):** `{build_ts}`
- **Git Commit SHA:** `{git_commit}`
- **Execution Classification:** `{actual_classification}`
- **Process Exit Code:** `{actual_exit_code}` (recorded in `build_exit_code.txt`)
- **Stdout Log:** `build_evidence/build_stdout.log` (SHA-256: `{stdout_sha}`)
- **Stderr Log:** `build_evidence/build_stderr.log` (SHA-256: `{stderr_sha}`)

---

## 2. Pre-Build Release Bundle Preservation & Verification

- **Preservation Directory:** `{backup_dir.as_posix()}`
- **Preservation Manifest:** `build_preservation/RELEASE_BACKUP_MANIFEST.txt` (SHA-256: `{bp_manifest_sha}`)
- **Verified Entry Count:** {actual_backup_entry_count} files

---

## 3. Pre-Build Source Snapshot & Truthful Sanitized Checksums

- **Tracked Working Tree Patch:** `build_evidence/source_tracked_working_tree.patch` (SHA-256: `{tracked_patch_sha}`)
- **Sanitized Untracked Build Inputs Manifest:** `build_evidence/untracked_build_inputs.manifest` (Truthful Sanitized SHA-256: `{san_untracked_manifest_sha}`; Private Original SHA-256: `{private_evidence_hashes_before.get('untracked_build_inputs.manifest', 'N/A')}`)
- **Sanitized Untracked Build Inputs Patch:** `build_evidence/untracked_build_inputs.patch` (Truthful Sanitized SHA-256: `{san_untracked_patch_sha}`; Private Original SHA-256: `{private_evidence_hashes_before.get('untracked_build_inputs.patch', 'N/A')}`)
- **Captured Untracked Build-Input Files ({len(untracked_comparison_records)} files):**
{chr(10).join(untracked_md_lines)}
- **Key Source Checksums:** `build_evidence/source_checksums.txt` (SHA-256: `{source_checksums_sha}`)
- **Release Manifest:** `build_evidence/RELEASE_MANIFEST.txt` (SHA-256: `{rel_manifest_sha}`, {actual_release_entry_count if actual_release_entry_count is not None else 'N/A'} entries)
"""
    (output_dir / "VERIFICATION_BUILD_SUMMARY.md").write_text(summary_md, encoding="utf-8")

    # 12. Verify private originals in evidence_dir and backup_dir remain 100% untouched
    private_evidence_hashes_after = _snapshot_directory_hashes(evidence_dir)
    if private_evidence_hashes_after != private_evidence_hashes_before:
        raise RuntimeError("Private evidence directory was modified during sanitization! Invariant violated.")
    if sha256_file(backup_manifest_src) != private_backup_manifest_hash_before:
        raise RuntimeError("Private backup manifest was modified during sanitization! Invariant violated.")

    # 13. Write SANITIZED_ARTIFACTS_RECORD.json and truthful SHA256SUMS.txt / SHA256SUMS_SANITIZED.txt
    sanitized_record_path = output_dir / "SANITIZED_ARTIFACTS_RECORD.json"
    sanitized_record = {
        "schema_version": "1.1",
        "module": module,
        "build_id": build_id,
        "status": actual_status,
        "process_exit_code": actual_exit_code,
        "is_failed_build": is_failed_build,
        "approved": False,
        "private_originals_preserved": True,
        "source_evidence_dir": str(evidence_dir),
        "source_backup_dir": str(backup_dir),
        "sanitized_output_dir": str(output_dir),
        "backup_manifest_entry_count": actual_backup_entry_count,
        "release_manifest_entry_count": actual_release_entry_count,
        "redacted_files": redacted_files_rel,
        "captured_untracked_inputs_count": len(untracked_comparison_records),
        "captured_untracked_inputs": untracked_comparison_records
    }
    sanitized_record_path.write_text(json.dumps(sanitized_record, indent=2) + "\n", encoding="utf-8")

    lines: List[str] = []
    sanitized_file_hashes: Dict[str, str] = {}
    for root, dirs, files in os.walk(output_dir):
        dirs.sort()
        for f in sorted(files):
            if f in ("SHA256SUMS.txt", "SHA256SUMS_SANITIZED.txt"):
                continue
            fp = Path(root) / f
            rel = fp.relative_to(output_dir).as_posix()
            h = sha256_file(fp)
            sanitized_file_hashes[rel] = h
            lines.append(f"{h}  {rel}")

    lines.sort(key=lambda x: x.split("  ")[1])
    manifest_content = "\n".join(lines) + "\n"

    (output_dir / "SHA256SUMS.txt").write_text(manifest_content, encoding="utf-8")
    (output_dir / "SHA256SUMS_SANITIZED.txt").write_text(manifest_content, encoding="utf-8")

    return {
        "success": True,
        "module": module,
        "build_id": build_id,
        "status": actual_status,
        "process_exit_code": actual_exit_code,
        "is_failed_build": is_failed_build,
        "output_dir": str(output_dir),
        "private_originals_preserved": True,
        "captured_untracked_inputs_count": len(untracked_comparison_records),
        "backup_manifest_entry_count": actual_backup_entry_count,
        "release_manifest_entry_count": actual_release_entry_count,
        "redacted_files": redacted_files_rel,
        "total_files_indexed": len(lines),
        "sanitized_file_hashes": sanitized_file_hashes
    }


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Create a sanitized review copy of Stage 6 verification build evidence without printing secrets."
    )
    parser.add_argument("--evidence-dir", type=str, required=True, help="Path to private build_evidence directory")
    parser.add_argument("--backup-dir", type=str, required=True, help="Path to private build_preservation directory")
    parser.add_argument("--output-dir", type=str, required=True, help="Target path for sanitized review package")
    parser.add_argument("--build-id", type=str, default=None, help="Optional build identifier override")
    parser.add_argument("--module", type=str, default=DEFAULT_MODULE, help="Module identifier (default: 09_insights_and_ai_analytics)")
    parser.add_argument("--repo-root", type=str, default=None, help="Repository root path")
    parser.add_argument("--overwrite", action="store_true", help="Allow replacing an existing sanitized output directory")

    args = parser.parse_args()

    res = create_sanitized_review_copy(
        evidence_dir=Path(args.evidence_dir),
        backup_dir=Path(args.backup_dir),
        output_dir=Path(args.output_dir),
        repo_root=Path(args.repo_root) if args.repo_root else None,
        build_id=args.build_id,
        module=args.module,
        overwrite_output=args.overwrite
    )
    print(f"Created sanitized review package at: {res['output_dir']}")
    print(f"Module: {res['module']}")
    print(f"Status: {res['status']}")
    print(f"Process Exit Code: {res['process_exit_code']}")
    print(f"Captured untracked build inputs included: {res['captured_untracked_inputs_count']}")
    print(f"Backup manifest entry count: {res['backup_manifest_entry_count']}")
    print(f"Release manifest entry count: {res['release_manifest_entry_count']}")
    print(f"Private originals preserved untouched: {res['private_originals_preserved']}")
    print(f"Total sanitized files indexed: {res['total_files_indexed']}")


if __name__ == "__main__":
    main()
