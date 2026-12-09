import os
import sys
import json
import base64
import time
import subprocess
from pathlib import Path

REPO_ROOT = Path("d:/Threadstock5.0")
PACKAGE_DIR = REPO_ROOT / "review_packages/transfers/stage4/20261018_220500"
TEST_LOGS_DIR = PACKAGE_DIR / "test_logs"
TEST_LOGS_DIR.mkdir(parents=True, exist_ok=True)

PROPOSED_HARNESS = PACKAGE_DIR / "transfers_stage4_live_harness.proposed.dart"
PROPOSED_LAUNCHER = PACKAGE_DIR / "launch_stage4_live_qa.proposed.ps1"

OWNER_USER_ID = "b5859677-b28c-4154-8f10-444b2232770c"

def make_dummy_token():
    header = base64.urlsafe_b64encode(json.dumps({"alg": "HS256", "typ": "JWT"}).encode()).decode().rstrip("=")
    payload = base64.urlsafe_b64encode(json.dumps({
        "sub": OWNER_USER_ID,
        "role": "authenticated",
        "exp": int(time.time()) + 3600
    }).encode()).decode().rstrip("=")
    signature = "dummy_signature_for_offline_validation"
    return f"{header}.{payload}.{signature}"

import shutil

FLUTTER_EXE = shutil.which("flutter") or "flutter.bat"

results = []

def run_flutter_test(test_id, name, dart_defines, env_vars=None, expected_exit_code=0):
    print(f"\n========================================================")
    print(f"RUNNING: [{test_id}] {name}")
    print(f"========================================================")
    
    out_dir = TEST_LOGS_DIR / test_id
    out_dir.mkdir(parents=True, exist_ok=True)
    
    cmd = [FLUTTER_EXE, "test", str(PROPOSED_HARNESS)]
    for k, v in dart_defines.items():
        cmd.append(f"--dart-define={k}={v}")
    cmd.append(f"--dart-define=OUTPUT_DIR={out_dir.relative_to(REPO_ROOT).as_posix()}")
    
    env = os.environ.copy()
    if env_vars:
        env.update(env_vars)
        
    start_t = time.time()
    proc = subprocess.run(cmd, cwd=REPO_ROOT, env=env, capture_output=True, text=True, shell=True)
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
    
    evidence_found = {
        "scenario_audit": (out_dir / "scenario_audit.json").exists(),
        "execution_log": (out_dir / "harness_execution_log.json").exists(),
        "manifest": (out_dir / "evidence_manifest.json").exists()
    }
    
    print(f"Exit code: {proc.returncode} (expected: {expected_exit_code}) -> {'PASS' if passed else 'FAIL'}")
    print(f"Evidence files retained: {evidence_found}")
    
    result = {
        "test_id": test_id,
        "name": name,
        "command": " ".join(cmd),
        "actual_exit_code": proc.returncode,
        "expected_exit_code": expected_exit_code,
        "passed": passed,
        "duration_sec": round(duration, 2),
        "evidence_retained": evidence_found,
        "raw_log": str(raw_output_path.relative_to(PACKAGE_DIR).as_posix())
    }
    results.append(result)
    return result

# 1. Reproduce 23502-equivalent create rejection
run_flutter_test(
    test_id="case1_23502_rejection",
    name="PostgreSQL 23502 Contract Rejection & Failure Propagation",
    dart_defines={"MODE": "offline_check", "SIMULATE_23502": "true"},
    expected_exit_code=1
)

# 2. Preflight failure simulation
dummy_token = make_dummy_token()
run_flutter_test(
    test_id="case2_preflight_failure",
    name="Preflight Failure Retention and Propagation",
    dart_defines={"MODE": "live", "SIMULATE_PREFLIGHT_FAILURE": "true"},
    env_vars={"THREADSTOCK_PILOT_USER_TOKEN": dummy_token},
    expected_exit_code=1
)

# 3. Auth failure simulation
run_flutter_test(
    test_id="case3_auth_failure",
    name="Authentication Failure Retention and Propagation",
    dart_defines={"MODE": "live", "SIMULATE_AUTH_FAILURE": "true"},
    expected_exit_code=1
)

# 4. Evidence export failure simulation
run_flutter_test(
    test_id="case4_export_failure",
    name="Evidence Retention Failure Failing Closed",
    dart_defines={"MODE": "live", "SIMULATE_EXPORT_FAILURE": "true"},
    env_vars={"THREADSTOCK_PILOT_USER_TOKEN": dummy_token},
    expected_exit_code=1
)

