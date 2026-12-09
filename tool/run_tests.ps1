# One-click runner for the ThreadStock automated UI + logic tests.
#   RUN_TESTS.bat            -> full run against the TEST Supabase project
#   RUN_TESTS.bat -Smoke     -> quick run, no backend calls (login/sign-up screens only)
param(
    [switch]$Smoke,
    [string]$Suites = ''
)

$ErrorActionPreference = 'Stop'
# Default: skip the login / sign-up / forgot-password screen tests (they already pass).
# The account is still created through the sign-up form as part of the onboarding suite.
if (-not $Suites) { $Suites = if ($Smoke) { 'auth' } else { 'auth,onboarding,import,scenario,masterdata,logistics,app,layout,backend,lifecycle' } }
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$settingsFile = Join-Path $root 'integration_test\test_settings.json'
$exampleFile  = Join-Path $root 'integration_test\test_settings.example.json'
$liveConfig   = Join-Path $root 'config\supabase.local.json'
$backupConfig = Join-Path $root 'config\supabase.local.json.runner_backup'
$utf8NoBom    = New-Object System.Text.UTF8Encoding($false)

function Restore-Config {
    if (Test-Path $backupConfig) {
        Copy-Item $backupConfig $liveConfig -Force
        Remove-Item $backupConfig -Force
        Write-Host 'Restored your original config\supabase.local.json' -ForegroundColor DarkGray
    }
}

# A previous run may have crashed before restoring; do that first.
if (Test-Path $backupConfig) {
    Write-Host 'Found a config backup from an interrupted run - restoring it first.' -ForegroundColor Yellow
    Restore-Config
}

$settings = $null
$swapConfig = $false

if ($Smoke) {
    # Smoke mode never touches a real project or your saved login: it starts the app against a
    # dummy, offline configuration (valid format, points nowhere), so no session exists.
    $url = 'https://smoke-test-offline.supabase.co'
    $key = 'sb_publishable_smoke_test_offline_key'
    $swapConfig = $true
}

if (-not $Smoke) {
    if (-not (Test-Path $settingsFile)) {
        Copy-Item $exampleFile $settingsFile
        Write-Host ''
        Write-Host 'FIRST-TIME SETUP' -ForegroundColor Cyan
        Write-Host 'I created integration_test\test_settings.json.'
        Write-Host 'Fill in the URL and publishable key of your TEST Supabase project, save, then run this again.'
        Start-Process notepad.exe $settingsFile
        exit 1
    }
    $settings = Get-Content $settingsFile -Raw | ConvertFrom-Json
    $url = "$($settings.SUPABASE_URL)".Trim()
    $key = "$($settings.SUPABASE_PUBLISHABLE_KEY)".Trim()
    if ($url -notmatch '^https://[a-z0-9-]+\.supabase\.(co|in)' -or $url -match 'YOUR-TEST-PROJECT') {
        Write-Host "SUPABASE_URL in test_settings.json is not set to a real project URL." -ForegroundColor Red
        Start-Process notepad.exe $settingsFile
        exit 1
    }
    if (-not $key.StartsWith('sb_publishable_') -or $key -match '\.\.\.') {
        Write-Host "SUPABASE_PUBLISHABLE_KEY in test_settings.json must be the 'sb_publishable_...' key." -ForegroundColor Red
        Start-Process notepad.exe $settingsFile
        exit 1
    }
    # Safety: never run the destructive suite against the project the app normally uses.
    if (Test-Path $liveConfig) {
        try {
            $live = Get-Content $liveConfig -Raw | ConvertFrom-Json
            if ("$($live.SUPABASE_URL)".Trim().TrimEnd('/') -eq $url.TrimEnd('/') -and $settings.allow_live_project -ne $true) {
                Write-Host ''
                Write-Host 'STOPPED: test_settings.json points at the SAME project as config\supabase.local.json.' -ForegroundColor Red
                Write-Host 'The full run creates accounts, products, stock and sales. Use a separate test project.'
                Write-Host 'If you really want to use this project, set "allow_live_project": true in test_settings.json.'
                exit 1
            }
        } catch { }
    }
    $swapConfig = $true
}

$stamp     = Get-Date -Format 'yyyyMMdd_HHmmss'
$reportDir = Join-Path $root "test_reports\run_$stamp"
New-Item -ItemType Directory -Force -Path $reportDir | Out-Null
$logFile   = Join-Path $reportDir 'run.log'

$defines = @(
    "--dart-define=TS_REPORT_DIR=$reportDir",
    "--dart-define=TS_SUITES=$Suites",
    "--dart-define=TS_SAMPLE_DIR=$(Join-Path $root 'docs\sample_data')",
    "--dart-define=TS_IMAGE_DIR=$(Join-Path $root 'test_assets\product_images')"
)
if ($Smoke) { $defines += '--dart-define=TS_SMOKE=true' }
if ($settings) {
    if ($settings.email_domain)          { $defines += "--dart-define=TS_EMAIL_DOMAIN=$($settings.email_domain)" }
    if ($settings.max_buttons_per_screen){ $defines += "--dart-define=TS_MAX_BUTTONS=$($settings.max_buttons_per_screen)" }
    if ($settings.max_fields_per_screen) { $defines += "--dart-define=TS_MAX_FIELDS=$($settings.max_fields_per_screen)" }
    if ($null -ne $settings.crawl_depth) { $defines += "--dart-define=TS_CRAWL_DEPTH=$($settings.crawl_depth)" }
}

Write-Host ''
Write-Host '=============================================' -ForegroundColor Cyan
Write-Host ' ThreadStock automated tests' -ForegroundColor Cyan
Write-Host (' Mode   : ' + $(if ($Smoke) { 'SMOKE (offline, nothing real is touched)' } else { 'FULL (test Supabase project)' }))
Write-Host " Report : $reportDir"
Write-Host '=============================================' -ForegroundColor Cyan
Write-Host 'The ThreadStock window will open by itself. Please do not click inside it while tests run.'
Write-Host 'The first run compiles the app and can take several minutes.'
Write-Host ''

$exit = 0
try {
    if ($swapConfig) {
        if (Test-Path $liveConfig) { Copy-Item $liveConfig $backupConfig -Force }
        $cfg = @{ SUPABASE_URL = $url; SUPABASE_PUBLISHABLE_KEY = $key } | ConvertTo-Json
        [System.IO.File]::WriteAllText($liveConfig, $cfg, $utf8NoBom)
        Write-Host 'Using the TEST project configuration for this run.' -ForegroundColor DarkGray
    }

    & flutter pub get | Out-Null

    $flutterArgs = @('test', 'integration_test/app_test.dart', '-d', 'windows') + $defines
    & flutter @flutterArgs 2>&1 | Tee-Object -FilePath $logFile
    $exit = $LASTEXITCODE
}
finally {
    if ($swapConfig) { Restore-Config }
}

Write-Host ''
Write-Host 'Building the report...' -ForegroundColor Cyan
$resultsJson = Join-Path $reportDir 'results.json'
if (Test-Path $resultsJson) {
    & dart (Join-Path $root 'tool\generate_report.dart') $reportDir
    $latest = Join-Path $root 'test_reports\latest'
    if (Test-Path $latest) { Remove-Item $latest -Recurse -Force }
    Copy-Item $reportDir $latest -Recurse
    $html = Join-Path $reportDir 'report.html'
    if (Test-Path $html) { Start-Process $html }
} else {
    Write-Host 'No results were produced. The app probably failed to build or start.' -ForegroundColor Red
    Write-Host "Open this log to see why: $logFile"
    Start-Process notepad.exe $logFile
}
exit $exit
