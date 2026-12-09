# PowerShell runner for Stage 2 Real Actions Windows Flutter UI Verification against isolated test backend

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$liveConfig   = Join-Path $root 'config\supabase.local.json'
$backupConfig = Join-Path $root 'config\supabase.local.json.stage2_backup'
$utf8NoBom    = New-Object System.Text.UTF8Encoding($false)

$testUrl = 'https://dhcdvlcapsruhomrozxg.supabase.co'
$testKey = 'sb_publishable_eQzfDHfE5SWTnUVsZ9-gkQ_ZrmeGx5H'

$outDir = Join-Path $root 'test_reports\stage2_actions'
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }
$logFile = Join-Path $outDir 'stage2_run.log'

function Restore-Config {
    if (Test-Path $backupConfig) {
        Copy-Item $backupConfig $liveConfig -Force
        Remove-Item $backupConfig -Force
        Write-Host '[SAFETY] Restored original config\supabase.local.json' -ForegroundColor Green
    }
}

try {
    Write-Host '======================================================' -ForegroundColor Cyan
    Write-Host ' THREADSTOCK 5.0 — STAGE 2 ACTIONS ACCEPTANCE RUNNER' -ForegroundColor Cyan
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
    Write-Host '[SETUP] Active config pointed to isolated TEST project' -ForegroundColor DarkGray

    # Run the Windows integration test
    Write-Host '[RUN] Executing integration_test/profile_stage2_windows_actions_test.dart on Windows...' -ForegroundColor Yellow
    & flutter test integration_test/profile_stage2_windows_actions_test.dart -d windows 2>&1 | Tee-Object -FilePath $logFile
    $exitCode = $LASTEXITCODE
    Write-Host "Test execution finished with exit code: $exitCode" -ForegroundColor $(if ($exitCode -eq 0) { 'Green' } else { 'Red' })
    exit $exitCode
}
finally {
    Restore-Config
}
