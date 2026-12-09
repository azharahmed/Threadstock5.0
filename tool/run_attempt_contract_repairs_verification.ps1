# Verification script for Attempt: Contract Repairs (Return Accounting, Timezone Parity, Cache Completeness)
$ErrorActionPreference = "Continue"

$targetDir = "scratch/attempt_contract_repairs"
if (!(Test-Path $targetDir)) {
    New-Item -ItemType Directory -Path $targetDir | Out-Null
}

$summary = @()

Write-Host "=== STEP 1: Focused Static Analysis ==="
$out1 = flutter analyze lib/features/insights lib/features/ai_studio lib/features/sales/data/sales_repository.dart test/insights_stage1_real_data_test.dart 2>&1 | Out-String
$code1 = $LASTEXITCODE
[System.IO.File]::WriteAllText("$targetDir/analysis_stage1.log", $out1 + "`r`nEXIT_CODE: $code1`r`n", [System.Text.Encoding]::UTF8)
$summary += "1. flutter analyze: exit code $code1"
Write-Host "Step 1 Exit Code: $code1"

Write-Host "=== STEP 2: Complete Insights Stage 1 Suite (with 41 Real Data Regressions) ==="
$out2 = flutter test test/insights_stage1_real_data_test.dart 2>&1 | Out-String
$code2 = $LASTEXITCODE
[System.IO.File]::WriteAllText("$targetDir/insights_stage1_suite.log", $out2 + "`r`nEXIT_CODE: $code2`r`n", [System.Text.Encoding]::UTF8)
$summary += "2. flutter test insights_stage1_real_data_test.dart: exit code $code2"
Write-Host "Step 2 Exit Code: $code2"

Write-Host "=== STEP 3: Demand Forecast Regressions ==="
$out3 = flutter test test/ai_studio_demand_forecast_test.dart 2>&1 | Out-String
$code3 = $LASTEXITCODE
[System.IO.File]::WriteAllText("$targetDir/demand_forecast.log", $out3 + "`r`nEXIT_CODE: $code3`r`n", [System.Text.Encoding]::UTF8)
$summary += "3. flutter test ai_studio_demand_forecast_test.dart: exit code $code3"
Write-Host "Step 3 Exit Code: $code3"

Write-Host "=== STEP 4: Affected Offline Sales Regressions ==="
$out4 = flutter test test/canonical_sales_reporting_architecture_test.dart test/sales_discount_calculation_test.dart 2>&1 | Out-String
$code4 = $LASTEXITCODE
[System.IO.File]::WriteAllText("$targetDir/sales_offline.log", $out4 + "`r`nEXIT_CODE: $code4`r`n", [System.Text.Encoding]::UTF8)
$summary += "4. flutter test offline sales regressions: exit code $code4"
Write-Host "Step 4 Exit Code: $code4"

$summaryText = $summary -join "`r`n"
[System.IO.File]::WriteAllText("$targetDir/verification_exit_codes.log", $summaryText + "`r`n", [System.Text.Encoding]::UTF8)
Write-Host "`n=== ATTEMPT SUMMARY ==="
Write-Host $summaryText
