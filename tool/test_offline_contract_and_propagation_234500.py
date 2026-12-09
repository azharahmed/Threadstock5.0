import os
import sys
import json
import base64
import time
import shutil
import hashlib
import subprocess
from pathlib import Path

REPO_ROOT = Path("d:/Threadstock5.0")
PACKAGE_DIR = REPO_ROOT / "review_packages/transfers/stage4/20261018_234500"
TEST_LOGS_DIR = PACKAGE_DIR / "test_logs"
TEST_LOGS_DIR.mkdir(parents=True, exist_ok=True)

PROPOSED_HARNESS = PACKAGE_DIR / "transfers_stage4_live_harness.proposed.dart"
PROPOSED_LAUNCHER = PACKAGE_DIR / "launch_stage4_live_qa.proposed.ps1"

FLUTTER_EXE = shutil.which("flutter") or "flutter.bat"

OWNER_USER_ID = "b5859677-b28c-4154-8f10-444b2232770c"

def make_dummy_token():
    header = base64.urlsafe_b64encode(json.dumps({"alg": "HS256", "typ": "JWT"}).encode()).decode().rstrip("=")
    payload = base64.urlsafe_b64encode(json.dumps({
        "sub": OWNER_USER_ID,
        "role": "authenticated",
        "exp": int(time.time()) + 3600
    }).encode()).decode().rstrip("=")
    signature = "offline_mock_signature"
    return f"{header}.{payload}.{signature}"

results = []

def run_flutter_test_case(test_id, name, test_case, expected_exit_code, custom_assertions=None):
    print(f"\n========================================================")
    print(f"RUNNING FLUTTER TEST: [{test_id}] {name}")
    print(f"========================================================")

    out_dir = TEST_LOGS_DIR / test_id
    out_dir.mkdir(parents=True, exist_ok=True)

    cmd = [
        FLUTTER_EXE, "test", str(PROPOSED_HARNESS),
        f"--dart-define=OFFLINE_TEST_CASE={test_case}",
        f"--dart-define=OUTPUT_DIR={out_dir.relative_to(REPO_ROOT).as_posix()}"
    ]

    start_t = time.time()
    proc = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, encoding="utf-8", errors="replace", shell=True)
    duration = time.time() - start_t

    raw_output_path = out_dir / f"{test_id}_raw_output.txt"
    with open(raw_output_path, "w", encoding="utf-8") as f:
        f.write(f"COMMAND: {' '.join(cmd)}\n")
        f.write(f"EXIT CODE: {proc.returncode}\n")
        f.write(f"DURATION: {duration:.2f}s\n\n")
        f.write("--- STDOUT ---\n")
        f.write(proc.stdout)
        f.write("\n--- STDERR ---\n")
        f.write(proc.stderr)

    passed = (proc.returncode == expected_exit_code)
    assertion_errors = []

    # Run custom structural assertions beyond just exit code
    if custom_assertions:
        try:
            custom_assertions(out_dir, proc.stdout, proc.stderr, assertion_errors)
        except Exception as e:
            assertion_errors.append(f"Assertion exception: {e}")

    if assertion_errors:
        passed = False

    manifest_data = None
    manifest_file = out_dir / "evidence_manifest.json"
    if manifest_file.exists():
        try:
            with open(manifest_file, "r", encoding="utf-8") as mf:
                manifest_data = json.load(mf)
        except Exception:
            pass

    evidence_found = {
        "scenario_audit": (out_dir / "scenario_audit.json").exists(),
        "execution_log": (out_dir / "harness_execution_log.json").exists(),
        "manifest": manifest_file.exists(),
        "has_evidence_failure": manifest_data.get("has_evidence_failure") if manifest_data else None
    }

    print(f"Exit code: {proc.returncode} (expected: {expected_exit_code})")
    print(f"Assertion errors: {assertion_errors if assertion_errors else 'None'}")
    print(f"Test Result: {'PASS' if passed else 'FAIL'}")

    res = {
        "test_id": test_id,
        "type": "flutter_subprocess",
        "name": name,
        "command": " ".join(cmd),
        "actual_exit_code": proc.returncode,
        "expected_exit_code": expected_exit_code,
        "passed": passed,
        "assertion_errors": assertion_errors,
        "duration_sec": round(duration, 2),
        "evidence_retained": evidence_found,
        "raw_log": str(raw_output_path.relative_to(PACKAGE_DIR).as_posix())
    }
    results.append(res)
    return res

