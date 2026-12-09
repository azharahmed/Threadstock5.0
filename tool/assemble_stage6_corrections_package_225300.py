#!/usr/bin/env python3
"""
assemble_stage6_corrections_package_225300.py
=============================================
Assembles the corrected offline review package for ThreadStock Stage 6.

Parent package (preserved, not included here):
  stage6_offline_repairs_20261021_203500

This package contains:
  - Complete corrected transfers_page.dart (live source)
  - Complete corrected transfers_stage6_offline_repairs_test.dart (live test)
  - Focused diff against package 203500 for both files
  - Captured stdout/stderr for Suite 1 (16/16), Suite 2 (15/15), static analysis
  - Requirement-to-test mapping document
  - This packaging script
  - SHA256SUMS.txt

No native builds, app launches, logins, database changes, SDK changes, or
launcher hash updates are performed by this script.
"""

import hashlib
import os
import shutil
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
STAGE6_DIR = REPO_ROOT / "review_packages" / "transfers" / "stage6"
PARENT_PKG = "stage6_offline_repairs_20261021_203500"
PKG_NAME   = "stage6_offline_repairs_corrections_20261021_225300"
OUT_DIR    = STAGE6_DIR / PKG_NAME
ZIP_OUT    = STAGE6_DIR / f"{PKG_NAME}.zip"

# ---------------------------------------------------------------------------
# Source payload paths
# ---------------------------------------------------------------------------
LIVE_PAGE = REPO_ROOT / "lib/features/transfers/presentation/pages/transfers_page.dart"
LIVE_TEST  = REPO_ROOT / "test/transfers_stage6_offline_repairs_test.dart"
DIFF_FILE  = STAGE6_DIR / "DIFF_AGAINST_203500.patch"
LOG_SUITE1 = STAGE6_DIR / "VALIDATION_SUITE1_STDOUT_OFFLINE_REPAIRS.log"
LOG_SUITE2 = STAGE6_DIR / "VALIDATION_SUITE2_STDOUT_FOCUSED_REGRESSION.log"
LOG_STATIC = STAGE6_DIR / "VALIDATION_STATIC_ANALYSIS.log"
REQ_MAP    = STAGE6_DIR / "REQUIREMENT_TO_TEST_MAPPING.md"

# ---------------------------------------------------------------------------
REQUIREMENT_TO_TEST_MAPPING = """\
# Requirement-to-Test Mapping
## Package: stage6_offline_repairs_corrections_20261021_225300
## Parent: stage6_offline_repairs_20261021_203500 (preserved unchanged)

---

## Correction 1 - Generation guard in _loadTransfers() catch block

Requirement: The catch block must apply the same generation guard
(gen != _loadGeneration) as the success path before mutating _isLoading,
_hasError, or _errorMessage. A stale error from a superseded request must
never overwrite the rows, counts, or successful state written by a newer load.

Change: transfers_page.dart lines 350-358 - replaced
  if (mounted) { setState(...) }
with
  if (!mounted || gen != _loadGeneration) return;
  setState(...)

Test coverage:
  Suite 1 +11  Pending-request regression: older failed request does not overwrite newer successful load
               After gen=2 loads 3 rows successfully and gen=1 throws, _transfers.length==3,
               _hasError==false, _isLoading==false. Log line confirms old error fired and was dropped.
  Suite 1 +8   Switching business context while detail request is pending drops stale result
  Suite 1 +9   Switching location context while detail request is pending drops stale error
  Suite 1 +10  Clearing transfer selection while detail request is pending drops stale result
  Suite 2 REQ-LOAD-01  Single loading owner design invalidates stale responses without leaking rows

---

## Correction 2 - 800x600 AppShell test uses populated mocked repository

Requirement: AppShell renders at 800x600 test must inject _TestTransfersRepo
returning real rows so the screen renders in its populated state (not an
auth-error screen). FlutterError.onError must not be overridden.

Change: transfers_stage6_offline_repairs_test.dart lines 141-193 -
  Removed bare AppShell(initialIndex: 3) without mock data.
  Added TransfersRepository.setInstanceForTesting(repo) before pumpWidget.
  Used AppShell(initialIndex: 4, currentRoute: '/transfers') with populated rows.
  Asserts find.text(transferNumber1) succeeds.

Test coverage:
  Suite 1 +1   AppShell renders at 800x600 logical client viewport without overflow
               find.byType(AppShell) found; find.text(transferNumber1) found; tester.takeException() null
  Suite 1 +2   TransfersPage renders at 800x600 without overflow
  Suite 2 REQ-LAYOUT-01  Viewport 800x600 renders with zero overflow and cycles keyboard focus

---

## Correction 3 - Keyboard test exercises Tab traversal, focus borders, activation

Requirement: The AppShell keyboard test must press Tab, assert visible focus
borders (BoxDecoration.border color/width), and activate each header control
(Enter/Space), verifying resulting state.

Change: transfers_stage6_offline_repairs_test.dart lines 975-1135 -
  tabUntilFocused() helper sends Tab until target node.hasFocus==true (max 40).
  Sales nav: focus border color==navFocusBorderColor; Enter activates Sales.
  Search: border color+width asserted; Enter opens CommandPaletteDialog.
  AI: border asserted; Enter navigates to AiStudioPage.
  Notifications: border asserted; Enter opens ActivityDrawer.
  Theme toggle: canRequestFocus==false (honestly disabled, skipped by Tab).

Test coverage:
  Suite 1 +14  ThreadStockHoverRow renders visible focus border and activates on Enter/Space
  Suite 1 +15  AppShell keyboard accessibility: Search, AI button, Notifications, and Navigation
               Tab->Sales: border color; Enter->Sales. Tab->Search: border color+width; Enter->CommandPaletteDialog.
               Tab->AI: border; Enter->AiStudioPage. Tab->Notifications: border; Enter->ActivityDrawer.
  Suite 2 REQ-FOCUS-01  Keyboard Tab navigation advances focus to queue search input without mouse click

---

## Responsive Header (supporting Correction 2)

Change: transfers_page.dart lines 812-851 - Row(spaceBetween)/Flexible replaced
with Wrap(alignment: spaceBetween, spacing: 16, runSpacing: 12).

Test coverage: Suite 1 +1, +2 (tester.takeException() null); Suite 2 REQ-LAYOUT-01.

---

## Test Totals

Suite 1: transfers_stage6_offline_repairs_test.dart      16/16 passed  exit 0
Suite 2: transfers_stage6_focused_offline_repairs_test   15/15 passed  exit 0
Static Analysis: flutter analyze (3 files)               No issues     exit 0
TOTAL                                                    31/31 passed
"""

