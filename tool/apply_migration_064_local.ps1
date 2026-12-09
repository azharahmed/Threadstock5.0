# ==============================================================================
# ThreadStock 5.0 — Stage 2 Closeout: Migration 064 Local Apply Script
# Target Migration: 20261015000003_064_adjust_stock_idempotency_and_concurrency_repair.sql
#
# STRICT OPERATIONAL SAFETY RULES:
# 1. Local-only Docker execution. Does NOT target staging, production, or remote Supabase.
# 2. Never calls 'supabase db push' or 'supabase migration up' (prevents premature 061-063 apply).
# 3. Verifies migrations 061-063 remain unapplied.
# 4. Verifies Migration 064 is not already applied.
# 5. Verifies protected shared pilot ledger (11111111-1111-1111-1111-111111111111) has exactly 47 rows.
# 6. Uses single atomic transaction for BOTH migration SQL and migration history recording.
# 7. Strictly avoids 'ON CONFLICT DO NOTHING' on migration-history insert.
# 8. Reloads PostgREST schema cache only after successful commit.
# ==============================================================================

[CmdletBinding()]
param(
    [switch]$Approve,
    [string]$ContainerName = 'supabase_db_threadstock',
    [string]$Database = 'postgres',
    [string]$User = 'postgres'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$migrationRelPath = 'supabase\migrations\20261015000003_064_adjust_stock_idempotency_and_concurrency_repair.sql'
$migrationFile = Join-Path $root $migrationRelPath
$containerTempSql = '/tmp/20261015000003_064_migration.sql'
$containerWrapperSql = '/tmp/apply_064_atomic_wrapper.sql'
$versionTimestamp = '20261015000003'
$migrationName = '064_adjust_stock_idempotency_and_concurrency_repair'
$pilotBusinessId = '11111111-1111-1111-1111-111111111111'
$localWrapperPath = $null

function Write-Step {
    param([string]$Text, [ConsoleColor]$Color = [ConsoleColor]::Cyan)
    Write-Host "`n[$([DateTime]::Now.ToString('HH:mm:ss'))] $Text" -ForegroundColor $Color
}

function Invoke-PsqlQuery {
    param([string]$Sql)
    $out = $Sql | docker exec -i $ContainerName psql -U $User -d $Database -X -v ON_ERROR_STOP=1 -t -A 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "psql query failed: $out`nSQL was: $Sql"
    }
    return ($out | Out-String).Trim()
}

Write-Host '====================================================================' -ForegroundColor Yellow
Write-Host ' THREADSTOCK 5.0 — MIGRATION 064 LOCAL APPLICATION CONTROLLER       ' -ForegroundColor Yellow
Write-Host '====================================================================' -ForegroundColor Yellow
Write-Host " Root Directory:     $root" -ForegroundColor DarkGray
Write-Host " Target Container:   $ContainerName" -ForegroundColor DarkGray
Write-Host " Target Database:    $Database (User: $User)" -ForegroundColor DarkGray
Write-Host " Source Migration:   $migrationRelPath" -ForegroundColor DarkGray
Write-Host " Pilot Business ID:  $pilotBusinessId" -ForegroundColor DarkGray

# -----------------------------------------------------------------------------
# CHECK 1: Verify source migration file existence
# -----------------------------------------------------------------------------
Write-Step '1. Verifying source migration file on host filesystem...'
if (-not (Test-Path $migrationFile)) {
    throw "Source migration file not found at: $migrationFile"
}
$fileBytes = (Get-Item $migrationFile).Length
Write-Host "   Found: $migrationFile ($fileBytes bytes)" -ForegroundColor Green

# -----------------------------------------------------------------------------
# CHECK 2: Assert Docker container existence and database connectivity
# -----------------------------------------------------------------------------
Write-Step "2. Asserting Docker container [$ContainerName] and database connectivity..."
$containerCheck = & docker ps --filter "name=^/${ContainerName}$" --format "{{.Names}}" 2>&1
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($containerCheck)) {
    throw "Docker container [$ContainerName] is not running. Please start the local Supabase stack."
}
Write-Host "   Container [$ContainerName] is active." -ForegroundColor Green

$dbCheck = Invoke-PsqlQuery "SELECT current_database() || ':' || current_user;"
Write-Host "   Connected to database: $dbCheck" -ForegroundColor Green