# -----------------------------------------------------------------------------
# Part A: Distinct Flutter Subprocess Tests with Tight Assertions
# -----------------------------------------------------------------------------

# Case 1 Assertions: Client guard rejection, 0 downstream calls
def assert_case1(out_dir, stdout, stderr, errs):
    log_file = out_dir / "harness_execution_log.json"
    if log_file.exists():
        with open(log_file, "r", encoding="utf-8") as f:
            content = f.read().strip()
            if content and content != "[]":
                try:
                    entries = json.loads(content)
                    if any("CALL_FORWARDED" in str(e) for e in entries):
                        errs.append("Downstream call forwarded despite missing product_name")
                except Exception:
                    pass
    if "strictly rejected missing product_name with zero downstream calls" not in stdout:
        errs.append("Missing client rejection confirmation in stdout")

run_flutter_test_case(
    test_id="flutter_case1_client_guard_missing_product_name",
    name="Client-Side Missing product_name Guard Rejection (Zero Downstream Calls)",
    test_case="client_guard_missing_product_name",
    expected_exit_code=0,
    custom_assertions=assert_case1
)

# Case 2 Assertions: Downstream 23502, exactly 1 create call, 0 subsequent mutations, definitely_rejected journal
def assert_case2(out_dir, stdout, stderr, errs):
    # Check journal status
    journal_file = out_dir / "retained_journal.json"
    if not journal_file.exists():
        errs.append("retained_journal.json missing")
    else:
        with open(journal_file, "r", encoding="utf-8") as f:
            jdata = json.load(f)
            create_op = jdata.get("pending_create_lifecycle_1")
            if not create_op:
                errs.append("pending_create_lifecycle_1 not found in journal")
            else:
                status = create_op.get("status")
                if status != "definitely_rejected":
                    errs.append(f"Journal status is '{status}' (expected 'definitely_rejected')")
                err_details = str(create_op.get("errorDetails", ""))
                if "23502" not in err_details and "violates not-null" not in err_details:
                    errs.append(f"errorDetails '{err_details}' does not record 23502 not-null violation")

    # Check execution log for exactly 1 create call and 0 subsequent mutations
    log_file = out_dir / "harness_execution_log.json"
    if not log_file.exists():
        errs.append("harness_execution_log.json missing")
    else:
        with open(log_file, "r", encoding="utf-8") as f:
            logs = json.load(f)
            fatal_entries = [e for e in logs if e.get("phase") == "CRITICAL_RUNNER_FAILURE"]
            if not fatal_entries:
                errs.append("No CRITICAL_RUNNER_FAILURE phase recorded in execution log")
            else:
                msg = fatal_entries[0].get("message", "")
                if "23502" not in msg and "violates not-null" not in msg:
                    errs.append(f"CRITICAL_RUNNER_FAILURE message '{msg}' missing 23502 reference")

            # Subsequent mutations must not be dispatched
            for invalid_phase in ["SCENARIO_1_STEP_2", "SCENARIO_1_STEP_3", "SCENARIO_1_STEP_4", "SCENARIO_1_STEP_5", "SCENARIO_1_STEP_6"]:
                if any(e.get("phase") == invalid_phase for e in logs):
                    errs.append(f"Subsequent mutation phase {invalid_phase} was dispatched after 23502 failure")

run_flutter_test_case(
    test_id="flutter_case2_downstream_23502_live_branch",
    name="Downstream PostgrestException 23502 Through Live Control-Flow Branch",
    test_case="downstream_23502_live_branch",
    expected_exit_code=1,
    custom_assertions=assert_case2
)