# ---------------------------------------------------------------------------

def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def build_package() -> None:
    # ------------------------------------------------------------------
    # 1. Create fresh output directory
    # ------------------------------------------------------------------
    if OUT_DIR.exists():
        shutil.rmtree(OUT_DIR)
    OUT_DIR.mkdir(parents=True)

    # ------------------------------------------------------------------
    # 2. Write the requirement-to-test mapping
    # ------------------------------------------------------------------
    req_path = OUT_DIR / "REQUIREMENT_TO_TEST_MAPPING.md"
    req_path.write_text(REQUIREMENT_TO_TEST_MAPPING, encoding="utf-8")

    # ------------------------------------------------------------------
    # 3. Copy payload files
    # ------------------------------------------------------------------
    payloads = {
        "transfers_page.dart":                         LIVE_PAGE,
        "transfers_stage6_offline_repairs_test.dart":  LIVE_TEST,
        "DIFF_AGAINST_203500.patch":                   DIFF_FILE,
        "VALIDATION_SUITE1_STDOUT_OFFLINE_REPAIRS.log": LOG_SUITE1,
        "VALIDATION_SUITE2_STDOUT_FOCUSED_REGRESSION.log": LOG_SUITE2,
        "VALIDATION_STATIC_ANALYSIS.log":              LOG_STATIC,
        "REQUIREMENT_TO_TEST_MAPPING.md":              None,  # already written above
    }

    for dest_name, src_path in payloads.items():
        dest = OUT_DIR / dest_name
        if dest.exists():
            continue  # already written (mapping doc)
        if src_path is None or not src_path.exists():
            print(f"WARNING: source not found for {dest_name}: {src_path}")
            continue
        shutil.copy2(src_path, dest)

    # Copy THIS script into the package
    this_script = OUT_DIR / Path(__file__).name
    shutil.copy2(__file__, this_script)

    # ------------------------------------------------------------------
    # 4. Build SHA256SUMS.txt
    # ------------------------------------------------------------------
    sums_lines = []
    for p in sorted(OUT_DIR.iterdir()):
        if p.name == "SHA256SUMS.txt":
            continue
        sums_lines.append(f"{sha256_file(p)}  {p.name}")
    sums_path = OUT_DIR / "SHA256SUMS.txt"
    sums_path.write_text("\n".join(sums_lines) + "\n", encoding="utf-8")

    # ------------------------------------------------------------------
    # 5. Create ZIP
    # ------------------------------------------------------------------
    if ZIP_OUT.exists():
        ZIP_OUT.unlink()
    with zipfile.ZipFile(ZIP_OUT, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for p in sorted(OUT_DIR.iterdir()):
            zf.write(p, arcname=f"{PKG_NAME}/{p.name}")

    zip_sha = sha256_file(ZIP_OUT)

    # ------------------------------------------------------------------
    # 6. Report
    # ------------------------------------------------------------------
    print(f"\nPackage: {PKG_NAME}")
    print(f"ZIP:     {ZIP_OUT}")
    print(f"ZIP SHA-256: {zip_sha}")
    print("\nPayload SHA-256:")
    print((sums_path).read_text(encoding="utf-8"))


if __name__ == "__main__":
    build_package()
