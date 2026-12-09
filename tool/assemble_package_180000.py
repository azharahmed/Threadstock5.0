#!/usr/bin/env python3
"""
ThreadStock 5.0 - Final Package Assembler & Self-Verification Script (20261019_180000)
"""

import os
import shutil
import hashlib
import zipfile

BASE_DIR = r"d:\Threadstock5.0"
PACKAGE_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "20261019_180000")
ZIP_NAME = "stage6_tier_b_readiness_repaired.zip"
ZIP_PATH = os.path.join(PACKAGE_DIR, ZIP_NAME)
SIDECAR_PATH = os.path.join(PACKAGE_DIR, f"{ZIP_NAME}.sha256")

# 18 payload files to include
PAYLOAD_FILES = [
    "AUTHENTICATION_HANDOFF_AND_SESSION_ANALYSIS.md",
    "BEFORE_AFTER_INVARIANT_COMPARISONS.md",
    "BUILD_EVIDENCE.md",
    "FOCUSED_VERIFICATION_MODE_DIFFS.patch",
    "QA_STATUS_AND_HANDOVER.md",
    "REVIEW_PACKAGE_MANIFEST.md",
    "TIER_A_ACCEPTANCE_DECISION.md",
    "TIER_B_ENFORCEABLE_VERIFICATION_MODE.md",
    "TIER_B_FINAL_EXECUTION_CHECKLIST.md",
    "TIER_B_OFFLINE_PROTECTION_TEST_REPORT.md",
    "TIER_B_WINDOWS_WALKTHROUGH_SPECIFICATION.md",
    os.path.join("sources", "app_environment.dart"),
    os.path.join("sources", "main.dart"),
    os.path.join("sources", "transfers_repository.dart"),
    os.path.join("sources", "verification_http_transport.dart"),
    os.path.join("tests", "transfers_stage6_verification_mode_offline_test.dart"),
    os.path.join("tools", "audit_build_secrets.py"),
    os.path.join("tools", "stage6_tier_b_readonly_probes.sql"),
]

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def main():
    # Sync updated SQL probe
    shutil.copy2(
        os.path.join(BASE_DIR, "tool", "stage6_tier_b_readonly_probes.sql"),
        os.path.join(PACKAGE_DIR, "tools", "stage6_tier_b_readonly_probes.sql")
    )

    # 1. Pre-generate REVIEW_PACKAGE_MANIFEST.md placeholder
    manifest_md_path = os.path.join(PACKAGE_DIR, "REVIEW_PACKAGE_MANIFEST.md")
    
    # We will compute hashes of the other 17 files first
    temp_hashes = {}
    for rel_path in PAYLOAD_FILES:
        if rel_path == "REVIEW_PACKAGE_MANIFEST.md":
            continue
        full_path = os.path.join(PACKAGE_DIR, rel_path)
        if not os.path.exists(full_path):
            print(f"Error: missing payload file {full_path}")
            return 1
        temp_hashes[rel_path.replace("\\", "/")] = sha256_file(full_path)
    
    # Write REVIEW_PACKAGE_MANIFEST.md
    manifest_lines = [
        "# ThreadStock 5.0 — Review Package Manifest (20261019_180000)",
        "",
        "**Package Directory:** `review_packages/transfers/stage6/20261019_180000/`  ",
        "**Status:** COMPLETE & SELF-VERIFYING  ",
        "**Scope:** Tier B Offline Verification Mode Corrections & Protection Invariants  ",
        "",
        "---",
        "",
        "## Payload Manifest",
        "",
        "| File Path | Description |",
        "| :--- | :--- |",
        "| `AUTHENTICATION_HANDOFF_AND_SESSION_ANALYSIS.md` | Standard session handling analysis for approved owner `owner@pilot.local` |",
        "| `BEFORE_AFTER_INVARIANT_COMPARISONS.md` | Exact SQL probes, commands, raw outputs, and row-level invariant checks |",
        "| `BUILD_EVIDENCE.md` | Guarded Windows build evidence, updated binary hashes, and full secrets auditor |",
        "| `FOCUSED_VERIFICATION_MODE_DIFFS.patch` | Unified patch for verification transport, target validator, and tests |",
        "| `QA_STATUS_AND_HANDOVER.md` | Accounting of 6/11 modules, 41/66 gates, and current operating invariants |",
        "| `REVIEW_PACKAGE_MANIFEST.md` | Package file directory and verification manifest |",
        "| `TIER_A_ACCEPTANCE_DECISION.md` | Recorded acceptance of Tier A offline UI scope from package `20261019_161500` |",
        "| `TIER_B_ENFORCEABLE_VERIFICATION_MODE.md` | Irreversible process lock, destination validation, and fail-closed RPC routing |",
        "| `TIER_B_FINAL_EXECUTION_CHECKLIST.md` | Definitive pre-flight checklist, verified routes, and stop conditions |",
        "| `TIER_B_OFFLINE_PROTECTION_TEST_REPORT.md` | Comprehensive 9/9 offline protection test report |",
        "| `TIER_B_WINDOWS_WALKTHROUGH_SPECIFICATION.md` | Planned 6-step read-only walkthrough specification |",
        "| `sources/app_environment.dart` | Source containing irreversible verification lock and target validator |",
        "| `sources/main.dart` | Entrypoint with verification mode startup logging |",
        "| `sources/transfers_repository.dart` | Repository source with read-only verification guard |",
        "| `sources/verification_http_transport.dart` | Transport enforcing origin check, fail-closed RPCs, and auth blocking |",
        "| `tests/transfers_stage6_verification_mode_offline_test.dart` | 9/9 offline protection test suite |",
        "| `tools/audit_build_secrets.py` | Complete source of build artifact secrets scanning script |",
        "| `tools/stage6_tier_b_readonly_probes.sql` | Exact SQL script executed for read-only baseline invariant checks |",
        "",
        "---",
        "",
        "## Checksums",
        "See internal `SHA256SUMS.txt` inside the ZIP archive for authoritative SHA-256 hashes of all payload files.",
    ]
    with open(manifest_md_path, "w", encoding="utf-8") as f:
        f.write("\n".join(manifest_lines) + "\n")
    
    # Compute manifest hash
    temp_hashes["REVIEW_PACKAGE_MANIFEST.md"] = sha256_file(manifest_md_path)
    
    # Write internal SHA256SUMS.txt
    sha256sums_path = os.path.join(PACKAGE_DIR, "SHA256SUMS.txt")
    sorted_files = sorted(temp_hashes.keys())
    with open(sha256sums_path, "w", encoding="utf-8") as f:
        for rel_path in sorted_files:
            f.write(f"{temp_hashes[rel_path]}  {rel_path}\n")
    print(f"Created SHA256SUMS.txt covering {len(sorted_files)} payload files.")
    
    # Remove old zip and sidecar if present
    if os.path.exists(ZIP_PATH):
        os.remove(ZIP_PATH)
    if os.path.exists(SIDECAR_PATH):
        os.remove(SIDECAR_PATH)
        
    # Build the ZIP containing the 18 payload files PLUS SHA256SUMS.txt (19 items total)
    with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as zf:
        for rel_path in sorted_files:
            full_path = os.path.join(PACKAGE_DIR, rel_path.replace("/", os.sep))
            zf.write(full_path, rel_path)
        zf.write(sha256sums_path, "SHA256SUMS.txt")
        
    print(f"Built ZIP archive: {ZIP_PATH}")
    
    # Compute ZIP hash
    zip_hash = sha256_file(ZIP_PATH)
    with open(SIDECAR_PATH, "w", encoding="utf-8") as f:
        f.write(f"{zip_hash}  {ZIP_NAME}\n")
    print(f"Wrote sidecar checksum: {SIDECAR_PATH}")
    print(f"ZIP SHA-256: {zip_hash}")
    
    # Verify ZIP integrity
    print("\n--- Verifying ZIP Integrity ---")
    with zipfile.ZipFile(ZIP_PATH, "r") as zf:
        namelist = zf.namelist()
        print(f"Total files inside ZIP: {len(namelist)}")
        for name in sorted(namelist):
            data = zf.read(name)
            h = hashlib.sha256(data).hexdigest()
            expected = temp_hashes.get(name)
            if expected:
                assert h == expected, f"Mismatch for {name}: {h} != {expected}"
            print(f"  [OK] {h}  {name}")
            
    print("\nPackage generation and verification 100% SUCCESSFUL!")
    return 0

if __name__ == "__main__":
    exit(main())
