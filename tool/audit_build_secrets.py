#!/usr/bin/env python3
"""
Inspectable Secret Audit Script for ThreadStock 5.0 Release Binaries and Configs
Scans release artifacts for potential credential leakage without printing secret values.
"""

import os
import sys
import re

PATTERNS = [
    (re.compile(rb'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9._-]{10,}\.[A-Za-z0-9._-]+'), 'Embedded JWT Token'),
    (re.compile(rb'sb_secret_[a-zA-Z0-9_\-]{16,}'), 'Supabase Secret Key Token'),
    (re.compile(rb'postgresql://[a-zA-Z0-9_]+:[a-zA-Z0-9_]+@'), 'PostgreSQL URI with Embedded Password'),
    (re.compile(rb'-----BEGIN (?:RSA|EC|PRIVATE) KEY-----'), 'Private Cryptographic Key Block'),
]

SAFE_KEY_PATTERN = re.compile(r'^sb_publishable_[a-zA-Z0-9_\-]+$')

def scan_file(filepath):
    findings = []
    try:
        with open(filepath, 'rb') as f:
            content = f.read()
            for pattern, desc in PATTERNS:
                matches = pattern.findall(content)
                if matches:
                    findings.append((desc, len(matches)))
    except Exception as e:
        findings.append((f'Read Error: {e}', 1))
    return findings

def audit_directory(base_dir):
    print(f"=== ThreadStock 5.0 Secret Audit: {base_dir} ===")
    total_files = 0
    clean_files = 0
    flagged_files = 0

    if not os.path.exists(base_dir):
        print(f"Directory not found: {base_dir}")
        return 1

    for root, dirs, files in os.walk(base_dir):
        for file in files:
            total_files += 1
            full_path = os.path.join(root, file)
            rel_path = os.path.relpath(full_path, base_dir)
            findings = scan_file(full_path)
            if findings:
                flagged_files += 1
                print(f"[FLAGGED] {rel_path}:")
                for desc, count in findings:
                    print(f"   - {desc} (occurrences: {count})")
            else:
                clean_files += 1

    print("--------------------------------------------------")
    print(f"Total Files Scanned: {total_files}")
    print(f"Clean Files:        {clean_files}")
    print(f"Flagged Files:      {flagged_files}")
    print("--------------------------------------------------")

    return 0 if flagged_files == 0 else 1

def audit_runtime_config(config_path):
    print(f"=== Runtime Config Verification: {config_path} ===")
    if not os.path.exists(config_path):
        print(f"Runtime config not found: {config_path}")
        return 1
    
    with open(config_path, 'r', encoding='utf-8') as f:
        text = f.read()

    # Verify no service role or secret keywords
    lower = text.lower()
    forbidden = ['service_role', 'sb_secret_', 'postgresql://', 'jwt', 'password', 'secret']
    violations = [w for w in forbidden if w in lower]

    if violations:
        print(f"[FAIL] Runtime config contains forbidden keywords: {violations}")
        return 1
    
    # Check publishable key format
    match = re.search(r'"SUPABASE_PUBLISHABLE_KEY":\s*"([^"]+)"', text)
    if not match:
        print("[FAIL] Missing SUPABASE_PUBLISHABLE_KEY in config.")
        return 1

    key = match.group(1).strip()
    if not SAFE_KEY_PATTERN.match(key):
        print("[FAIL] Key does not match approved publishable key pattern (sb_publishable_...).")
        return 1

    print("[PASS] Config contains valid publishable key format without secret leakage.")
    print("--------------------------------------------------")
    return 0

def main():
    build_dir = os.path.join('build', 'windows', 'x64', 'runner', 'Release')
    config_path = os.path.join('config', 'supabase.local.json')

    res1 = audit_directory(build_dir)
    res2 = audit_runtime_config(config_path)

    if res1 == 0 and res2 == 0:
        print("[AUDIT SUCCESS] Zero credentials or forbidden secrets detected in build artifacts.")
        sys.exit(0)
    else:
        print("[AUDIT FAILURE] Detected potential secret exposure.")
        sys.exit(1)

if __name__ == '__main__':
    main()
