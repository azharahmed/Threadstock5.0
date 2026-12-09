<#
.SYNOPSIS
    ThreadStock 5.0 - Stage 6 Tier B Operator-Controlled Native Walkthrough Script
.DESCRIPTION
    Guarded operator-controlled launch-and-capture script for Stage 6 Tier B.
    Validates binaries, database baseline invariants with exact structured field checks,
    process lifecycle, runtime activation log, native visible window (IsWindowVisible),
    guides operator sign-in and requires the 5 evidence screenshots + completed operator checklist,
    confirms process closure in OS before settled post-execution comparison, and performs
    authoritative before/after zero-drift database comparison.
#>

[CmdletBinding()]
param(
    [string]$TargetExe = "build\windows\x64\runner\Release\threadstock.exe",
    [string]$TargetAppSo = "build\windows\x64\runner\Release\data\app.so",
    [string]$ProbesSql = "tool\stage6_tier_b_readonly_probes.sql",
    [string]$OutputBaseDir = "review_packages\transfers\stage6",
    [string]$MockScenario = "",
    [switch]$FunctionsOnly = $false
)

$ErrorActionPreference = "Stop"

# Derive absolute repository root from $PSScriptRoot
$RepoRoot = if ($PSScriptRoot) {
    [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
} elseif ($MyInvocation.MyCommand.Path) {
    [System.IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) ".."))
} else {
    [System.IO.Path]::GetFullPath((Get-Location).Path)
}

function Resolve-RepoPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $Path
    }
    if ([System.IO.Path]::IsPathRooted($Path)) {
        return [System.IO.Path]::GetFullPath($Path)
    }
    return [System.IO.Path]::GetFullPath((Join-Path $RepoRoot $Path))
}

$TargetExe = Resolve-RepoPath $TargetExe
$TargetAppSo = Resolve-RepoPath $TargetAppSo
$ProbesSql = Resolve-RepoPath $ProbesSql
$OutputBaseDir = Resolve-RepoPath $OutputBaseDir

# Keep .NET process working directory aligned with repository root
try {
    [System.IO.Directory]::SetCurrentDirectory($RepoRoot)
} catch {}

# P/Invoke declaration for Win32 API
if (-not ([System.Management.Automation.PSTypeName]'ThreadStockNativeHelper').Type) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class ThreadStockNativeHelper {
    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool IsWindow(IntPtr hWnd);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);

    public const uint PW_CLIENTONLY = 0x00000001;

    [DllImport("user32.dll", SetLastError = true)]
    public static extern uint GetDpiForWindow(IntPtr hWnd);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr OpenProcess(uint processAccess, bool bInheritHandle, int processId);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool GetExitCodeProcess(IntPtr hProcess, out uint lpExitCode);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool CloseHandle(IntPtr hObject);

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    public const uint PROCESS_QUERY_LIMITED_INFORMATION = 0x1000;
    public const uint SYNCHRONIZE = 0x00100000;
}
'@
}

function Get-WindowViewportMetrics {
    param([IntPtr]$hWnd)
    if ($hWnd -eq [IntPtr]::Zero) {
        return @{ PhysicalWidth = 0; PhysicalHeight = 0; Dpi = $null; DpiKnown = $false; ScaleFactor = $null; LogicalWidth = $null; LogicalHeight = $null; PlannedValid = $false }
    }
    if ($MockScenario -and ($hWnd -eq [IntPtr]99999 -or $hWnd -eq [IntPtr]77777)) {
        return @{
            PhysicalWidth  = 800
            PhysicalHeight = 600
            Dpi            = 96
            DpiKnown       = $true
            ScaleFactor    = 1.0
            LogicalWidth   = 800
            LogicalHeight  = 600
            PlannedValid   = $true
        }
    }
    try {
        $rect = New-Object ThreadStockNativeHelper+RECT
        $ok = [ThreadStockNativeHelper]::GetClientRect($hWnd, [ref]$rect)
        if (-not $ok) {
            return @{ PhysicalWidth = 0; PhysicalHeight = 0; Dpi = $null; DpiKnown = $false; ScaleFactor = $null; LogicalWidth = $null; LogicalHeight = $null; PlannedValid = $false }
        }
        $physWidth = $rect.Right - $rect.Left
        $physHeight = $rect.Bottom - $rect.Top

        $dpi = $null
        $dpiKnown = $false
        try {
            $rawDpi = [ThreadStockNativeHelper]::GetDpiForWindow($hWnd)
            if ($rawDpi -ne 0) {
                $dpi = [int]$rawDpi
                $dpiKnown = $true
            }
        } catch {
            $dpi = $null
            $dpiKnown = $false
        }

        $scaleFactor = if ($dpiKnown) { [double]$dpi / 96.0 } else { $null }
        $logicalWidth = if ($dpiKnown) { [Math]::Round($physWidth / $scaleFactor) } else { $null }
        $logicalHeight = if ($dpiKnown) { [Math]::Round($physHeight / $scaleFactor) } else { $null }

        return @{
            PhysicalWidth  = $physWidth
            PhysicalHeight = $physHeight
            Dpi            = $dpi
            DpiKnown       = $dpiKnown
            ScaleFactor    = $scaleFactor
            LogicalWidth   = $logicalWidth
            LogicalHeight  = $logicalHeight
            PlannedValid   = $true
        }
    } catch {
        return @{ PhysicalWidth = 0; PhysicalHeight = 0; Dpi = $null; DpiKnown = $false; ScaleFactor = $null; LogicalWidth = $null; LogicalHeight = $null; PlannedValid = $false }
    }
}

function Invoke-NativeIsWindow {
    param([IntPtr]$hWnd, [hashtable]$Hooks)
    if ($Hooks -and $Hooks.ContainsKey("IsWindow")) {
        return & $Hooks["IsWindow"] $hWnd
    }
    if ($MockScenario -and ($hWnd -eq [IntPtr]99999 -or $hWnd -eq [IntPtr]77777)) {
        return $true
    }
    return [ThreadStockNativeHelper]::IsWindow($hWnd)
}

function Invoke-NativeGetWindowThreadProcessId {
    param([IntPtr]$hWnd, [ref]$OutProcessId, [hashtable]$Hooks)
    if ($Hooks -and $Hooks.ContainsKey("GetWindowThreadProcessId")) {
        $hookVal = & $Hooks["GetWindowThreadProcessId"] $hWnd
        if ($hookVal -is [hashtable]) {
            $OutProcessId.Value = [uint32]$hookVal.ProcessId
            return [uint32]$hookVal.ThreadId
        } else {
            $OutProcessId.Value = [uint32]$hookVal
            return [uint32]1
        }
    }
    if ($MockScenario -and ($hWnd -eq [IntPtr]99999 -or $hWnd -eq [IntPtr]77777) -and $Process) {
        $OutProcessId.Value = [uint32]$Process.Id
        return [uint32]1
    }
    $localPid = [uint32]0
    $null = [ThreadStockNativeHelper]::GetWindowThreadProcessId($hWnd, [ref]$localPid)
    $OutProcessId.Value = $localPid
    return [uint32]0
}

function Invoke-NativeEnumWindows {
    param([scriptblock]$Callback, [hashtable]$Hooks)
    if ($Hooks -and $Hooks.ContainsKey("EnumWindows")) {
        $res = & $Hooks["EnumWindows"] $Callback
        if ($res -is [System.Array]) {
            return [bool]$res[-1]
        }
        return [bool]$res
    }
    $cb = [ThreadStockNativeHelper+EnumWindowsProc]$Callback
    return [ThreadStockNativeHelper]::EnumWindows($cb, [IntPtr]::Zero)
}

function Invoke-NativeIsIconic {
    param([IntPtr]$hWnd, [hashtable]$Hooks)
    if ($Hooks -and $Hooks.ContainsKey("IsIconic")) {
        return & $Hooks["IsIconic"] $hWnd
    }
    return [ThreadStockNativeHelper]::IsIconic($hWnd)
}

function Invoke-NativeIsWindowVisible {
    param([IntPtr]$hWnd, [hashtable]$Hooks)
    if ($Hooks -and $Hooks.ContainsKey("IsWindowVisible")) {
        return & $Hooks["IsWindowVisible"] $hWnd
    }
    return [ThreadStockNativeHelper]::IsWindowVisible($hWnd)
}

function Invoke-NativePrintWindow {
    param([IntPtr]$hWnd, [IntPtr]$hdc, [uint32]$Flags = 1, [hashtable]$Hooks = $null)
    if ($Hooks -and $Hooks.ContainsKey("PrintWindow")) {
        return [bool](& $Hooks["PrintWindow"] $hWnd $hdc $Flags)
    }
    return [ThreadStockNativeHelper]::PrintWindow($hWnd, $hdc, $Flags)
}

function Get-ProcessWindows {
    param(
        [int]$ProcessId,
        [hashtable]$NativeHooks = $null
    )
    $effectiveHooks = if ($NativeHooks) { $NativeHooks } elseif ($script:NativeHooks) { $script:NativeHooks } else { $null }
    $list = New-Object System.Collections.Generic.List[IntPtr]
    $enumSucceeded = $false
    try {
        $callback = {
            param([IntPtr]$hWnd, [IntPtr]$lParam)
            $windowOwnerProcessId = [uint32]0
            $null = Invoke-NativeGetWindowThreadProcessId -hWnd $hWnd -OutProcessId ([ref]$windowOwnerProcessId) -Hooks $effectiveHooks
            if ($windowOwnerProcessId -eq $ProcessId) {
                $list.Add($hWnd)
            }
            return $true
        }
        $enumSucceeded = Invoke-NativeEnumWindows -Callback $callback -Hooks $effectiveHooks
    } catch {
        $enumSucceeded = $false
    }
    return @{ List = $list; Succeeded = $enumSucceeded }
}

