#!/usr/bin/env python3
"""
Creates sanitized review copy for the 2026-10-26 verification build.
Redacts service role keys from review copies while preserving original evidence.
"""

import os
import shutil
import hashlib
import json
import zipfile
from pathlib import Path

REPO_ROOT = Path(r"D:\Threadstock5.0")
SRC_EVIDENCE_DIR = REPO_ROOT / "build_evidence" / "build_stage6_tier_b_20261026_104403_1381e919"
SRC_BACKUP_DIR = REPO_ROOT / "build_preservation" / "release_pre_stage6_tier_b_20261026_104403_1381e919"

PKG_DIR = REPO_ROOT / "review_packages" / "stock_counts" / "stage6_verification_build_evidence_sanitized_20261026_161516"
if PKG_DIR.exists():
    shutil.rmtree(PKG_DIR)
PKG_DIR.mkdir(parents=True, exist_ok=True)

dest_ev = PKG_DIR / "build_evidence"
dest_bp = PKG_DIR / "build_preservation"

shutil.copytree(SRC_EVIDENCE_DIR, dest_ev)
dest_bp.mkdir(parents=True, exist_ok=True)
shutil.copy2(SRC_BACKUP_DIR / "RELEASE_BACKUP_MANIFEST.txt", dest_bp / "RELEASE_BACKUP_MANIFEST.txt")

# Sanitize untracked_inputs/config/supabase.service.json
svc_json_path = dest_ev / "untracked_inputs" / "config" / "supabase.service.json"
raw_key = ""
if svc_json_path.exists():
    svc_data = json.loads(svc_json_path.read_text(encoding="utf-8"))
    raw_key = svc_data.get("SUPABASE_SERVICE_ROLE_KEY", "")
    svc_data["SUPABASE_SERVICE_ROLE_KEY"] = "[REDACTED_SUPABASE_SERVICE_ROLE_KEY_FOR_REVIEW]"
    svc_json_path.write_text(json.dumps(svc_data, indent=2) + "\n", encoding="utf-8")
    print("Sanitized:", svc_json_path)

# Sanitize untracked_build_inputs.patch
patch_path = dest_ev / "untracked_build_inputs.patch"
if patch_path.exists() and raw_key:
    patch_text = patch_path.read_text(encoding="utf-8")
    patch_text = patch_text.replace(raw_key, "[REDACTED_SUPABASE_SERVICE_ROLE_KEY_FOR_REVIEW]")
    patch_path.write_text(patch_text, encoding="utf-8")
    print("Sanitized:", patch_path)

