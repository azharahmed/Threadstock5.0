#!/usr/bin/env python3
"""
Packaging & Self-Verification Script for ThreadStock Stage 6 Tier B (20261019_174500)
"""

import os
import zipfile
import hashlib

PACKAGE_DIR = os.path.join('review_packages', 'transfers', 'stage6', '20261019_174500')
ZIP_NAME = 'stage6_tier_b_readiness_repaired.zip'

PAYLOAD_FILES = [
    'AUTHENTICATION_HANDOFF_AND_SESSION_ANALYSIS.md',
    'BEFORE_AFTER_INVARIANT_COMPARISONS.md',
    'BUILD_EVIDENCE.md',
    'FOCUSED_VERIFICATION_MODE_DIFFS.patch',
    'QA_STATUS_AND_HANDOVER.md',
    'REVIEW_PACKAGE_MANIFEST.md',
    'TIER_A_ACCEPTANCE_DECISION.md',
    'TIER_B_ENFORCEABLE_VERIFICATION_MODE.md',
    'TIER_B_OFFLINE_PROTECTION_TEST_REPORT.md',
    'TIER_B_WINDOWS_WALKTHROUGH_SPECIFICATION.md',
    'sources/app_environment.dart',
    'sources/main.dart',
    'sources/transfers_repository.dart',
    'sources/verification_http_transport.dart',
    'tests/transfers_stage6_verification_mode_offline_test.dart',
    'tools/audit_build_secrets.py',
]

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def main():
    # 1. Generate SHA256SUMS.txt covering all 16 payload files
    sums_file = os.path.join(PACKAGE_DIR, 'SHA256SUMS.txt')
    sums_lines = []
    for rel_path in sorted(PAYLOAD_FILES):
        full_path = os.path.join(PACKAGE_DIR, rel_path.replace('/', os.sep))
        f_hash = sha256_file(full_path)
        sums_lines.append(f"{f_hash}  {rel_path}")

    with open(sums_file, 'w', encoding='utf-8') as f:
        for line in sums_lines:
            f.write(line + '\n')

    print(f"SHA256SUMS.txt written with {len(sums_lines)} entries.")

    # 2. Files to include in the ZIP: all payload files PLUS SHA256SUMS.txt (17 files total)
    files_to_zip = sorted(PAYLOAD_FILES + ['SHA256SUMS.txt'])
    zip_path = os.path.join(PACKAGE_DIR, ZIP_NAME)
    if os.path.exists(zip_path):
        os.remove(zip_path)

    print(f"Creating {zip_path}...")
    with zipfile.ZipFile(zip_path, 'w', compression=zipfile.ZIP_DEFLATED) as zf:
        for rel_path in files_to_zip:
            full_path = os.path.join(PACKAGE_DIR, rel_path.replace('/', os.sep))
            arcname = rel_path.replace('\\', '/')
            print(f"  Adding: {arcname}")
            zf.write(full_path, arcname=arcname)

    # 3. Compute ZIP hash sidecar
    zip_hash = sha256_file(zip_path)
    zip_sha_file = os.path.join(PACKAGE_DIR, f"{ZIP_NAME}.sha256")
    with open(zip_sha_file, 'w', encoding='utf-8') as f:
        f.write(f"{zip_hash}  {ZIP_NAME}\n")
    print(f"ZIP created. SHA-256: {zip_hash}")

    # 4. Self-verify all files extracted from the ZIP against SHA256SUMS.txt
    print("\nSelf-Verifying Archive Contents:")
    with zipfile.ZipFile(zip_path, 'r') as zf:
        infolist = zf.infolist()
        print(f"  Archive contains {len(infolist)} files.")
        
        # Verify SHA256SUMS.txt is present inside the ZIP
        assert 'SHA256SUMS.txt' in [info.filename for info in infolist], "SHA256SUMS.txt missing from archive!"
        
        # Parse internal SHA256SUMS.txt
        sums_data = zf.read('SHA256SUMS.txt').decode('utf-8').strip().splitlines()
        manifest_hashes = {}
        for line in sums_data:
            h, name = line.split('  ', 1)
            manifest_hashes[name.strip()] = h.strip()

        # Check every payload file
        for name, expected_hash in manifest_hashes.items():
            content = zf.read(name)
            calc_hash = hashlib.sha256(content).hexdigest()
            assert calc_hash == expected_hash, f"Hash mismatch for {name}: {calc_hash} != {expected_hash}"
            print(f"  [OK] {name}: {calc_hash}")

    print("\nALL VERIFICATIONS PASSED: Package is completely self-verifying!")

if __name__ == '__main__':
    main()
