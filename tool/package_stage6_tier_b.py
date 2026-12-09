#!/usr/bin/env python3
"""
Packaging Script for ThreadStock Stage 6 Tier B Review Package (20261019_173000)
Creates stage6_tier_b_readiness_repaired.zip and generates SHA256SUMS.txt.
"""

import os
import zipfile
import hashlib

PACKAGE_DIR = os.path.join('review_packages', 'transfers', 'stage6', '20261019_173000')
ZIP_NAME = 'stage6_tier_b_readiness_repaired.zip'

PAYLOAD_FILES = [
    'TIER_A_ACCEPTANCE_DECISION.md',
    'TIER_B_ENFORCEABLE_VERIFICATION_MODE.md',
    'TIER_B_OFFLINE_PROTECTION_TEST_REPORT.md',
    'TIER_B_WINDOWS_WALKTHROUGH_SPECIFICATION.md',
    'AUTHENTICATION_HANDOFF_AND_SESSION_ANALYSIS.md',
    'BUILD_EVIDENCE.md',
    'BEFORE_AFTER_INVARIANT_COMPARISONS.md',
    'QA_STATUS_AND_HANDOVER.md',
    'REVIEW_PACKAGE_MANIFEST.md',
    'FOCUSED_VERIFICATION_MODE_DIFFS.patch',
    os.path.join('sources', 'app_environment.dart'),
    os.path.join('sources', 'verification_http_transport.dart'),
    os.path.join('sources', 'transfers_repository.dart'),
    os.path.join('sources', 'main.dart'),
    os.path.join('tests', 'transfers_stage6_verification_mode_offline_test.dart'),
]

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def main():
    zip_path = os.path.join(PACKAGE_DIR, ZIP_NAME)
    if os.path.exists(zip_path):
        os.remove(zip_path)

    print(f"Creating {zip_path}...")
    with zipfile.ZipFile(zip_path, 'w', compression=zipfile.ZIP_DEFLATED) as zf:
        for rel_path in PAYLOAD_FILES:
            full_path = os.path.join(PACKAGE_DIR, rel_path)
            arcname = rel_path.replace(os.sep, '/')
            print(f"  Adding: {arcname}")
            zf.write(full_path, arcname=arcname)

    print(f"ZIP created successfully.")

    # Compute ZIP hash
    zip_hash = sha256_file(zip_path)
    zip_sha_file = os.path.join(PACKAGE_DIR, f"{ZIP_NAME}.sha256")
    with open(zip_sha_file, 'w', encoding='utf-8') as f:
        f.write(f"{zip_hash}  {ZIP_NAME}\n")
    print(f"ZIP SHA-256: {zip_hash}")

    # Compute SHA256SUMS.txt for all files in package directory (including zip and sha256)
    sums_file = os.path.join(PACKAGE_DIR, 'SHA256SUMS.txt')
    sums = []
    for root, dirs, files in os.walk(PACKAGE_DIR):
        for file in sorted(files):
            if file == 'SHA256SUMS.txt':
                continue
            full = os.path.join(root, file)
            rel = os.path.relpath(full, PACKAGE_DIR).replace(os.sep, '/')
            f_hash = sha256_file(full)
            sums.append(f"{f_hash}  {rel}")

    with open(sums_file, 'w', encoding='utf-8') as f:
        for line in sorted(sums):
            f.write(line + '\n')

    print(f"SHA256SUMS.txt written with {len(sums)} entries.")

    # Verify all files inside the zip
    with zipfile.ZipFile(zip_path, 'r') as zf:
        infolist = zf.infolist()
        print(f"Verification: ZIP contains {len(infolist)} files.")
        for info in infolist:
            extracted_data = zf.read(info.filename)
            mem_hash = hashlib.sha256(extracted_data).hexdigest()
            orig_path = os.path.join(PACKAGE_DIR, info.filename.replace('/', os.sep))
            disk_hash = sha256_file(orig_path)
            assert mem_hash == disk_hash, f"Hash mismatch for {info.filename}!"
            print(f"  [OK] {info.filename}: {mem_hash}")

    print("\nALL VERIFICATIONS PASSED!")

if __name__ == '__main__':
    main()