summary_md = """# ThreadStock 5.0 — Stage 6 Windows Native Verification Build Evidence Summary (Reviewed Auth Repair Build)

> [!IMPORTANT]
> **Status: UNREVIEWED BUILD PENDING OPERATOR REVIEW**
> **Approved Flag: `false` (enforced)**
> **Execution Result: Build Exit Code 0 (Success)**
> **No app launch, login, database access, cache cleaning, or retry has occurred.**

---

## 1. Build Invocation & Environment

- **Timestamp (UTC):** `2026-10-26T10:45:16Z`
- **Git Commit SHA:** `24b5c00e4b017495df8cc2b818d2eee5edc6914d`
- **Build Command Executed:**
  ```powershell
  C:\\flutter\\bin\\flutter.bat build windows --release `
    --dart-define=THREADSTOCK_VERIFICATION_MODE=true `
    --dart-define=THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN=true
  ```
- **Process Exit Code:** `0` (recorded in `build_exit_code.txt`)
- **Stdout Log:** `build_evidence/build_stdout.log` (SHA-256: `f19f75353f9f5266b1704bf568c9664f4027c7495b99054dd87653d287c7e190`, 132 bytes)
  ```text
  Building Windows application...                                    66.0s
  √ Built build\\windows\\x64\\runner\\Release\\threadstock.exe
  ```
- **Stderr Log:** `build_evidence/build_stderr.log` (SHA-256: `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`, 0 bytes)

---

## 2. Pre-Build Release Bundle Preservation & Verification

Before invoking compilation, the entire active Release bundle was preserved to a dedicated directory outside `build/` and bi-directionally verified:
- **Preservation Directory:** `build_preservation/release_pre_stage6_tier_b_20261026_104403_1381e919/`
- **Preservation Manifest:** `RELEASE_BACKUP_MANIFEST.txt` (SHA-256: `ed8276970da7a236e200d6f82fbcee7b3eb20128771126ffd83c724a3386d0ab`)
- **Verified Files Count:** 68 files
- **Verification Invariant:** Every file matched source byte-for-byte; zero unmanifested files; bi-directional match confirmed.

---

## 3. Pre-Build Source Snapshot & Linkage

Persisted to `build_evidence/` BEFORE compilation began:
- **Tracked Working Tree Patch:** `source_tracked_working_tree.patch` (SHA-256: `b4d5a84710146462a7ad6bfd20eb5efdfe3b94b3778f2b1fbc1168a5efe06d78`)
- **Untracked Build Inputs Manifest:** `untracked_build_inputs.manifest` (SHA-256: `50d60c41b984d6961054e18da44a15d1f51fd9702b5c0964b06d71d8e89fabef`)
- **Untracked Build Inputs Patch:** `untracked_build_inputs.patch` (SHA-256: `86b50255564c259440ac497bc485e93fd20fc77db88980f85eb05173df26950b`)
- **Exact Untracked Byte Copies:** Persisted in `untracked_inputs/` for 7 untracked build-input files:
  - `config/brands_cache.json` (`979e53193f1a19d19648e5c040ffa3cd7bd84deed7f16587631123ac181af2a3`)
  - `config/onboarding_progress.json` (`a283eaa3956bb1973a19a058d85a9536548444f3d83efeba7da90e7080b3e172`)
  - `config/supabase.service.json` (`1085f3f54b375d385a53d4d7f7d53dd101c0a2defd4a4bb5d00e81e0a6601fed`)
  - `lib/core/network/verification_http_transport.dart` (`79e56a215d856a9ba8748982fc43e49a11b91041ea29cf3e283bcc661da949ef`)
  - `lib/features/purchasing/data/pending_purchase_order_receipt_store.dart` (`50e0bf2912b5088dadbba636541188b430cf4d8bf597daf443090b91325b315c`)
  - `lib/features/sales/data/pending_sale_operation_store.dart` (`f111cb2fd9db454c9762a3076030f58d9cbcab6b33bc7ea6558e731ea3eab40a`)
  - `lib/features/transfers/data/pending_transfer_operation_store.dart` (`68dc156be9f3544adea1f44e8b900f2cad07c8aca48c548334d5397e5c46d37a`)
- **Key Source Checksums:** `source_checksums.txt` (SHA-256: `a864e6ec243ca1bae65f7f5b3b06204eb198cc65f398a12cd09ebefa1bbd8d45`).
- **Source Drift Detection:** Zero source drift detected between pre-build capture and post-build verification.

---

## 4. Binary Identity & Provenance Verification

| Binary | Pre-Build SHA-256 | Post-Build SHA-256 | Historical Match | Changed During Build | Provenance Finding |
| :--- | :--- | :--- | :---: | :---: | :--- |
| `threadstock.exe` | `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b` | `df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b` | **TRUE** | **FALSE** | Unchanged C++ host runner executable. Permitted because C++ source in `windows/` was not modified. |
| `data/app.so` | `9b9e8bcc1323da37c089e9a10cd20b675d4f0dc009b4d6bcab5add8be6ad54ff` | `9eb34e183a9d95aa7ecbf3d0a060bb6f1c6ccb8e9c0bd948dc9bb59ed51327f2` | **FALSE** | **TRUE** | **Newly compiled Dart AOT snapshot from current source.** Strictly does not match historical Transfers binary (`2fd0b525...`). |

---

## 5. Build Record & Manifests

- **Build Record:** `build_evidence/BUILD_RECORD.json`
  - `status`: `"unreviewed_build_pending_review"`
  - `approved`: `false`
  - `execution_type`: `"flutter_release_build"`
- **Release Manifest:** `build_evidence/RELEASE_MANIFEST.txt` (SHA-256: `e0bf811b0c3fc541b55c89e30f83a54b8048d1e4996cfb1c4b8e231660f609a7`, 68 files)
- **Backup Manifest:** `build_preservation/RELEASE_BACKUP_MANIFEST.txt` (SHA-256: `ed8276970da7a236e200d6f82fbcee7b3eb20128771126ffd83c724a3386d0ab`, 68 files)

---

## 6. Strict Guard Compliance

- **No Application Launch:** Zero processes launched from `build/windows/x64/runner/Release/threadstock.exe`.
- **No Login / Authentication:** Zero auth requests sent.
- **No Database Access:** Zero Supabase PostgreSQL connections opened or modified.
- **No Cache Cleaning:** Zero `flutter clean` or cache deletions executed.
- **No Automatic Retry:** Single execution halted immediately upon completion with exit code 0.

---

## 7. Sanitization & Redaction Notice (Shareable Review Copy)

> [!NOTE]
> **Sanitization Scope:**
> 1. In `build_evidence/untracked_inputs/config/supabase.service.json`, the service-role key has been redacted with `[REDACTED_SUPABASE_SERVICE_ROLE_KEY_FOR_REVIEW]`.
> 2. In `build_evidence/untracked_build_inputs.patch`, the service-role key has been redacted with `[REDACTED_SUPABASE_SERVICE_ROLE_KEY_FOR_REVIEW]`.
> 3. The original `BUILD_RECORD.json` and historical source hashes remain preserved as historical audit evidence of the exact local compilation.
> 4. Separate sanitized-package checksum manifests (`SHA256SUMS_SANITIZED.txt` and `SHA256SUMS.txt`) are provided for all files in this shareable package.
> 5. The private build evidence and unredacted archive remain private and unchanged.
"""