# Case 3 Assertions: Auth failure through live branch
def assert_case3(out_dir, stdout, stderr, errs):
    log_file = out_dir / "harness_execution_log.json"
    if not log_file.exists():
        errs.append("harness_execution_log.json missing")
    else:
        with open(log_file, "r", encoding="utf-8") as f:
            logs = json.load(f)
            auth_fatal = [e for e in logs if e.get("phase") in ["AUTH_FAILED", "SECURITY_FATAL", "CRITICAL_RUNNER_FAILURE"]]
            if not auth_fatal:
                errs.append("No authentication failure phase recorded in log")
            if any(e.get("phase", "").startswith("SCENARIO_1_STEP_") for e in logs):
                errs.append("Mutation steps dispatched despite auth failure")

run_flutter_test_case(
    test_id="flutter_case3_auth_failure_live_branch",
    name="Authentication Failure Through Live Control-Flow Branch",
    test_case="auth_failure_live_branch",
    expected_exit_code=1,
    custom_assertions=assert_case3
)

# Case 4 Assertions: Preflight failure through live branch
def assert_case4(out_dir, stdout, stderr, errs):
    log_file = out_dir / "harness_execution_log.json"
    if not log_file.exists():
        errs.append("harness_execution_log.json missing")
    else:
        with open(log_file, "r", encoding="utf-8") as f:
            logs = json.load(f)
            preflight_fatal = [e for e in logs if e.get("phase") in ["FATAL", "PREFLIGHT_FAILED", "CRITICAL_RUNNER_FAILURE"] and "preflight" in (str(e.get("message", "")) + str(e.get("phase", ""))).lower()]
            if not preflight_fatal:
                errs.append("No preflight failure phase recorded in log")
            if any(e.get("phase", "").startswith("SCENARIO_1_STEP_") for e in logs):
                errs.append("Mutation steps dispatched despite preflight failure")

run_flutter_test_case(
    test_id="flutter_case4_preflight_failure_live_branch",
    name="Preflight Failure Through Live Control-Flow Branch",
    test_case="preflight_failure_live_branch",
    expected_exit_code=1,
    custom_assertions=assert_case4
)

# Case 5 Assertions: Export failure after mocked lifecycle
def assert_case5(out_dir, stdout, stderr, errs):
    manifest_file = out_dir / "evidence_manifest.json"
    if not manifest_file.exists():
        errs.append("evidence_manifest.json missing")
    else:
        with open(manifest_file, "r", encoding="utf-8") as f:
            m = json.load(f)
            if m.get("has_evidence_failure") is not True:
                errs.append("has_evidence_failure is not true in manifest")
            if not m.get("export_error"):
                errs.append("export_error missing from manifest")

run_flutter_test_case(
    test_id="flutter_case5_export_failure_after_mocked_lifecycle",
    name="Evidence Retention Failure Failing Closed After Successful Mocked Lifecycle",
    test_case="export_failure_after_mocked_lifecycle",
    expected_exit_code=1,
    custom_assertions=assert_case5
)

# Case 6 Assertions: Complete mocked lifecycle success
def assert_case6(out_dir, stdout, stderr, errs):
    manifest_file = out_dir / "evidence_manifest.json"
    if not manifest_file.exists():
        errs.append("evidence_manifest.json missing")
    else:
        with open(manifest_file, "r", encoding="utf-8") as f:
            m = json.load(f)
            if m.get("has_evidence_failure") is not False:
                errs.append("has_evidence_failure is not false in manifest")
            j_sum = m.get("journal", {}).get("checksum", "")
            g_sum = m.get("guard_state", {}).get("checksum", "")
            if len(j_sum) != 64 or len(g_sum) != 64:
                errs.append("Invalid manifest checksums")

    audit_file = out_dir / "scenario_audit.json"
    if not audit_file.exists():
        errs.append("scenario_audit.json missing")
    else:
        with open(audit_file, "r", encoding="utf-8") as f:
            a = json.load(f)
            scenarios = a.get("scenarios", [])
            if len(scenarios) != 1 or scenarios[0].get("status") != "PASS":
                errs.append("scenario_audit does not record exactly 1 PASS scenario")