function Get-ProcessWindowState {
    param(
        [int]$ProcessId,
        [IntPtr]$KnownHwnd,
        [string]$MockState = "",
        [hashtable]$NativeHooks = $null
    )
    $effectiveHooks = if ($NativeHooks) { $NativeHooks } elseif ($script:NativeHooks) { $script:NativeHooks } else { $null }

    if (-not $effectiveHooks) {
        if ($MockState) {
            switch ($MockState) {
                "mock_window_visible"   { return @{ State = "visible";   Hwnd = [IntPtr]99999; IsValid = $true; IsVisible = $true; IsMinimized = $false; IsReplacement = $false } }
                "mock_window_minimized" { return @{ State = "minimized"; Hwnd = [IntPtr]99999; IsValid = $true; IsVisible = $false; IsMinimized = $true; IsReplacement = $false } }
                "mock_window_hidden"    { return @{ State = "hidden";    Hwnd = [IntPtr]99999; IsValid = $true; IsVisible = $false; IsMinimized = $false; IsReplacement = $false } }
                "mock_window_replaced"  { return @{ State = "visible";   Hwnd = [IntPtr]77777; IsValid = $true; IsVisible = $true; IsMinimized = $false; IsReplacement = $true } }
                "mock_window_destroyed" { return @{ State = "destroyed"; Hwnd = [IntPtr]::Zero; IsValid = $false; IsVisible = $false; IsMinimized = $false; IsReplacement = $false } }
            }
        }

        if ($MockScenario) {
            switch ($MockScenario) {
                "minimized_window_grace_reset" {
                    $script:MockWinIter++
                    if ($script:MockWinIter -eq 1) {
                        return @{ State = "minimized"; Hwnd = [IntPtr]99999; IsValid = $true; IsVisible = $false; IsMinimized = $true; IsReplacement = $false }
                    } else {
                        return @{ State = "visible"; Hwnd = [IntPtr]99999; IsValid = $true; IsVisible = $true; IsMinimized = $false; IsReplacement = $false }
                    }
                }
                "hidden_to_visible_transition" {
                    $script:MockWinIter++
                    if ($script:MockWinIter -eq 1) {
                        return @{ State = "hidden"; Hwnd = [IntPtr]99999; IsValid = $true; IsVisible = $false; IsMinimized = $false; IsReplacement = $false }
                    } else {
                        return @{ State = "visible"; Hwnd = [IntPtr]99999; IsValid = $true; IsVisible = $true; IsMinimized = $false; IsReplacement = $false }
                    }
                }
                "enum_windows_failure_recovery" {
                    $script:MockWinIter++
                    if ($script:MockWinIter -eq 1) {
                        return @{ State = "enumeration_failed"; Hwnd = [IntPtr]::Zero; IsValid = $false; IsVisible = $false; IsMinimized = $false; IsReplacement = $false }
                    } else {
                        return @{ State = "visible"; Hwnd = [IntPtr]99999; IsValid = $true; IsVisible = $true; IsMinimized = $false; IsReplacement = $false }
                    }
                }
                "replacement_hwnd_detected" {
                    return @{ State = "visible"; Hwnd = [IntPtr]77777; IsValid = $true; IsVisible = $true; IsMinimized = $false; IsReplacement = $true }
                }
                "destroyed_window_forced_exit" {
                    return @{ State = "destroyed"; Hwnd = [IntPtr]::Zero; IsValid = $false; IsVisible = $false; IsMinimized = $false; IsReplacement = $false }
                }
                "termination_access_denied" {
                    return @{ State = "destroyed"; Hwnd = [IntPtr]::Zero; IsValid = $false; IsVisible = $false; IsMinimized = $false; IsReplacement = $false }
                }
                default {
                    if ($KnownHwnd -eq [IntPtr]99999) {
                        return @{ State = "visible"; Hwnd = [IntPtr]99999; IsValid = $true; IsVisible = $true; IsMinimized = $false; IsReplacement = $false }
                    }
                }
            }
        }
    }

    $candidates = New-Object System.Collections.Generic.List[IntPtr]
    if ($KnownHwnd -ne [IntPtr]::Zero) {
        try {
            if (Invoke-NativeIsWindow -hWnd $KnownHwnd -Hooks $effectiveHooks) {
                $windowOwnerProcessId = [uint32]0
                $null = Invoke-NativeGetWindowThreadProcessId -hWnd $KnownHwnd -OutProcessId ([ref]$windowOwnerProcessId) -Hooks $effectiveHooks
                if ($windowOwnerProcessId -eq $ProcessId) {
                    $candidates.Add($KnownHwnd)
                }
            }
        } catch {}
    }

    $procRes = Get-ProcessWindows -ProcessId $ProcessId -NativeHooks $effectiveHooks
    $procWindows = $procRes.List
    foreach ($w in $procWindows) {
        if (-not $candidates.Contains($w)) {
            try {
                if (Invoke-NativeIsWindow -hWnd $w -Hooks $effectiveHooks) {
                    $candidates.Add($w)
                }
            } catch {}
        }
    }

    if ($candidates.Count -eq 0) {
        if (-not $procRes.Succeeded) {
            return @{ State = "enumeration_failed"; Hwnd = [IntPtr]::Zero; IsValid = $false; IsVisible = $false; IsMinimized = $false; IsReplacement = $false }
        }
        return @{ State = "destroyed"; Hwnd = [IntPtr]::Zero; IsValid = $false; IsVisible = $false; IsMinimized = $false; IsReplacement = $false }
    }

    # Check minimized state explicitly:
    foreach ($w in $candidates) {
        try {
            if (Invoke-NativeIsIconic -hWnd $w -Hooks $effectiveHooks) {
                $isRep = ($KnownHwnd -ne [IntPtr]::Zero -and $w -ne $KnownHwnd)
                return @{ State = "minimized"; Hwnd = $w; IsValid = $true; IsVisible = $false; IsMinimized = $true; IsReplacement = $isRep }
            }
        } catch {}
    }

    # Check visible state:
    foreach ($w in $candidates) {
        try {
            if (Invoke-NativeIsWindowVisible -hWnd $w -Hooks $effectiveHooks) {
                $isMin = Invoke-NativeIsIconic -hWnd $w -Hooks $effectiveHooks
                $isRep = ($KnownHwnd -ne [IntPtr]::Zero -and $w -ne $KnownHwnd)
                return @{ State = "visible"; Hwnd = $w; IsValid = $true; IsVisible = $true; IsMinimized = $isMin; IsReplacement = $isRep }
            }
        } catch {}
    }

    $isRep = ($KnownHwnd -ne [IntPtr]::Zero -and $candidates[0] -ne $KnownHwnd)
    return @{ State = "hidden"; Hwnd = $candidates[0]; IsValid = $true; IsVisible = $false; IsMinimized = $false; IsReplacement = $isRep }
}

$PredefinedChecklistSteps = @(
    "01_sign_in",
    "02_transfers_overview",
    "03_receiving_queue",
    "04_target_transfer_detail",
    "05_compact_layout",
    "06_keyboard_focus",
    "07_teardown"
)

function Get-TrackedProcessExitCode {
    param(
        [System.Diagnostics.Process]$Proc,
        [IntPtr]$NativeHandle
    )

    if ($MockScenario -eq "unknown_exit_status") {
        return @{ Known = $false; Code = $null }
    }

    if ($NativeHandle -ne [IntPtr]::Zero) {
        $code = [uint32]0
        $ok = [ThreadStockNativeHelper]::GetExitCodeProcess($NativeHandle, [ref]$code)
        if ($ok -and $code -ne 259) {
            $signedCode = [System.BitConverter]::ToInt32([System.BitConverter]::GetBytes($code), 0)
            return @{ Known = $true; Code = $signedCode }
        }
    }

    if ($Proc) {
        try {
            $Proc.Refresh()
            if ($Proc.HasExited -and $null -ne $Proc.ExitCode) {
                return @{ Known = $true; Code = [int]$Proc.ExitCode }
            }
        } catch {}
    }

    return @{ Known = $false; Code = $null }
}

function Capture-CoordinatedCompactEvidence {
    param(
        [IntPtr]$hWnd,
        [int]$ProcessId,
        [string]$ScreenshotPath,
        [string]$EvidenceOutDir,
        [scriptblock]$ImageCaptureHook = $null,
        [hashtable]$ViewportHook = $null,
        [hashtable]$NativeHooks = $null
    )
    $timestampUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    $effectiveHooks = if ($NativeHooks) { $NativeHooks } elseif ($script:NativeHooks) { $script:NativeHooks } else { $null }

    # 1. Reject non-positive PID
    if ($ProcessId -le 0) {
        return @{
            Verified     = $false
            Status       = "invalid_process_id"
            TimestampUtc = $timestampUtc
        }
    }

    # 2. Reject invalid HWND or failed window existence
    if ($hWnd -eq [IntPtr]::Zero -or -not (Invoke-NativeIsWindow -hWnd $hWnd -Hooks $effectiveHooks)) {
        return @{
            Verified     = $false
            Status       = "invalid_hwnd"
            TimestampUtc = $timestampUtc
        }
    }

    # 3. Reject HWND ownership mismatch
    $windowOwnerPid = [uint32]0
    $null = Invoke-NativeGetWindowThreadProcessId -hWnd $hWnd -OutProcessId ([ref]$windowOwnerPid) -Hooks $effectiveHooks
    if ($windowOwnerPid -ne [uint32]$ProcessId) {
        return @{
            Verified     = $false
            Status       = "unverified_owner_pid_mismatch"
            TimestampUtc = $timestampUtc
        }
    }

    # 4. Sample metrics immediately BEFORE capture
    $preMetrics = if ($ViewportHook -and $ViewportHook.ContainsKey("Pre")) {
        & $ViewportHook["Pre"] $hWnd
    } else {
        Get-WindowViewportMetrics -hWnd $hWnd
    }

    if (-not $preMetrics.PlannedValid -or $null -eq $preMetrics.PhysicalWidth -or $null -eq $preMetrics.PhysicalHeight -or $preMetrics.PhysicalWidth -le 0 -or $preMetrics.PhysicalHeight -le 0) {
        return @{
            Verified     = $false
            Status       = "pre_metrics_invalid"
            TimestampUtc = $timestampUtc
        }
    }

    # 5. Capture attempt into a unique temporary image file to isolate from any existing screenshot
    $tempAttemptPath = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), ("threadstock_capture_" + [Guid]::NewGuid().ToString("N") + ".png"))
    $captureSucceeded = $false

    try {
        if ($ImageCaptureHook) {
            & $ImageCaptureHook $tempAttemptPath $hWnd $preMetrics
            $captureSucceeded = (Test-Path $tempAttemptPath) -and ((Get-Item $tempAttemptPath).Length -gt 0)
        } elseif ($MockScenario -and ($hWnd -eq [IntPtr]99999 -or $hWnd -eq [IntPtr]77777)) {
            Add-Type -AssemblyName System.Drawing
            $mbmp = New-Object System.Drawing.Bitmap($preMetrics.PhysicalWidth, $preMetrics.PhysicalHeight)
            $mgfx = [System.Drawing.Graphics]::FromImage($mbmp)
            $mgfx.Clear([System.Drawing.Color]::FromArgb(255, 30, 41, 59))
            $mgfx.Dispose()
            $mbmp.Save($tempAttemptPath, [System.Drawing.Imaging.ImageFormat]::Png)
            $mbmp.Dispose()
            $captureSucceeded = $true
        } else {
            $bmp = $null
            $gfx = $null
            $hdc = [IntPtr]::Zero
            try {
                Add-Type -AssemblyName System.Drawing
                $rect = New-Object ThreadStockNativeHelper+RECT
                $okRect = [ThreadStockNativeHelper]::GetClientRect($hWnd, [ref]$rect)
                $w = $rect.Right - $rect.Left
                $h = $rect.Bottom - $rect.Top
                if ($okRect -and $w -gt 0 -and $h -gt 0) {
                    $bmp = New-Object System.Drawing.Bitmap($w, $h)
                    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
                    $hdc = $gfx.GetHdc()
                    # PW_CLIENTONLY (1) captures the client-area consistent with GetClientRect
                    $pwOk = Invoke-NativePrintWindow -hWnd $hWnd -hdc $hdc -Flags 1 -Hooks $effectiveHooks
                    if ($pwOk) {
                        $gfx.ReleaseHdc($hdc)
                        $hdc = [IntPtr]::Zero
                        $bmp.Save($tempAttemptPath, [System.Drawing.Imaging.ImageFormat]::Png)
                        $captureSucceeded = (Test-Path $tempAttemptPath) -and ((Get-Item $tempAttemptPath).Length -gt 0)
                    }
                }
            } catch {
                $captureSucceeded = $false
            } finally {
                if ($hdc -ne [IntPtr]::Zero -and $gfx) {
                    try { $gfx.ReleaseHdc($hdc) } catch {}
                }
                if ($gfx) {
                    try { $gfx.Dispose() } catch {}
                }
                if ($bmp) {
                    try { $bmp.Dispose() } catch {}
                }
            }
        }
    } catch {
        $captureSucceeded = $false
    }

    if (-not $captureSucceeded) {
        if (Test-Path $tempAttemptPath) { Remove-Item -Path $tempAttemptPath -Force -ErrorAction SilentlyContinue }
        return @{
            Verified     = $false
            Status       = "capture_failed"
            TimestampUtc = $timestampUtc
        }
    }

    # 6. Decode resulting image and verify image dimensions match measured capture area
    $decodedImg = $null
    $decodedOk = $false
    $imgW = 0
    $imgH = 0
    try {
        Add-Type -AssemblyName System.Drawing
        $decodedImg = [System.Drawing.Image]::FromFile($tempAttemptPath)
        $imgW = $decodedImg.Width
        $imgH = $decodedImg.Height
        $decodedOk = $true
    } catch {
        $decodedOk = $false
    } finally {
        if ($decodedImg) {
            try { $decodedImg.Dispose() } catch {}
        }
    }

    if (-not $decodedOk) {
        if (Test-Path $tempAttemptPath) { Remove-Item -Path $tempAttemptPath -Force -ErrorAction SilentlyContinue }
        return @{
            Verified     = $false
            Status       = "malformed_image"
            TimestampUtc = $timestampUtc
        }
    }

    if ($imgW -ne $preMetrics.PhysicalWidth -or $imgH -ne $preMetrics.PhysicalHeight) {
        if (Test-Path $tempAttemptPath) { Remove-Item -Path $tempAttemptPath -Force -ErrorAction SilentlyContinue }
        return @{
            Verified     = $false
            Status       = "image_dimension_mismatch"
            TimestampUtc = $timestampUtc
        }
    }

    # 7. Sample metrics immediately AFTER capture
    $postMetrics = if ($ViewportHook -and $ViewportHook.ContainsKey("Post")) {
        & $ViewportHook["Post"] $hWnd
    } else {
        Get-WindowViewportMetrics -hWnd $hWnd
    }

    # 8. Detect window/DPI/size changes during capture
    $changedDuringCapture = $false
    if (-not $postMetrics.PlannedValid) {
        $changedDuringCapture = $true
    } elseif ($preMetrics.PhysicalWidth -ne $postMetrics.PhysicalWidth -or
              $preMetrics.PhysicalHeight -ne $postMetrics.PhysicalHeight -or
              $preMetrics.Dpi -ne $postMetrics.Dpi -or
              $preMetrics.DpiKnown -ne $postMetrics.DpiKnown) {
        $changedDuringCapture = $true
    }

    if ($changedDuringCapture) {
        if (Test-Path $tempAttemptPath) { Remove-Item -Path $tempAttemptPath -Force -ErrorAction SilentlyContinue }
        return @{
            Verified          = $false
            MeasurementStatus = "unverified_changed_during_capture"
            Status            = "changed_viewport"
            TimestampUtc      = $timestampUtc
        }
    }

    if (-not $postMetrics.DpiKnown -or $null -eq $postMetrics.Dpi -or $postMetrics.Dpi -le 0) {
        if (Test-Path $tempAttemptPath) { Remove-Item -Path $tempAttemptPath -Force -ErrorAction SilentlyContinue }
        return @{
            Verified          = $false
            MeasurementStatus = "unverified_unknown_dpi"
            Status            = "unknown_dpi"
            TimestampUtc      = $timestampUtc
        }
    }

    # 9. Now that capture, decoding, dimension matching, and viewport stability all passed, publish screenshot
    Copy-Item -Path $tempAttemptPath -Destination $ScreenshotPath -Force
    Remove-Item -Path $tempAttemptPath -Force -ErrorAction SilentlyContinue

    $pngBytes = [System.IO.File]::ReadAllBytes($ScreenshotPath)
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    $hashBytes = $sha256.ComputeHash($pngBytes)
    $hashHex = [System.BitConverter]::ToString($hashBytes).Replace("-", "").ToLowerInvariant()

    $logicalCompliance = $false
    # Viewport target: exact 800x600 logical resolution.
    # Allowable desktop framing & OS chrome tolerance range: 750-850 logical width x 550-650 logical height.
    if ($postMetrics.LogicalWidth -ge 750 -and $postMetrics.LogicalWidth -le 850 -and
        $postMetrics.LogicalHeight -ge 550 -and $postMetrics.LogicalHeight -le 650) {
        $logicalCompliance = $true
    }

    $measurementStatus = "coordinated_capture_verified"
    $verified = $true

    $record = @{
        CaptureTimestampUtc      = $timestampUtc
        TargetPid                = $ProcessId
        TargetHwnd               = $hWnd.ToInt64()
        ScreenshotFilename       = [System.IO.Path]::GetFileName($ScreenshotPath)
        ScreenshotSha256         = $hashHex
        MeasurementStatus        = $measurementStatus
        Verified                 = $verified
        PhysicalWidth            = $postMetrics.PhysicalWidth
        PhysicalHeight           = $postMetrics.PhysicalHeight
        DpiKnown                 = $postMetrics.DpiKnown
        DpiValue                 = $postMetrics.Dpi
        ScaleFactor              = $postMetrics.ScaleFactor
        LogicalWidth             = $postMetrics.LogicalWidth
        LogicalHeight            = $postMetrics.LogicalHeight
        ViewportSpecification    = @{
            TargetLogicalWidth   = 800
            TargetLogicalHeight  = 600
            Description          = "Nominal design system compact layout target (exact 800x600 logical pixels)"
            ToleranceRange       = "Width: 750-850 logical px, Height: 550-650 logical px (allowable OS framing and non-client chrome tolerance)"
            MinLogicalWidth      = 750
            MaxLogicalWidth      = 850
            MinLogicalHeight     = 550
            MaxLogicalHeight     = 650
        }
        LogicalComplianceClaimed = $logicalCompliance
    }

    $outJsonPath = Join-Path $EvidenceOutDir "compact_viewport_evidence.json"
    $record | ConvertTo-Json -Depth 4 | Set-Content -Path $outJsonPath -Encoding UTF8

    return @{
        Verified = $verified
        Record   = $record
        JsonPath = $outJsonPath
    }
}

