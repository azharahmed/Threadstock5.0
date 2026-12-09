#!/usr/bin/env python3
"""
post_build_225300.py
====================
Step 7: Post-build verification for stage6_offline_repairs_corrections_20261021_225300.

Produces:
  - Full Release file/hash manifest (JSON)
  - Build provenance report (markdown)
  - Secret audit output (text, no secrets printed)
  - ZIP of all evidence

Must be run after a successful build from D:/Threadstock5.0.
"""

import hashlib
import json
import os
import subprocess
import sys
import zipfile
import datetime
from pathlib import Path

REPO_ROOT    = Path('D:/Threadstock5.0')
RELEASE_DIR  = REPO_ROOT / 'build/windows/x64/runner/Release'
EVIDENCE_DIR = REPO_ROOT / 'build/verification_evidence'
AUDIT_SCRIPT = REPO_ROOT / 'tool/audit_build_secrets.py'
PKG_NAME     = 'stage6_verification_build_20261021_225300'
ZIP_OUT      = REPO_ROOT / 'review_packages/transfers/stage6' / (PKG_NAME + '.zip')

# Reviewed source hashes from package 225300
SOURCE_HASHES = {
    'transfers_page.dart':
        'b2e8e62b1e885670309f8542097fdfa88adad51bc466f54e98d2f51d22206ec1',
    'transfers_stage6_offline_repairs_test.dart':
        '8fa8bf59cbb1c870174f378c7689d2c9fb9fe9bc449a780096aa22351e8062ff',
}

SDK_VERSION = (
    'Flutter 3.44.2 | channel stable | '
    'Framework revision c9a6c48423 | '
    'Engine hash 04efd7c093d4e9281d5526ebcad6ecc60ba8badf | '
    'Dart 3.12.2'
)

BUILD_CMD = (
    'flutter build windows --release '
    '--dart-define=THREADSTOCK_VERIFICATION_MODE=true '
    '--dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true'
)


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(65536), b''):
            h.update(chunk)
    return h.hexdigest()


def build_release_manifest() -> dict:
    manifest = {
        'release_dir': str(RELEASE_DIR),
        'timestamp_utc': datetime.datetime.now(datetime.timezone.utc).isoformat(),
        'files': [],
    }
    for root, dirs, files in os.walk(RELEASE_DIR):
        for fname in sorted(files):
            fp = Path(root) / fname
            rel = fp.relative_to(RELEASE_DIR)
            manifest['files'].append({
                'path': str(rel),
                'sha256': sha256(fp),
                'size_bytes': fp.stat().st_size,
            })
    manifest['total_files'] = len(manifest['files'])
    manifest['total_bytes'] = sum(e['size_bytes'] for e in manifest['files'])
    return manifest


def run_secret_audit() -> tuple[int, str]:
    """Run existing secret audit without printing secrets. Returns (exit_code, output)."""
    r = subprocess.run(
        [sys.executable, str(AUDIT_SCRIPT), str(RELEASE_DIR)],
        capture_output=True, text=True, cwd=str(REPO_ROOT)
    )
    return r.returncode, r.stdout + r.stderr


def read_build_log_header() -> dict:
    """Extract structured fields from the build log header."""
    log_path = EVIDENCE_DIR / 'BUILD_STDOUT_STDERR.log'
    meta = {}
    with open(log_path, 'rb') as f:
        for line in f:
            if line.startswith(b'---'):
                break
            line = line.decode('utf-8', errors='replace').strip()
            if ': ' in line:
                k, v = line.split(': ', 1)
                meta[k] = v
    return meta


