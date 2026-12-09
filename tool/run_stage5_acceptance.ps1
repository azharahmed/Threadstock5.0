# PowerShell runner for Stage 5 No Fake Success Windows Flutter UI Verification against isolated local Supabase backend

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$liveConfig   = Join-Path $root 'config\supabase.local.json'
$backupConfig = Join-Path $root 'config\supabase.local.json.stage5_backup'
$utf8NoBom    = New-Object System.Text.UTF8Encoding($false)

$testUrl = 'http://127.0.0.1:55321'
$testKey = 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH'

$outDir = Join-Path $root 'test_reports\stage5_no_fake_success'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
$logFile = Join-Path $outDir 'stage5_run.log'

function Restore-Config {
    if (Test-Path $backupConfig) {
        Copy-Item $backupConfig $liveConfig -Force
        Remove-Item $backupConfig -Force
        Write-Host '[SAFETY] Restored original config\supabase.local.json' -ForegroundColor Green
    }
}

try {
    Write-Host '======================================================' -ForegroundColor Cyan
    Write-Host ' THREADSTOCK 5.0 — STAGE 5 NO FAKE SUCCESS ACCEPTANCE ' -ForegroundColor Cyan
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

    # Run the Windows integration test
    Write-Host '[RUN] Executing integration_test/profile_stage5_windows_acceptance_test.dart on Windows...' -ForegroundColor Yellow
    & flutter test integration_test/profile_stage5_windows_acceptance_test.dart -d windows 2>&1 | Tee-Object -FilePath $logFile
    $exitCode = $LASTEXITCODE
    Write-Host "Test execution finished with exit code: $exitCode" -ForegroundColor $(if ($exitCode -eq 0) { 'Green' } else { 'Red' })
    exit $exitCode
}
finally {
    Restore-Config
}