function Test-CoordinatedCompactEvidenceRecord {
    param(
        [string]$RecordPath,
        [string]$ScreenshotPath
    )

    if (-not (Test-Path $RecordPath) -or (Get-Item $RecordPath).Length -eq 0) {
        return @{ Valid = $false; Reason = "missing_record"; Error = "Coordinated compact evidence record is missing: $RecordPath" }
    }

    $raw = [System.IO.File]::ReadAllText($RecordPath, [System.Text.Encoding]::UTF8)
    $rec = $null
    try {
        $rec = $raw | ConvertFrom-Json
    } catch {
        return @{ Valid = $false; Reason = "invalid_record_json"; Error = "Cannot parse compact evidence JSON: $($_.Exception.Message)" }
    }

    if ($null -eq $rec) {
        return @{ Valid = $false; Reason = "invalid_record_json"; Error = "Parsed record is null" }
    }

    # Detect specific measurement failure statuses
    if ($rec.MeasurementStatus -eq "unverified_changed_during_capture") {
        return @{ Valid = $false; Reason = "changed_viewport"; Error = "Window dimensions or DPI changed during capture ($($rec.MeasurementStatus))" }
    }
    if ($rec.MeasurementStatus -eq "unverified_unknown_dpi" -or -not $rec.DpiKnown -or $null -eq $rec.DpiValue -or $rec.DpiValue -le 0) {
        return @{ Valid = $false; Reason = "unknown_dpi"; Error = "Window DPI is unknown or unverified ($($rec.DpiValue))" }
    }

    # Require both: Verified is explicitly boolean true AND MeasurementStatus is coordinated_capture_verified
    # Reject missing, non-boolean, false, string-valued, or contradictory verification fields
    if ($null -eq $rec.Verified -or $rec.Verified -isnot [bool] -or -not $rec.Verified) {
        return @{ Valid = $false; Reason = "unverified_capture"; Error = "Capture record Verified field must be explicitly boolean true (got: $($rec.Verified))" }
    }
    if ($rec.MeasurementStatus -ne "coordinated_capture_verified") {
        return @{ Valid = $false; Reason = "unverified_capture"; Error = "MeasurementStatus ($($rec.MeasurementStatus)) is not coordinated_capture_verified" }
    }

    # Missing measurements or hash
    if ($null -eq $rec.PhysicalWidth -or $null -eq $rec.PhysicalHeight -or $null -eq $rec.LogicalWidth -or $null -eq $rec.LogicalHeight -or $null -eq $rec.ScreenshotSha256) {
        return @{ Valid = $false; Reason = "missing_measurements"; Error = "Record lacks required dimensional measurements or screenshot hash" }
    }

    # Positive dimensions verification
    $physW = [double]$rec.PhysicalWidth
    $physH = [double]$rec.PhysicalHeight
    $logW = [double]$rec.LogicalWidth
    $logH = [double]$rec.LogicalHeight
    $dpi = [double]$rec.DpiValue

    if ($physW -le 0 -or $physH -le 0 -or $logW -le 0 -or $logH -le 0) {
        return @{ Valid = $false; Reason = "missing_measurements"; Error = "Recorded physical or logical dimensions are non-positive" }
    }

    # Internal consistency: Scale factor = DPI / 96, Logical = Round(Physical / ScaleFactor)
    $expectedScale = $dpi / 96.0
    $expectedLogW = [Math]::Round($physW / $expectedScale)
    $expectedLogH = [Math]::Round($physH / $expectedScale)

    if ([Math]::Abs($logW - $expectedLogW) -gt 2 -or [Math]::Abs($logH - $expectedLogH) -gt 2) {
        return @{ Valid = $false; Reason = "inconsistent_dimensions"; Error = "Logical dimensions (${logW}x${logH}) are inconsistent with physical dimensions (${physW}x${physH}) at DPI $dpi (expected ~${expectedLogW}x${expectedLogH})" }
    }

    # Out of range dimensions: Nominal target 800x600, tolerance 750-850 x 550-650
    if ($logW -lt 750 -or $logW -gt 850 -or $logH -lt 550 -or $logH -gt 650) {
        return @{ Valid = $false; Reason = "out_of_range_dimensions"; Error = "Logical dimensions (${logW}x${logH}) exceed allowable tolerance range [750-850 x 550-650] around 800x600 target" }
    }

    # Verify screenshot file exists and matches hash
    if (-not (Test-Path $ScreenshotPath) -or (Get-Item $ScreenshotPath).Length -eq 0) {
        return @{ Valid = $false; Reason = "screenshot_missing"; Error = "Screenshot file missing or empty: $ScreenshotPath" }
    }

    $actualBytes = [System.IO.File]::ReadAllBytes($ScreenshotPath)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $actualHash = [System.BitConverter]::ToString($sha.ComputeHash($actualBytes)).Replace("-", "").ToLowerInvariant()
    if ($actualHash -ne $rec.ScreenshotSha256.ToLowerInvariant()) {
        return @{ Valid = $false; Reason = "replaced_screenshot"; Error = "Screenshot SHA-256 ($actualHash) does not match recorded capture SHA-256 ($($rec.ScreenshotSha256))" }
    }

    return @{ Valid = $true; Reason = "valid_capture"; Record = $rec }
}