# -----------------------------------------------------------------------------
# CHECK 3: Assert pending migrations 061-063 remain unapplied
# -----------------------------------------------------------------------------
Write-Step '3. Verifying pending migrations 061-063 remain unapplied...'
$pending061_063 = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM supabase_migrations.schema_migrations
WHERE version LIKE '20261015000000%'
   OR version LIKE '20261015000001%'
   OR version LIKE '20261015000002%'
   OR version IN ('20261015000000', '20261015000001', '20261015000002');
"@
if ([int]$pending061_063 -ne 0) {
    throw "SAFETY HALT: Found $pending061_063 rows for migrations 061-063 in schema_migrations! These must remain unapplied for Stage 2."
}
Write-Host '   Verified: Migrations 061-063 are NOT applied.' -ForegroundColor Green

# -----------------------------------------------------------------------------
# CHECK 4: Assert Migration 064 is not already applied
# -----------------------------------------------------------------------------
Write-Step '4. Verifying Migration 064 is not already applied...'
$existing064 = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM supabase_migrations.schema_migrations
WHERE version LIKE '$versionTimestamp%';
"@
if ([int]$existing064 -ne 0) {
    throw "Migration 064 is already recorded in schema_migrations (count: $existing064)."
}
Write-Host '   Verified: Migration 064 has not yet been applied.' -ForegroundColor Green

# -----------------------------------------------------------------------------
# CHECK 5: Assert protected shared pilot ledger contains exactly 47 rows
# -----------------------------------------------------------------------------
Write-Step "5. Verifying protected shared pilot ledger baseline (business: $pilotBusinessId)..."
$ledgerBaseline = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM public.inventory_ledger
WHERE business_id = '$pilotBusinessId';
"@
if ([int]$ledgerBaseline -ne 47) {
    throw "SAFETY HALT: public.inventory_ledger row count for pilot business ($ledgerBaseline) != expected 47 rows! Shared pilot fixture violated."
}
Write-Host "   Verified: Shared pilot inventory_ledger ($pilotBusinessId) has exactly 47 rows." -ForegroundColor Green

# -----------------------------------------------------------------------------
# CHECK 6: Inspect schema_migrations schema contract
# -----------------------------------------------------------------------------
Write-Step '6. Inspecting schema_migrations schema contract for atomic history recording...'
$columns = Invoke-PsqlQuery @"
SELECT column_name
FROM information_schema.columns
WHERE table_schema = 'supabase_migrations' AND table_name = 'schema_migrations';
"@
$colList = $columns -split "`n" | ForEach-Object { $_.Trim() }

$sampleVersion = Invoke-PsqlQuery 'SELECT version FROM supabase_migrations.schema_migrations ORDER BY version DESC LIMIT 1;'
$useFullFilename = $sampleVersion -and $sampleVersion.Contains('_')
$targetVersion = if ($useFullFilename) { "${versionTimestamp}_${migrationName}" } else { $versionTimestamp }

# Build history insert WITHOUT 'ON CONFLICT DO NOTHING' to prevent concealing conflicts
$insertSql = if ($colList -contains 'name' -and $colList -contains 'statements') {
    "INSERT INTO supabase_migrations.schema_migrations (version, name, statements) VALUES ('$targetVersion', '$migrationName', ARRAY[]::text[]);"
} elseif ($colList -contains 'name') {
    "INSERT INTO supabase_migrations.schema_migrations (version, name) VALUES ('$targetVersion', '$migrationName');"
} else {
    "INSERT INTO supabase_migrations.schema_migrations (version) VALUES ('$targetVersion');"
}
Write-Host "   Target Version:  $targetVersion" -ForegroundColor DarkGray
Write-Host "   History SQL:     $insertSql" -ForegroundColor DarkGray

# -----------------------------------------------------------------------------
# APPROVAL GATE
# -----------------------------------------------------------------------------
if (-not $Approve) {
    Write-Host "`n--------------------------------------------------------------------" -ForegroundColor Yellow
    Write-Host ' PRE-FLIGHT CHECKS PASSED — WAITING FOR OPERATOR APPROVAL' -ForegroundColor Yellow
    Write-Host ' Run with -Approve to execute the atomic local-only migration.' -ForegroundColor Yellow
    Write-Host '--------------------------------------------------------------------' -ForegroundColor Yellow
    exit 0
}

# -----------------------------------------------------------------------------
# EXECUTION (Single Atomic PostgreSQL Transaction)
# -----------------------------------------------------------------------------
try {
    Write-Step "7. Staging migration SQL and atomic transaction wrapper inside container..."
    & docker cp $migrationFile "${ContainerName}:${containerTempSql}"
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to copy migration file to container"
    }

    # Generate atomic wrapper script enclosing migration SQL and history recording
    $wrapperContent = @"