run_flutter_test_case(
    test_id="flutter_case6_complete_mocked_lifecycle_success",
    name="Complete Successful Mocked Lifecycle Scenario",
    test_case="complete_mocked_lifecycle_success",
    expected_exit_code=0,
    custom_assertions=assert_case6
)

# -----------------------------------------------------------------------------
# Part B: Launcher PowerShell Subprocess Tests (Targeting Evidence Elements)
# -----------------------------------------------------------------------------
def run_launcher_test(test_id, name, ps_body, expected_launcher_exit, expected_has_success, expected_has_fail, assertion_validator=None):
    print(f"\n========================================================")
    print(f"RUNNING LAUNCHER TEST: [{test_id}] {name}")
    print(f"========================================================")

    case_dir = TEST_LOGS_DIR / test_id
    case_dir.mkdir(parents=True, exist_ok=True)

    dummy_token = make_dummy_token()

    ps_script = f"""
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'
Set-Location 'D:\\Threadstock5.0'
Add-Type -AssemblyName System.Net.Http

Add-Type -TypeDefinition @'
using System;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

public class MockLauncherHandler_{test_id} : HttpMessageHandler {{
    public string MockSub = "b5859677-b28c-4154-8f10-444b2232770c";
    public string MockEmail = "owner@pilot.local";
    public string AccessToken = "";

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) {{
        HttpResponseMessage resp = new HttpResponseMessage(HttpStatusCode.OK);
        string userJson = "{{\\"id\\":\\"" + MockSub + "\\",\\"email\\":\\"" + MockEmail + "\\"}}";
        string body = "{{\\"access_token\\":\\"" + AccessToken + "\\",\\"token_type\\":\\"bearer\\",\\"expires_in\\":3600,\\"user\\":" + userJson + "}}";
        resp.Content = new StringContent(body, Encoding.UTF8, "application/json");
        return Task.FromResult(resp);
    }}
}}
'@ -ReferencedAssemblies System.Net.Http

$mockHandler = New-Object MockLauncherHandler_{test_id}
$mockHandler.AccessToken = '{dummy_token}'
$injectedPwd = ConvertTo-SecureString "dummy_password" -AsPlainText -Force
$injectedAnalyze = {{ Write-Host "[OK] Mock analyze passed cleanly." }}

{ps_body}
"""

    ps_script_path = case_dir / f"{test_id}.ps1"
    with open(ps_script_path, "w", encoding="utf-8") as f:
        f.write(ps_script)

    start_t = time.time()
    proc = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ps_script_path)], cwd=REPO_ROOT, capture_output=True, encoding="utf-8", errors="replace")
    duration = time.time() - start_t

    stdout_path = case_dir / "launcher_stdout.txt"
    stderr_path = case_dir / "launcher_stderr.txt"
    with open(stdout_path, "w", encoding="utf-8") as f:
        f.write(proc.stdout)
    with open(stderr_path, "w", encoding="utf-8") as f:
        f.write(proc.stderr)

    actual_launcher_exit = proc.returncode
    has_success = "[SUCCESS]" in proc.stdout
    has_fail = "[FAIL]" in proc.stdout

    passed = (
        actual_launcher_exit == expected_launcher_exit and
        has_success == expected_has_success and
        has_fail == expected_has_fail
    )
    assertion_errors = []
    if assertion_validator:
        try:
            assertion_validator(proc.stdout, proc.stderr, assertion_errors)
        except Exception as e:
            assertion_errors.append(f"Assertion error: {e}")

    if assertion_errors:
        passed = False

    print(f"Launcher exit code: {actual_launcher_exit} (expected: {expected_launcher_exit})")
    print(f"Contains [SUCCESS]: {has_success} (expected: {expected_has_success})")
    print(f"Contains [FAIL]: {has_fail} (expected: {expected_has_fail})")
    print(f"Assertion errors: {assertion_errors if assertion_errors else 'None'}")
    print(f"Test Result: {'PASS' if passed else 'FAIL'}")

    res = {
        "test_id": test_id,
        "type": "launcher_subprocess",
        "name": name,
        "command": f"powershell -File {ps_script_path.relative_to(REPO_ROOT).as_posix()}",
        "actual_exit_code": actual_launcher_exit,
        "expected_exit_code": expected_launcher_exit,
        "has_success": has_success,
        "expected_has_success": expected_has_success,
        "has_fail": has_fail,
        "expected_has_fail": expected_has_fail,
        "passed": passed,
        "assertion_errors": assertion_errors,
        "duration_sec": round(duration, 2),
        "raw_log": str(stdout_path.relative_to(PACKAGE_DIR).as_posix())
    }
    results.append(res)
    return res