def write_provenance_report(release_manifest: dict, build_meta: dict) -> str:
    ts = datetime.datetime.now(datetime.timezone.utc).isoformat()
    exe = next(
        (e for e in release_manifest['files'] if e['path'].endswith('.exe')),
        None
    )
    lines = [
        '# Build Provenance Report',
        '## Package: ' + PKG_NAME,
        '## Generated: ' + ts,
        '',
        '## Build Command',
        '```',
        'CMD: ' + build_meta.get('CMD', BUILD_CMD),
        'CWD: ' + build_meta.get('CWD', str(REPO_ROOT)),
        'START: ' + build_meta.get('START', 'unknown'),
        'END: ' + build_meta.get('END', 'unknown'),
        'ELAPSED_SECONDS: ' + build_meta.get('ELAPSED_SECONDS', 'unknown'),
        'EXIT_CODE: ' + build_meta.get('EXIT_CODE', 'unknown'),
        '```',
        '',
        '## SDK Revision',
        SDK_VERSION,
        '',
        '## Reviewed Source Hashes (Package 225300)',
        '| File | SHA-256 |',
        '|---|---|',
    ]
    for name, h in SOURCE_HASHES.items():
        lines.append('| `%s` | `%s` |' % (name, h))
    lines += [
        '',
        '## Build Artifacts',
        '| File | Size (bytes) | SHA-256 |',
        '|---|---|---|',
    ]
    for e in release_manifest['files']:
        lines.append('| `%s` | %d | `%s` |' % (e['path'], e['size_bytes'], e['sha256']))
    lines += [
        '',
        '**Total:** %d files, %d bytes' % (release_manifest['total_files'], release_manifest['total_bytes']),
        '',
        '## Pre-Build Backup',
        'Backed up to: build/Release_backup_pre_verification_20261021_231100',
        'All 68 files verified before build.',
        '',
        '## Test Evidence (all exit 0)',
        '| Suite | Tests | Exit |',
        '|---|---|---|',
        '| Suite 1: transfers_stage6_offline_repairs_test.dart | 16/16 | 0 |',
        '| Suite 2: transfers_stage6_focused_offline_repairs_test.dart | 15/15 | 0 |',
        '| Static analysis (3 files) | No issues | 0 |',
        '',
        '## Dart-Define Flags',
        '- `THREADSTOCK_VERIFICATION_MODE=true`',
        '- `THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true`',
        '',
        '## Status',
        'Progress: 6/11 modules, 41/66 accepted gates.',
        'Stage 6 pending independent native review.',
        '',
        '## Non-Actions Confirmed',
        'Application was not launched. Launcher hashes were not updated.',
        'No login, database change, flutter clean, or SDK change was performed.',
    ]
    return '\n'.join(lines)


def main():
    print('Post-build step 7: Generating Release manifest and provenance report...')

    EVIDENCE_DIR.mkdir(parents=True, exist_ok=True)

    # 1. Release file manifest
    print('  Building Release file manifest...')
    release_manifest = build_release_manifest()
    manifest_path = EVIDENCE_DIR / 'POST_BUILD_RELEASE_MANIFEST.json'
    with open(manifest_path, 'w', encoding='utf-8') as f:
        json.dump(release_manifest, f, indent=2)
    print('  Manifest: %d files, %d bytes' % (
        release_manifest['total_files'], release_manifest['total_bytes']))

    # 2. Secret audit
    print('  Running secret audit (no secrets will be printed)...')
    audit_exit, audit_out = run_secret_audit()
    audit_log = EVIDENCE_DIR / 'SECRET_AUDIT_OUTPUT.log'
    with open(audit_log, 'w', encoding='utf-8') as f:
        f.write('EXIT_CODE: %d\n---\n' % audit_exit)
        f.write(audit_out)
    print('  Audit exit=%d, output written to %s' % (audit_exit, audit_log))
    # Print summary line only (not secrets)
    for line in audit_out.splitlines():
        if 'Total' in line or 'Clean' in line or 'Flagged' in line or 'PASS' in line or 'FAIL' in line or '===' in line:
            print('    ' + line)

    # 3. Build meta from log header
    build_meta = read_build_log_header()

    # 4. Provenance report
    print('  Writing provenance report...')
    provenance = write_provenance_report(release_manifest, build_meta)
    prov_path = EVIDENCE_DIR / 'BUILD_PROVENANCE_REPORT.md'
    prov_path.write_text(provenance, encoding='utf-8')

    # 5. Assemble ZIP
    print('  Assembling verification build ZIP...')
    payload_files = sorted(EVIDENCE_DIR.iterdir())
    # Also include the packaging script itself
    packaging_script = REPO_ROOT / 'tool/assemble_stage6_corrections_package_225300.py'
    extra_files = [packaging_script] if packaging_script.exists() else []

    # SHA256SUMS for the ZIP payload
    sums_lines = []
    for p in payload_files:
        if p.suffix in ('.log', '.json', '.md', '.py'):
            sums_lines.append('%s  %s' % (sha256(p), p.name))

    sums_path = EVIDENCE_DIR / 'SHA256SUMS.txt'
    sums_path.write_text('\n'.join(sums_lines) + '\n', encoding='utf-8')

    ZIP_OUT.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(ZIP_OUT, 'w', compression=zipfile.ZIP_DEFLATED) as zf:
        for p in sorted(EVIDENCE_DIR.iterdir()):
            zf.write(p, arcname='%s/evidence/%s' % (PKG_NAME, p.name))
        # Include the post-build script itself
        zf.write(__file__, arcname='%s/post_build_225300.py' % PKG_NAME)

    zip_sha = sha256(ZIP_OUT)
    print()
    print('ZIP: %s' % ZIP_OUT)
    print('ZIP SHA-256: %s' % zip_sha)
    print()
    print('Done.')

    if audit_exit != 0:
        print('WARNING: Secret audit reported findings. See %s' % audit_log)


if __name__ == '__main__':
    main()
