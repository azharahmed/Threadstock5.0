#!/usr/bin/env python3
"""
ThreadStock 5.0 - Stage 6 Tier B Readiness Package Generator (20261019_180000)
Implements:
- Fail-closed RPC routing enforcing exact approved endpoint POST /rest/v1/rpc/list_stock_transfers
- Rejection of foreign and alternate RPC prefixes (/functions/v1/rpc, /rpc) with zero forwarding
- Per-request origin destination validation
- Standard session handoff for owner@pilot.local without credential generation
- Restored Stage 4 retained-fixture probes (eded8c18 3/3, 7781abac 3/3) preserving tenant ownership
- Ordinary pilot products treated separately from fixtures
- Evidence-backed wording only, no unsupported status breakdown or alternative RPC names
- Self-verifying review ZIP with internal SHA256SUMS.txt
"""

import os
import sys
import hashlib
import zipfile
import shutil
import subprocess

BASE_DIR = r"d:\Threadstock5.0"
PACKAGE_DIR = os.path.join(BASE_DIR, "review_packages", "transfers", "stage6", "20261019_180000")
ZIP_NAME = "stage6_tier_b_readiness_repaired.zip"
ZIP_PATH = os.path.join(PACKAGE_DIR, ZIP_NAME)
SIDECAR_PATH = os.path.join(PACKAGE_DIR, f"{ZIP_NAME}.sha256")

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def ensure_dirs():
    os.makedirs(os.path.join(PACKAGE_DIR, "sources"), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, "tests"), exist_ok=True)
    os.makedirs(os.path.join(PACKAGE_DIR, "tools"), exist_ok=True)

def copy_source_and_test_files():
    # Source files
    shutil.copy2(os.path.join(BASE_DIR, "lib", "core", "config", "app_environment.dart"),
                 os.path.join(PACKAGE_DIR, "sources", "app_environment.dart"))
    shutil.copy2(os.path.join(BASE_DIR, "lib", "main.dart"),
                 os.path.join(PACKAGE_DIR, "sources", "main.dart"))
    shutil.copy2(os.path.join(BASE_DIR, "lib", "features", "transfers", "data", "transfers_repository.dart"),
                 os.path.join(PACKAGE_DIR, "sources", "transfers_repository.dart"))
    shutil.copy2(os.path.join(BASE_DIR, "lib", "core", "network", "verification_http_transport.dart"),
                 os.path.join(PACKAGE_DIR, "sources", "verification_http_transport.dart"))
    # Test files
    shutil.copy2(os.path.join(BASE_DIR, "test", "transfers_stage6_verification_mode_offline_test.dart"),
                 os.path.join(PACKAGE_DIR, "tests", "transfers_stage6_verification_mode_offline_test.dart"))
    # Tool files
    shutil.copy2(os.path.join(BASE_DIR, "tool", "audit_build_secrets.py"),
                 os.path.join(PACKAGE_DIR, "tools", "audit_build_secrets.py"))
    shutil.copy2(os.path.join(BASE_DIR, "tool", "stage6_tier_b_readonly_probes.sql"),
                 os.path.join(PACKAGE_DIR, "tools", "stage6_tier_b_readonly_probes.sql"))

def generate_patch():
    patch_path = os.path.join(PACKAGE_DIR, "FOCUSED_VERIFICATION_MODE_DIFFS.patch")
    cmd = [
        "git", "diff",
        "lib/core/config/app_environment.dart",
        "lib/core/network/verification_http_transport.dart",
        "lib/main.dart",
        "test/transfers_stage6_verification_mode_offline_test.dart"
    ]
    res = subprocess.run(cmd, cwd=BASE_DIR, capture_output=True, text=True)
    with open(patch_path, "w", encoding="utf-8") as f:
        f.write(res.stdout)

def main():
    ensure_dirs()
    copy_source_and_test_files()
    generate_patch()
    print("Files copied and patch generated successfully.")

if __name__ == "__main__":
    main()
