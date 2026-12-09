# Comprehensive Test Runner for Validating Launcher Control Flow & Invariant Gates Offline
# Enforces scenario-specific assertion checks, exit code validation, launch counts, and suite exit status.

$testScenarios = @(
    @{ 
        Name = "successful_mock_startup"
        Args = @("-MockScenario", "successful_mock_startup")
        ExpectedExit = 0
        ExpectedPattern = "evidence collection complete--independent review pending"
        SecondaryPattern = "ZERO DRIFT CONFIRMED"
    },
    @{ 
        Name = "clean_exit_no_evidence"
        Args = @("-MockScenario", "clean_exit_no_evidence")
        ExpectedExit = 1
        ExpectedPattern = "Missing or empty screenshot\(s\): 01_transfers_overview_verified\.png"
    },
    @{ 
        Name = "incomplete_operator_checklist"
        Args = @("-MockScenario", "incomplete_operator_checklist")
        ExpectedExit = 1
        ExpectedPattern = "Checklist step '03_receiving_queue' has uncompleted status 'blocked'"
    },
    @{ 
        Name = "empty_checklist"
        Args = @("-MockScenario", "empty_checklist")
        ExpectedExit = 1
        ExpectedPattern = "Operator checklist 'steps' object is empty"
    },
    @{ 
        Name = "missing_required_step"
        Args = @("-MockScenario", "missing_required_step")
        ExpectedExit = 1
        ExpectedPattern = "Missing required checklist step: '03_receiving_queue'"
    },
    @{ 
        Name = "post_startup_crash"
        Args = @("-MockScenario", "post_startup_crash")
        ExpectedExit = 1
        ExpectedPattern = "Application process exited with nonzero exit code: 42"
        SecondaryPattern = "Termination type: crash_nonzero_exit"
    },
    @{ 
        Name = "unknown_exit_status"
        Args = @("-MockScenario", "unknown_exit_status")
        ExpectedExit = 1
        ExpectedPattern = "Application exited with UNKNOWN or unreadable exit status"
        SecondaryPattern = "Termination type: unknown_termination"
    },
    @{ 
        Name = "unsuccessful_process_closure"
        Args = @("-MockScenario", "unsuccessful_process_closure")
        ExpectedExit = 1
        ExpectedPattern = "CRITICAL: Process closure could NOT be confirmed! PID \d+ remains live in OS"
        SecondaryPattern = "\[PROVISIONAL CAPTURE\]"
    },
    @{ 
        Name = "missing_activation"
        Args = @("-MockScenario", "missing_activation")
        ExpectedExit = 1
        ExpectedPattern = "Exact verification activation message was not found"
    },
    @{ 
        Name = "missing_window"
        Args = @("-MockScenario", "missing_window")
        ExpectedExit = 1
        ExpectedPattern = "Process has no main window handle \(HWND is 0\)"
    },
    @{ 
        Name = "invisible_window"
        Args = @("-MockScenario", "invisible_window")
        ExpectedExit = 1
        ExpectedPattern = "IsWindowVisible returned false for HWND"
    },
    @{ 
        Name = "premature_exit"
        Args = @("-MockScenario", "premature_exit")
        ExpectedExit = 1
        ExpectedPattern = "Application exited prematurely after \d+ seconds with exit code 101"
    },
    @{ 
        Name = "baseline_mismatch"
        Args = @("-MockScenario", "baseline_mismatch")
        ExpectedExit = 1
        ExpectedPattern = "Conserved balance at loc 3333 mismatch"
    },
    @{ 
        Name = "baseline_negative_quantities"
        Args = @("-MockScenario", "baseline_negative_quantities")
        ExpectedExit = 1
        ExpectedPattern = "Target line quantity mismatch: expected exactly '5'"
    },
    @{ 
        Name = "baseline_negative_deltas"
        Args = @("-MockScenario", "baseline_negative_deltas")
        ExpectedExit = 1
        ExpectedPattern = "Ledger row d12b9239-80d0-4935-bd9a-5699b54a4a62 quantity_delta mismatch"
    },
    @{ 
        Name = "baseline_negative_recovery"
        Args = @("-MockScenario", "baseline_negative_recovery")
        ExpectedExit = 1
        ExpectedPattern = "Recovery quantity mismatch: expected exactly '1'"
    },
    @{ 
        Name = "post_probe_failure"
        Args = @("-MockScenario", "post_probe_failure")
        ExpectedExit = 1
        ExpectedPattern = "Post-attempt SQL probe failed with exit code 2"
        SecondaryPattern = "INCOMPLETE CAPTURE"
    },
    @{ 
        Name = "database_differences"
        Args = @("-MockScenario", "database_differences")
        ExpectedExit = 1
        ExpectedPattern = "DATABASE DRIFT DETECTED!"
    },
    @{ 
        Name = "comparison_tool_error"
        Args = @("-MockScenario", "comparison_tool_error")
        ExpectedExit = 1
        ExpectedPattern = "CRITICAL: COMPARISON TOOL ERROR!"
    },
    @{ 
        Name = "minimized_window_grace_reset"
        Args = @("-MockScenario", "minimized_window_grace_reset")
        ExpectedExit = 0
        ExpectedPattern = "Window restored from minimized to visible state for PID"
        SecondaryPattern = "ZERO DRIFT CONFIRMED"
    },
    @{ 
        Name = "hidden_to_visible_transition"
        Args = @("-MockScenario", "hidden_to_visible_transition")
        ExpectedExit = 0
        ExpectedPattern = "Window transitioned from hidden to visible state for PID"
        SecondaryPattern = "ZERO DRIFT CONFIRMED"
    },
    @{ 
        Name = "enum_windows_failure_recovery"
        Args = @("-MockScenario", "enum_windows_failure_recovery")
        ExpectedExit = 0
        ExpectedPattern = "Window enumeration failed or incomplete for PID"
        SecondaryPattern = "ZERO DRIFT CONFIRMED"
    },
    @{ 
        Name = "replacement_hwnd_detected"
        Args = @("-MockScenario", "replacement_hwnd_detected")
        ExpectedExit = 0
        ExpectedPattern = "evidence collection complete--independent review pending"
        SecondaryPattern = "ZERO DRIFT CONFIRMED"
    },
    @{ 
        Name = "destroyed_window_forced_exit"
        Args = @("-MockScenario", "destroyed_window_forced_exit")
        ExpectedExit = 1
        ExpectedPattern = "Application windows destroyed and no windows returned within 10s grace period"
        SecondaryPattern = "Termination type: window_destroyed_forced_exit"
    },
    @{ 
        Name = "termination_access_denied"
        Args = @("-MockScenario", "termination_access_denied")
        ExpectedExit = 1
        ExpectedPattern = "Process termination failed \(Access Denied / Exception\)"
        SecondaryPattern = "Termination type: termination_access_denied"
    }
)

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host " OFFLINE UNIT TESTS: WINDOW CLASSIFICATION & COMPACT EVIDENCE " -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

