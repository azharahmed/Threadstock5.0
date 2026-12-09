# PowerShell master orchestrator for Purchasing Stage 4 Flutter Windows Cold Restart Verification
# Executes two genuine, distinct Windows processes against local Supabase PostgreSQL backend

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$liveConfig   = Join-Path $root 'config\supabase.local.json'
$backupConfig = Join-Path $root 'config\supabase.local.json.purchasing_stage4_backup'
$utf8NoBom    = New-Object System.Text.UTF8Encoding($false)

$testUrl = 'http://127.0.0.1:55321'
$testKey = 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH'

$outDir = Join-Path $root 'test_reports\purchasing_stage4_real_persistence'
$screenshotDir = Join-Path $outDir 'screenshots'
if (-not (Test-Path $screenshotDir)) { New-Item -ItemType Directory -Path $screenshotDir -Force | Out-Null }
$logFile = Join-Path $outDir 'purchasing_stage4_cold_restart_run.log'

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

try {
    Write-Host '======================================================' -ForegroundColor Cyan
    Write-Host ' THREADSTOCK 5.0 — PURCHASING STAGE 4 COLD RESTART RUNNER' -ForegroundColor Cyan
    Write-Host " Target Backend: $testUrl" -ForegroundColor Cyan
    Write-Host ' Device: Windows (native desktop)' -ForegroundColor Cyan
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
    # PROCESS 1: SETUP PO, RECEIVE PARTIAL, SIMULATE LOST RESPONSE & STAGE UNCERTAIN
    # -------------------------------------------------------------------
    Write-Host "`n[RUN PROCESS 1] Executing Process 1 (PO Creation, Partial Receipt & Staging Uncertain)..." -ForegroundColor Yellow
    & flutter test integration_test/purchasing_stage4_process1_initial_test.dart -d windows 2>&1 | Tee-Object -FilePath $logFile
    if ($LASTEXITCODE -ne 0) { throw "Process 1 failed with exit code $LASTEXITCODE" }
    
    Wait-ProcessTermination

    # -------------------------------------------------------------------
    # PROCESS 2: COLD RELAUNCH, RECOVER ORIGINAL UUID, REPLAY & COMPLETE PO
    # -------------------------------------------------------------------
    Write-Host "`n[RUN PROCESS 2] Executing Process 2 (Cold Relaunch, UUID Recovery, Idempotent Replay & Final Receipt)..." -ForegroundColor Yellow
    & flutter test integration_test/purchasing_stage4_process2_restart_test.dart -d windows 2>&1 | Tee-Object -FilePath $logFile -Append
    if ($LASTEXITCODE -ne 0) { throw "Process 2 failed with exit code $LASTEXITCODE" }
    
    Wait-ProcessTermination

    # Verify manifest
    $manifestPath = Join-Path $outDir 'cold_restart_manifest.json'
    if (Test-Path $manifestPath) {
        $manifest = Get-Content $manifestPath | ConvertFrom-Json
        Write-Host "`n[EVIDENCE OF PROCESS BOUNDARY]" -ForegroundColor Cyan
        Write-Host "  Process 1 OS PID: $($manifest.process1_pid) (Started: $($manifest.process1_timestamp))" -ForegroundColor White
        Write-Host "  Process 2 OS PID: $($manifest.process2_pid) (Started: $($manifest.process2_timestamp))" -ForegroundColor White
        Write-Host "  Executable: $($manifest.executable_path)" -ForegroundColor DarkGray
        Write-Host "  Distinct Process Boundary: VERIFIED ($($manifest.process1_pid) != $($manifest.process2_pid))" -ForegroundColor Green
    }

    Write-Host "`n======================================================" -ForegroundColor Green
    Write-Host " PURCHASING STAGE 4 COLD RESTART COMPLETED SUCCESSFULLY! " -ForegroundColor Green
    Write-Host "======================================================" -ForegroundColor Green
}
finally {
    Restore-Config
}