# 5. Correct payload completes mocked lifecycle
run_flutter_test(
    test_id="case5_correct_payload",
    name="Correct Payload Mocked Lifecycle Completion",
    dart_defines={"MODE": "offline_check"},
    expected_exit_code=0
)

# 6. Launcher Failure Interception Test
print(f"\n========================================================")
print(f"RUNNING: [case6_launcher_dual_verification] Launcher Dual Failure Verification")
print(f"========================================================")
case6_dir = TEST_LOGS_DIR / "case6_launcher_dual_verification"
case6_dir.mkdir(parents=True, exist_ok=True)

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

public class MockLauncherFailHandler : HttpMessageHandler {{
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

$mockHandler = New-Object MockLauncherFailHandler
$mockHandler.AccessToken = '{dummy_token}'
$injectedPwd = ConvertTo-SecureString "dummy_password" -AsPlainText -Force
$injectedFlutter = {{ param($out) Write-Host "Simulated Flutter Test Failure"; cmd.exe /c "exit 1" }}

$outputCapture = & '{PROPOSED_LAUNCHER.as_posix()}' `
    -HarnessPath '{PROPOSED_HARNESS.as_posix()}' `
    -InjectedPassword $injectedPwd `
    -InjectedHttpHandler $mockHandler `
    -InjectedAnalyze {{ Write-Host "[OK] Mock analyze passed cleanly." }} `
    -InjectedFlutterTest $injectedFlutter *>&1 | Out-String

$launcherExitCode = $LASTEXITCODE
Set-Content "{ (case6_dir / 'launcher_stdout.txt').as_posix() }" $outputCapture

$hasFail = $outputCapture.Contains("[FAIL]")
$hasSuccess = $outputCapture.Contains("[SUCCESS]")

Write-Host "Launcher ExitCode: $launcherExitCode, hasFail: $hasFail, hasSuccess: $hasSuccess"
if ($launcherExitCode -ne 0 -and $hasFail -and -not $hasSuccess) {{
    Write-Host "PASS: Launcher strictly reported [FAIL] and non-zero exit code without [SUCCESS]."
    exit 0
}} else {{
    Write-Host "FAIL: Launcher did not meet verification criteria."
    exit 1
}}
"""

ps_script_path = case6_dir / "test_launcher.ps1"
with open(ps_script_path, "w", encoding="utf-8") as f:
    f.write(ps_script)

start_t = time.time()
proc_launcher = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ps_script_path)], cwd=REPO_ROOT, capture_output=True, text=True)
duration_launcher = time.time() - start_t
passed_launcher = (proc_launcher.returncode == 0)

with open(case6_dir / "launcher_verification_summary.txt", "w", encoding="utf-8") as f:
    f.write(f"LAUNCHER TEST RETURN CODE: {proc_launcher.returncode}\n")
    f.write(f"STDOUT:\n{proc_launcher.stdout}\n")
    f.write(f"STDERR:\n{proc_launcher.stderr}\n")

results.append({
    "test_id": "case6_launcher_dual_verification",
    "name": "Launcher Never Prints SUCCESS On Harness or Evidence Failure",
    "command": f"powershell -File {ps_script_path.relative_to(REPO_ROOT).as_posix()}",
    "actual_exit_code": proc_launcher.returncode,
    "expected_exit_code": 0,
    "passed": passed_launcher,
    "duration_sec": round(duration_launcher, 2),
    "evidence_retained": {
        "launcher_stdout": (case6_dir / "launcher_stdout.txt").exists(),
        "summary": (case6_dir / "launcher_verification_summary.txt").exists()
    },
    "raw_log": str((case6_dir / "launcher_verification_summary.txt").relative_to(PACKAGE_DIR).as_posix())
})

# Save overall summary
summary_path = PACKAGE_DIR / "offline_flutter_test_summary.json"
with open(summary_path, "w", encoding="utf-8") as f:
    json.dump({
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "total_tests": len(results),
        "passed_tests": sum(1 for r in results if r["passed"]),
        "all_passed": all(r["passed"] for r in results),
        "test_results": results
    }, f, indent=2)

print("\n========================================================")
print(f"OFFLINE VERIFICATION COMPLETE: {sum(1 for r in results if r['passed'])}/{len(results)} PASSED")
print(f"Summary written to: {summary_path}")
print("========================================================")