. (Join-Path $PSScriptRoot "run_operator_walkthrough.ps1") -FunctionsOnly

$unitTestResults = @()

function Assert-UnitTest {
    param(
        [string]$TestName,
        [bool]$Condition,
        [string]$FailureMessage = ""
    )
    $res = [PSCustomObject]@{
        Test   = $TestName
        Passed = $Condition
        Error  = if (-not $Condition) { $FailureMessage } else { "" }
    }
    $script:unitTestResults += $res
    $color = if ($Condition) { "Green" } else { "Red" }
    $status = if ($Condition) { "PASS" } else { "FAIL" }
    Write-Host "  [$status] $TestName" -ForegroundColor $color
    if (-not $Condition -and $FailureMessage) {
        Write-Host "         Reason: $FailureMessage" -ForegroundColor Red
    }
}

# 1. Owned and foreign KnownHwnd
$hooksOwned = @{
    "IsWindow" = { param([IntPtr]$h) return ($h -eq [IntPtr]1001) }
    "GetWindowThreadProcessId" = { param([IntPtr]$h) if ($h -eq [IntPtr]1001) { return 4242 } else { return 9999 } }
    "EnumWindows" = { param([scriptblock]$cb) return $true }
    "IsIconic" = { param([IntPtr]$h) return $false }
    "IsWindowVisible" = { param([IntPtr]$h) return $true }
}
$stateOwned = Get-ProcessWindowState -ProcessId 4242 -KnownHwnd ([IntPtr]1001) -NativeHooks $hooksOwned
Assert-UnitTest "WindowHelper: Owned KnownHwnd recognized as visible without replacement" ($stateOwned.State -eq "visible" -and $stateOwned.Hwnd -eq [IntPtr]1001 -and -not $stateOwned.IsReplacement) "State: $($stateOwned.State), Rep: $($stateOwned.IsReplacement)"

