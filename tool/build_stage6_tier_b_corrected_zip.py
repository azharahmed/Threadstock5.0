import os
import hashlib
import zipfile

WORKSPACE_ROOT = r"d:\Threadstock5.0"
OUTPUT_ZIP = os.path.join(WORKSPACE_ROOT, "stock_counts_stage6_tier_b_corrected_package.zip")
STAGE6_CORRECTED_DIR = os.path.join(WORKSPACE_ROOT, "review_packages", "stock_counts", "stage6_tier_b_corrected")

files_to_pack = [
    # Procedure & Checklist
    ("TIER_B_CORRECTED_PROCEDURE.md", os.path.join(STAGE6_CORRECTED_DIR, "TIER_B_CORRECTED_PROCEDURE.md")),
    ("STAGE6_TIER_B_OPERATOR_CHECKLIST.md", os.path.join(STAGE6_CORRECTED_DIR, "STAGE6_TIER_B_OPERATOR_CHECKLIST.md")),
    
    # Proposed SQL Probe
    ("sql/PROPOSED_TIER_B_READONLY_PROBE.sql", os.path.join(STAGE6_CORRECTED_DIR, "sql", "PROPOSED_TIER_B_READONLY_PROBE.sql")),
    
    # Lifecycle Scripts
    ("scripts/launch_stage6_tier_b_verification.ps1", os.path.join(STAGE6_CORRECTED_DIR, "scripts", "launch_stage6_tier_b_verification.ps1")),
    ("scripts/capture_stage6_tier_b_screenshots.ps1", os.path.join(STAGE6_CORRECTED_DIR, "scripts", "capture_stage6_tier_b_screenshots.ps1")),
    
    # Patches / Diffs
    ("diffs/stock_count_repository_guard_diff.patch", os.path.join(STAGE6_CORRECTED_DIR, "diffs", "stock_count_repository_guard_diff.patch")),
    ("diffs/stock_counts_stage6_verification_mode_test_diff.patch", os.path.join(STAGE6_CORRECTED_DIR, "diffs", "stock_counts_stage6_verification_mode_test_diff.patch")),
]

# Generate internal checksums
checksums_lines = []
for arcname, filepath in files_to_pack:
    if not os.path.exists(filepath):
        raise FileNotFoundError(f"Missing file: {filepath}")
    with open(filepath, "rb") as f:
        sha = hashlib.sha256(f.read()).hexdigest()
    checksums_lines.append(f"{sha}  {arcname}")

checksums_content = "\n".join(checksums_lines) + "\n"
sha256sums_path = os.path.join(STAGE6_CORRECTED_DIR, "SHA256SUMS.txt")
with open(sha256sums_path, "w", encoding="utf-8") as f:
    f.write(checksums_content)

files_to_pack.append(("SHA256SUMS.txt", sha256sums_path))

# Build ZIP
if os.path.exists(OUTPUT_ZIP):
    os.remove(OUTPUT_ZIP)

with zipfile.ZipFile(OUTPUT_ZIP, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for arcname, filepath in files_to_pack:
        zf.write(filepath, arcname)

# Compute ZIP checksum
with open(OUTPUT_ZIP, "rb") as f:
    zip_bytes = f.read()
    zip_sha = hashlib.sha256(zip_bytes).hexdigest()
    zip_size = len(zip_bytes)

print(f"Archive: {OUTPUT_ZIP}")
print(f"Size: {zip_size} bytes")
print(f"SHA-256: {zip_sha}")
print("\nContents and checksums:")
for line in checksums_lines:
    print("  " + line)
