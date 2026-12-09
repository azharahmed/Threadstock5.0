# tool/run_attempt_stage2_repairs.ps1
# Module 09 Stage 2: Real Actions Offline Repairs Verification Runner

$ErrorActionPreference = "Continue"

$AttemptDir = "d:\Threadstock5.0\scratch\attempt_stage2_repairs"
if (-not (Test-Path $AttemptDir)) {
    New-Item -ItemType Directory -Path $AttemptDir -Force | Out-Null
}

$SummaryFile = Join-Path $AttemptDir "EXECUTION_SUMMARY.txt"
Set-Content -Path $SummaryFile -Value "==================================================" -Encoding utf8
Add-Content -Path $SummaryFile -Value "Module 09: AI Insights & Planning -- Stage 2 Real Actions (Offline Repairs)" -Encoding utf8
Add-Content -Path $SummaryFile -Value "Verification Run: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -Encoding utf8
Add-Content -Path $SummaryFile -Value "Ledger Status: 49/66 gates accepted (Stage 2 pending independent review)" -Encoding utf8
Add-Content -Path $SummaryFile -Value "==================================================" -Encoding utf8

$TotalExitCode = 0

function Execute-VerificationStep {
    param(
        [string]$StepName,
        [string]$CommandText,
        [string]$LogFileName
    )

    Write-Host "Running: $StepName..."
    $LogPath = Join-Path $AttemptDir $LogFileName

    $StartTime = Get-Date
    Invoke-Expression $CommandText 2>&1 | Out-File -FilePath $LogPath -Encoding utf8
    $ExitCode = $LASTEXITCODE
    $EndTime = Get-Date
    $Duration = [math]::Round(($EndTime - $StartTime).TotalSeconds, 2)

    $Status = "FAIL"
    if ($ExitCode -eq 0) {
        $Status = "PASS"
    } else {
        $script:TotalExitCode = 1
    }

    Add-Content -Path $SummaryFile -Value "Step: $StepName" -Encoding utf8
    Add-Content -Path $SummaryFile -Value "Command: $CommandText" -Encoding utf8
    Add-Content -Path $SummaryFile -Value "ExitCode: $ExitCode ($Status) in ${Duration}s" -Encoding utf8
    Add-Content -Path $SummaryFile -Value "Log: $LogFileName" -Encoding utf8
    Add-Content -Path $SummaryFile -Value "--------------------------------------------------" -Encoding utf8

    Write-Host "Completed: $StepName [ExitCode: $ExitCode] in ${Duration}s"
    return $ExitCode
}

# 1. Static Analysis
$cmd1 = "flutter analyze lib/features/insights lib/features/ai_studio lib/features/inventory test/insights_stage2_real_actions_test.dart test/stock_ageing_variant_identity_test.dart test/ai_studio_demand_forecast_test.dart"
$code1 = Execute-VerificationStep -StepName "Static Analysis (Insights, AI Studio, Inventory, Stage 2 Tests)" -CommandText $cmd1 -LogFileName "01_flutter_analyze.log"

# 2. Stage 2 Focused & Mock-Transport Tests
$cmd2 = "flutter test test/insights_stage2_real_actions_test.dart"
$code2 = Execute-VerificationStep -StepName "Stage 2 Real Actions & Mock-Transport Tests (31 test cases)" -CommandText $cmd2 -LogFileName "02_stage2_real_actions_tests.log"

# 3. Stage 1 Regression Tests
$cmd3 = "flutter test test/insights_stage1_real_data_test.dart"
$code3 = Execute-VerificationStep -StepName "Stage 1 Offline Regression Tests (44 test cases)" -CommandText $cmd3 -LogFileName "03_stage1_regression_tests.log"

# 4. AI Studio Demand Forecast Regression
$cmd4 = "flutter test test/ai_studio_demand_forecast_test.dart"
$code4 = Execute-VerificationStep -StepName "Demand Forecast Regression Tests (2 test cases)" -CommandText $cmd4 -LogFileName "04_demand_forecast_regression_tests.log"

# 5. Canonical Sales Reporting Regression
$cmd5 = "flutter test test/canonical_sales_reporting_architecture_test.dart test/sales_discount_calculation_test.dart"
$code5 = Execute-VerificationStep -StepName "Canonical Sales Reporting & Discounts Regression Tests (24 test cases)" -CommandText $cmd5 -LogFileName "05_canonical_sales_regression_tests.log"

# 6. Affected Offline Inventory Ageing Regressions
$cmd6 = "flutter test test/stock_ageing_variant_identity_test.dart test/inventory_stage1_reporting_accuracy_test.dart"
$code6 = Execute-VerificationStep -StepName "Stock Ageing Variant Identity & Inventory Reporting Regressions (9 test cases)" -CommandText $cmd6 -LogFileName "06_inventory_ageing_regression_tests.log"

# Overall Summary
Add-Content -Path $SummaryFile -Value "OVERALL VERIFICATION RESULT: $(if ($TotalExitCode -eq 0) {'PASS (Exit Code 0)'} else {'FAIL (Exit Code 1)'})" -Encoding utf8
Add-Content -Path $SummaryFile -Value "==================================================" -Encoding utf8

# Manifest Generation
$ManifestFile = Join-Path $AttemptDir "SHA256SUMS.txt"
Set-Content -Path $ManifestFile -Value "" -Encoding utf8
Get-ChildItem -Path $AttemptDir -File | Where-Object { $_.Name -ne "SHA256SUMS.txt" } | ForEach-Object {
    $hash = (Get-FileHash -Path $_.FullName -Algorithm SHA256).Hash.ToLower()
    Add-Content -Path $ManifestFile -Value "$hash  $($_.Name)" -Encoding utf8
}

Write-Host "Execution Summary written to: $SummaryFile"
Write-Host "Manifest generated at: $ManifestFile"
exit $TotalExitCode
