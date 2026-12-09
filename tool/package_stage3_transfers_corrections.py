import os
import sys
import hashlib
import json
import zipfile
from datetime import datetime, timezone

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, 'rb') as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

target_dir = r"D:\Threadstock5.0\review_packages\transfers\stage3\20261017_152500"
repo_root = r"D:\Threadstock5.0"

# Files to manifest
source_files = [
    "lib/features/transfers/data/transfers_repository.dart",
    "lib/features/transfers/presentation/pages/transfers_page.dart",
    "lib/features/transfers/presentation/widgets/dispatch_transfer_view.dart",
    "lib/features/transfers/presentation/widgets/new_stock_transfer_view.dart",
    "lib/features/transfers/presentation/widgets/receive_transfer_view.dart",
    "lib/features/transfers/presentation/widgets/receiving_queue_view.dart",
    "lib/features/transfers/presentation/widgets/transfer_order_detail_view.dart",
    "test/transfers_stage3_correct_states_test.dart",
    "test/transfers_stage2_real_actions_test.dart"
]

manifest_files = {}

for rel_path in source_files:
    full_path = os.path.join(repo_root, rel_path.replace("/", os.sep))
    if os.path.exists(full_path):
        manifest_files[rel_path] = {
            "sha256": sha256_file(full_path),
            "size_bytes": os.path.getsize(full_path),
            "type": "source"
        }

log_files = [
    "verification_flutter_analyze.log",
    "verification_transfers_stage3.log",
    "verification_regression_suites.log",
    "transfers_stage3_bounded_corrections.patch",
    "STAGE3_TRANSFERS_REPORT.md"
]

for log_name in log_files:
    full_path = os.path.join(target_dir, log_name)
    if os.path.exists(full_path):
        manifest_files[log_name] = {
            "sha256": sha256_file(full_path),
            "size_bytes": os.path.getsize(full_path),
            "type": "artifact"
        }

manifest = {
    "module": "transfers",
    "stage": 3,
    "stage_title": "Transfers Stage 3: Correct States (Bounded Corrections)",
    "timestamp_utc": datetime.now(timezone.utc).isoformat(),
    "accepted_progress": "38/66 (In Progress - pending evidence)",
    "invariants_preserved": {
        "no_database_mutations": True,
        "no_schema_migrations": True,
        "no_fixture_runs": True,
        "retained_runs_preserved": [
            "eded8c18",
            "7781abac"
        ],
        "pilot_baseline_invariant": "19 trf, 47 ledg, 22 po, 1 sup, 1 sale, 1 cust, 1 ret, Silk Trench 95:15",
        "stage_4_started": False
    },
    "defects_resolved_count": 12,
    "test_results": {
        "flutter_analyze": {
            "exit_code": 0,
            "status": "PASS (0 issues)"
        },
        "stage3_tests": {
            "exit_code": 0,
            "total_tests": 31,
            "passed": 31,
            "failed": 0
        },
        "regression_suites": {
            "exit_code": 0,
            "total_tests": 65,
            "passed": 65,
            "failed": 0
        }
    },
    "files": manifest_files
}

manifest_path = os.path.join(target_dir, "manifest.json")
with open(manifest_path, "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2)

print("Generated manifest.json")

# Create zip archive
zip_filename = os.path.join(target_dir, "stage3_transfers_bounded_corrections_review.zip")
zip_items = [
    "transfers_stage3_bounded_corrections.patch",
    "verification_flutter_analyze.log",
    "verification_transfers_stage3.log",
    "verification_regression_suites.log",
    "STAGE3_TRANSFERS_REPORT.md",
    "manifest.json"
]

with zipfile.ZipFile(zip_filename, "w", zipfile.ZIP_DEFLATED) as z:
    for item in zip_items:
        src = os.path.join(target_dir, item)
        if os.path.exists(src):
            z.write(src, arcname=item)
            print(f"Added to zip: {item}")

print("Created zip archive:", zip_filename)

# Generate SHA256SUMS.txt
sha256sums_path = os.path.join(target_dir, "SHA256SUMS.txt")
with open(sha256sums_path, "w", encoding="utf-8") as out:
    for fname in sorted(os.listdir(target_dir)):
        if fname == "SHA256SUMS.txt":
            continue
        fpath = os.path.join(target_dir, fname)
        if os.path.isfile(fpath):
            digest = sha256_file(fpath)
            out.write(f"{digest}  {fname}\n")

print("Generated SHA256SUMS.txt")