$stateForeign = Get-ProcessWindowState -ProcessId 4242 -KnownHwnd ([IntPtr]1002) -NativeHooks $hooksOwned
Assert-UnitTest "WindowHelper: Foreign KnownHwnd rejected (classified destroyed when no owned candidates)" ($stateForeign.State -eq "destroyed" -and -not $stateForeign.IsValid) "State: $($stateForeign.State)"

# 2. Destroyed old HWND plus failed enumeration
$hooksFailedEnum = @{
    "IsWindow" = { param([IntPtr]$h) return $false }
    "EnumWindows" = { param([scriptblock]$cb) return $false }
}
$stateEnumFail = Get-ProcessWindowState -ProcessId 4242 -KnownHwnd ([IntPtr]1001) -NativeHooks $hooksFailedEnum
Assert-UnitTest "WindowHelper: Destroyed old HWND plus failed enumeration returns enumeration_failed (not false destroyed)" ($stateEnumFail.State -eq "enumeration_failed" -and -not $stateEnumFail.IsValid) "State: $($stateEnumFail.State)"

# 3. Successful enumeration with genuinely no owned windows
$hooksEmptyEnum = @{
    "IsWindow" = { param([IntPtr]$h) return $false }
    "EnumWindows" = { param([scriptblock]$cb) return $true }
}
$stateGenuineDestroyed = Get-ProcessWindowState -ProcessId 4242 -KnownHwnd ([IntPtr]::Zero) -NativeHooks $hooksEmptyEnum
Assert-UnitTest "WindowHelper: Successful enumeration with genuinely no windows returns destroyed" ($stateGenuineDestroyed.State -eq "destroyed" -and -not $stateGenuineDestroyed.IsValid) "State: $($stateGenuineDestroyed.State)"

# 4. Replacement window discovery
$hooksReplacement = @{
    "IsWindow" = { param([IntPtr]$h) return ($h -eq [IntPtr]2002) }
    "GetWindowThreadProcessId" = { param([IntPtr]$h) if ($h -eq [IntPtr]2002) { return 4242 } else { return 9999 } }
    "EnumWindows" = { param([scriptblock]$cb) $null = & $cb ([IntPtr]2002) ([IntPtr]::Zero); return $true }
    "IsIconic" = { param([IntPtr]$h) return $false }
    "IsWindowVisible" = { param([IntPtr]$h) return $true }
}
$stateReplacement = Get-ProcessWindowState -ProcessId 4242 -KnownHwnd ([IntPtr]1001) -NativeHooks $hooksReplacement
Assert-UnitTest "WindowHelper: Replacement window discovered with IsReplacement true" ($stateReplacement.State -eq "visible" -and $stateReplacement.Hwnd -eq [IntPtr]2002 -and $stateReplacement.IsReplacement) "State: $($stateReplacement.State), Rep: $($stateReplacement.IsReplacement)"

# 5. Minimized and hidden restoration
$hooksMinimized = @{
    "IsWindow" = { param([IntPtr]$h) return $true }
    "GetWindowThreadProcessId" = { param([IntPtr]$h) return 4242 }
    "EnumWindows" = { param([scriptblock]$cb) return $true }
    "IsIconic" = { param([IntPtr]$h) return $true }
    "IsWindowVisible" = { param([IntPtr]$h) return $false }
}
$stateMin = Get-ProcessWindowState -ProcessId 4242 -KnownHwnd ([IntPtr]3001) -NativeHooks $hooksMinimized
Assert-UnitTest "WindowHelper: Minimized window classified with State minimized and IsMinimized true" ($stateMin.State -eq "minimized" -and $stateMin.IsMinimized) "State: $($stateMin.State)"

