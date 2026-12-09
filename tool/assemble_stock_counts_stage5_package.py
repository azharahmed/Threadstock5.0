#!/usr/bin/env python3
import difflib
import hashlib
import os
import shutil
import subprocess
import zipfile
from datetime import datetime, timezone

def sha256_file(filepath):
    h = hashlib.sha256()
    with open(filepath, 'rb') as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()

def main():
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    stage5_dir = os.path.join(repo_root, "review_packages", "stock_counts", "stage5")
    package_root = os.path.join(stage5_dir, "package_contents_rev4")
    
    if os.path.exists(package_root):
        shutil.rmtree(package_root)
    os.makedirs(package_root, exist_ok=True)

    diffs_dir = os.path.join(package_root, "diffs")
    source_dir = os.path.join(package_root, "source")
    tests_dir = os.path.join(package_root, "tests")
    evidence_dir = os.path.join(package_root, "evidence")
    docs_dir = os.path.join(package_root, "docs")
    
    for d in [diffs_dir, source_dir, tests_dir, evidence_dir, docs_dir]:
        os.makedirs(d, exist_ok=True)

    # 1. Export diffs against HEAD for tracked files
    tracked_diffs = [
        ("stock_count_repository.dart", "lib/features/inventory/data/stock_count_repository.dart"),
        ("active_stock_count_view.dart", "lib/features/inventory/presentation/widgets/active_stock_count_view.dart"),
        ("stock_count_reconciliation_view.dart", "lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart"),
    ]

    for filename, rel_path in tracked_diffs:
        diff_path = os.path.join(diffs_dir, f"{filename}.diff")
        res = subprocess.run(
            ["git", "diff", "HEAD", "--", rel_path],
            cwd=repo_root,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            shell=True,
        )
        with open(diff_path, "w", encoding="utf-8") as f:
            f.write(res.stdout)

    all_diff_path = os.path.join(diffs_dir, "all_stage5_rev4_changes.patch")
    res_all = subprocess.run(
        ["git", "diff", "HEAD", "--",
         "lib/features/inventory/data/stock_count_repository.dart",
         "lib/features/inventory/presentation/widgets/active_stock_count_view.dart",
         "lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart"],
        cwd=repo_root,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=True,
    )
    with open(all_diff_path, "w", encoding="utf-8") as f:
        f.write(res_all.stdout)

    # 2. Export focused revision diffs (Rev 3 vs Rev 4) by extracting Rev 3 from preserved zip
    rev3_zip_path = os.path.join(stage5_dir, "stock_counts_stage5_review_package_rev3.zip")
    if os.path.exists(rev3_zip_path):
        with zipfile.ZipFile(rev3_zip_path, 'r') as z:
            rev_diff_mappings = [
                ("active_stock_count_view.dart", "source/active_stock_count_view.dart", "lib/features/inventory/presentation/widgets/active_stock_count_view.dart"),
                ("stock_count_reconciliation_view.dart", "source/stock_count_reconciliation_view.dart", "lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart"),
                ("stock_count_repository.dart", "source/stock_count_repository.dart", "lib/features/inventory/data/stock_count_repository.dart"),
                ("stock_counts_stage5_no_fake_success_test.dart", "tests/stock_counts_stage5_no_fake_success_test.dart", "test/stock_counts_stage5_no_fake_success_test.dart"),
            ]
            all_rev_diffs = []
            for diff_name, zip_internal_path, repo_rel_path in rev_diff_mappings:
                if zip_internal_path in z.namelist():
                    rev3_content = z.read(zip_internal_path).decode('utf-8').splitlines(keepends=True)
                    repo_full_path = os.path.join(repo_root, repo_rel_path)
                    with open(repo_full_path, 'r', encoding='utf-8') as f:
                        rev4_content = f.readlines()
                    diff_lines = list(difflib.unified_diff(
                        rev3_content,
                        rev4_content,
                        fromfile=f"a/{diff_name} (Rev 3)",
                        tofile=f"b/{diff_name} (Rev 4)",
                    ))
                    diff_out_path = os.path.join(diffs_dir, f"rev3_to_rev4_{diff_name}.diff")
                    with open(diff_out_path, 'w', encoding='utf-8') as out_f:
                        out_f.writelines(diff_lines)
                    all_rev_diffs.extend(diff_lines)
            
            all_rev_diff_path = os.path.join(diffs_dir, "all_rev3_to_rev4_changes.patch")
            with open(all_rev_diff_path, 'w', encoding='utf-8') as out_f:
                out_f.writelines(all_rev_diffs)

    # 3. Copy source files
    source_files = [
        ("stock_count_repository.dart", "lib/features/inventory/data/stock_count_repository.dart"),
        ("active_stock_count_view.dart", "lib/features/inventory/presentation/widgets/active_stock_count_view.dart"),
        ("stock_count_reconciliation_view.dart", "lib/features/inventory/presentation/widgets/stock_count_reconciliation_view.dart"),
    ]
    for filename, rel_path in source_files:
        src = os.path.join(repo_root, rel_path)
        dst = os.path.join(source_dir, filename)
        shutil.copy2(src, dst)

    # 4. Copy tests
    for t in [
        "stock_counts_stage5_no_fake_success_test.dart",
        "stock_counts_stage1_contract_test.dart",
        "stock_counts_stage3_correct_states_test.dart",
        "stock_counts_stage4_persistence_test.dart",
    ]:
        src = os.path.join(repo_root, "test", t)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(tests_dir, t))

    # 5. Copy evidence
    orig_evidence = os.path.join(stage5_dir, "evidence")
    if os.path.exists(orig_evidence):
        for item in sorted(os.listdir(orig_evidence)):
            s = os.path.join(orig_evidence, item)
            d = os.path.join(evidence_dir, item)
            if os.path.isfile(s):
                shutil.copy2(s, d)

    # 6. Copy docs
    req_map = os.path.join(stage5_dir, "REQUIREMENT_TO_TEST_MAPPING.md")
    if os.path.exists(req_map):
        shutil.copy2(req_map, os.path.join(docs_dir, "REQUIREMENT_TO_TEST_MAPPING.md"))
    findings = os.path.join(stage5_dir, "STAGE5_NO_FAKE_SUCCESS_FINDINGS_AND_PLAN.md")
    if os.path.exists(findings):
        shutil.copy2(findings, os.path.join(docs_dir, "STAGE5_NO_FAKE_SUCCESS_FINDINGS_AND_PLAN.md"))

    # 7. Generate MANIFEST.txt
    now_utc = datetime.now(timezone.utc).isoformat()
    manifest_lines = []
    manifest_lines.append("================================================================================")
    manifest_lines.append("Module 08 Stage 5: No Fake Success - Review Package SHA-256 Checksum Manifest (Revision 4)")
    manifest_lines.append(f"Generated at: {now_utc}")
    manifest_lines.append("Status: PENDING INDEPENDENT REVIEW (7/11 modules, 46/66 gates accepted)")
    manifest_lines.append("Environment: Offline QA - Zero Live Mutations / Zero App Launches")
    manifest_lines.append("Preserved Prior Archives:")
    manifest_lines.append("  - stock_counts_stage5_review_package.zip (c390234dbbb103629aa1515d3c3f5b483f731bae421df338e634827b444c8552)")
    manifest_lines.append("  - stock_counts_stage5_review_package_rev2.zip (6088d568a01c6de1ac31ec9510dab1b75f5cd6cd0e80c08702583cea766b2f7d)")
    manifest_lines.append("  - stock_counts_stage5_review_package_rev3.zip (f26fb98218e8e4759679bad3291b7beabb2222822021cb4cd8357275e3fe7201)")
    manifest_lines.append("================================================================================\n")
    manifest_lines.append(f"{'SHA-256 Checksum':<66} {'File Path'}")
    manifest_lines.append(f"{'-'*64:<66} {'-'*40}")

    for root, dirs, files in os.walk(package_root):
        dirs.sort()
        for f in sorted(files):
            full_path = os.path.join(root, f)
            rel_path = os.path.relpath(full_path, package_root)
            csum = sha256_file(full_path)
            manifest_lines.append(f"{csum:<66} {rel_path.replace(os.sep, '/')}")

    manifest_path = os.path.join(package_root, "MANIFEST.txt")
    with open(manifest_path, "w", encoding="utf-8") as f:
        f.write("\n".join(manifest_lines) + "\n")

    # 8. Zip package as Rev 4 archive
    zip_path = os.path.join(stage5_dir, "stock_counts_stage5_review_package_rev4.zip")
    if os.path.exists(zip_path):
        os.remove(zip_path)

    with zipfile.ZipFile(zip_path, 'w', zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(package_root):
            dirs.sort()
            for f in sorted(files):
                full_path = os.path.join(root, f)
                arc_name = os.path.relpath(full_path, package_root)
                z.write(full_path, arc_name)

    zip_hash = sha256_file(zip_path)
    print(f"\n================================================================================")
    print(f"Archive Created: {zip_path}")
    print(f"Archive SHA-256: {zip_hash}")
    print(f"================================================================================")

    # Write archive checksum record for Rev 4
    chk_record = os.path.join(stage5_dir, "ARCHIVE_CHECKSUM_REV4.txt")
    with open(chk_record, "w", encoding="utf-8") as f:
        f.write(f"Archive: stock_counts_stage5_review_package_rev4.zip\n")
        f.write(f"SHA-256: {zip_hash}\n")
        f.write(f"Timestamp: {now_utc}\n")
        f.write(f"Status: PENDING INDEPENDENT REVIEW\n")
        f.write(f"Preserved Original: stock_counts_stage5_review_package.zip (c390234dbbb103629aa1515d3c3f5b483f731bae421df338e634827b444c8552)\n")
        f.write(f"Preserved Rev 2: stock_counts_stage5_review_package_rev2.zip (6088d568a01c6de1ac31ec9510dab1b75f5cd6cd0e80c08702583cea766b2f7d)\n")
        f.write(f"Preserved Rev 3: stock_counts_stage5_review_package_rev3.zip (f26fb98218e8e4759679bad3291b7beabb2222822021cb4cd8357275e3fe7201)\n")

if __name__ == "__main__":
    main()