function Test-OperatorChecklist {
    param(
        [string]$FilePath,
        [string[]]$RequiredSteps,
        [switch]$AllowPendingTeardown
    )

    if (-not (Test-Path $FilePath) -or (Get-Item $FilePath).Length -eq 0) {
        return @{ Valid = $false; Error = "Operator checklist file is missing or empty: $FilePath" }
    }

    $rawJson = [System.IO.File]::ReadAllText($FilePath, [System.Text.Encoding]::UTF8)

    $jsonObj = $null
    try {
        $jsonObj = $rawJson | ConvertFrom-Json
    } catch {
        return @{ Valid = $false; Error = "Operator checklist is invalid JSON: $($_.Exception.Message)" }
    }

    if ($null -eq $jsonObj) {
        return @{ Valid = $false; Error = "Operator checklist JSON parsed to null" }
    }

    $stepsProp = $jsonObj.PSObject.Properties['steps']
    if ($null -eq $stepsProp -or $null -eq $stepsProp.Value) {
        return @{ Valid = $false; Error = "Operator checklist missing required 'steps' object" }
    }

    $stepsObj = $stepsProp.Value
    if ($stepsObj -isnot [System.Management.Automation.PSCustomObject]) {
        return @{ Valid = $false; Error = "Operator checklist 'steps' must be a JSON object, got: $($stepsObj.GetType().Name)" }
    }

    $stepProperties = @($stepsObj.PSObject.Properties)
    if ($stepProperties.Count -eq 0) {
        return @{ Valid = $false; Error = "Operator checklist 'steps' object is empty" }
    }

    foreach ($step in $RequiredSteps) {
        $pattern = '(?m)"' + [regex]::Escape($step) + '"\s*:'
        $keyMatches = [regex]::Matches($rawJson, $pattern)
        if ($keyMatches.Count -gt 1) {
            return @{ Valid = $false; Error = "Duplicate step key detected in checklist JSON: '$step' appears $($keyMatches.Count) times" }
        }
    }

    foreach ($reqStep in $RequiredSteps) {
        $prop = $stepsObj.PSObject.Properties[$reqStep]
        if ($null -eq $prop) {
            return @{ Valid = $false; Error = "Missing required checklist step: '$reqStep'" }
        }

        if ($null -eq $prop.Value) {
            return @{ Valid = $false; Error = "Checklist step '$reqStep' has null value; status string is required" }
        }
        if ($prop.Value -isnot [string]) {
            return @{ Valid = $false; Error = "Checklist step '$reqStep' has invalid value type '$($prop.Value.GetType().Name)'; status string is required" }
        }

        $valStr = ([string]$prop.Value).Trim()
        if ($valStr -eq "") {
            return @{ Valid = $false; Error = "Checklist step '$reqStep' has empty status" }
        }

        if ($reqStep -eq "07_teardown" -and $AllowPendingTeardown) {
            if ($valStr -eq "pending" -or $valStr -eq "completed") {
                continue
            } else {
                return @{ Valid = $false; Error = "Checklist step '$reqStep' status must be 'pending' or 'completed' during active walkthrough, got '$valStr'" }
            }
        }

        if ($valStr -ne "completed") {
            return @{ Valid = $false; Error = "Checklist step '$reqStep' has uncompleted status '$valStr' (expected 'completed')" }
        }
    }

    foreach ($prop in $stepProperties) {
        if ($RequiredSteps -notcontains $prop.Name) {
            return @{ Valid = $false; Error = "Unexpected step '$($prop.Name)' found in checklist steps object" }
        }
    }

    return @{ Valid = $true; Error = $null }
}

if ($FunctionsOnly) {
    return
}

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host " ThreadStock 5.0 -- Stage 6 Tier B Operator-Controlled Walkthrough " -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

if ($MockScenario) {
    Write-Host "[MOCK TEST MODE ENGAGED: $MockScenario]" -ForegroundColor Magenta
    Write-Host "NOTE: Console mock validation tests control flow only and does NOT prove Flutter window visibility or log capture." -ForegroundColor Magenta
}

$ExpectedExeHash = "df78369e0cb6120e6f4fa5c9d8f8ca61c840b575817c8a9c75b891e46827950b"
$ExpectedAppSoHash = "2fd0b52554c2cba203cc650d845094f22fdecc8d4a498f10878db8c6af09eb18"
$ExpectedActivation = "[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321)."

$LaunchCount = 0
$StartupSucceeded = $false
$OverallError = $false
$PostProbeFailed = $false
$PostProbeResult = "unattempted"
$ComparisonResult = "unattempted"
$ProcessClosureConfirmed = $false
$TerminationAttempted = $false
$TerminationAttemptType = "none"
$TerminationResult = "none"
$ProcessExitClassification = "unsettled"
$TerminationType = "none"
$WalkthroughEvidenceComplete = $false
$Process = $null
$PidVal = $null
$HwndVal = 0
$WindowTitle = ""
$ProcessPath = ""
$hNativeProc = [IntPtr]::Zero
$StartupClientMetricsStr = "Unavailable"
$CompactClientMetricsStr = "Unavailable"

# -------------------------------------------------------------------------
# Helper: Validate Baseline SQL Invariants (Exact Structured Parsing)
# -------------------------------------------------------------------------
function Test-AcceptedBaselineSql {
    param([string[]]$Lines)

    $text = $Lines -join "`n"
    $failures = @()

    $pattern = '(?s)[-+]{10,}\r?\n(.*?)\r?\n\s*\(\d+\s+rows?\)'
    $matches = [regex]::Matches($text, $pattern)

    if ($matches.Count -ne 11) {
        $failures += "Expected exactly 11 query result blocks in baseline probe, found $($matches.Count)"
        return $failures
    }

    function Parse-BlockRows($body) {
        $rList = @()
        foreach ($l in $body.Trim().Split("`n")) {
            $l = $l.Trim()
            if (-not $l) { continue }
            $cols = @($l.Split('|') | ForEach-Object { $_.Trim() })
            $rList += ,$cols
        }
        return ,$rList
    }

    # Query 1: Target Transfer (1 row)
    $r1 = Parse-BlockRows $matches[0].Groups[1].Value
    if ($r1.Count -ne 1) {
        $failures += "Query 1 (Target Transfer) expected exactly 1 row, got $($r1.Count)"
    } else {
        $c = $r1[0]
        if ($c[0] -ne '227c7b48-b607-45cc-85f2-bacd0aff6311') { $failures += "Target transfer id mismatch: expected 227c7b48-b607-45cc-85f2-bacd0aff6311, got '$($c[0])'" }
        if ($c[1] -ne '11111111-1111-1111-1111-111111111111') { $failures += "Target transfer business_id mismatch: got '$($c[1])'" }
        if ($c[2] -ne '33333333-3333-3333-3333-333333333333') { $failures += "Target transfer source_location_id mismatch: got '$($c[2])'" }
        if ($c[3] -ne '22222222-2222-2222-2222-222222222222') { $failures += "Target transfer destination_location_id mismatch: got '$($c[3])'" }
        if ($c[4] -ne 'received') { $failures += "Target transfer status mismatch: expected 'received', got '$($c[4])'" }
    }

    # Query 2: Target Transfer Line (1 row: qty 5, rec 4, recov 1)
    $r2 = Parse-BlockRows $matches[1].Groups[1].Value
    if ($r2.Count -ne 1) {
        $failures += "Query 2 (Target Line) expected exactly 1 row, got $($r2.Count)"
    } else {
        $c = $r2[0]
        if ($c[0] -ne '8f2954e4-2da2-42bb-aa6b-439d02cde206') { $failures += "Target line id mismatch: got '$($c[0])'" }
        if ($c[1] -ne '227c7b48-b607-45cc-85f2-bacd0aff6311') { $failures += "Target line transfer_id mismatch: got '$($c[1])'" }
        if ($c[2] -ne '11111111-1111-1111-1111-111111111111') { $failures += "Target line business_id mismatch: got '$($c[2])'" }
        if ($c[3] -ne '77777777-7777-7777-7777-777777777777') { $failures += "Target line variant_id mismatch: got '$($c[3])'" }
        if ($c[4] -ne 'Cashmere Knit Cardigan') { $failures += "Target line product_name mismatch: got '$($c[4])'" }
        if ($c[5] -ne 'CKC-CRM-M') { $failures += "Target line sku mismatch: got '$($c[5])'" }
        if ($c[6] -ne '5') { $failures += "Target line quantity mismatch: expected exactly '5', got '$($c[6])'" }
        if ($c[7] -ne '4') { $failures += "Target line received_quantity mismatch: expected exactly '4', got '$($c[7])'" }
        if ($c[8] -ne '1') { $failures += "Target line recovered_quantity mismatch: expected exactly '1', got '$($c[8])'" }
    }

    # Query 3: Target Transfer Ledger Rows (exactly 4 rows with deltas -5, +2, +2, +1)
    $r3 = Parse-BlockRows $matches[2].Groups[1].Value
    if ($r3.Count -ne 4) {
        $failures += "Query 3 (Ledger Rows) expected exactly 4 rows, got $($r3.Count)"
    } else {
        $expectedLedger = @{
            'd12b9239-80d0-4935-bd9a-5699b54a4a62' = @('33333333-3333-3333-3333-333333333333', 'transfer_out', '-5')
            'db986170-69d4-45f9-a69e-41000860a000' = @('22222222-2222-2222-2222-222222222222', 'transfer_in',  '2')
            '52146df8-242b-414f-b203-d39f23bb3e71' = @('22222222-2222-2222-2222-222222222222', 'transfer_in',  '2')
            '33e3687a-f824-4b93-a405-a8706c3d9b92' = @('22222222-2222-2222-2222-222222222222', 'transfer_in',  '1')
        }
        $seenLedger = @{}
        foreach ($row in $r3) {
            $lid = $row[0]
            if ($seenLedger.ContainsKey($lid)) {
                $failures += "Duplicate ledger row found: $lid"
            }
            $seenLedger[$lid] = $true
            if (-not $expectedLedger.ContainsKey($lid)) {
                $failures += "Unexpected ledger row found: $lid"
            } else {
                $exp = $expectedLedger[$lid]
                if ($row[1] -ne '11111111-1111-1111-1111-111111111111') { $failures += "Ledger row $lid business_id mismatch" }
                if ($row[2] -ne $exp[0]) { $failures += "Ledger row $lid location mismatch: expected $($exp[0]), got $($row[2])" }
                if ($row[3] -ne '77777777-7777-7777-7777-777777777777') { $failures += "Ledger row $lid variant_id mismatch" }
                if ($row[4] -ne $exp[1]) { $failures += "Ledger row $lid event_type mismatch: expected $($exp[1]), got $($row[4])" }
                if ($row[5] -ne $exp[2]) { $failures += "Ledger row $lid quantity_delta mismatch: expected $($exp[2]), got $($row[5])" }
                if ($row[6] -ne '227c7b48-b607-45cc-85f2-bacd0aff6311') { $failures += "Ledger row $lid reference_id mismatch" }
            }
        }
    }

    # Query 4: Target Recovery Record (1 row: qty 1)
    $r4 = Parse-BlockRows $matches[3].Groups[1].Value
    if ($r4.Count -ne 1) {
        $failures += "Query 4 (Recovery) expected exactly 1 row, got $($r4.Count)"
    } else {
        $c = $r4[0]
        if ($c[0] -ne '6afa49b9-96f1-489e-a0c1-d68c4cb7a216') { $failures += "Recovery id mismatch: got '$($c[0])'" }
        if ($c[1] -ne 'ed017f83-78d7-43a9-8a0c-be21175ba304') { $failures += "Recovery request_id mismatch: got '$($c[1])'" }
        if ($c[2] -ne '11111111-1111-1111-1111-111111111111') { $failures += "Recovery business_id mismatch: got '$($c[2])'" }
        if ($c[3] -ne '227c7b48-b607-45cc-85f2-bacd0aff6311') { $failures += "Recovery transfer_id mismatch: got '$($c[3])'" }
        if ($c[4] -ne '8f2954e4-2da2-42bb-aa6b-439d02cde206') { $failures += "Recovery line_id mismatch: got '$($c[4])'" }
        if ($c[5] -ne '1') { $failures += "Recovery quantity mismatch: expected exactly '1', got '$($c[5])'" }
    }

    # Query 5: Conserved Balances (Location 2222 -> 20, Location 3333 -> 45)
    $r5 = Parse-BlockRows $matches[4].Groups[1].Value
    if ($r5.Count -ne 2) {
        $failures += "Query 5 (Conserved Balances) expected exactly 2 rows, got $($r5.Count)"
    } else {
        $bMap = @{}
        foreach ($row in $r5) { $bMap[$row[0]] = @($row[1], $row[2]) }
        if (-not $bMap.ContainsKey('22222222-2222-2222-2222-222222222222') -or $bMap['22222222-2222-2222-2222-222222222222'][0] -ne '20' -or $bMap['22222222-2222-2222-2222-222222222222'][1] -ne '0') {
            $failures += "Conserved balance at loc 2222 mismatch: expected 20/0"
        }
        if (-not $bMap.ContainsKey('33333333-3333-3333-3333-333333333333') -or $bMap['33333333-3333-3333-3333-333333333333'][0] -ne '45' -or $bMap['33333333-3333-3333-3333-333333333333'][1] -ne '0') {
            $failures += "Conserved balance at loc 3333 mismatch: expected 45/0"
        }
    }

    # Query 6: Protected Silk Trench Coat (Location aaaa, variant dddd: 95 avail, 15 damaged)
    $r6 = Parse-BlockRows $matches[5].Groups[1].Value
    if ($r6.Count -ne 1) {
        $failures += "Query 6 (Silk Trench Coat) expected exactly 1 row, got $($r6.Count)"
    } else {
        $c = $r6[0]
        if ($c[0] -ne 'aaaa9999-bbbb-cccc-dddd-179198600006' -or $c[1] -ne 'dddd9999-eeee-ffff-0000-179198600006' -or $c[2] -ne '95' -or $c[3] -ne '15') {
            $failures += "Protected Silk Trench Coat balance mismatch: expected 95/15, got '$($c[2])/$($c[3])'"
        }
    }

    # Query 7: Pilot Counts (20 transfers, 51 ledger rows)
    $r7 = Parse-BlockRows $matches[6].Groups[1].Value
    if ($r7.Count -ne 1 -or $r7[0][0] -ne '20' -or $r7[0][1] -ne '51') {
        $failures += "Query 7 (Pilot counts) mismatch: expected 20 transfers, 51 ledger rows"
    }

    # Query 8: Non-Transfer Business Entity Counts (22 POs, 1 supplier, 1 sale, 1 customer, 1 return)
    $r8 = Parse-BlockRows $matches[7].Groups[1].Value
    if ($r8.Count -ne 1 -or $r8[0][0] -ne '22' -or $r8[0][1] -ne '1' -or $r8[0][2] -ne '1' -or $r8[0][3] -ne '1' -or $r8[0][4] -ne '1') {
        $failures += "Query 8 (Non-transfer entities) mismatch: expected 22/1/1/1/1"
    }

    # Query 9: Historical Fixture Counts (3 / 3 / 3 / 3)
    $r9 = Parse-BlockRows $matches[8].Groups[1].Value
    if ($r9.Count -ne 1 -or $r9[0][0] -ne '3' -or $r9[0][1] -ne '3' -or $r9[0][2] -ne '3' -or $r9[0][3] -ne '3') {
        $failures += "Query 9 (Historical fixture counts) mismatch: expected 3/3/3/3"
    }

    # Query 10: Retained Fixture Detailed Identifiers (exactly 6 rows)
    $r10 = Parse-BlockRows $matches[9].Groups[1].Value
    if ($r10.Count -ne 6) {
        $failures += "Query 10 (Historical fixture SKUs) expected exactly 6 rows, got $($r10.Count)"
    }

    # Query 11: Ordinary Pilot Products (exactly 2 rows)
    $r11 = Parse-BlockRows $matches[10].Groups[1].Value
    if ($r11.Count -ne 2) {
        $failures += "Query 11 (Ordinary pilot products) expected exactly 2 rows, got $($r11.Count)"
    }

    return $failures
}