$hooksHidden = @{
    "IsWindow" = { param([IntPtr]$h) return $true }
    "GetWindowThreadProcessId" = { param([IntPtr]$h) return 4242 }
    "EnumWindows" = { param([scriptblock]$cb) return $true }
    "IsIconic" = { param([IntPtr]$h) return $false }
    "IsWindowVisible" = { param([IntPtr]$h) return $false }
}
$stateHidden = Get-ProcessWindowState -ProcessId 4242 -KnownHwnd ([IntPtr]3002) -NativeHooks $hooksHidden
Assert-UnitTest "WindowHelper: Hidden window classified with State hidden and IsValid true" ($stateHidden.State -eq "hidden" -and $stateHidden.IsValid -and -not $stateHidden.IsVisible) "State: $($stateHidden.State)"

# 6. No forced termination triggered solely by enumeration failure
Assert-UnitTest "WindowHelper: enumeration_failed state is non-destructive (State enumeration_failed != destroyed)" ($stateEnumFail.State -eq "enumeration_failed" -and $stateEnumFail.State -ne "destroyed") "State should be enumeration_failed"

# 7. Exactly one structured helper result without stray numeric output
$hooksStray = @{
    "IsWindow" = { param([IntPtr]$h) return $true }
    "GetWindowThreadProcessId" = { param([IntPtr]$h) return 4242 }
    "EnumWindows" = { param([scriptblock]$cb) $null = & $cb ([IntPtr]4001) ([IntPtr]::Zero); return $true }
    "IsIconic" = { param([IntPtr]$h) return $false }
    "IsWindowVisible" = { param([IntPtr]$h) return $true }
}
$procWinOutputs = @(Get-ProcessWindows -ProcessId 4242 -NativeHooks $hooksStray)
Assert-UnitTest "WindowHelper: Get-ProcessWindows produces exactly 1 output object (no stray numbers)" ($procWinOutputs.Count -eq 1 -and $procWinOutputs[0] -is [hashtable]) "Output count: $($procWinOutputs.Count)"

$stateWinOutputs = @(Get-ProcessWindowState -ProcessId 4242 -KnownHwnd ([IntPtr]4001) -NativeHooks $hooksStray)
Assert-UnitTest "WindowHelper: Get-ProcessWindowState produces exactly 1 structured result (no stray numbers)" ($stateWinOutputs.Count -eq 1 -and $stateWinOutputs[0] -is [hashtable]) "Output count: $($stateWinOutputs.Count)"

# 8. Compact Evidence Offline Tests
$testTempDir = Join-Path $env:TEMP ("threadstock_compact_test_" + [Guid]::NewGuid().ToString("N"))
$null = New-Item -ItemType Directory -Path $testTempDir -Force
$testPng = Join-Path $testTempDir "04_compact_layout_no_overflow.png"

$testNativeHooks = @{
    "IsWindow"                 = { param([IntPtr]$h) return ($h -eq [IntPtr]5001) }
    "GetWindowThreadProcessId" = { param([IntPtr]$h) return 1234 }
}

$generateDecodablePng = {
    param([string]$path, [int]$w, [int]$h)
    Add-Type -AssemblyName System.Drawing
    $b = New-Object System.Drawing.Bitmap($w, $h)
    $g = [System.Drawing.Graphics]::FromImage($b)
    $g.Clear([System.Drawing.Color]::FromArgb(255, 30, 41, 59))
    $g.Dispose()
    $b.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $b.Dispose()
}

$hookValidImage = {
    param([string]$outPath, [IntPtr]$h, [hashtable]$metrics)
    & $generateDecodablePng $outPath $metrics.PhysicalWidth $metrics.PhysicalHeight
}

