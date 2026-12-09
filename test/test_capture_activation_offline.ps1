# test/test_capture_activation_offline.ps1
#
# Focused offline verification for coordinated screenshot capture foreground activation guards:
# 1. Activation Success: Target window is activated and GetForegroundWindow matches target HWND.
# 2. Activation Failure: Foreground window mismatch fails closed with foreground_activation_failed.
# 3. Process Owner Mismatch: Window owner PID mismatch fails closed with unverified_owner_pid_mismatch.
# 4. Dead/Invalid HWND: Invalid window handle fails closed with invalid_hwnd.

[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

$scriptRoot = $PSScriptRoot
$repoRoot = Split-Path -Parent $scriptRoot
$launcherScript = Join-Path $repoRoot "review_packages\stock_counts\stage6_verification_build_prep\scripts\run_stock_counts_operator_walkthrough.ps1"

if (-not (Test-Path $launcherScript -PathType Leaf)) {
    Write-Error "FAIL: Launcher script not found: $launcherScript"
    exit 1
}

# Dot-source launcher script functions in export mode
. $launcherScript -ExportFunctionsOnly

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host " Running Offline Capture Activation Guard Tests                   " -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

$testTmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("threadstock_act_test_" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $testTmpDir -Force | Out-Null

$passCount = 0
$failCount = 0

function Assert-Test {
    param(
        [string]$Name,
        [bool]$Condition,
        [string]$Detail = ""
    )
    if ($Condition) {
        Write-Host "  [PASS] $Name" -ForegroundColor Green
        $script:passCount++
    } else {
        Write-Host "  [FAIL] $($Name): $Detail" -ForegroundColor Red
        $script:failCount++
    }
}

try {
    Add-Type -AssemblyName System.Drawing
    $targetHwnd = [IntPtr]4263200
    $targetPid = 40992
    $screenshotPath = Join-Path $testTmpDir "screenshot_test.png"

    $script:captureCallCount = 0
    $countedCaptureHook = {
        param($path, $h, $metrics)
        $script:captureCallCount++
        $bmp = New-Object System.Drawing.Bitmap 800, 600
        try {
            $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $bmp.Dispose()
        }
    }

    $validViewportHook = @{
        "Pre" = {
            param($h)
            return @{
                PhysicalWidth  = 800
                PhysicalHeight = 600
                LogicalWidth   = 800
                LogicalHeight  = 600
                DpiKnown       = $true
                Dpi            = 96
                ScaleFactor    = 1.0
                PlannedValid   = $true
            }
        }
        "Post" = {
            param($h)
            return @{
                PhysicalWidth  = 800
                PhysicalHeight = 600
                LogicalWidth   = 800
                LogicalHeight  = 600
                DpiKnown       = $true
                Dpi            = 96
                ScaleFactor    = 1.0
                PlannedValid   = $true
            }
        }
    }

    # -------------------------------------------------------------------------
    # TEST 1: FOREGROUND ACTIVATION SUCCESS
    # -------------------------------------------------------------------------
    $script:captureCallCount = 0
    if (Test-Path $screenshotPath) { Remove-Item $screenshotPath -Force }
    $mockCurrentFg = [IntPtr]::Zero
    $fgSetCalled = $false

    $successHooks = @{
        "IsWindow" = { param($h) return $true }
        "GetWindowThreadProcessId" = { param($h) return [uint32]$targetPid }
        "SetForegroundWindow" = {
            param($h)
            $script:fgSetCalled = $true
            $script:mockCurrentFg = $h
            return $true
        }
        "GetForegroundWindow" = {
            return $script:mockCurrentFg
        }
    }

    $res1 = Capture-CoordinatedCompactEvidence `
        -hWnd $targetHwnd `
        -ProcessId $targetPid `
        -ScreenshotPath $screenshotPath `
        -EvidenceOutDir $testTmpDir `
        -ImageCaptureHook $countedCaptureHook `
        -ViewportHook $validViewportHook `
        -NativeHooks $successHooks

    Assert-Test `
        -Name "Test 1: Activation Success (GetForegroundWindow matches target, exactly 1 capture call)" `
        -Condition ($res1.Verified -eq $true -and $fgSetCalled -eq $true -and $res1.Status -eq "coordinated_capture_verified" -and $script:captureCallCount -eq 1 -and (Test-Path $screenshotPath)) `
        -Detail "Result: Verified=$($res1.Verified), Status=$($res1.Status), SetCalled=$fgSetCalled, CaptureCalls=$($script:captureCallCount)"

    # -------------------------------------------------------------------------
    # TEST 2: FOREGROUND ACTIVATION FAILURE (GetForegroundWindow mismatch)
    # -------------------------------------------------------------------------
    $script:captureCallCount = 0
    if (Test-Path $screenshotPath) { Remove-Item $screenshotPath -Force }
    $terminalHwnd = [IntPtr]99999
    $failHooks = @{
        "IsWindow" = { param($h) return $true }
        "GetWindowThreadProcessId" = { param($h) return [uint32]$targetPid }
        "SetForegroundWindow" = {
            param($h)
            # Simulates OS blocking activation (terminal remains foreground)
            return $false
        }
        "GetForegroundWindow" = {
            # Returns terminal HWND instead of target
            return $terminalHwnd
        }
    }

    $res2 = Capture-CoordinatedCompactEvidence `
        -hWnd $targetHwnd `
        -ProcessId $targetPid `
        -ScreenshotPath $screenshotPath `
        -EvidenceOutDir $testTmpDir `
        -ImageCaptureHook $countedCaptureHook `
        -ViewportHook $validViewportHook `
        -NativeHooks $failHooks

    $cond2 = ($res2.Verified -eq $false) -and `
             ($res2.Status -eq "foreground_activation_failed") -and `
             ($res2.ExpectedHwnd -eq $targetHwnd) -and `
             ($res2.ActualForegroundHwnd -eq $terminalHwnd) -and `
             ($res2.Error -like "*could not be activated as foreground window*") -and `
             ($script:captureCallCount -eq 0) -and `
             (-not (Test-Path $screenshotPath))

    Assert-Test `
        -Name "Test 2: Activation Failure (Fails closed on mismatch with ZERO capture calls)" `
        -Condition $cond2 `
        -Detail "Result: Verified=$($res2.Verified), Status=$($res2.Status), CaptureCalls=$($script:captureCallCount), FileWritten=$(Test-Path $screenshotPath)"

    # -------------------------------------------------------------------------
    # TEST 3: PROCESS OWNER PID MISMATCH
    # -------------------------------------------------------------------------
    $script:captureCallCount = 0
    if (Test-Path $screenshotPath) { Remove-Item $screenshotPath -Force }
    $foreignPid = 88888
    $pidMismatchHooks = @{
        "IsWindow" = { param($h) return $true }
        "GetWindowThreadProcessId" = { param($h) return [uint32]$foreignPid }
        "SetForegroundWindow" = { param($h) return $true }
        "GetForegroundWindow" = { return $h }
    }

    $res3 = Capture-CoordinatedCompactEvidence `
        -hWnd $targetHwnd `
        -ProcessId $targetPid `
        -ScreenshotPath $screenshotPath `
        -EvidenceOutDir $testTmpDir `
        -ImageCaptureHook $countedCaptureHook `
        -ViewportHook $validViewportHook `
        -NativeHooks $pidMismatchHooks

    $cond3 = ($res3.Verified -eq $false) -and `
             ($res3.Status -eq "unverified_owner_pid_mismatch") -and `
             ($script:captureCallCount -eq 0) -and `
             (-not (Test-Path $screenshotPath))

    Assert-Test `
        -Name "Test 3: Process Owner Mismatch (Fails closed with ZERO capture calls)" `
        -Condition $cond3 `
        -Detail "Result: Verified=$($res3.Verified), Status=$($res3.Status), CaptureCalls=$($script:captureCallCount), FileWritten=$(Test-Path $screenshotPath)"

    # -------------------------------------------------------------------------
    # TEST 4: INVALID / DEAD HWND
    # -------------------------------------------------------------------------
    $script:captureCallCount = 0
    if (Test-Path $screenshotPath) { Remove-Item $screenshotPath -Force }
    $deadHwndHooks = @{
        "IsWindow" = { param($h) return $false }
    }

    $res4 = Capture-CoordinatedCompactEvidence `
        -hWnd ([IntPtr]11111) `
        -ProcessId $targetPid `
        -ScreenshotPath $screenshotPath `
        -EvidenceOutDir $testTmpDir `
        -ImageCaptureHook $countedCaptureHook `
        -NativeHooks $deadHwndHooks

    $cond4 = ($res4.Verified -eq $false) -and `
             ($res4.Status -eq "invalid_hwnd") -and `
             ($script:captureCallCount -eq 0) -and `
             (-not (Test-Path $screenshotPath))

    Assert-Test `
        -Name "Test 4: Invalid/Dead HWND (Fails closed with ZERO capture calls)" `
        -Condition $cond4 `
        -Detail "Result: Verified=$($res4.Verified), Status=$($res4.Status), CaptureCalls=$($script:captureCallCount), FileWritten=$(Test-Path $screenshotPath)"

} finally {
    if (Test-Path $testTmpDir) {
        Remove-Item -Path $testTmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "`nSummary: $passCount passed, $failCount failed." -ForegroundColor $(if ($failCount -eq 0) { "Green" } else { "Red" })

if ($failCount -gt 0) {
    exit 1
}
exit 0