# -------------------------------------------------------------------------
# Step 1: Pre-Flight Integrity Verification
# -------------------------------------------------------------------------
Write-Host ""
Write-Host "[Step 1/8] Verifying executable and AOT binary hashes..." -ForegroundColor Yellow

if (-not (Test-Path $TargetExe)) {
    Write-Error "Target executable not found: $TargetExe"
    exit 1
}
if (-not (Test-Path $TargetAppSo)) {
    Write-Error "Target app.so not found: $TargetAppSo"
    exit 1
}

$ActualExeHash = (Get-FileHash -Path $TargetExe -Algorithm SHA256).Hash.ToLower()
$ActualAppSoHash = (Get-FileHash -Path $TargetAppSo -Algorithm SHA256).Hash.ToLower()

if ($ActualExeHash -ne $ExpectedExeHash) {
    Write-Error ("Executable hash mismatch!`n  Expected: " + $ExpectedExeHash + "`n  Actual:   " + $ActualExeHash)
    exit 1
}
Write-Host ("  [OK] threadstock.exe hash verified: " + $ActualExeHash) -ForegroundColor Green

if ($ActualAppSoHash -ne $ExpectedAppSoHash) {
    Write-Error ("app.so hash mismatch!`n  Expected: " + $ExpectedAppSoHash + "`n  Actual:   " + $ActualAppSoHash)
    exit 1
}
Write-Host ("  [OK] data/app.so hash verified:     " + $ActualAppSoHash) -ForegroundColor Green

# -------------------------------------------------------------------------
# Step 2: Refuse Launch if Any Existing Instance Exists
# -------------------------------------------------------------------------
Write-Host ""
Write-Host "[Step 2/8] Checking for existing ThreadStock instances..." -ForegroundColor Yellow

$Existing = Get-Process threadstock -ErrorAction SilentlyContinue
if ($Existing) {
    Write-Error "An existing ThreadStock instance is already running (PID: $($Existing.Id)). Refusing to launch. Terminate existing instances first."
    exit 1
}
Write-Host "  [OK] No existing ThreadStock instance found. Clean environment." -ForegroundColor Green

# -------------------------------------------------------------------------
# Step 3: Setup Fresh Evidence Directory & Checklist Template
# -------------------------------------------------------------------------
$Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$EvidenceDirName = if ($MockScenario) { "mock_evidence_${MockScenario}_$Timestamp" } else { "live_evidence_$Timestamp" }
$EvidenceDir = [System.IO.Path]::GetFullPath((Join-Path $OutputBaseDir $EvidenceDirName))
$ScreenshotsDir = [System.IO.Path]::GetFullPath((Join-Path $EvidenceDir "screenshots"))

New-Item -ItemType Directory -Path $ScreenshotsDir -Force | Out-Null
Write-Host ""
Write-Host "[Step 3/8] Created evidence directory:" -ForegroundColor Yellow
Write-Host "  $EvidenceDir"

$BaselineSqlFile  = [System.IO.Path]::GetFullPath((Join-Path $EvidenceDir "baseline_sql_evidence.txt"))
$BaselineErrFile  = [System.IO.Path]::GetFullPath((Join-Path $EvidenceDir "baseline_sql_error.txt"))
$PostSqlFile      = [System.IO.Path]::GetFullPath((Join-Path $EvidenceDir "post_sql_evidence.txt"))
$PostErrFile      = [System.IO.Path]::GetFullPath((Join-Path $EvidenceDir "post_sql_error.txt"))
$StdoutFile       = [System.IO.Path]::GetFullPath((Join-Path $EvidenceDir "app_stdout.log"))
$StderrFile       = [System.IO.Path]::GetFullPath((Join-Path $EvidenceDir "app_stderr.log"))
$MetaFile         = [System.IO.Path]::GetFullPath((Join-Path $EvidenceDir "process_metadata.txt"))
$ChecklistFile    = [System.IO.Path]::GetFullPath((Join-Path $EvidenceDir "operator_checklist.json"))

# Create initial template checklist
$initialChecklist = @{
    operator = "Azhar"
    timestamp = $Timestamp
    steps = @{
        "01_sign_in"                = "pending"
        "02_transfers_overview"     = "pending"
        "03_receiving_queue"        = "pending"
        "04_target_transfer_detail" = "pending"
        "05_compact_layout"         = "pending"
        "06_keyboard_focus"         = "pending"
        "07_teardown"               = "pending"
    }
    notes = ""
}
$initialChecklist | ConvertTo-Json -Depth 4 | Set-Content -Path $ChecklistFile -Encoding UTF8

# -------------------------------------------------------------------------
# Step 4: Capture & Validate Baseline SQL Invariants (Exact Structured Parsing)
# -------------------------------------------------------------------------
Write-Host ""
Write-Host "[Step 4/8] Capturing read-only baseline SQL evidence..." -ForegroundColor Yellow

if (-not (Test-Path $ProbesSql)) {
    Write-Error "Probes SQL file not found: $ProbesSql"
    exit 1
}

$rawBaseline = $null
$sqlExit = 0

$rawBaseline = Get-Content $ProbesSql | docker exec -i supabase_db_threadstock psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres 2> $BaselineErrFile
$sqlExit = $LASTEXITCODE

# Handle negative mock cases for structured baseline validation
if ($MockScenario -eq "baseline_mismatch") {
    $rawBaseline = $rawBaseline | ForEach-Object { $_ -replace "45\s+\|\s+0", "999 | 0" }
} elseif ($MockScenario -eq "baseline_negative_quantities") {
    # Injected 50/40/10 quantities on target line
    $rawBaseline = $rawBaseline | ForEach-Object { $_ -replace "\|\s+5\s+\|\s+4\s+\|\s+1", "| 50 | 40 | 10" }
} elseif ($MockScenario -eq "baseline_negative_deltas") {
    # Altered ledger delta -10 instead of -5 with unchanged IDs
    $rawBaseline = $rawBaseline | ForEach-Object { $_ -replace "transfer_out\s+\|\s+-5", "transfer_out | -10" }
} elseif ($MockScenario -eq "baseline_negative_recovery") {
    # Altered recovery quantity 5 instead of 1
    $rawBaseline = $rawBaseline | ForEach-Object { $_ -replace "8f2954e4-2da2-42bb-aa6b-439d02cde206\s+\|\s+1\s+\|", "8f2954e4-2da2-42bb-aa6b-439d02cde206 | 5 |" }
}

if ($sqlExit -ne 0) {
    Write-Error ("Baseline SQL probe failed with exit code " + $sqlExit + "! Check " + $BaselineErrFile)
    exit $sqlExit
}

[System.IO.File]::WriteAllLines($BaselineSqlFile, $rawBaseline, [System.Text.Encoding]::UTF8)
Write-Host ("  [OK] Baseline SQL captured (Exit code: 0). Evidence saved to " + $BaselineSqlFile) -ForegroundColor Green

Write-Host "  Validating baseline database invariants against accepted specifications (exact column check)..." -ForegroundColor Yellow
$baselineFailures = Test-AcceptedBaselineSql -Lines $rawBaseline

if ($baselineFailures.Count -gt 0) {
    $msg = "Baseline SQL invariants validation FAILED with $($baselineFailures.Count) discrepancy(ies):`n" + ($baselineFailures -join "`n")
    Write-Error $msg
    exit 1
}
Write-Host "  [OK] All accepted baseline SQL invariants confirmed intact via exact column parsing." -ForegroundColor Green

# -------------------------------------------------------------------------
# Step 5: Exactly One Application Launch with Direct File Redirection
# -------------------------------------------------------------------------
Write-Host ""
Write-Host "[Step 5/8] Launching ThreadStock (single start, direct file redirection)..." -ForegroundColor Yellow

if ($LaunchCount -ge 1) {
    Write-Error "CRITICAL: Multiple launch attempts detected! Strictly one launch permitted."
    exit 1
}
$LaunchCount++

$FullExePath = (Resolve-Path $TargetExe).Path

