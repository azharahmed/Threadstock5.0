import os
import sys
import json
import base64
import time
import shutil
import subprocess
from pathlib import Path

REPO_ROOT = Path("d:/Threadstock5.0")
PACKAGE_DIR = REPO_ROOT / "review_packages/transfers/stage4/20261018_231500"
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

def run_flutter_test_case(test_id, name, test_case, expected_exit_code=0):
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
    proc = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True, shell=True)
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

    print(f"Exit code: {proc.returncode} (expected: {expected_exit_code}) -> {'PASS' if passed else 'FAIL'}")
    print(f"Evidence status: {evidence_found}")

    res = {
        "test_id": test_id,
        "type": "flutter_subprocess",
        "name": name,
        "command": " ".join(cmd),
        "actual_exit_code": proc.returncode,
        "expected_exit_code": expected_exit_code,
        "passed": passed,
        "duration_sec": round(duration, 2),
        "evidence_retained": evidence_found,
        "raw_log": str(raw_output_path.relative_to(PACKAGE_DIR).as_posix())
    }
    results.append(res)
    return res

# -----------------------------------------------------------------------------
# Part A: Distinct Flutter Subprocess Tests
# -----------------------------------------------------------------------------

# 1. Client-side guard rejection for missing product_name (0 downstream calls)
run_flutter_test_case(
    test_id="flutter_case1_client_guard_missing_product_name",
    name="Client-Side Missing product_name Guard Rejection (Zero Downstream Calls)",
    test_case="client_guard_missing_product_name",
    expected_exit_code=0 # Test asserts rejection and 0 downstream calls, passing the test
)

# 2. Downstream 23502 injection using valid payload through live execution branch
run_flutter_test_case(
    test_id="flutter_case2_downstream_23502_live_branch",
    name="Downstream PostgrestException 23502 Through Live Control-Flow Branch",
    test_case="downstream_23502_live_branch",
    expected_exit_code=1 # Must fail test and exit 1
)

# 3. Auth failure through live execution branch
run_flutter_test_case(
    test_id="flutter_case3_auth_failure_live_branch",
    name="Authentication Failure Through Live Control-Flow Branch",
    test_case="auth_failure_live_branch",
    expected_exit_code=1 # Must fail test and exit 1
)

# 4. Preflight failure through live execution branch
run_flutter_test_case(
    test_id="flutter_case4_preflight_failure_live_branch",
    name="Preflight Failure Through Live Control-Flow Branch",
    test_case="preflight_failure_live_branch",
    expected_exit_code=1 # Must fail test and exit 1
)

# 5. Evidence export failure after otherwise successful mocked lifecycle
run_flutter_test_case(
    test_id="flutter_case5_export_failure_after_mocked_lifecycle",
    name="Evidence Retention Failure Failing Closed After Successful Mocked Lifecycle",
    test_case="export_failure_after_mocked_lifecycle",
    expected_exit_code=1 # Must fail test and exit 1
)

# 6. Complete successful mocked lifecycle
run_flutter_test_case(
    test_id="flutter_case6_complete_mocked_lifecycle_success",
    name="Complete Successful Mocked Lifecycle Scenario",
    test_case="complete_mocked_lifecycle_success",
    expected_exit_code=0 # Must pass cleanly and exit 0
)

# -----------------------------------------------------------------------------
# Part B: Launcher PowerShell Subprocess Tests
# -----------------------------------------------------------------------------
def run_launcher_test(test_id, name, ps_body, expected_launcher_exit, expected_has_success, expected_has_fail):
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
    proc = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ps_script_path)], cwd=REPO_ROOT, capture_output=True, text=True)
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

    print(f"Launcher exit code: {actual_launcher_exit} (expected: {expected_launcher_exit})")
    print(f"Contains [SUCCESS]: {has_success} (expected: {expected_has_success})")
    print(f"Contains [FAIL]: {has_fail} (expected: {expected_has_fail})")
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
        "duration_sec": round(duration, 2),
        "raw_log": str(stdout_path.relative_to(PACKAGE_DIR).as_posix())
    }
    results.append(res)
    return res

# 1. Launcher rejects non-zero Flutter exit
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

# 2. Launcher rejects zero Flutter exit with failed lifecycle evidence
run_launcher_test(
    test_id="launcher_case2_zero_flutter_failed_lifecycle_evidence",
    name="Launcher Strictly Rejects Zero Flutter Exit When Lifecycle Evidence Failed",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Set-Content -Path (Join-Path $out "execution_summary.md") "# Failed Execution"
    Set-Content -Path (Join-Path $out "harness_execution_log.json") '[{{"phase":"CRITICAL_RUNNER_FAILURE","message":"Database constraint violation"}}]'
    Set-Content -Path (Join-Path $out "evidence_manifest.json") '{{"manifest_version":"1.0","has_evidence_failure":false}}'
    Set-Content -Path (Join-Path $out "scenario_audit.json") '{{"scenarios_count":1,"scenarios":[{{"scenario_id":"L4-SCENARIO-1","status":"FAIL","error":"PostgrestException 23502"}}]}}'
    Write-Host "Flutter completed (exit 0) but evidence failed"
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

# 3. Launcher rejects zero Flutter exit with missing/incomplete evidence
run_launcher_test(
    test_id="launcher_case3_zero_flutter_missing_evidence",
    name="Launcher Strictly Rejects Zero Flutter Exit When Evidence Is Missing or Empty",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    # Missing scenario_audit.json, harness_execution_log.json, evidence_manifest.json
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

# 4. Launcher rejects zero Flutter exit with evidence-retention failure
run_launcher_test(
    test_id="launcher_case4_zero_flutter_retention_failure",
    name="Launcher Strictly Rejects Zero Flutter Exit When Evidence Manifest Declares Retention Failure",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    Set-Content -Path (Join-Path $out "execution_summary.md") "# Partial Execution"
    Set-Content -Path (Join-Path $out "harness_execution_log.json") '[]'
    Set-Content -Path (Join-Path $out "scenario_audit.json") '{{"scenarios_count":1,"scenarios":[{{"scenario_id":"L4-SCENARIO-1","status":"PASS"}}]}}'
    # Manifest declares has_evidence_failure = true
    Set-Content -Path (Join-Path $out "evidence_manifest.json") '{{"manifest_version":"1.0","has_evidence_failure":true,"export_error":"Disk write error"}}'
    Write-Host "Flutter completed with retention failure"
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

# 5. Launcher accepts zero Flutter exit with genuine, complete successful mocked evidence
run_launcher_test(
    test_id="launcher_case5_zero_flutter_complete_successful_evidence",
    name="Launcher Accepts Complete Successful Mocked Lifecycle Evidence",
    ps_body=f"""
$injectedFlutter = {{
    param($out)
    & '{FLUTTER_EXE}' test '{PROPOSED_HARNESS.as_posix()}' `
        --dart-define=OFFLINE_TEST_CASE=complete_mocked_lifecycle_success `
        --dart-define="OUTPUT_DIR=$out"
    cmd.exe /c "exit $LASTEXITCODE"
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
    expected_has_fail=False
)

# -----------------------------------------------------------------------------
# Save Overall Summary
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
