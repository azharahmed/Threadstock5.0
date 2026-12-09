# PowerShell master orchestrator for Stage 6 Real Windows UI Verification
# Runs complete walkthrough and true multi-process restart sequence

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$liveConfig   = Join-Path $root 'config\supabase.local.json'
$backupConfig = Join-Path $root 'config\supabase.local.json.stage6_backup'
$utf8NoBom    = New-Object System.Text.UTF8Encoding($false)

$testUrl = 'http://127.0.0.1:55321'
$testKey = 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH'

$outDir = Join-Path $root 'test_reports\stage6_real_ui_verification'
$screenshotDir = Join-Path $outDir 'screenshots'
if (-not (Test-Path $screenshotDir)) { New-Item -ItemType Directory -Path $screenshotDir -Force | Out-Null }
$logFile = Join-Path $outDir 'stage6_run.log'

function Restore-Config {
    if (Test-Path $backupConfig) {
        Copy-Item $backupConfig $liveConfig -Force
        Remove-Item $backupConfig -Force
        Write-Host '[SAFETY] Restored original config\supabase.local.json' -ForegroundColor Green
    }
}

function Wait-ProcessTermination {
    param([string]$ProcessName = 'threadstock')
    Start-Sleep -Seconds 2
    $procs = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue
    if ($procs) {
        Write-Host "[PROCESS] Waiting for $ProcessName process termination (PIDs: $($procs.Id -join ', '))..." -ForegroundColor DarkGray
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 1
    }
    $dead = -not (Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)
    if ($dead) {
        Write-Host "[PROCESS] Verified: No active $ProcessName process running." -ForegroundColor Green
    } else {
        Write-Host "[PROCESS] Warning: $ProcessName process may still be lingering." -ForegroundColor Yellow
    }
}

