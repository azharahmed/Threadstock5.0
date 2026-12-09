# Validation test: Launcher invocation from foreign working directory with .NET current directory mismatch

$testDir = "C:\Users\Admin"
Set-Location $testDir
[System.IO.Directory]::SetCurrentDirectory('C:\WINDOWS\system32')

Write-Host "Initial PowerShell PWD:     $((Get-Location).Path)"
Write-Host "Initial .NET CurrentDir:    $([System.IO.Directory]::GetCurrentDirectory())"

$launcherPath = "D:\Threadstock5.0\tool\run_operator_walkthrough.ps1"

# 1. Test successful_mock_startup from foreign directory
Write-Host "`n>>> Running successful_mock_startup from $testDir (CurrentDir: C:\WINDOWS\system32)..." -ForegroundColor Cyan
$out1 = & powershell.exe -ExecutionPolicy Bypass -File $launcherPath -MockScenario successful_mock_startup 2>&1
$exit1 = $LASTEXITCODE

Write-Host "ExitCode: $exit1"
foreach ($line in $out1) {
    if ($line -match "Created evidence directory:|Baseline SQL captured|Process created|evidence collection complete|ZERO DRIFT CONFIRMED") {
        Write-Host "  $line"
    }
}

# 2. Test baseline_mismatch (preflight failure) with mismatch
Write-Host "`n>>> Running baseline_mismatch from $testDir (CurrentDir: C:\WINDOWS\system32)..." -ForegroundColor Cyan
$out2 = & powershell.exe -ExecutionPolicy Bypass -File $launcherPath -MockScenario baseline_mismatch 2>&1
$exit2 = $LASTEXITCODE

Write-Host "ExitCode: $exit2"
$launchMatches = ([regex]::Matches(($out2 -join "`n"), "Process created\. PID:")).Count
Write-Host "Launch count: $launchMatches (Expected: 0)"
foreach ($line in $out2) {
    if ($line -match "Created evidence directory:|Baseline SQL invariants validation FAILED|Walkthrough FAILED") {
        Write-Host "  $line"
    }
}

# 3. Check file locations
Write-Host "`n>>> Verifying filesystem containment..." -ForegroundColor Cyan
$sys32Evidence = Test-Path "C:\WINDOWS\system32\review_packages"
Write-Host "Did any evidence leak to C:\WINDOWS\system32? $sys32Evidence (Expected: False)"

$repoEvidence = Get-ChildItem -Path "D:\Threadstock5.0\review_packages\transfers\stage6" -Filter "mock_evidence_successful_mock_startup_*"
Write-Host "Evidence located in D:\Threadstock5.0\review_packages\transfers\stage6: $($repoEvidence.Count -gt 0) (Count: $($repoEvidence.Count))"

# Check baseline_sql_evidence.txt exists in the latest mock directory
$latestMock = $repoEvidence | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$hasBaselineFile = Test-Path (Join-Path $latestMock.FullName "baseline_sql_evidence.txt")
Write-Host "baseline_sql_evidence.txt exists in repo: $hasBaselineFile (Expected: True)"
$hasPostFile = Test-Path (Join-Path $latestMock.FullName "post_sql_evidence.txt")
Write-Host "post_sql_evidence.txt exists in repo: $hasPostFile (Expected: True)"

# Clean up location
Set-Location "D:\Threadstock5.0"

if ($exit1 -eq 0 -and $exit2 -eq 1 -and $launchMatches -eq 0 -and (-not $sys32Evidence) -and $hasBaselineFile -and $hasPostFile) {
    Write-Host "`n>>> PATH MISMATCH VALIDATION TEST PASSED! <<<" -ForegroundColor Green
    exit 0
} else {
    Write-Host "`n>>> PATH MISMATCH VALIDATION TEST FAILED! <<<" -ForegroundColor Red
    exit 1
}
