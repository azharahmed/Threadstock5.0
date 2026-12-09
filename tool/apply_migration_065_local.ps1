# ==============================================================================
# ThreadStock 5.0 — Stage 5 Closeout: Migration 065 Local Apply Script
# Target Migration: 20261016000000_065_damaged_stock_idempotency_and_concurrency_repair.sql
#
# STRICT OPERATIONAL SAFETY RULES:
# 1. Local-only Docker execution. Does NOT target staging, production, or remote Supabase.
# 2. Never calls 'supabase db push' or 'supabase migration up' (prevents premature 061-063 apply).
# 3. Verifies migrations 061-063 remain unapplied.
# 4. Verifies Migration 064 has already been applied.
# 5. Verifies Migration 065 is not already applied.
# 6. Verifies protected shared pilot ledger (11111111-1111-1111-1111-111111111111) has exactly 47 rows.
# 7. Verifies prerequisites: public.inventory_ledger.idempotency_key and idx_inventory_ledger_biz_idempotency exist.
# 8. Uses single atomic transaction for BOTH migration SQL and migration history recording.
# 9. Strictly avoids 'ON CONFLICT DO NOTHING' on migration-history insert.
# 10. Reloads PostgREST schema cache only after successful commit.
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

$migrationRelPath = 'supabase\migrations\20261016000000_065_damaged_stock_idempotency_and_concurrency_repair.sql'
$migrationFile = Join-Path $root $migrationRelPath
$containerTempSql = '/tmp/20261016000000_065_migration.sql'
$containerWrapperSql = '/tmp/apply_065_atomic_wrapper.sql'
$versionTimestamp = '20261016000000'
$migrationName = '065_damaged_stock_idempotency_and_concurrency_repair'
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
Write-Host ' THREADSTOCK 5.0 — MIGRATION 065 LOCAL APPLICATION CONTROLLER       ' -ForegroundColor Yellow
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
    throw "SAFETY HALT: Found $pending061_063 rows for migrations 061-063 in schema_migrations! These must remain unapplied."
}
Write-Host '   Verified: Migrations 061-063 are NOT applied.' -ForegroundColor Green

# -----------------------------------------------------------------------------
# CHECK 4: Assert Migration 064 is applied
# -----------------------------------------------------------------------------
Write-Step '4. Verifying Migration 064 prerequisite is already applied...'
$existing064 = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM supabase_migrations.schema_migrations
WHERE version LIKE '20261015000003%';
"@
if ([int]$existing064 -lt 1) {
    throw "SAFETY HALT: Migration 064 is NOT applied! Migration 065 depends on Migration 064."
}
Write-Host '   Verified: Migration 064 is present in schema_migrations.' -ForegroundColor Green

# -----------------------------------------------------------------------------
# CHECK 5: Assert Migration 065 is not already applied
# -----------------------------------------------------------------------------
Write-Step '5. Verifying Migration 065 is not already applied...'
$existing065 = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM supabase_migrations.schema_migrations
WHERE version LIKE '$versionTimestamp%';
"@
if ([int]$existing065 -ne 0) {
    throw "Migration 065 is already recorded in schema_migrations (count: $existing065)."
}
Write-Host '   Verified: Migration 065 has not yet been applied.' -ForegroundColor Green

# -----------------------------------------------------------------------------
# CHECK 6: Assert protected shared pilot ledger contains exactly 47 rows
# -----------------------------------------------------------------------------
Write-Step "6. Verifying protected shared pilot ledger baseline (business: $pilotBusinessId)..."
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
# CHECK 7: Verify schema prerequisites (idempotency column and index)
# -----------------------------------------------------------------------------
Write-Step '7. Verifying schema prerequisites (idempotency_key column and index)...'
$colCheck = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'inventory_ledger'
  AND column_name = 'idempotency_key';
"@
if ([int]$colCheck -ne 1) {
    throw "Prerequisite missing: column public.inventory_ledger.idempotency_key does not exist!"
}

$idxCheck = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename = 'inventory_ledger'
  AND indexname = 'idx_inventory_ledger_biz_idempotency';
"@
if ([int]$idxCheck -ne 1) {
    throw "Prerequisite missing: unique index idx_inventory_ledger_biz_idempotency does not exist!"
}
Write-Host '   Verified: idempotency_key column and unique partial index exist.' -ForegroundColor Green

# -----------------------------------------------------------------------------
# CHECK 8: Inspect schema_migrations schema contract for atomic history recording
# -----------------------------------------------------------------------------
Write-Step '8. Inspecting schema_migrations schema contract for atomic history recording...'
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
    Write-Step "9. Staging migration SQL and atomic transaction wrapper inside container..."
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
    $localWrapperPath = Join-Path $env:TEMP "apply_065_atomic_wrapper_$([Guid]::NewGuid().ToString('N')).sql"
    [System.IO.File]::WriteAllText($localWrapperPath, $wrapperContent, [System.Text.Encoding]::UTF8)

    & docker cp $localWrapperPath "${ContainerName}:${containerWrapperSql}"
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to copy atomic wrapper to container"
    }
    Write-Host '   Staged migration SQL and atomic wrapper inside container.' -ForegroundColor Green

    Write-Step '10. Executing atomic migration + history recording (--single-transaction -f)...'
    $applyOut = docker exec -i $ContainerName psql -U $User -d $Database -X -v ON_ERROR_STOP=1 --single-transaction -f $containerWrapperSql 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Atomic Migration + History transaction failed and was ROLLED BACK completely!`n$applyOut"
    }
    Write-Host '   Atomic transaction committed successfully: function updated AND history recorded together.' -ForegroundColor Green

    # -------------------------------------------------------------------------
    # RELOAD POSTGREST CACHE (Only after successful commit)
    # -------------------------------------------------------------------------
    Write-Step '11. Reloading PostgREST schema cache after successful commit...'
    Invoke-PsqlQuery "NOTIFY pgrst, 'reload schema';" | Out-Null
    Start-Sleep -Seconds 1
    Write-Host '   PostgREST schema reload signal dispatched.' -ForegroundColor Green

    # -------------------------------------------------------------------------
    # POST-APPLICATION VERIFICATION
    # -------------------------------------------------------------------------
    Write-Step '12. Running post-application function and fixture checks...'

    # Check function exists
    $funcExists = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'record_damaged_stock';
"@
    if ([int]$funcExists -lt 1) { throw 'Post-check failed: function public.record_damaged_stock not found.' }
    Write-Host '   [PASS] Function public.record_damaged_stock(jsonb) is registered.' -ForegroundColor Green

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
        throw "Post-check failed: Migration 065 not found in schema_migrations!"
    }
    Write-Host "   [PASS] Migration 065 confirmed recorded in supabase_migrations.schema_migrations." -ForegroundColor Green

    Write-Host "`n====================================================================" -ForegroundColor Green
    Write-Host ' MIGRATION 065 APPLIED AND VERIFIED SUCCESSFULLY LOCALLY' -ForegroundColor Green
    Write-Host '====================================================================' -ForegroundColor Green
} finally {
    # Clean up container and host temporary files
    & docker exec $ContainerName rm -f $containerTempSql $containerWrapperSql 2>&1 | Out-Null
    if ($localWrapperPath -and (Test-Path $localWrapperPath)) {
        Remove-Item $localWrapperPath -Force -ErrorAction SilentlyContinue
    }
}