# 8.1 Valid capture with ImageCaptureHook generating complete, decodable PNG
$viewportValid = @{
    "Pre"  = { param([IntPtr]$h) return @{ PlannedValid = $true; PhysicalWidth = 800; PhysicalHeight = 600; Dpi = 96; DpiKnown = $true; ScaleFactor = 1.0; LogicalWidth = 800; LogicalHeight = 600 } }
    "Post" = { param([IntPtr]$h) return @{ PlannedValid = $true; PhysicalWidth = 800; PhysicalHeight = 600; Dpi = 96; DpiKnown = $true; ScaleFactor = 1.0; LogicalWidth = 800; LogicalHeight = 600 } }
}
$coordValid = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]5001) -ProcessId 1234 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportValid -ImageCaptureHook $hookValidImage -NativeHooks $testNativeHooks
$testValid = Test-CoordinatedCompactEvidenceRecord -RecordPath $coordValid.JsonPath -ScreenshotPath $testPng
Assert-UnitTest "CompactEvidence: Valid capture with decodable ImageCaptureHook passes verification" ($testValid.Valid -and $testValid.Reason -eq "valid_capture" -and $coordValid.Verified) "Reason: $($testValid.Reason) - $($testValid.Error)"

# 8.2 Capture failure with pre-existing screenshot: does not overwrite, does not inherit success
[System.IO.File]::WriteAllBytes($testPng, [byte[]]@(0x01, 0x02, 0x03, 0x04, 0x05))
$hookFailing = { param($outPath, $h, $m) throw "Mock hardware capture failure" }
$coordFailedCapture = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]5001) -ProcessId 1234 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportValid -ImageCaptureHook $hookFailing -NativeHooks $testNativeHooks
Assert-UnitTest "CompactEvidence: Capture failure never inherits existing screenshot" (-not $coordFailedCapture.Verified -and $coordFailedCapture.Status -eq "capture_failed") "Status: $($coordFailedCapture.Status)"
$bytesAfter = [System.IO.File]::ReadAllBytes($testPng)
Assert-UnitTest "CompactEvidence: Existing screenshot preserved untouched on capture failure" ($bytesAfter.Length -eq 5 -and $bytesAfter[0] -eq 1) "Length: $($bytesAfter.Length)"

# 8.3 Invalid HWND rejection
$coordInvalidHwnd = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]999999) -ProcessId 1234 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportValid -ImageCaptureHook $hookValidImage -NativeHooks $testNativeHooks
Assert-UnitTest "CompactEvidence: Invalid HWND fails with invalid_hwnd" (-not $coordInvalidHwnd.Verified -and $coordInvalidHwnd.Status -eq "invalid_hwnd") "Status: $($coordInvalidHwnd.Status)"

# 8.4 Wrong owner PID rejection
$coordWrongPid = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]5001) -ProcessId 9999 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportValid -ImageCaptureHook $hookValidImage -NativeHooks $testNativeHooks
Assert-UnitTest "CompactEvidence: Wrong owner PID fails with unverified_owner_pid_mismatch" (-not $coordWrongPid.Verified -and $coordWrongPid.Status -eq "unverified_owner_pid_mismatch") "Status: $($coordWrongPid.Status)"

# 8.5 Malformed PNG rejection
$hookMalformed = {
    param($outPath, $h, $m)
    [System.IO.File]::WriteAllBytes($outPath, [byte[]]@(0x89, 0x50, 0x4E, 0x47, 0x00, 0x00, 0xFF, 0xFE))
}
$coordMalformed = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]5001) -ProcessId 1234 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportValid -ImageCaptureHook $hookMalformed -NativeHooks $testNativeHooks
Assert-UnitTest "CompactEvidence: Malformed PNG fails decoding check" (-not $coordMalformed.Verified -and $coordMalformed.Status -eq "malformed_image") "Status: $($coordMalformed.Status)"

# 8.6 Image dimension mismatch rejection
$hookWrongDim = {
    param($outPath, $h, $m)
    & $generateDecodablePng $outPath 640 480
}
$coordWrongDim = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]5001) -ProcessId 1234 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportValid -ImageCaptureHook $hookWrongDim -NativeHooks $testNativeHooks
Assert-UnitTest "CompactEvidence: Image dimension mismatch fails with image_dimension_mismatch" (-not $coordWrongDim.Verified -and $coordWrongDim.Status -eq "image_dimension_mismatch") "Status: $($coordWrongDim.Status)"