try {
    if ($MockScenario) {
        # Offline mock process modes for testing control flow
        switch ($MockScenario) {
            "successful_mock_startup" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2; Write-Output ''Mock session completed.''; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "clean_exit_no_evidence" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2; Write-Output ''Exited clean without capturing evidence.''; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "incomplete_operator_checklist" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2; Write-Output ''Operator checklist incomplete.''; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "empty_checklist" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2; Write-Output ''Empty checklist mock.''; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "missing_required_step" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2; Write-Output ''Missing step mock.''; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "post_startup_crash" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 1; [Console]::Error.WriteLine(''Fatal post-startup crash''); exit 42'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "unknown_exit_status" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2; Write-Output ''Unknown exit status mock.''; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "unsuccessful_process_closure" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2; Write-Output ''Session active.'''
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "missing_activation" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''Application started without verification activation.''; Start-Sleep -Seconds 6'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "missing_window" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 6'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "invisible_window" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 6'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "premature_exit" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; [Console]::Error.WriteLine(''Fatal unhandled error on startup''); exit 101'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "comparison_tool_error" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2; Write-Output ''Mock session completed.'''
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "minimized_window_grace_reset" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 4; Write-Output ''Mock session completed.''; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "replacement_hwnd_detected" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2; Write-Output ''Mock session completed.''; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "destroyed_window_forced_exit" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 12; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            "termination_access_denied" {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 12; exit 0'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
            default {
                $mockScript = '[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Write-Output ''[VerificationMode] ACTIVE: Read-only transfer guard engaged for local QA target (http://127.0.0.1:55321).''; Start-Sleep -Seconds 2'
                $Process = Start-Process -FilePath "powershell.exe" -WorkingDirectory $RepoRoot -ArgumentList "-NoProfile", "-Command", $mockScript -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
            }
        }
    } else {
        $Process = Start-Process -FilePath $FullExePath -WorkingDirectory $RepoRoot -RedirectStandardOutput $StdoutFile -RedirectStandardError $StderrFile -PassThru
    }

    $PidVal = $Process.Id
    $StartTime = $Process.StartTime
    Write-Host ("  [OK] Process created. PID: " + $PidVal + " (Start time: " + $StartTime + ")") -ForegroundColor Green

    # Acquire native process handle for deterministic exit status queries
    try {
        $hNativeProc = [ThreadStockNativeHelper]::OpenProcess(
            [ThreadStockNativeHelper]::PROCESS_QUERY_LIMITED_INFORMATION -bor [ThreadStockNativeHelper]::SYNCHRONIZE,
            $false,
            $PidVal
        )
    } catch {
        $hNativeProc = [IntPtr]::Zero
    }

    # ---------------------------------------------------------------------
    # Step 6: Mandatory Startup Checks
    # ---------------------------------------------------------------------
    Write-Host ""
    Write-Host "[Step 6/8] Executing mandatory startup checks..." -ForegroundColor Yellow

    $MaxWaitSec = if ($MockScenario) { 3 } else { 20 }
    $Elapsed = 0
    $Activated = $false
    $IsVisible = $false

    while ($Elapsed -lt $MaxWaitSec) {
        Start-Sleep -Seconds 1
        $Elapsed++

        if ($Process.HasExited) {
            $Process.Refresh()
            $exitStatus = Get-TrackedProcessExitCode -Proc $Process -NativeHandle $hNativeProc
            $exitMsg = if ($exitStatus.Known) { "exit code " + $exitStatus.Code } else { "unknown exit status" }
            Write-Error ("Application exited prematurely after " + $Elapsed + " seconds with " + $exitMsg + "! See " + $StdoutFile + " and " + $StderrFile)
            break
        }

        # 1. Exact verification activation message
        if (Test-Path $StdoutFile) {
            $logContent = Get-Content $StdoutFile -Raw -ErrorAction SilentlyContinue
            if ($logContent -and $logContent.Contains($ExpectedActivation)) {
                $Activated = $true
            }
        }

        # 2. Window Handle, Visibility & Properties
        $refreshedProc = Get-Process -Id $PidVal -ErrorAction SilentlyContinue
        if ($refreshedProc) {
            $HwndVal = $refreshedProc.MainWindowHandle
            $WindowTitle = $refreshedProc.MainWindowTitle
            $ProcessPath = $refreshedProc.Path

            if ($MockScenario -in @("successful_mock_startup", "comparison_tool_error", "clean_exit_no_evidence", "incomplete_operator_checklist", "empty_checklist", "missing_required_step", "post_startup_crash", "unsuccessful_process_closure", "unknown_exit_status", "minimized_window_grace_reset", "hidden_to_visible_transition", "enum_windows_failure_recovery", "replacement_hwnd_detected", "destroyed_window_forced_exit", "termination_access_denied")) {
                $HwndVal = 99999
                $WindowTitle = "ThreadStock 5.0 (Mock QA Window)"
                $ProcessPath = $FullExePath
                $IsVisible = $true
            } elseif ($MockScenario -eq "missing_window") {
                $HwndVal = 0
                $IsVisible = $false
            } elseif ($MockScenario -eq "invisible_window") {
                $HwndVal = 88888
                $IsVisible = $false
            } else {
                if ($HwndVal -ne 0) {
                    $IsVisible = [ThreadStockNativeHelper]::IsWindowVisible([IntPtr]$HwndVal)
                }
            }
        }

        if ($Activated -and $HwndVal -ne 0 -and $IsVisible) {
            break
        }
    }

    # Record Process & Window Metadata
    $StartupClientMetricsStr = "Unavailable"
    if ($HwndVal -ne 0) {
        $viewportMetrics = Get-WindowViewportMetrics -hWnd ([IntPtr]$HwndVal)
        if ($viewportMetrics.PlannedValid) {
            $dpiText = if ($viewportMetrics.DpiKnown) { [string]$viewportMetrics.Dpi } else { "unknown" }
            $scaleText = if ($viewportMetrics.DpiKnown) { [string]$viewportMetrics.ScaleFactor } else { "unknown" }
            $logWText = if ($viewportMetrics.DpiKnown) { [string]$viewportMetrics.LogicalWidth } else { "unknown" }
            $logHText = if ($viewportMetrics.DpiKnown) { [string]$viewportMetrics.LogicalHeight } else { "unknown" }
            $StartupClientMetricsStr = "Physical: $($viewportMetrics.PhysicalWidth)x$($viewportMetrics.PhysicalHeight), DPI: $dpiText, Scale: $scaleText, Logical: ${logWText}x${logHText}"
        }
    }

    $metaLines = @(
        ("Timestamp:            " + (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")),
        ("ProcessId:            " + $PidVal),
        ("ExecutablePath:       " + $ProcessPath),
        ("StartTime:            " + $StartTime),
        ("MainWindowHandle:     " + $HwndVal),
        ("MainWindowTitle:      " + $WindowTitle),
        ("IsWindowVisible:       " + $IsVisible),
        ("VerificationLog:      " + $Activated),
        ("ExitStatus:           " + $Process.HasExited),
        ("StartupClientMetrics: " + $StartupClientMetricsStr)
    )
    [System.IO.File]::WriteAllLines($MetaFile, $metaLines, [System.Text.Encoding]::UTF8)

    # Validate Mandatory Requirements
    if ($Process.HasExited) {
        $Process.Refresh()
        $exitStatus = Get-TrackedProcessExitCode -Proc $Process -NativeHandle $hNativeProc
        if ($exitStatus.Known) {
            throw ("Startup validation FAILED: Application process terminated prematurely with exit code " + $exitStatus.Code)
        } else {
            throw ("Startup validation FAILED: Application process terminated prematurely with unknown exit status")
        }
    }

    if (-not $Activated) {
        throw ("Startup validation FAILED: Exact verification activation message was not found in " + $StdoutFile + " within " + $MaxWaitSec + " seconds.`nExpected: " + $ExpectedActivation)
    }
    Write-Host "  [OK] Exact verification activation message verified in log: $ExpectedActivation" -ForegroundColor Green

    if ($HwndVal -eq 0) {
        throw ("Startup validation FAILED: Process has no main window handle (HWND is 0). Native window not established.")
    }
    Write-Host ("  [OK] Native window handle confirmed: " + $HwndVal) -ForegroundColor Green

    if (-not $IsVisible) {
        throw ("Startup validation FAILED: IsWindowVisible returned false for HWND " + $HwndVal + ". Window is not visible on desktop.")
    }
    Write-Host ("  [OK] Window visibility confirmed via IsWindowVisible: TRUE") -ForegroundColor Green
    Write-Host ("  [OK] Window Title: '" + $WindowTitle + "'") -ForegroundColor Green
    Write-Host ("  [OK] Process Path: '" + $ProcessPath + "'") -ForegroundColor Green

    $StartupSucceeded = $true

    # ---------------------------------------------------------------------
    # Step 7: Operator Walkthrough & Checklist (ONLY Reached If Startup Passed)
    # ---------------------------------------------------------------------
    if (-not $MockScenario) {
        Write-Host ""
        Write-Host "=================================================================" -ForegroundColor Cyan
        Write-Host " OPERATOR WALKTHROUGH CHECKLIST FOR AZHAR " -ForegroundColor Cyan
        Write-Host "=================================================================" -ForegroundColor Cyan
        Write-Host "1. SESSION AND SIGN-IN:" -ForegroundColor White
        Write-Host "   - If Connection Error appears, click 'Sign out and return to login'."
        Write-Host "   - Enter owner@pilot.local credentials privately in the login form."
        Write-Host "   - Exactly ONE password login is permitted. Do NOT retry on failure."
        Write-Host "   - Router navigates to Overview (/overview)."
        Write-Host ""
        Write-Host "2. FIVE REQUIRED SCREENSHOTS:" -ForegroundColor White
        Write-Host ("   Target folder: " + $ScreenshotsDir) -ForegroundColor Gray
        Write-Host "   [1] 01_transfers_overview_verified.png"
        Write-Host "       -> Transfers overview list with real data"
        Write-Host "   [2] 02_receiving_queue_header_navigation.png"
        Write-Host "       -> Receiving Queue reached via top header breadcrumb"
        Write-Host "   [3] 03_target_transfer_227c7b48_detail.png"
        Write-Host "       -> Transfer 227c7b48 detail: Qty 5, Rec 4, Recov 1, Short 0"
        Write-Host "       -> Mutating buttons disabled or unavailable"
        Write-Host "   [4] 04_compact_layout_no_overflow.png"
        Write-Host "       -> Compact window target exact 800x600 (allowable desktop framing tolerance: 750-850 x 550-650)"
        Write-Host "       -> Operator trigger: create 'trigger_compact_capture.txt' in screenshots folder or press 'C' in this console"
        Write-Host "   [5] 05_keyboard_focus_ring.png"
        Write-Host "       -> Visible focus indicator ring on Tab navigation"
        Write-Host ""
        Write-Host "3. OPERATOR CHECKLIST JSON:" -ForegroundColor White
        Write-Host ("   Update all steps to 'completed' in: " + $ChecklistFile) -ForegroundColor Gray
        Write-Host ""
        Write-Host "4. TEARDOWN:" -ForegroundColor White
        Write-Host "   - Close the ThreadStock application window normally when finished."
        Write-Host "=================================================================" -ForegroundColor Cyan
    } else {
        Write-Host "  [OK] Mock walkthrough instructions verified. (Mock session active)" -ForegroundColor Green

        # Synthesize screenshots for scenarios requiring baseline evidence artifacts
        if ($MockScenario -in @("successful_mock_startup", "comparison_tool_error", "post_startup_crash", "unsuccessful_process_closure", "unknown_exit_status", "incomplete_operator_checklist", "empty_checklist", "missing_required_step", "minimized_window_grace_reset", "hidden_to_visible_transition", "enum_windows_failure_recovery", "replacement_hwnd_detected")) {
            $reqScreens = @(
                "01_transfers_overview_verified.png",
                "02_receiving_queue_header_navigation.png",
                "03_target_transfer_227c7b48_detail.png",
                "04_compact_layout_no_overflow.png",
                "05_keyboard_focus_ring.png"
            )
            foreach ($s in $reqScreens) {
                [System.IO.File]::WriteAllBytes((Join-Path $ScreenshotsDir $s), [byte[]]@(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A))
            }
        }

        # Handle Mock Checklist Configurations
        if ($MockScenario -in @("successful_mock_startup", "comparison_tool_error", "post_startup_crash", "unsuccessful_process_closure", "unknown_exit_status", "minimized_window_grace_reset", "hidden_to_visible_transition", "enum_windows_failure_recovery", "replacement_hwnd_detected")) {
            $completeChecklist = @{
                operator = "Azhar (Mock)"
                timestamp = $Timestamp
                steps = @{
                    "01_sign_in"                = "completed"
                    "02_transfers_overview"     = "completed"
                    "03_receiving_queue"        = "completed"
                    "04_target_transfer_detail" = "completed"
                    "05_compact_layout"         = "completed"
                    "06_keyboard_focus"         = "completed"
                    "07_teardown"               = "pending"
                }
                notes = "Mock verification complete"
            }
            $completeChecklist | ConvertTo-Json -Depth 4 | Set-Content -Path $ChecklistFile -Encoding UTF8
        } elseif ($MockScenario -eq "incomplete_operator_checklist") {
            $blockedChecklist = @{
                operator = "Azhar (Mock)"
                timestamp = $Timestamp
                steps = @{
                    "01_sign_in"                = "completed"
                    "02_transfers_overview"     = "completed"
                    "03_receiving_queue"        = "blocked"
                    "04_target_transfer_detail" = "pending"
                    "05_compact_layout"         = "pending"
                    "06_keyboard_focus"         = "pending"
                    "07_teardown"               = "pending"
                }
                notes = "Receiving queue blocked"
            }
            $blockedChecklist | ConvertTo-Json -Depth 4 | Set-Content -Path $ChecklistFile -Encoding UTF8
        } elseif ($MockScenario -eq "empty_checklist") {
            $emptyChecklist = @{
                operator = "Azhar (Mock)"
                timestamp = $Timestamp
                steps = @{}
                notes = "Empty checklist steps"
            }
            $emptyChecklist | ConvertTo-Json -Depth 4 | Set-Content -Path $ChecklistFile -Encoding UTF8
        } elseif ($MockScenario -eq "missing_required_step") {
            $missingStepChecklist = @{
                operator = "Azhar (Mock)"
                timestamp = $Timestamp
                steps = @{
                    "01_sign_in"                = "completed"
                    "02_transfers_overview"     = "completed"
                    # "03_receiving_queue" intentionally missing
                    "04_target_transfer_detail" = "completed"
                    "05_compact_layout"         = "completed"
                    "06_keyboard_focus"         = "completed"
                    "07_teardown"               = "completed"
                }
                notes = "Missing step 03"
            }
            $missingStepChecklist | ConvertTo-Json -Depth 4 | Set-Content -Path $ChecklistFile -Encoding UTF8
        }
    }

    Write-Host ""
    Write-Host "Monitoring ThreadStock application lifecycle..." -ForegroundColor Yellow
    $windowDestroyed = $false
    $windowDestroyedTime = $null
    $prevWindowState = "visible"

    while ($true) {
        Start-Sleep -Milliseconds 300
        $Process.Refresh()

        if ($Process.HasExited) {
            break
        }

        # Evaluate process window health
        $winState = Get-ProcessWindowState -ProcessId $PidVal -KnownHwnd ([IntPtr]$HwndVal)
        if ($winState.IsValid -and $winState.Hwnd -ne [IntPtr]::Zero) {
            $HwndVal = $winState.Hwnd.ToInt64()
        }

        # Operator-triggered compact evidence capture mechanism:
        $compactPngPath = Join-Path $ScreenshotsDir "04_compact_layout_no_overflow.png"
        $compactTrigger1 = Join-Path $ScreenshotsDir "trigger_compact_capture.txt"
        $compactTrigger2 = Join-Path $EvidenceDir "trigger_compact_capture.txt"
        $isOperatorTriggered = (Test-Path $compactTrigger1) -or (Test-Path $compactTrigger2)
        if (-not $isOperatorTriggered -and -not [Console]::IsInputRedirected) {
            try {
                if ([Console]::KeyAvailable) {
                    $key = [Console]::ReadKey($true)
                    if ($key.Key -eq [ConsoleKey]::C) {
                        $isOperatorTriggered = $true
                        Write-Host "Operator trigger detected via keyboard ('C') for coordinated compact capture." -ForegroundColor Cyan
                    }
                }
            } catch {}
        }
        $shouldCaptureCompact = $isOperatorTriggered -or ($MockScenario -and (Test-Path $compactPngPath) -and (Get-Item $compactPngPath).Length -gt 0)

        if ($shouldCaptureCompact -and $CompactClientMetricsStr -eq "Unavailable") {
            if ($winState.IsValid -and $winState.Hwnd -ne [IntPtr]::Zero) {
                $coordResult = Capture-CoordinatedCompactEvidence -hWnd $winState.Hwnd -ProcessId $PidVal -ScreenshotPath $compactPngPath -EvidenceOutDir $EvidenceDir
                if (Test-Path $compactTrigger1) { Remove-Item $compactTrigger1 -Force -ErrorAction SilentlyContinue }
                if (Test-Path $compactTrigger2) { Remove-Item $compactTrigger2 -Force -ErrorAction SilentlyContinue }

                $rec = $coordResult.Record
                if ($coordResult.Verified) {
                    $dpiDisp = if ($rec.DpiKnown) { [string]$rec.DpiValue } else { "unknown" }
                    $scaleDisp = if ($rec.DpiKnown) { [string]$rec.ScaleFactor } else { "unknown" }
                    $logWDisp = if ($rec.DpiKnown) { [string]$rec.LogicalWidth } else { "unknown" }
                    $logHDisp = if ($rec.DpiKnown) { [string]$rec.LogicalHeight } else { "unknown" }
                    $CompactClientMetricsStr = "Physical: $($rec.PhysicalWidth)x$($rec.PhysicalHeight), DPI: $dpiDisp, Scale: $scaleDisp, Logical: ${logWDisp}x${logHDisp}, Status: $($rec.MeasurementStatus), Target: 800x600 (Tol: 750-850x550-650), SHA256: $($rec.ScreenshotSha256.Substring(0, 12))..."
                    Write-Host "  [OK] Bound coordinated compact viewport evidence to screenshot capture: $CompactClientMetricsStr" -ForegroundColor Green
                } else {
                    Write-Host "  [WARNING] Coordinated compact evidence unverified: $($rec.MeasurementStatus)" -ForegroundColor Yellow
                }
            }
        }

        $currState = $winState.State
        if ($prevWindowState -eq "minimized" -and $currState -eq "visible") {
            Write-Host "Window restored from minimized to visible state for PID $PidVal." -ForegroundColor Green
            $windowDestroyed = $false
            $windowDestroyedTime = $null
        } elseif ($prevWindowState -eq "hidden" -and $currState -eq "visible") {
            Write-Host "Window transitioned from hidden to visible state for PID $PidVal." -ForegroundColor Green
            $windowDestroyed = $false
            $windowDestroyedTime = $null
        }
        $prevWindowState = $currState

        if ($winState.IsReplacement) {
            Write-Host "Truthful replacement window detected (HWND $($winState.Hwnd)) for PID $PidVal." -ForegroundColor Green
        }

        if ($winState.State -eq "visible") {
            if ($windowDestroyed) {
                Write-Host "Valid visible window returned. Resetting grace timer." -ForegroundColor Green
                $windowDestroyed = $false
                $windowDestroyedTime = $null
            }
            continue
        }

        if ($winState.State -eq "enumeration_failed") {
            Write-Host "Window enumeration failed or incomplete for PID $PidVal. Preserving process lifecycle without treating as window destruction." -ForegroundColor Yellow
            continue
        }

        if ($winState.State -eq "minimized" -or $winState.State -eq "hidden") {
            # Valid window exists (minimized or temporarily hidden) - do NOT treat as destroyed!
            if ($windowDestroyed) {
                Write-Host "Valid $($winState.State) window confirmed for PID $PidVal. Resetting grace timer." -ForegroundColor Green
                $windowDestroyed = $false
                $windowDestroyedTime = $null
            } else {
                Write-Host "Valid $($winState.State) window confirmed for PID $PidVal. Lifecycle monitoring active." -ForegroundColor Yellow
            }
            continue
        }

        # State is "destroyed" (0 valid windows belong to process)
        if (-not $windowDestroyed) {
            $windowDestroyed = $true
            $windowDestroyedTime = [System.DateTime]::UtcNow
            Write-Host "Application window destruction confirmed (0 valid windows for PID $PidVal). Awaiting process exit within bounded 10s grace period..." -ForegroundColor Yellow
        } else {
            $elapsedSinceDestroy = ([System.DateTime]::UtcNow - $windowDestroyedTime).TotalSeconds
            $graceThreshold = if ($MockScenario) { 1 } else { 10 }
            if ($elapsedSinceDestroy -ge $graceThreshold) {
                Write-Warning "Application windows destroyed and no windows returned within 10s grace period."
                Write-Host "Initiating targeted process termination for verified PID $PidVal only..." -ForegroundColor Yellow
                $TerminationAttempted = $true
                $TerminationAttemptType = "window_destroyed_forced_exit"
                try {
                    if ($MockScenario -eq "termination_access_denied") {
                        throw [System.UnauthorizedAccessException]::new("Access is denied (Mock simulated Stop-Process denial)")
                    }
                    Stop-Process -Id $Process.Id -Force
                    $TerminationResult = "success"
                    Write-Host "Targeted Stop-Process completed for PID $PidVal." -ForegroundColor Yellow
                } catch {
                    $TerminationResult = "access_denied"
                    Write-Host ("Process termination failed (Access Denied / Exception): " + $_.Exception.Message) -ForegroundColor Red
                }
                $null = $Process.WaitForExit(3000)
                break
            }
        }
    }

    $Process.Refresh()
    $exitStatus = Get-TrackedProcessExitCode -Proc $Process -NativeHandle $hNativeProc
    if (-not $exitStatus.Known) {
        $ProcessExitClassification = "unknown_termination"
        Write-Host "Application exited with UNKNOWN or unreadable exit status! Failing closed." -ForegroundColor Red
        throw "Application exited with UNKNOWN or unreadable exit status"
    }

    $procExit = $exitStatus.Code
    Write-Host ("Application closed with exit code: " + $procExit) -ForegroundColor $(if ($procExit -eq 0) { "Green" } else { "Red" })

    if ($procExit -ne 0) {
        $ProcessExitClassification = "crash_nonzero_exit"
        throw ("Application process exited with nonzero exit code: " + $procExit)
    } else {
        $ProcessExitClassification = "normal_exit"
    }

    # Verify Five Screenshots and Operator Checklist
    Write-Host ""
    Write-Host "Verifying walkthrough evidence artifacts and operator checklist..." -ForegroundColor Yellow
    $requiredScreenshots = @(
        "01_transfers_overview_verified.png",
        "02_receiving_queue_header_navigation.png",
        "03_target_transfer_227c7b48_detail.png",
        "04_compact_layout_no_overflow.png",
        "05_keyboard_focus_ring.png"
    )

    $missingScreens = @()
    foreach ($scr in $requiredScreenshots) {
        $scrPath = Join-Path $ScreenshotsDir $scr
        if (-not (Test-Path $scrPath) -or (Get-Item $scrPath).Length -eq 0) {
            $missingScreens += $scr
        }
    }

    if ($missingScreens.Count -gt 0) {
        throw ("Walkthrough evidence incomplete: Missing or empty screenshot(s): " + ($missingScreens -join ", "))
    }
    Write-Host "  [OK] All 5 required screenshot evidence files confirmed present and non-empty." -ForegroundColor Green

    $chkResult = Test-OperatorChecklist -FilePath $ChecklistFile -RequiredSteps $PredefinedChecklistSteps -AllowPendingTeardown
    if (-not $chkResult.Valid) {
        throw ("Walkthrough evidence incomplete: " + $chkResult.Error)
    }
    Write-Host "  [OK] Operator checklist confirmed: all required steps verified present and completed (teardown pending actual closure)." -ForegroundColor Green

    $WalkthroughEvidenceComplete = $true

} catch {
    $OverallError = $true
    Write-Host ""
    Write-Host ("CRITICAL WALKTHROUGH/STARTUP FAILURE: " + $_.Exception.Message) -ForegroundColor Red
} finally {
    # ---------------------------------------------------------------------
    # Step 8: Post-Execution Confirmation, Cleanup & SQL Comparison
    # ---------------------------------------------------------------------
    Write-Host ""
    Write-Host "[Step 8/8] Finalizing execution and verifying process closure..." -ForegroundColor Yellow

    # Confirm process closure
    if ($Process) {
        if (-not $Process.HasExited) {
            Write-Host "Coordinating closure of launched instance (PID: $($Process.Id))..." -ForegroundColor Yellow
            $closed = $false
            if (-not $TerminationAttempted) {
                $TerminationAttempted = $true
                $TerminationAttemptType = "graceful_close_main_window"
                try {
                    $null = $Process.CloseMainWindow()
                    $closed = $Process.WaitForExit(3000)
                    if ($closed) {
                        $TerminationResult = "success"
                    }
                } catch {
                    $TerminationResult = "exception"
                }

                if (-not $closed) {
                    Write-Warning "Process did not exit following CloseMainWindow; attempting forced termination (Stop-Process)..."
                    $TerminationAttemptType = "forced_stop_process"
                    try {
                        Stop-Process -Id $Process.Id -Force
                        $TerminationResult = "success"
                    } catch {
                        $TerminationResult = "access_denied"
                        Write-Host ("Stop-Process failed (Access Denied / Exception): " + $_.Exception.Message) -ForegroundColor Red
                    }
                    $null = $Process.WaitForExit(2000)
                }
            }
        }

        # Track exit code
        $exitStatus = Get-TrackedProcessExitCode -Proc $Process -NativeHandle $hNativeProc
        if ($exitStatus.Known) {
            if ($exitStatus.Code -eq 0) {
                $ProcessExitClassification = "normal_exit"
            } else {
                $ProcessExitClassification = "crash_nonzero_exit"
                $OverallError = $true
            }
        } else {
            $ProcessExitClassification = "unknown_termination"
            $OverallError = $true
        }

        # Determine composite TerminationType without overwriting attempted/denied/forced history:
        if ($TerminationAttempted) {
            if ($TerminationResult -eq "access_denied") {
                $TerminationType = "termination_access_denied"
            } elseif ($TerminationAttemptType -eq "window_destroyed_forced_exit") {
                $TerminationType = "window_destroyed_forced_exit"
            } elseif ($TerminationAttemptType -eq "forced_stop_process") {
                $TerminationType = "forced_stop_process"
            } elseif ($TerminationAttemptType -eq "graceful_close_main_window") {
                $TerminationType = "graceful_close_main_window"
            } else {
                $TerminationType = $ProcessExitClassification
            }
        } else {
            $TerminationType = $ProcessExitClassification
        }

        # Verify in OS that owned process has actually exited
        $Process.Refresh()
        $stillRunning = Get-Process -Id $PidVal -ErrorAction SilentlyContinue
        if ($MockScenario -eq "unsuccessful_process_closure") {
            $stillRunning = [PSCustomObject]@{ Id = $PidVal; HasExited = $false }
        }

        if ($stillRunning -and -not $stillRunning.HasExited) {
            $ProcessClosureConfirmed = $false
            $OverallError = $true
            Write-Host ("CRITICAL: Process closure could NOT be confirmed! PID $PidVal remains live in OS. Termination type: " + $TerminationType + " (OS exit: " + $ProcessExitClassification + ")") -ForegroundColor Red
        } else {
            $ProcessClosureConfirmed = $true
            Write-Host ("Process closure confirmed in OS. Termination type: " + $TerminationType + " (OS exit: " + $ProcessExitClassification + ")") -ForegroundColor Green

            # Now that process closure is confirmed, update teardown step in checklist to completed if pending
            if (Test-Path $ChecklistFile) {
                try {
                    $cContent = [System.IO.File]::ReadAllText($ChecklistFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
                    if ($cContent.steps -and $cContent.steps."07_teardown" -eq "pending") {
                        $cContent.steps."07_teardown" = "completed"
                        $cContent | ConvertTo-Json -Depth 4 | Set-Content -Path $ChecklistFile -Encoding UTF8
                        Write-Host "  [OK] Operator checklist '07_teardown' verified and updated to 'completed' upon confirmed process exit." -ForegroundColor Green
                    }
                } catch {}
            }
        }

        if ($hNativeProc -ne [IntPtr]::Zero) {
            $null = [ThreadStockNativeHelper]::CloseHandle($hNativeProc)
            $hNativeProc = [IntPtr]::Zero
        }
    }

    # Verify checklist strictly after closure
    if ($WalkthroughEvidenceComplete -and (Test-Path $ChecklistFile)) {
        $finalChkResult = Test-OperatorChecklist -FilePath $ChecklistFile -RequiredSteps $PredefinedChecklistSteps
        if (-not $finalChkResult.Valid) {
            $WalkthroughEvidenceComplete = $false
            $OverallError = $true
            Write-Host ("  [CHECKLIST DEFECT] Post-closure checklist validation failed: " + $finalChkResult.Error) -ForegroundColor Red
        }
    }

    # Verify coordinated compact evidence strictly after closure
    if ($WalkthroughEvidenceComplete) {
        $compactJsonPath = Join-Path $EvidenceDir "compact_viewport_evidence.json"
        $compactPngPath = Join-Path $ScreenshotsDir "04_compact_layout_no_overflow.png"
        $compactVal = Test-CoordinatedCompactEvidenceRecord -RecordPath $compactJsonPath -ScreenshotPath $compactPngPath
        if (-not $compactVal.Valid) {
            $WalkthroughEvidenceComplete = $false
            $OverallError = $true
            Write-Host ("  [COMPACT EVIDENCE DEFECT] Coordinated compact evidence validation failed: " + $compactVal.Error + " (Reason: " + $compactVal.Reason + ")") -ForegroundColor Red
        } else {
            Write-Host ("  [OK] Coordinated compact evidence verified: " + $compactVal.Record.MeasurementStatus + ", Dimensions: " + $compactVal.Record.LogicalWidth + "x" + $compactVal.Record.LogicalHeight + " (Target: 800x600, Tol: 750-850x550-650)") -ForegroundColor Green
        }
    }

    # Post-attempt SQL Capture
    Write-Host "Capturing post-attempt SQL evidence..." -ForegroundColor Yellow

    $rawPost = $null
    $postExit = 0

    if ($MockScenario -eq "post_probe_failure") {
        $postExit = 2
        [System.IO.File]::WriteAllText($PostErrFile, "psql: error: could not connect to server: Connection refused`n", [System.Text.Encoding]::UTF8)
    } elseif ($MockScenario -eq "database_differences") {
        $rawPost = Get-Content $ProbesSql | docker exec -i supabase_db_threadstock psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres 2> $PostErrFile
        $postExit = $LASTEXITCODE
        $rawPost = $rawPost | ForEach-Object { $_ -replace "received", "corrupted_drift" }
    } else {
        $rawPost = Get-Content $ProbesSql | docker exec -i supabase_db_threadstock psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres 2> $PostErrFile
        $postExit = $LASTEXITCODE
    }

    if ($postExit -ne 0) {
        $PostProbeFailed = $true
        $PostProbeResult = "failed_exit_$postExit"
        $ComparisonResult = "skipped_probe_failed"
        $OverallError = $true
        Write-Host ("  [INCOMPLETE CAPTURE] Post-attempt SQL probe failed with exit code " + $postExit + "! Check " + $PostErrFile) -ForegroundColor Red
    } else {
        $PostProbeResult = "passed_exit_0"
        [System.IO.File]::WriteAllLines($PostSqlFile, $rawPost, [System.Text.Encoding]::UTF8)
        
        if (-not $ProcessClosureConfirmed) {
            $ComparisonResult = "omitted_process_live"
            Write-Host "  [PROVISIONAL CAPTURE] Post-attempt SQL captured while application process PID $PidVal remains live in OS. Not settled." -ForegroundColor Red
        } elseif (Test-Path $BaselineSqlFile) {
            $diffOutput = @()
            $diffExit = 0

            if ($MockScenario -eq "comparison_tool_error") {
                $diffOutput = @("fatal: comparison failed with simulated fatal error (exit 128)")
                $diffExit = 128
            } else {
                $diffOutput = & git diff --no-index $BaselineSqlFile $PostSqlFile 2>&1
                $diffExit = $LASTEXITCODE
            }

            if ($diffExit -eq 0) {
                $ComparisonResult = "zero_drift_confirmed"
                if ($StartupSucceeded -and $WalkthroughEvidenceComplete -and -not $OverallError) {
                    Write-Host "  [OK] ZERO DRIFT CONFIRMED. Baseline and post-attempt SQL evidence are byte-for-byte identical." -ForegroundColor Green
                } else {
                    Write-Host "  [INFO] Database invariants remained unchanged, but walkthrough evidence/execution did not pass." -ForegroundColor Yellow
                }
            } elseif ($diffExit -eq 1) {
                $ComparisonResult = "drift_detected"
                $OverallError = $true
                Write-Host ("  [CRITICAL: DATABASE DRIFT DETECTED!`n" + ($diffOutput -join "`n")) -ForegroundColor Red
            } else {
                $ComparisonResult = "comparison_tool_error"
                $OverallError = $true
                Write-Host ("  [CRITICAL: COMPARISON TOOL ERROR! (Exit code: " + $diffExit + ")`n" + ($diffOutput -join "`n")) -ForegroundColor Red
            }
        } else {
            $ComparisonResult = "skipped_no_baseline"
        }
    }

    # Record complete updated metadata with all result fields explicitly initialized
    $processExitStr = if ($exitStatus.Known) { [string]$exitStatus.Code } else { "unknown" }
    $walkthroughResultStr = if ($WalkthroughEvidenceComplete) { "completed" } elseif ($StartupSucceeded) { "incomplete" } else { "startup_failed" }

    $metaLines = @(
        ("Timestamp:                 " + (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")),
        ("ProcessId:                 " + $PidVal),
        ("ExecutablePath:            " + $ProcessPath),
        ("StartTime:                 " + $StartTime),
        ("MainWindowHandle:          " + $HwndVal),
        ("MainWindowTitle:           " + $WindowTitle),
        ("IsWindowVisible:           " + $IsVisible),
        ("VerificationLog:           " + $Activated),
        ("StartupSucceeded:          " + $StartupSucceeded),
        ("TerminationAttempted:      " + $TerminationAttempted),
        ("TerminationAttemptType:    " + $TerminationAttemptType),
        ("TerminationResult:         " + $TerminationResult),
        ("ProcessExitClassification: " + $ProcessExitClassification),
        ("TerminationType:           " + $TerminationType),
        ("ProcessClosureConfirmed:   " + $ProcessClosureConfirmed),
        ("EvidenceComplete:          " + $WalkthroughEvidenceComplete),
        ("ProcessExitCode:           " + $processExitStr),
        ("ProcessExitKnown:          " + $exitStatus.Known),
        ("WalkthroughResult:         " + $walkthroughResultStr),
        ("StartupClientMetrics:      " + $StartupClientMetricsStr),
        ("CompactClientMetrics:      " + $CompactClientMetricsStr),
        ("PostProbeResult:           " + $PostProbeResult),
        ("ComparisonResult:          " + $ComparisonResult)
    )
    [System.IO.File]::WriteAllLines($MetaFile, $metaLines, [System.Text.Encoding]::UTF8)

    Write-Host ""
    Write-Host "=================================================================" -ForegroundColor Cyan
    if ($StartupSucceeded -and $WalkthroughEvidenceComplete -and $ProcessClosureConfirmed -and -not $OverallError -and -not $PostProbeFailed -and $diffExit -eq 0) {
        if ($MockScenario) {
            Write-Host " [MOCK CONTROL-FLOW VALIDATION SUCCESS: evidence collection complete--independent review pending]" -ForegroundColor Magenta
        } else {
            Write-Host " [evidence collection complete--independent review pending]" -ForegroundColor Green
        }
        Write-Host " All evidence preserved in:" -ForegroundColor Green
        Write-Host (" " + $EvidenceDir) -ForegroundColor Green
        Write-Host "=================================================================" -ForegroundColor Cyan
        Write-Host ""
        exit 0
    } else {
        Write-Host " Walkthrough FAILED or INCOMPLETE. Diagnostics preserved in:" -ForegroundColor Red
        Write-Host (" " + $EvidenceDir) -ForegroundColor Red
        Write-Host "=================================================================" -ForegroundColor Cyan
        Write-Host ""
        exit 1
    }
}