\set ON_ERROR_STOP on
\i $containerTempSql

-- Atomically record migration history in the SAME single transaction
$insertSql
"@
    $localWrapperPath = Join-Path $env:TEMP "apply_064_atomic_wrapper_$([Guid]::NewGuid().ToString('N')).sql"
    [System.IO.File]::WriteAllText($localWrapperPath, $wrapperContent, [System.Text.Encoding]::UTF8)

    & docker cp $localWrapperPath "${ContainerName}:${containerWrapperSql}"
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to copy atomic wrapper to container"
    }
    Write-Host '   Staged migration SQL and atomic wrapper inside container.' -ForegroundColor Green

    Write-Step '8. Executing atomic migration + history recording (--single-transaction -f)...'
    $applyOut = docker exec -i $ContainerName psql -U $User -d $Database -X -v ON_ERROR_STOP=1 --single-transaction -f $containerWrapperSql 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Atomic Migration + History transaction failed and was ROLLED BACK completely!`n$applyOut"
    }
    Write-Host '   Atomic transaction committed successfully: schema changes AND history recorded together.' -ForegroundColor Green

    # -------------------------------------------------------------------------
    # RELOAD POSTGREST CACHE (Only after successful commit)
    # -------------------------------------------------------------------------
    Write-Step '9. Reloading PostgREST schema cache after successful commit...'
    Invoke-PsqlQuery "NOTIFY pgrst, 'reload schema';" | Out-Null
    Start-Sleep -Seconds 1
    Write-Host '   PostgREST schema reload signal dispatched.' -ForegroundColor Green

    # -------------------------------------------------------------------------
    # POST-APPLICATION VERIFICATION
    # -------------------------------------------------------------------------
    Write-Step '10. Running post-application schema and fixture checks...'

    # Check idempotency_key column
    $colExists = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'inventory_ledger'
  AND column_name = 'idempotency_key';
"@
    if ([int]$colExists -ne 1) { throw 'Post-check failed: column public.inventory_ledger.idempotency_key was not found.' }
    Write-Host '   [PASS] Column public.inventory_ledger.idempotency_key exists.' -ForegroundColor Green

    # Check unique index
    $idxExists = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename = 'inventory_ledger'
  AND indexname = 'idx_inventory_ledger_biz_idempotency';
"@
    if ([int]$idxExists -ne 1) { throw 'Post-check failed: unique index idx_inventory_ledger_biz_idempotency not found.' }
    Write-Host '   [PASS] Index idx_inventory_ledger_biz_idempotency exists.' -ForegroundColor Green

    # Check function exists
    $funcExists = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'adjust_stock';
"@
    if ([int]$funcExists -lt 1) { throw 'Post-check failed: function public.adjust_stock not found.' }
    Write-Host '   [PASS] Function public.adjust_stock(jsonb) is registered.' -ForegroundColor Green

    # Check shared pilot ledger row count preserved (strictly scoped to pilotBusinessId)
    $ledgerPost = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM public.inventory_ledger
WHERE business_id = '$pilotBusinessId';
"@
    if ([int]$ledgerPost -ne 47) {
        throw "SAFETY VIOLATION: Post-check public.inventory_ledger row count for pilot ($ledgerPost) != 47!"
    }
    Write-Host "   [PASS] Protected shared pilot ledger ($pilotBusinessId) remains intact at exactly 47 rows." -ForegroundColor Green

    # Check migration history recorded
    $historyCheck = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM supabase_migrations.schema_migrations
WHERE version LIKE '$versionTimestamp%';
"@
    if ([int]$historyCheck -ne 1) {
        throw "Post-check failed: Migration 064 not found in schema_migrations!"
    }
    Write-Host "   [PASS] Migration 064 confirmed recorded in supabase_migrations.schema_migrations." -ForegroundColor Green

    Write-Host "`n====================================================================" -ForegroundColor Green
    Write-Host ' MIGRATION 064 APPLIED AND VERIFIED SUCCESSFULLY LOCALLY' -ForegroundColor Green
    Write-Host '====================================================================' -ForegroundColor Green
} finally {
    # Clean up container and host temporary files
    & docker exec $ContainerName rm -f $containerTempSql $containerWrapperSql 2>&1 | Out-Null
    if ($localWrapperPath -and (Test-Path $localWrapperPath)) {
        Remove-Item $localWrapperPath -Force -ErrorAction SilentlyContinue
    }
}