(PKG_DIR / "VERIFICATION_BUILD_SUMMARY.md").write_text(summary_md, encoding="utf-8")

# Generate SHA256SUMS
lines = []
for root, dirs, files in os.walk(PKG_DIR):
    dirs.sort()
    for f in sorted(files):
        if f in ("SHA256SUMS.txt", "SHA256SUMS_SANITIZED.txt"):
            continue
        fp = Path(root) / f
        rel = fp.relative_to(PKG_DIR).as_posix()
        h = hashlib.sha256(fp.read_bytes()).hexdigest().lower()
        lines.append(f"{h}  {rel}")

lines.sort(key=lambda x: x.split("  ")[1])
manifest_content = "\n".join(lines) + "\n"

(PKG_DIR / "SHA256SUMS.txt").write_text(manifest_content, encoding="utf-8")
(PKG_DIR / "SHA256SUMS_SANITIZED.txt").write_text(manifest_content, encoding="utf-8")

print("Wrote VERIFICATION_BUILD_SUMMARY.md and SHA256SUMS.txt.")
print(f"Total files indexed: {len(lines)}")

# Create ZIP archive
zip_name = "stock_counts_stage6_verification_build_evidence_sanitized_20261026_161516_package.zip"
zip_path = REPO_ROOT / zip_name
fixed_time = (2026, 10, 26, 16, 15, 0)

with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    for root, dirs, files in os.walk(PKG_DIR):
        dirs.sort()
        for f in sorted(files):
            fp = Path(root) / f
            rel = fp.relative_to(PKG_DIR).as_posix()
            data = fp.read_bytes()
            zinfo = zipfile.ZipInfo(rel, fixed_time)
            zinfo.external_attr = 0o644 << 16
            zf.writestr(zinfo, data)

zip_hash = hashlib.sha256(zip_path.read_bytes()).hexdigest().lower()
print(f"Created ZIP: {zip_path}")
print(f"ZIP Size: {zip_path.stat().st_size} bytes")
print(f"ZIP SHA-256: {zip_hash}")
