import json
import hashlib
import os

repo_root = r"D:\Threadstock5.0"
launcher_dir = os.path.join(repo_root, "review_packages", "insights", "stage6", "tier_b_staged_launcher_20261103_233000")
cand_path = os.path.join(launcher_dir, "CANDIDATE_LAUNCH_AUTHORIZATION_RECORD.json")
auth_path = os.path.join(launcher_dir, "LAUNCH_AUTHORIZATION_RECORD_ATTENDED.json")

with open(cand_path, "r", encoding="utf-8") as f:
    data = json.load(f)

# Modify for authorized single attended attempt
data["record_version"] = "1.0-authorized-attended-walkthrough"
data["generated_at_utc"] = "2026-11-03T18:15:00Z"
data["review_reference"] = "Revision 233000 package approval & operator-attended Windows walkthrough"

data["governance_ledger"]["status"] = "launch_authorized_attended_walkthrough_stage6_pending"
data["governance_ledger"]["approved"] = False
data["governance_ledger"]["stage_gates"] = "53/66"
data["governance_ledger"]["completed_modules"] = "8/11"

data["stage6_acceptance"]["approved"] = False
data["stage6_acceptance"]["status"] = "pending_native_acceptance"
data["stage6_acceptance"]["notes"] = "Stage 6 native acceptance remains strictly pending independent operator review and walkthrough evaluation. Attended launch authorization does not grant Stage 6 acceptance."

data["launch_authorization"] = {
    "status": "authorized_bounded_local_walkthrough_attended",
    "approved": True,
    "executable": True,
    "approval_authority": "INDEPENDENT_OPERATOR_REVIEW_REVISION_233000_ATTENDED",
    "scope": "single_guarded_local_qa_native_walkthrough_attended",
    "notes": "Separately authorized for one operator-attended guarded local QA native walkthrough. Allows interactive owner sign-in via 'Sign out and return to login' under verification mode guards without credential logging or token refresh relaxation. Does not advance ledger or grant Stage 6 acceptance.",
    "attended_operator": "azhar\\admin",
    "interactive_session_id": 1,
    "desktop_state": "active_unlocked_console"
}

data["reviewed_evidence_packages"]["reviewed_launcher_package_zip"] = {
    "relative_path": "review_packages/insights/stage6/tier_b_staged_launcher_20261103_233000.zip",
    "sha256": "1774a357f9b4bc894285c06bb24788985c0caabeeaab7b1edb987bfedacd6c28",
    "size_bytes": 203613,
    "classification": "reviewed_staged_launcher_package"
}

# Ensure dependency paths resolve to reviewed files
cap_script = os.path.join(launcher_dir, "scripts", "capture_stage6_tier_b_screenshots.ps1")
sql_probe = os.path.join(launcher_dir, "sql", "PROPOSED_TIER_B_READONLY_PROBE.sql")

data["executable_dependencies"]["capture_helper"] = {
    "relative_path": "review_packages/insights/stage6/tier_b_staged_launcher_20261103_233000/scripts/capture_stage6_tier_b_screenshots.ps1",
    "sha256": hashlib.sha256(open(cap_script, "rb").read()).hexdigest(),
    "classification": "reviewed_client_only_capture_script"
}
data["executable_dependencies"]["sql_probe"] = {
    "relative_path": "review_packages/insights/stage6/tier_b_staged_launcher_20261103_233000/sql/PROPOSED_TIER_B_READONLY_PROBE.sql",
    "sha256": hashlib.sha256(open(sql_probe, "rb").read()).hexdigest(),
    "classification": "reviewed_readonly_sql_probe"
}

with open(auth_path, "w", encoding="utf-8", newline="\n") as f:
    json.dump(data, f, indent=2)

print("Written:", auth_path)
print("SHA-256:", hashlib.sha256(open(auth_path, "rb").read()).hexdigest())