# 8.7 Changed viewport during capture
$viewportChanged = @{
    "Pre"  = { param([IntPtr]$h) return @{ PlannedValid = $true; PhysicalWidth = 800; PhysicalHeight = 600; Dpi = 96; DpiKnown = $true; ScaleFactor = 1.0; LogicalWidth = 800; LogicalHeight = 600 } }
    "Post" = { param([IntPtr]$h) return @{ PlannedValid = $true; PhysicalWidth = 1024; PhysicalHeight = 768; Dpi = 96; DpiKnown = $true; ScaleFactor = 1.0; LogicalWidth = 1024; LogicalHeight = 768 } }
}
$coordChanged = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]5001) -ProcessId 1234 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportChanged -ImageCaptureHook $hookValidImage -NativeHooks $testNativeHooks
Assert-UnitTest "CompactEvidence: Changed viewport fails with changed_viewport" (-not $coordChanged.Verified -and $coordChanged.Status -eq "changed_viewport") "Status: $($coordChanged.Status)"

# 8.8 Unknown DPI fails verification
$viewportUnknownDpi = @{
    "Pre"  = { param([IntPtr]$h) return @{ PlannedValid = $true; PhysicalWidth = 800; PhysicalHeight = 600; Dpi = $null; DpiKnown = $false; ScaleFactor = $null; LogicalWidth = $null; LogicalHeight = $null } }
    "Post" = { param([IntPtr]$h) return @{ PlannedValid = $true; PhysicalWidth = 800; PhysicalHeight = 600; Dpi = $null; DpiKnown = $false; ScaleFactor = $null; LogicalWidth = $null; LogicalHeight = $null } }
}
$coordUnknownDpi = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]5001) -ProcessId 1234 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportUnknownDpi -ImageCaptureHook $hookValidImage -NativeHooks $testNativeHooks
Assert-UnitTest "CompactEvidence: Unknown DPI fails verification with unknown_dpi" (-not $coordUnknownDpi.Verified -and $coordUnknownDpi.Status -eq "unknown_dpi") "Status: $($coordUnknownDpi.Status)"

# Re-run valid capture to obtain fresh record and screenshot for validator tests
$coordValid = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]5001) -ProcessId 1234 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportValid -ImageCaptureHook $hookValidImage -NativeHooks $testNativeHooks

# 8.9 Replaced screenshot fails record check
$coordReplaced = Capture-CoordinatedCompactEvidence -hWnd ([IntPtr]5001) -ProcessId 1234 -ScreenshotPath $testPng -EvidenceOutDir $testTempDir -ViewportHook $viewportValid -ImageCaptureHook $hookValidImage -NativeHooks $testNativeHooks
[System.IO.File]::WriteAllBytes($testPng, [byte[]]@(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0xFE, 0xED, 0xBE, 0xEF))
$testReplaced = Test-CoordinatedCompactEvidenceRecord -RecordPath $coordReplaced.JsonPath -ScreenshotPath $testPng
Assert-UnitTest "CompactEvidence: Replaced/tampered screenshot fails with replaced_screenshot" (-not $testReplaced.Valid -and $testReplaced.Reason -eq "replaced_screenshot") "Reason: $($testReplaced.Reason)"

# 8.10 Missing record
$missingRecordPath = Join-Path $testTempDir "non_existent_compact_record.json"
$testMissing = Test-CoordinatedCompactEvidenceRecord -RecordPath $missingRecordPath -ScreenshotPath $testPng
Assert-UnitTest "CompactEvidence: Missing record fails with missing_record" (-not $testMissing.Valid -and $testMissing.Reason -eq "missing_record") "Reason: $($testMissing.Reason)"

# Restore valid PNG for negative validator tests
& $generateDecodablePng $testPng 800 600

# 8.11 Contradictory verification: Verified=false with MeasurementStatus="coordinated_capture_verified"
$recordContradictory = $coordValid.Record.Clone()
$recordContradictory.Verified = $false
$recordContradictoryPath = Join-Path $testTempDir "contradictory_record.json"
$recordContradictory | ConvertTo-Json -Depth 4 | Set-Content -Path $recordContradictoryPath -Encoding UTF8
$testContradictory = Test-CoordinatedCompactEvidenceRecord -RecordPath $recordContradictoryPath -ScreenshotPath $testPng
Assert-UnitTest "CompactEvidence: Verified=false with coordinated_capture_verified fails with unverified_capture" (-not $testContradictory.Valid -and $testContradictory.Reason -eq "unverified_capture") "Reason: $($testContradictory.Reason)"