function Generate-GalleryHtml {
    param([string]$OutputDir, [string]$ScreenshotDir)
    $images = Get-ChildItem -Path $ScreenshotDir -Filter "*.png" | Sort-Object Name
    $htmlPath = Join-Path $OutputDir 'gallery.html'

    $cards = foreach ($img in $images) {
        $name = $img.Name
        $sizeKb = [math]::Round($img.Length / 1024, 1)
        @"
        <div class="card">
            <div class="card-header">
                <h3>$name</h3>
                <span class="badge">$sizeKb KB</span>
            </div>
            <div class="card-body">
                <a href="screenshots/$name" target="_blank">
                    <img src="screenshots/$name" alt="$name" loading="lazy" />
                </a>
            </div>
        </div>
"@
    }

    $html = @"
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>ThreadStock 5.0 — Stage 6 My Profile UI Verification Gallery</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif; background: #0E0D0C; color: #E8E5E0; margin: 0; padding: 32px 48px; }
        h1 { font-size: 26px; font-weight: 700; color: #BA8A55; margin-bottom: 8px; }
        p.subtitle { color: #A8A29E; font-size: 14px; margin-bottom: 32px; }
        .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(440px, 1fr)); gap: 24px; }
        .card { background: #181614; border: 1px solid #2B2824; border-radius: 12px; overflow: hidden; box-shadow: 0 4px 16px rgba(0,0,0,0.4); }
        .card-header { padding: 12px 16px; background: #201D1A; border-bottom: 1px solid #2B2824; display: flex; justify-content: space-between; align-items: center; }
        .card-header h3 { font-size: 13.5px; font-weight: 600; margin: 0; color: #E8E5E0; font-family: monospace; }
        .badge { background: #2E2820; color: #BA8A55; font-size: 11px; padding: 3px 8px; border-radius: 4px; font-weight: 600; }
        .card-body { padding: 12px; background: #12100E; display: flex; align-items: center; justify-content: center; }
        .card-body img { width: 100%; height: auto; border-radius: 6px; border: 1px solid #2B2824; display: block; }
    </style>
</head>
<body>
    <h1>ThreadStock 5.0 — Stage 6 Real Windows UI Verification</h1>
    <p class="subtitle">Authoritative evidence gallery from actual compiled Windows application on isolated local Supabase backend. Total screenshots: $($images.Count)</p>
    <div class="grid">
        $($cards -join "`n")
    </div>
</body>
</html>
"@
    [System.IO.File]::WriteAllText($htmlPath, $html, $utf8NoBom)
    Write-Host "[GALLERY] Generated interactive visual gallery at: $htmlPath" -ForegroundColor Cyan
}

try {
    Write-Host '======================================================' -ForegroundColor Cyan
    Write-Host ' THREADSTOCK 5.0 — STAGE 6 REAL UI ACCEPTANCE RUNNER  ' -ForegroundColor Cyan
    Write-Host " Target Backend: $testUrl" -ForegroundColor Cyan
    Write-Host ' Device: Windows (desktop)' -ForegroundColor Cyan
    Write-Host '======================================================' -ForegroundColor Cyan

    # Backup current config
    if (Test-Path $liveConfig) {
        Copy-Item $liveConfig $backupConfig -Force
        Write-Host '[SAFETY] Backed up production config\supabase.local.json' -ForegroundColor DarkGray
    }

    # Write test config
    $cfg = @{ SUPABASE_URL = $testUrl; SUPABASE_PUBLISHABLE_KEY = $testKey } | ConvertTo-Json
    [System.IO.File]::WriteAllText($liveConfig, $cfg, $utf8NoBom)
    Write-Host '[SETUP] Active config pointed to isolated LOCAL Supabase project' -ForegroundColor DarkGray

    # -------------------------------------------------------------------
    # PROCESS #1: FULL USER WALKTHROUGH
    # -------------------------------------------------------------------
    Write-Host "`n[STEP 1/3] Executing Process #1: Complete Windows User Walkthrough..." -ForegroundColor Yellow
    & flutter test integration_test/profile_stage6_windows_walkthrough_test.dart -d windows 2>&1 | Tee-Object -FilePath $logFile
    if ($LASTEXITCODE -ne 0) { throw "Process #1 failed with exit code $LASTEXITCODE" }
    Wait-ProcessTermination

    # -------------------------------------------------------------------
    # PROCESS #2: PROCESS RESTART PHASE 1 (SESSION RESTORE & DB VERIFY)
    # -------------------------------------------------------------------
    Write-Host "`n[STEP 2/3] Executing Process #2: True Process Restart & Database Verification..." -ForegroundColor Yellow
    & flutter test integration_test/profile_stage6_windows_restart_phase1_test.dart -d windows 2>&1 | Tee-Object -FilePath $logFile -Append
    if ($LASTEXITCODE -ne 0) { throw "Process #2 failed with exit code $LASTEXITCODE" }
    Wait-ProcessTermination

    # -------------------------------------------------------------------
    # PROCESS #3: PROCESS RESTART PHASE 2 (PERSISTENT LOGOUT & USER B)
    # -------------------------------------------------------------------
    Write-Host "`n[STEP 3/3] Executing Process #3: Multi-User Account Isolation in Fresh Process..." -ForegroundColor Yellow
    & flutter test integration_test/profile_stage6_windows_restart_phase2_test.dart -d windows 2>&1 | Tee-Object -FilePath $logFile -Append
    if ($LASTEXITCODE -ne 0) { throw "Process #3 failed with exit code $LASTEXITCODE" }
    Wait-ProcessTermination

    # Generate Gallery
    Generate-GalleryHtml -OutputDir $outDir -ScreenshotDir $screenshotDir

    Write-Host "`n======================================================" -ForegroundColor Green
    Write-Host " STAGE 6 REAL UI VERIFICATION COMPLETED SUCCESSFULLY! " -ForegroundColor Green
    Write-Host "======================================================" -ForegroundColor Green
    exit 0
}
finally {
    Restore-Config
}
