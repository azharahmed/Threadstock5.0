import os
import hashlib

BUNDLE_DIR = r"d:\Threadstock5.0\review_packages\insights\stage6\tier_a_review_bundle"

def get_sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

lines = []
lines.append("# ==============================================================================")
lines.append("# THREADSTOCK 5.0 — MODULE 09 STAGE 6 TIER A SHA256 MANIFEST")
lines.append("# Generated: 2026-10-28")
lines.append("# ==============================================================================")
lines.append("")

# 1. Bundle documentation and review artifacts
lines.append("# --- Tier A Review Bundle Artifacts ---")
bundle_files = [
    "STAGE6_TIER_A_VERIFICATION_SUMMARY.md",
    "REQUIREMENT_TO_TEST_MAPPING.md",
    "TEST_EXECUTION_LOGS.txt",
    "FOCUSED_DIFF.patch",
]
for fname in bundle_files:
    p = os.path.join(BUNDLE_DIR, fname)
    if os.path.exists(p):
        lines.append(f"{get_sha256(p)}  tier_a_review_bundle/{fname}")

lines.append("")
lines.append("# --- Changed Sources & Tests (in bundle) ---")
changed_dir = os.path.join(BUNDLE_DIR, "changed_sources_and_tests")
if os.path.exists(changed_dir):
    for fname in sorted(os.listdir(changed_dir)):
        p = os.path.join(changed_dir, fname)
        if os.path.isfile(p):
            lines.append(f"{get_sha256(p)}  tier_a_review_bundle/changed_sources_and_tests/{fname}")

lines.append("")
lines.append("# --- Active Production Source Files (workspace) ---")
active_modified = [
    r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\weekly_sales_summary_view.dart",
    r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\report_studio_view.dart",
    r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\dead_stock_view.dart",
    r"d:\Threadstock5.0\lib\features\ai_studio\presentation\widgets\demand_forecast_view.dart",
    r"d:\Threadstock5.0\lib\features\ai_studio\presentation\widgets\proposal_detail_view.dart",
    r"d:\Threadstock5.0\test\insights_stage6_tier_a_offline_ui_test.dart",
]
for p in active_modified:
    if os.path.exists(p):
        rel = os.path.relpath(p, r"d:\Threadstock5.0").replace("\\", "/")
        lines.append(f"{get_sha256(p)}  {rel}")

lines.append("")
lines.append("# --- Reference Accepted Sources from Prior Stages (Unchanged) ---")
reference_unchanged = [
    r"d:\Threadstock5.0\lib\features\insights\data\insights_repository.dart",
    r"d:\Threadstock5.0\lib\features\insights\data\insights_snapshot_store.dart",
    r"d:\Threadstock5.0\lib\features\insights\data\insights_snapshot_access.dart",
    r"d:\Threadstock5.0\lib\features\insights\domain\models\insights_models.dart",
    r"d:\Threadstock5.0\lib\features\ai_studio\data\demand_forecast_repository.dart",
    r"d:\Threadstock5.0\lib\features\ai_studio\presentation\widgets\ai_actions_view.dart",
    r"d:\Threadstock5.0\lib\features\ai_studio\presentation\widgets\ai_history_view.dart",
    r"d:\Threadstock5.0\lib\features\insights\presentation\pages\insights_page.dart",
    r"d:\Threadstock5.0\lib\features\ai_studio\presentation\pages\ai_studio_page.dart",
    r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\schedule_automated_report_dialog.dart",
    r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\location_comparison_view.dart",
    r"d:\Threadstock5.0\lib\features\insights\presentation\widgets\profitability_analysis_view.dart",
]
for p in reference_unchanged:
    if os.path.exists(p):
        rel = os.path.relpath(p, r"d:\Threadstock5.0").replace("\\", "/")
        lines.append(f"{get_sha256(p)}  {rel}")

manifest_path = os.path.join(BUNDLE_DIR, "SHA256SUMS.txt")
with open(manifest_path, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")

print(f"Generated {manifest_path}")
print(f"Total entries: {len([l for l in lines if l and not l.startswith('#')])}")