# 8.12 String-valued verification: Verified="true" (string) fails with unverified_capture
$recordStringVerified = $coordValid.Record.Clone()
$recordStringVerified.Verified = "true"
$recordStringVerifiedPath = Join-Path $testTempDir "string_verified_record.json"
$recordStringVerified | ConvertTo-Json -Depth 4 | Set-Content -Path $recordStringVerifiedPath -Encoding UTF8
$testStringVerified = Test-CoordinatedCompactEvidenceRecord -RecordPath $recordStringVerifiedPath -ScreenshotPath $testPng
Assert-UnitTest "CompactEvidence: String-valued Verified field fails with unverified_capture" (-not $testStringVerified.Valid -and $testStringVerified.Reason -eq "unverified_capture") "Reason: $($testStringVerified.Reason)"

# 8.13 Inconsistent dimensions: Physical 800x600 at 96 DPI but Logical 400x300
$recordInconsistent = $coordValid.Record.Clone()
$recordInconsistent.LogicalWidth = 400
$recordInconsistent.LogicalHeight = 300
$recordInconsistentPath = Join-Path $testTempDir "inconsistent_dimensions_record.json"
$recordInconsistent | ConvertTo-Json -Depth 4 | Set-Content -Path $recordInconsistentPath -Encoding UTF8
$testInconsistent = Test-CoordinatedCompactEvidenceRecord -RecordPath $recordInconsistentPath -ScreenshotPath $testPng
Assert-UnitTest "CompactEvidence: Inconsistent dimensions fail with inconsistent_dimensions" (-not $testInconsistent.Valid -and $testInconsistent.Reason -eq "inconsistent_dimensions") "Reason: $($testInconsistent.Reason)"

# 8.14 Non-positive dimensions: PhysicalWidth = -800
$recordNonPositiveDim = $coordValid.Record.Clone()
$recordNonPositiveDim.PhysicalWidth = -800
$recordNonPositiveDimPath = Join-Path $testTempDir "non_positive_dim_record.json"
$recordNonPositiveDim | ConvertTo-Json -Depth 4 | Set-Content -Path $recordNonPositiveDimPath -Encoding UTF8
$testNonPositiveDim = Test-CoordinatedCompactEvidenceRecord -RecordPath $recordNonPositiveDimPath -ScreenshotPath $testPng
Assert-UnitTest "CompactEvidence: Non-positive dimensions fail with missing_measurements" (-not $testNonPositiveDim.Valid -and $testNonPositiveDim.Reason -eq "missing_measurements") "Reason: $($testNonPositiveDim.Reason)"

# 8.15 Non-positive DPI: DpiValue = 0
$recordNonPositiveDpi = $coordValid.Record.Clone()
$recordNonPositiveDpi.DpiValue = 0
$recordNonPositiveDpiPath = Join-Path $testTempDir "non_positive_dpi_record.json"
$recordNonPositiveDpi | ConvertTo-Json -Depth 4 | Set-Content -Path $recordNonPositiveDpiPath -Encoding UTF8
$testNonPositiveDpi = Test-CoordinatedCompactEvidenceRecord -RecordPath $recordNonPositiveDpiPath -ScreenshotPath $testPng
Assert-UnitTest "CompactEvidence: Non-positive DPI fails with unknown_dpi" (-not $testNonPositiveDpi.Valid -and $testNonPositiveDpi.Reason -eq "unknown_dpi") "Reason: $($testNonPositiveDpi.Reason)"

Remove-Item -Path $testTempDir -Recurse -Force -ErrorAction SilentlyContinue

$results = @()