# Base fixture path from flutter_case6 for positive baseline
CASE6_DIR = (TEST_LOGS_DIR / "flutter_case6_complete_mocked_lifecycle_success").as_posix()

# 1. Non-zero Flutter exit
run_launcher_test(
    test_id="launcher_case1_nonzero_flutter_exit",
    name="Launcher Strictly Rejects Non-Zero Flutter Test Exit",
    ps_body=f"""
$injectedFlutter = {{ param($out) Write-Host 'Simulated Flutter Test Failure'; cmd.exe /c "exit 1" }}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=1,
    expected_has_success=False,
    expected_has_fail=True
)

# 2. Corrupted execution log: JSON object instead of array
def assert_log_object(stdout, stderr, errs):
    if "must be a JSON array" not in stdout and "harness_execution_log.json" not in stdout:
        errs.append("Failure reason did not mention that log must be a JSON array")

run_launcher_test(
    test_id="launcher_neg1_corrupted_log_empty_or_object",
    name="Launcher Strictly Rejects Execution Log That Is An Object Instead Of Array",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Get-ChildItem -Path '{CASE6_DIR}' | Copy-Item -Destination $out -Recurse -Force
    Set-Content -Path (Join-Path $out "harness_execution_log.json") '{{"phase":"INVALID_OBJECT"}}'
    Write-Host "Flutter completed with object execution log"
    cmd.exe /c "exit 0"
}}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=1,
    expected_has_success=False,
    expected_has_fail=True,
    assertion_validator=assert_log_object
)

# 3. Corrupted execution log: missing affirmative LIVE_EXECUTION PASS entry
def assert_log_no_completion(stdout, stderr, errs):
    if "affirmative LIVE_EXECUTION PASS" not in stdout:
        errs.append("Failure reason did not mention missing affirmative LIVE_EXECUTION PASS entry")

run_launcher_test(
    test_id="launcher_neg2_corrupted_log_no_completion",
    name="Launcher Strictly Rejects Execution Log Missing Affirmative PASS Completion Entry",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Get-ChildItem -Path '{CASE6_DIR}' | Copy-Item -Destination $out -Recurse -Force
    # Filter out LIVE_EXECUTION pass entry
    $logRaw = Get-Content -Path (Join-Path $out "harness_execution_log.json") -Raw | ConvertFrom-Json
    $filtered = @($logRaw | Where-Object {{ $_.phase -ne "LIVE_EXECUTION" }})
    Set-Content -Path (Join-Path $out "harness_execution_log.json") ($filtered | ConvertTo-Json -Depth 10)
    Write-Host "Flutter completed with execution log lacking affirmative pass entry"
    cmd.exe /c "exit 0"
}}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=1,
    expected_has_success=False,
    expected_has_fail=True,
    assertion_validator=assert_log_no_completion
)

# 4. Corrupted scenario audit: status changed to FAIL (and verify NO .Count exception!)
def assert_audit_fail(stdout, stderr, errs):
    if "status is 'FAIL' (expected PASS)" not in stdout:
        errs.append("Failure reason did not mention scenario status is 'FAIL'")
    if "The property 'Count' cannot be found on this object" in stdout:
        errs.append("Regression: .Count exception was thrown on single object")

run_launcher_test(
    test_id="launcher_neg3_corrupted_audit_non_pass",
    name="Launcher Strictly Rejects Scenario Audit With Non-PASS Status (No .Count Exception)",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Get-ChildItem -Path '{CASE6_DIR}' | Copy-Item -Destination $out -Recurse -Force
    $auditRaw = Get-Content -Path (Join-Path $out "scenario_audit.json") -Raw | ConvertFrom-Json
    $auditRaw.scenarios[0].status = "FAIL"
    Set-Content -Path (Join-Path $out "scenario_audit.json") ($auditRaw | ConvertTo-Json -Depth 10)
    Write-Host "Flutter completed with failed scenario audit status"
    cmd.exe /c "exit 0"
}}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=1,
    expected_has_success=False,
    expected_has_fail=True,
    assertion_validator=assert_audit_fail
)

# 5. Corrupted scenario audit: missing completion details (completed_at & authoritative_reads)
def assert_audit_incomplete(stdout, stderr, errs):
    if "missing started_at or completed_at" not in stdout and "missing authoritative_reads" not in stdout:
        errs.append("Failure reason did not mention missing completion details")

run_launcher_test(
    test_id="launcher_neg4_corrupted_audit_missing_completion_details",
    name="Launcher Strictly Rejects Scenario Audit Missing Completion Timestamps or Reads",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Get-ChildItem -Path '{CASE6_DIR}' | Copy-Item -Destination $out -Recurse -Force
    $auditRaw = Get-Content -Path (Join-Path $out "scenario_audit.json") -Raw | ConvertFrom-Json
    $auditRaw.scenarios[0].completed_at = $null
    Set-Content -Path (Join-Path $out "scenario_audit.json") ($auditRaw | ConvertTo-Json -Depth 10)
    Write-Host "Flutter completed with missing completed_at in audit"
    cmd.exe /c "exit 0"
}}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=1,
    expected_has_success=False,
    expected_has_fail=True,
    assertion_validator=assert_audit_incomplete
)

# 6. Corrupted manifest: has_evidence_failure = true
def assert_manifest_retention_fail(stdout, stderr, errs):
    if "Manifest declares has_evidence_failure = true" not in stdout:
        errs.append("Failure reason did not mention has_evidence_failure = true")

run_launcher_test(
    test_id="launcher_neg5_corrupted_manifest_retention_failure",
    name="Launcher Strictly Rejects Evidence Manifest Declaring Retention Failure",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Get-ChildItem -Path '{CASE6_DIR}' | Copy-Item -Destination $out -Recurse -Force
    $mf = Get-Content -Path (Join-Path $out "evidence_manifest.json") -Raw | ConvertFrom-Json
    $mf.has_evidence_failure = $true
    $mf | Add-Member -NotePropertyName "export_error" -NotePropertyValue "Disk quota exceeded" -Force
    Set-Content -Path (Join-Path $out "evidence_manifest.json") ($mf | ConvertTo-Json -Depth 10)
    Write-Host "Flutter completed with manifest retention failure"
    cmd.exe /c "exit 0"
}}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=1,
    expected_has_success=False,
    expected_has_fail=True,
    assertion_validator=assert_manifest_retention_fail
)

# 7. Corrupted manifest checksum: retained_journal.json modified on disk
def assert_checksum_mismatch(stdout, stderr, errs):
    if "checksum mismatch" not in stdout:
        errs.append("Failure reason did not mention checksum mismatch")

run_launcher_test(
    test_id="launcher_neg6_corrupted_manifest_checksum_mismatch",
    name="Launcher Strictly Rejects Retained Artifact Checksum Mismatch",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Get-ChildItem -Path '{CASE6_DIR}' | Copy-Item -Destination $out -Recurse -Force
    # Append corruption to retained_journal.json
    Add-Content -Path (Join-Path $out "retained_journal.json") "/* CORRUPTED_BYTE */"
    Write-Host "Flutter completed with altered journal checksum"
    cmd.exe /c "exit 0"
}}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=1,
    expected_has_success=False,
    expected_has_fail=True,
    assertion_validator=assert_checksum_mismatch
)

# 8. Inconsistent evidence identity: Audit harness_pid altered to 99999
def assert_identity_mismatch(stdout, stderr, errs):
    if "Harness PID mismatch" not in stdout:
        errs.append("Failure reason did not mention Harness PID mismatch")

run_launcher_test(
    test_id="launcher_neg7_inconsistent_evidence_identity",
    name="Launcher Strictly Rejects Inconsistent Harness PID Across Manifest and Audit",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Get-ChildItem -Path '{CASE6_DIR}' | Copy-Item -Destination $out -Recurse -Force
    $auditRaw = Get-Content -Path (Join-Path $out "scenario_audit.json") -Raw | ConvertFrom-Json
    $auditRaw.harness_pid = 99999
    Set-Content -Path (Join-Path $out "scenario_audit.json") ($auditRaw | ConvertTo-Json -Depth 10)
    Write-Host "Flutter completed with mismatched PID in audit"
    cmd.exe /c "exit 0"
}}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=1,
    expected_has_success=False,
    expected_has_fail=True,
    assertion_validator=assert_identity_mismatch
)

# 9. Missing evidence files
run_launcher_test(
    test_id="launcher_case3_zero_flutter_missing_evidence",
    name="Launcher Strictly Rejects Zero Flutter Exit When Evidence Is Missing or Empty",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Write-Host "Flutter completed with missing evidence files"
    cmd.exe /c "exit 0"
}}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=1,
    expected_has_success=False,
    expected_has_fail=True
)

# 10. Genuine positive run: all structural evidence matches and verifies cleanly
def assert_positive_launcher(stdout, stderr, errs):
    if "[SUCCESS]" not in stdout:
        errs.append("Positive run did not emit [SUCCESS]")
    if "[FAIL]" in stdout:
        errs.append("Positive run unexpectedly emitted [FAIL]")

run_launcher_test(
    test_id="launcher_pos_complete_successful_evidence",
    name="Launcher Accepts Complete Successful Mocked Lifecycle Evidence",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Get-ChildItem -Path '{CASE6_DIR}' | Copy-Item -Destination $out -Recurse -Force
    Write-Host "Flutter completed with genuine complete successful evidence"
    cmd.exe /c "exit 0"
}}
& '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze $injectedAnalyze `
    -InjectedFlutterTest $injectedFlutter *>&1
exit $LASTEXITCODE
""",
    expected_launcher_exit=0,
    expected_has_success=True,
    expected_has_fail=False,
    assertion_validator=assert_positive_launcher
)

# -----------------------------------------------------------------------------
# Save Overall Summary & Enforce Non-Zero Exit on Any Failure
# -----------------------------------------------------------------------------
summary_path = PACKAGE_DIR / "offline_flutter_test_summary.json"
total_tests = len(results)
passed_tests = sum(1 for r in results if r["passed"])
all_passed = (total_tests == passed_tests)

summary_data = {
    "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "total_tests": total_tests,
    "passed_tests": passed_tests,
    "all_passed": all_passed,
    "test_results": results
}

with open(summary_path, "w", encoding="utf-8") as f:
    json.dump(summary_data, f, indent=2)

print("\n========================================================")
print(f"OFFLINE VERIFICATION COMPLETE: {passed_tests}/{total_tests} PASSED")
print(f"Summary written to: {summary_path}")
print("========================================================")

if not all_passed:
    print("FATAL: One or more test assertions failed! Exiting non-zero.")
    sys.exit(1)
else:
    print("ALL 16 TESTS PASSED STRICT ASSERTIONS.")
    sys.exit(0)
