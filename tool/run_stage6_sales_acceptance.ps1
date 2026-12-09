# PowerShell master orchestrator for Sales, POS & Customer Returns Stage 6 Real Windows UI Verification
# Executes genuine native Windows Flutter desktop tests against local Docker Supabase PostgreSQL backend

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$liveConfig   = Join-Path $root 'config\supabase.local.json'
$backupConfig = Join-Path $root 'config\supabase.local.json.sales_stage6_backup'
$utf8NoBom    = New-Object System.Text.UTF8Encoding($false)

$testUrl = 'http://127.0.0.1:55321'
$testKey = 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH'

$outDir = Join-Path $root 'test_reports\sales_stage6_real_ui'
$screenshotDir = Join-Path $outDir 'screenshots'
if (-not (Test-Path $screenshotDir)) { New-Item -ItemType Directory -Path $screenshotDir -Force | Out-Null }
$logFile = Join-Path $outDir 'sales_stage6_real_ui_run.log'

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
        $hash = (Get-FileHash -Path $img.FullName -Algorithm SHA256).Hash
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
            <div class="card-footer">
                <code>SHA-256: $hash</code>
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
    <title>ThreadStock 5.0 — Sales, POS & Customer Returns Stage 6 Real UI Verification Gallery</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif; background: #0E0D0C; color: #E8E5E0; margin: 0; padding: 32px 48px; }
        h1 { font-size: 26px; font-weight: 700; color: #BA8A55; margin-bottom: 8px; }
        p.subtitle { color: #A8A29E; font-size: 14px; margin-bottom: 32px; }
        .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(460px, 1fr)); gap: 24px; }
        .card { background: #181614; border: 1px solid #2B2824; border-radius: 12px; overflow: hidden; box-shadow: 0 4px 16px rgba(0,0,0,0.4); display: flex; flex-direction: column; }
        .card-header { padding: 12px 16px; background: #201D1A; border-bottom: 1px solid #2B2824; display: flex; justify-content: space-between; align-items: center; }
        .card-header h3 { font-size: 13.5px; font-weight: 600; margin: 0; color: #E8E5E0; font-family: monospace; }
        .badge { background: #2E2820; color: #BA8A55; font-size: 11px; padding: 3px 8px; border-radius: 4px; font-weight: 600; }
        .card-body { padding: 12px; background: #12100E; display: flex; align-items: center; justify-content: center; flex: 1; }
        .card-body img { width: 100%; height: auto; border-radius: 6px; border: 1px solid #2B2824; display: block; }
        .card-footer { padding: 8px 16px; background: #161412; border-top: 1px solid #24211D; font-size: 10.5px; color: #78716C; overflow-wrap: break-word; }
    </style>
</head>
<body>
    <h1>ThreadStock 5.0 — Sales, POS & Customer Returns Stage 6 Real UI Verification Gallery</h1>
    <p class="subtitle">Authoritative visual evidence gallery from genuine compiled Windows Flutter application on isolated local Supabase backend. Total screenshots: $($images.Count)</p>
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
    Write-Host ' THREADSTOCK 5.0 — SALES, POS & RETURNS STAGE 6 ' -ForegroundColor Cyan
    Write-Host " Target Backend: $testUrl" -ForegroundColor Cyan
    Write-Host ' Target Platform: Native Windows Flutter Desktop' -ForegroundColor Cyan
    Write-Host '======================================================' -ForegroundColor Cyan

    # Backup current config
    if (Test-Path $liveConfig) {
        Copy-Item $liveConfig $backupConfig -Force
        Write-Host '[SAFETY] Backed up config\supabase.local.json' -ForegroundColor DarkGray
    }

    # Write test config
    $cfg = @{ SUPABASE_URL = $testUrl; SUPABASE_PUBLISHABLE_KEY = $testKey } | ConvertTo-Json
    [System.IO.File]::WriteAllText($liveConfig, $cfg, $utf8NoBom)
    Write-Host '[SETUP] Active config pointed to isolated LOCAL Supabase project' -ForegroundColor DarkGray

    Wait-ProcessTermination

    # -------------------------------------------------------------------
    # EXECUTION 1: REAL WINDOWS UI WALKTHROUGH, ACTIONS, RECEIPTS & NAVIGATION
    # -------------------------------------------------------------------
    Write-Host "`n[RUN STEP 1] Executing Real Windows UI Walkthrough (-d windows)..." -ForegroundColor Yellow
    & flutter test integration_test/sales_stage6_real_ui_walkthrough_test.dart -d windows 2>&1 | Tee-Object -FilePath $logFile
    if ($LASTEXITCODE -ne 0) { throw "Windows UI Walkthrough failed with exit code $LASTEXITCODE" }

    Wait-ProcessTermination

    # -------------------------------------------------------------------
    # EXECUTION 1B: RESOLUTION MATRIX, MULTI-ITEM CHECKOUT & NO-RESTOCK RETURN
    # -------------------------------------------------------------------
    Write-Host "`n[RUN STEP 1B] Executing Stage 6 Closeout Evidence Test (-d windows)..." -ForegroundColor Yellow
    & flutter test integration_test/sales_stage6_closeout_evidence_test.dart -d windows 2>&1 | Tee-Object -FilePath $logFile -Append
    if ($LASTEXITCODE -ne 0) { throw "Stage 6 Closeout Evidence test failed with exit code $LASTEXITCODE" }

    Wait-ProcessTermination

    # -------------------------------------------------------------------
    # EXECUTION 2: MULTI-INSTANCE SAFETY & FAIL-CLOSED INTEGRITY
    # -------------------------------------------------------------------
    Write-Host "`n[RUN STEP 2] Executing Multi-Instance Safety & Fail-Closed Integrity Test..." -ForegroundColor Yellow
    & flutter test test/sales_stage6_multi_instance_safety_test.dart 2>&1 | Tee-Object -FilePath $logFile -Append
    if ($LASTEXITCODE -ne 0) { throw "Multi-Instance Safety test failed with exit code $LASTEXITCODE" }

    # Generate Gallery
    Generate-GalleryHtml -OutputDir $outDir -ScreenshotDir $screenshotDir

    Write-Host "`n======================================================" -ForegroundColor Green
    Write-Host " SALES STAGE 6 REAL UI VERIFICATION SUCCESSFUL! " -ForegroundColor Green
    Write-Host "======================================================" -ForegroundColor Green
}
finally {
    Restore-Config
}