foreach ($test in $testScenarios) {
    Write-Host "`n>>> Running Scenario: $($test.Name)..." -ForegroundColor Cyan
    
    $outLog = "test_out_$($test.Name).log"
    $errLog = "test_err_$($test.Name).log"
    if (Test-Path $outLog) { Remove-Item $outLog -Force }
    if (Test-Path $errLog) { Remove-Item $errLog -Force }

    $allArgs = @("-ExecutionPolicy", "Bypass", "-File", "tool\run_operator_walkthrough.ps1") + $test.Args
    $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $allArgs -RedirectStandardOutput $outLog -RedirectStandardError $errLog -PassThru -Wait
    $exitCode = $proc.ExitCode

    $stdout = if (Test-Path $outLog) { Get-Content $outLog -Raw } else { "" }
    $stderr = if (Test-Path $errLog) { Get-Content $errLog -Raw } else { "" }
    $combined = $stdout + "`n" + $stderr

    # Check assertions:
    # 1. On failure, operator checklist instructions must not indicate success
    $hasZeroDriftOnFailure = ($exitCode -ne 0 -and $stdout -match "ZERO DRIFT CONFIRMED")
    
    # 2. Check launch count
    $launchMatches = [regex]::Matches($stdout, "Process created\. PID:").Count
    
    # 3. For baseline failures, launch count must be exactly 0
    $isBaselineScenario = $test.Name.StartsWith("baseline_")
    $passedLaunchCount = if ($isBaselineScenario) { $launchMatches -eq 0 } else { $launchMatches -le 1 }

    # 4. Exit code matches expected
    $passedExit = ($exitCode -eq $test.ExpectedExit)
    
    # 5. ZERO DRIFT suppressed on failure
    $passedZeroDriftCheck = -not $hasZeroDriftOnFailure

    # 6. Correct success label
    $hasCorrectSuccessLabel = if ($test.ExpectedExit -eq 0) { 
        $stdout -match "evidence collection complete--independent review pending" 
    } else { 
        -not ($stdout -match "evidence collection complete")
    }

    # 7. Scenario-specific assertion check
    $passedPrimaryPattern = $combined -match $test.ExpectedPattern
    $passedSecondaryPattern = if ($test.ContainsKey("SecondaryPattern")) { $combined -match $test.SecondaryPattern } else { $true }
    $passedScenarioAssertion = $passedPrimaryPattern -and $passedSecondaryPattern

    $overallPass = $passedExit -and $passedLaunchCount -and $passedZeroDriftCheck -and $hasCorrectSuccessLabel -and $passedScenarioAssertion
    $statusColor = if ($overallPass) { "Green" } else { "Red" }

    $resultObj = [PSCustomObject]@{
        Scenario               = $test.Name
        ExitCode               = $exitCode
        ExpectedExit           = $test.ExpectedExit
        SpecificAssertion      = $passedScenarioAssertion
        PassedLaunchCount      = $passedLaunchCount
        NoZeroDriftOnFailure   = $passedZeroDriftCheck
        CorrectLabel           = $hasCorrectSuccessLabel
        LaunchCount            = $launchMatches
        Result                 = if ($overallPass) { "PASS" } else { "FAIL" }
    }
    $results += $resultObj

    Write-Host "ExitCode: $exitCode (Expected: $($test.ExpectedExit)), SpecificAssertion: $passedScenarioAssertion, LaunchCount: $launchMatches, ZeroDriftCheck: $passedZeroDriftCheck => Result: $($resultObj.Result)" -ForegroundColor $statusColor
}

Write-Host "`n=================================================================" -ForegroundColor Cyan
Write-Host " SUMMARY OF MOCK CONTROL FLOW & INVARIANT VALIDATION TESTS " -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan
$results | Format-Table -AutoSize

$failedUnitTests = @($unitTestResults | Where-Object { -not $_.Passed })
$failedScenarios = @($results | Where-Object { $_.Result -ne "PASS" })

if ($failedUnitTests.Count -gt 0) {
    Write-Host "`nUNIT TESTS FAILED: $($failedUnitTests.Count) of $($unitTestResults.Count) unit tests failed!" -ForegroundColor Red
    $failedUnitTests | Format-Table -AutoSize
} else {
    Write-Host "`nUNIT TESTS PASSED: All $($unitTestResults.Count) helper & compact evidence unit tests passed!" -ForegroundColor Green
}

if ($failedScenarios.Count -gt 0 -or $failedUnitTests.Count -gt 0) {
    Write-Host "`nTEST SUITE FAILED: $($failedScenarios.Count) scenario(s) failed, $($failedUnitTests.Count) unit test(s) failed!`n" -ForegroundColor Red
    exit 1
} else {
    Write-Host "`nTEST SUITE PASSED: All $($unitTestResults.Count) unit tests and all $($results.Count) launcher scenarios passed successfully!`n" -ForegroundColor Green
    exit 0
}
