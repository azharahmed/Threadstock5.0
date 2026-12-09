# ==============================================================================
# ThreadStock 5.0 — Stage 1 Remediation: Migration 066 Local Apply Script
# Target Migration: 20261016120000_066_secure_list_stock_transfers_authorization.sql
#
# STRICT OPERATIONAL SAFETY RULES:
# 1. Local-only Docker execution. Inspects and rejects remote Docker daemons by transport.
# 2. Resolves effective Docker target (DOCKER_CONTEXT takes precedence over DOCKER_HOST).
# 3. Uses the same verified target for every subsequent Docker command.
# 4. Never calls 'supabase db push' or 'supabase migration up' (prevents premature 061-063 apply).
# 5. Verifies migrations 061-063 remain unapplied.
# 6. Verifies Migration 065 has already been applied.
# 7. Verifies Migration 066 is not already applied.
# 8. Verifies protected shared pilot baseline before and after execution:
#    (47 ledger, 22 POs, 1 supplier, 1 sale, 1 customer, 1 return, 19 transfers;
#     Silk Trench exact IDs: 95 avail / 15 damaged).
# 9. Uses single atomic transaction for BOTH migration SQL and migration history recording.
# 10. Strictly avoids 'ON CONFLICT DO NOTHING' on migration-history insert.
# 11. Correctly separates 14-digit timestamp version ('20261016120000') and descriptive name ('066_secure_list_stock_transfers_authorization').
# 12. Simplified failure classification: confirmed committed vs COMMIT_OUTCOME_UNKNOWN (no rollback guessing).
# 13. Compares explicit SQL CASE strings for boolean outcomes.
# ==============================================================================

[CmdletBinding()]
param(
    [switch]$Approve,
    [switch]$SourceOnly,
    [string]$ContainerName = 'supabase_db_threadstock',
    [string]$Database = 'postgres',
    [string]$User = 'postgres'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$migrationRelPath = 'supabase\migrations\20261016120000_066_secure_list_stock_transfers_authorization.sql'
$migrationFile = Join-Path $root $migrationRelPath
$containerTempSql = '/tmp/20261016120000_066_migration.sql'
$containerWrapperSql = '/tmp/apply_066_atomic_wrapper.sql'
$versionTimestamp = '20261016120000'
$migrationName = '066_secure_list_stock_transfers_authorization'
$pilotBusinessId = '11111111-1111-1111-1111-111111111111'
$silkTrenchBusinessId = '88889999-aaaa-bbbb-cccc-179198600006'
$silkTrenchVariantId  = 'dddd9999-eeee-ffff-0000-179198600006'
$silkTrenchLocationId = 'aaaa9999-bbbb-cccc-dddd-179198600006'
$localWrapperPath = $null

# Execution Phase State Machine & Target Resolution
$script:executionPhase = 'PREFLIGHT'
$script:primaryError = $null
$script:dockerTargetArgs = @()

function Write-Step {
    param([string]$Text, [ConsoleColor]$Color = [ConsoleColor]::Cyan)
    Write-Host "`n[$([DateTime]::Now.ToString('HH:mm:ss'))] $Text" -ForegroundColor $Color
}

function Test-DockerEndpointLocality {
    param([string]$Endpoint)
    if ([string]::IsNullOrWhiteSpace($Endpoint)) {
        return @{ IsValid = $false; Reason = "Empty Docker endpoint." }
    }
    $raw = $Endpoint.Trim()

    # Reject unsupported transports immediately
    if ($raw -match '^(ssh|ftp|ftps|ws|wss)://') {
        return @{ IsValid = $false; Reason = "Unsupported transport scheme: $raw" }
    }

    # Named pipes (Windows):
    # Formats to allow:
    #   npipe:////./pipe/<name>
    #   \\.\pipe\<name>
    # Formats to reject:
    #   \\remote-machine\pipe\...
    #   npipe:////remote-machine/pipe/...
    if ($raw.StartsWith('npipe:', [System.StringComparison]::OrdinalIgnoreCase) -or $raw.StartsWith('\\')) {
        $stripped = $raw -replace '^npipe:(//+)?', '' -replace '/', '\'
        $trimmedPath = $stripped.TrimStart('\')
        if ($trimmedPath -like '.\pipe\*') {
            return @{ IsValid = $true; Transport = 'npipe'; Target = $raw }
        } else {
            return @{ IsValid = $false; Reason = "Rejected remote-machine or malformed named pipe: $raw. Permitted format: local pipe \\.\pipe\..." }
        }
    }

    # Unix sockets (Linux/macOS):
    # Formats to allow:
    #   unix:///path/to/socket
    if ($raw.StartsWith('unix:', [System.StringComparison]::OrdinalIgnoreCase)) {
        $path = $raw -replace '^unix://?', ''
        if ($path.StartsWith('/')) {
            return @{ IsValid = $true; Transport = 'unix'; Target = $raw }
        } else {
            return @{ IsValid = $false; Reason = "Malformed unix socket path: $raw" }
        }
    }

    # TCP / HTTP / HTTPS:
    if ($raw -match '^(tcp|http|https)://') {
        $parseable = $raw -replace '^tcp://', 'http://'
        try {
            $uri = [System.Uri]$parseable
        } catch {
            return @{ IsValid = $false; Reason = "Malformed URI: $raw" }
        }

        # Reject URL credentials
        if (-not [string]::IsNullOrEmpty($uri.UserInfo)) {
            return @{ IsValid = $false; Reason = "URL userinfo credentials strictly forbidden: $raw" }
        }

        $hostOnly = $uri.DnsSafeHost.ToLowerInvariant()
        $permittedHosts = @('127.0.0.1', 'localhost', '::1', '[::1]')
        if ($permittedHosts -contains $hostOnly) {
            return @{ IsValid = $true; Transport = 'tcp'; Target = $raw }
        } else {
            return @{ IsValid = $false; Reason = "Rejected non-loopback host '$hostOnly': $raw" }
        }
    }

    return @{ IsValid = $false; Reason = "Unknown or unsupported Docker endpoint format: $raw" }
}

function Resolve-DockerTarget {
    param(
        [string]$ContextEnv,
        [string]$HostEnv,
        [scriptblock]$GetDefaultContext = { (& docker context show 2>&1 | Out-String).Trim() },
        [scriptblock]$GetContextHost = { param($ctx) (& docker context inspect $ctx --format '{{.Endpoints.docker.Host}}' 2>&1 | Out-String).Trim() }
    )

    # DOCKER_CONTEXT takes precedence over DOCKER_HOST in Docker CLI specification
    if ($ContextEnv -and -not [string]::IsNullOrWhiteSpace($ContextEnv)) {
        $effectiveContext = $ContextEnv.Trim()
        $contextHost = & $GetContextHost $effectiveContext
        if ([string]::IsNullOrWhiteSpace($contextHost)) {
            throw "Failed to inspect host for Docker context [$effectiveContext]"
        }
        $check = Test-DockerEndpointLocality $contextHost
        if (-not $check.IsValid) {
            throw "SECURITY HALT: Effective Docker target for context [$effectiveContext] is not local: $($check.Reason)"
        }
        return @{
            TargetArgs = @('--context', $effectiveContext)
            Endpoint   = $contextHost
            Transport  = $check.Transport
            Source     = 'DOCKER_CONTEXT'
        }
    } elseif ($HostEnv -and -not [string]::IsNullOrWhiteSpace($HostEnv)) {
        $rawTarget = $HostEnv.Trim()
        $check = Test-DockerEndpointLocality $rawTarget
        if (-not $check.IsValid) {
            throw "SECURITY HALT: Effective Docker target from DOCKER_HOST is not local: $($check.Reason)"
        }
        return @{
            TargetArgs = @('-H', $rawTarget)
            Endpoint   = $rawTarget
            Transport  = $check.Transport
            Source     = 'DOCKER_HOST'
        }
    } else {
        $effectiveContext = & $GetDefaultContext
        if ([string]::IsNullOrWhiteSpace($effectiveContext)) {
            throw "Failed to resolve active Docker context"
        }
        $contextHost = & $GetContextHost $effectiveContext
        if ([string]::IsNullOrWhiteSpace($contextHost)) {
            throw "Failed to inspect host for Docker context [$effectiveContext]"
        }
        $check = Test-DockerEndpointLocality $contextHost
        if (-not $check.IsValid) {
            throw "SECURITY HALT: Effective Docker target for default context [$effectiveContext] is not local: $($check.Reason)"
        }
        return @{
            TargetArgs = @('--context', $effectiveContext)
            Endpoint   = $contextHost
            Transport  = $check.Transport
            Source     = 'DEFAULT_CONTEXT'
        }
    }
}

function Classify-MigrationOutcome {
    param(
        [int]$ApplyExitCode,
        [string]$ApplyOut,
        [bool]$InspectionSuccess,
        [string]$InspectionError,
        [bool]$HasHistoryRow,
        [bool]$IsRoutineInvoker,
        [bool]$IsAnonRevoked
    )

    if ($InspectionSuccess -and $HasHistoryRow -and $IsRoutineInvoker -and $IsAnonRevoked) {
        return @{
            Phase = 'COMMITTED_PROCESS_FAILED'
            Error = "Process exited with code $ApplyExitCode, but database inspection confirmed migration COMMITTED (history recorded, routine is INVOKER, anon revoked). Manual verification required.`nOriginal process output:`n$ApplyOut"
        }
    } else {
        $detail = if ($InspectionError) { "`nInspection error: $InspectionError" } else { "" }
        return @{
            Phase = 'COMMIT_OUTCOME_UNKNOWN'
            Error = "Process exited with code $ApplyExitCode. Commit outcome UNKNOWN. Automatic retry is strictly prohibited; manual database inspection is required.`nOriginal process output:`n$ApplyOut$detail"
        }
    }
}

function Invoke-PsqlQuery {
    param([string]$Sql)
    $allArgs = $script:dockerTargetArgs + @('exec', '-i', $ContainerName, 'psql', '-U', $User, '-d', $Database, '-X', '-v', 'ON_ERROR_STOP=1', '-t', '-A')
    $out = $Sql | & docker @allArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "psql query failed: $out`nSQL was: $Sql"
    }
    return ($out | Out-String).Trim()
}

function Assert-PilotBaseline {
    param([string]$PhaseDescription)
    Write-Host "   Asserting pilot baseline ($PhaseDescription)..." -ForegroundColor DarkGray

    # 1. stock_transfers (19)
    $tc = Invoke-PsqlQuery "SELECT count(*)::text FROM public.stock_transfers WHERE business_id = '$pilotBusinessId';"
    if ([int]$tc -ne 19) { throw "SAFETY HALT: stock_transfers count for pilot ($tc) != expected 19 ($PhaseDescription)!" }

    # 2. inventory_ledger (47)
    $ilc = Invoke-PsqlQuery "SELECT count(*)::text FROM public.inventory_ledger WHERE business_id = '$pilotBusinessId';"
    if ([int]$ilc -ne 47) { throw "SAFETY HALT: inventory_ledger count for pilot ($ilc) != expected 47 ($PhaseDescription)!" }

    # 3. purchase_orders (22)
    $poc = Invoke-PsqlQuery "SELECT count(*)::text FROM public.purchase_orders WHERE business_id = '$pilotBusinessId';"
    if ([int]$poc -ne 22) { throw "SAFETY HALT: purchase_orders count for pilot ($poc) != expected 22 ($PhaseDescription)!" }

    # 4. suppliers (1)
    $sc = Invoke-PsqlQuery "SELECT count(*)::text FROM public.suppliers WHERE business_id = '$pilotBusinessId';"
    if ([int]$sc -ne 1) { throw "SAFETY HALT: suppliers count for pilot ($sc) != expected 1 ($PhaseDescription)!" }

    # 5. sales (1)
    $slc = Invoke-PsqlQuery "SELECT count(*)::text FROM public.sales WHERE business_id = '$pilotBusinessId';"
    if ([int]$slc -ne 1) { throw "SAFETY HALT: sales count for pilot ($slc) != expected 1 ($PhaseDescription)!" }

    # 6. customers (1)
    $cc = Invoke-PsqlQuery "SELECT count(*)::text FROM public.customers WHERE business_id = '$pilotBusinessId';"
    if ([int]$cc -ne 1) { throw "SAFETY HALT: customers count for pilot ($cc) != expected 1 ($PhaseDescription)!" }

    # 7. sale_returns (1)
    $src = Invoke-PsqlQuery "SELECT count(*)::text FROM public.sale_returns WHERE business_id = '$pilotBusinessId';"
    if ([int]$src -ne 1) { throw "SAFETY HALT: sale_returns count for pilot ($src) != expected 1 ($PhaseDescription)!" }

    # 8. Silk Trench Coat: exact business_id, variant_id, location_id -> 95:15
    $stBalance = Invoke-PsqlQuery @"
SELECT available_qty || ':' || damaged_qty
FROM public.inventory_balances
WHERE business_id = '$silkTrenchBusinessId'
  AND variant_id = '$silkTrenchVariantId'
  AND location_id = '$silkTrenchLocationId';
"@
    if ($stBalance -ne '95:15') {
        throw "SAFETY HALT: Silk Trench Coat balance ($stBalance) != expected 95:15 ($PhaseDescription)!"
    }
    Write-Host "   [PASS] Pilot baseline intact: 47 ledger, 22 POs, 1 supplier, 1 sale, 1 customer, 1 return, 19 transfers, Silk Trench (95/15)." -ForegroundColor Green
}

# Guard entry point when dot-sourced or running offline tests
if ($SourceOnly) {
    return
}

Write-Host '====================================================================' -ForegroundColor Yellow
Write-Host ' THREADSTOCK 5.0 — MIGRATION 066 LOCAL APPLICATION CONTROLLER       ' -ForegroundColor Yellow
Write-Host '====================================================================' -ForegroundColor Yellow
Write-Host " Root Directory:     $root" -ForegroundColor DarkGray
Write-Host " Target Container:   $ContainerName" -ForegroundColor DarkGray
Write-Host " Target Database:    $Database (User: $User)" -ForegroundColor DarkGray
Write-Host " Source Migration:   $migrationRelPath" -ForegroundColor DarkGray
Write-Host " Pilot Business ID:  $pilotBusinessId" -ForegroundColor DarkGray

try {
    # -----------------------------------------------------------------------------
    # CHECK 0: Resolve effective Docker target by precedence and reject remote daemons
    # -----------------------------------------------------------------------------
    Write-Step '0. Resolving effective Docker target and asserting local transport...'
    $targetRes = Resolve-DockerTarget -ContextEnv $env:DOCKER_CONTEXT -HostEnv $env:DOCKER_HOST
    $script:dockerTargetArgs = $targetRes.TargetArgs
    Write-Host "   Target resolved via $($targetRes.Source) [$($script:dockerTargetArgs -join ' ')]: $($targetRes.Endpoint) (Transport: $($targetRes.Transport))" -ForegroundColor Green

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
    # CHECK 2: Assert Docker container existence, identity, and database connectivity
    # -----------------------------------------------------------------------------
    Write-Step "2. Asserting Docker container [$ContainerName] identity and database connectivity..."
    $imageName = (& docker @($script:dockerTargetArgs + @('inspect', $ContainerName, '--format', '{{.Config.Image}}')) 2>&1 | Out-String).Trim().ToLower()
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($imageName)) {
        throw "Docker container [$ContainerName] is not running or inspection failed: $imageName"
    }

    $labelsJson = (& docker @($script:dockerTargetArgs + @('inspect', $ContainerName, '--format', '{{json .Config.Labels}}')) 2>&1 | Out-String).Trim()
    $labelsObj = $labelsJson | ConvertFrom-Json
    $projectLabel = $labelsObj.'com.supabase.cli.project'
    if ($projectLabel) { $projectLabel = $projectLabel.ToString().Trim().ToLower() }

    if ($imageName -notlike '*supabase/postgres*') {
        throw "SECURITY HALT: Target container image ($imageName) is not a Supabase Postgres image."
    }
    if ($projectLabel -ne 'threadstock') {
        throw "SECURITY HALT: Container project label ($projectLabel) does not match expected 'threadstock'."
    }
    Write-Host "   Container identity verified: Supabase Postgres ($imageName) for project [$projectLabel]." -ForegroundColor Green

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
    # CHECK 4: Assert Migration 065 prerequisite is applied
    # -----------------------------------------------------------------------------
    Write-Step '4. Verifying Migration 065 prerequisite is already applied...'
    $existing065 = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM supabase_migrations.schema_migrations
WHERE version LIKE '20261016000000%';
"@
    if ([int]$existing065 -lt 1) {
        throw "SAFETY HALT: Migration 065 is NOT applied! Migration 066 requires Migration 065."
    }
    Write-Host '   Verified: Migration 065 is present in schema_migrations.' -ForegroundColor Green

    # -----------------------------------------------------------------------------
    # CHECK 5: Assert Migration 066 is not already applied
    # -----------------------------------------------------------------------------
    Write-Step '5. Verifying Migration 066 is not already applied...'
    $existing066 = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM supabase_migrations.schema_migrations
WHERE version LIKE '$versionTimestamp%';
"@
    if ([int]$existing066 -ne 0) {
        throw "Migration 066 is already recorded in schema_migrations (count: $existing066)."
    }
    Write-Host '   Verified: Migration 066 has not yet been applied.' -ForegroundColor Green

    # -----------------------------------------------------------------------------
    # CHECK 6: Assert protected shared pilot baseline (pre-application)
    # -----------------------------------------------------------------------------
    Write-Step "6. Verifying protected shared pilot baseline before migration..."
    Assert-PilotBaseline -PhaseDescription 'Pre-Application'

    # -----------------------------------------------------------------------------
    # CHECK 7: Inspect schema_migrations schema contract
    # -----------------------------------------------------------------------------
    Write-Step '7. Inspecting schema_migrations schema contract for atomic history recording...'
    $columns = Invoke-PsqlQuery @"
SELECT column_name
FROM information_schema.columns
WHERE table_schema = 'supabase_migrations' AND table_name = 'schema_migrations';
"@
    $colList = $columns -split "`n" | ForEach-Object { $_.Trim() }

    $insertSql = if ($colList -contains 'name' -and $colList -contains 'statements') {
        "INSERT INTO supabase_migrations.schema_migrations (version, name, statements) VALUES ('$versionTimestamp', '$migrationName', ARRAY[]::text[]);"
    } elseif ($colList -contains 'name') {
        "INSERT INTO supabase_migrations.schema_migrations (version, name) VALUES ('$versionTimestamp', '$migrationName');"
    } else {
        "INSERT INTO supabase_migrations.schema_migrations (version) VALUES ('$versionTimestamp');"
    }
    Write-Host "   Target Version:  $versionTimestamp" -ForegroundColor DarkGray
    Write-Host "   Target Name:     $migrationName" -ForegroundColor DarkGray
    Write-Host "   History SQL:     $insertSql" -ForegroundColor DarkGray

    # -----------------------------------------------------------------------------
    # APPROVAL GATE
    # -----------------------------------------------------------------------------
    if (-not $Approve) {
        Write-Host "`n--------------------------------------------------------------------" -ForegroundColor Yellow
        Write-Host ' PRE-FLIGHT CHECKS PASSED — WAITING FOR OPERATOR APPROVAL' -ForegroundColor Yellow
        Write-Host ' Execution Phase: PREFLIGHT_PASSED (No migration attempted)' -ForegroundColor Yellow
        Write-Host ' Run with -Approve to execute the atomic local-only migration.' -ForegroundColor Yellow
        Write-Host '--------------------------------------------------------------------' -ForegroundColor Yellow
        exit 0
    }

    # -----------------------------------------------------------------------------
    # EXECUTION (Single Atomic PostgreSQL Transaction)
    # -----------------------------------------------------------------------------
    $script:executionPhase = 'EXECUTING'
    Write-Step "8. Staging migration SQL and atomic transaction wrapper inside container..."
    & docker @($script:dockerTargetArgs + @('cp', $migrationFile, "${ContainerName}:${containerTempSql}"))
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to copy migration file to container"
    }

    $wrapperContent = @"
\set ON_ERROR_STOP on
\i $containerTempSql

-- Atomically record migration history in the SAME single transaction
$insertSql
"@
    $localWrapperPath = Join-Path $env:TEMP "apply_066_atomic_wrapper_$([Guid]::NewGuid().ToString('N')).sql"
    [System.IO.File]::WriteAllText($localWrapperPath, $wrapperContent, [System.Text.Encoding]::UTF8)

    & docker @($script:dockerTargetArgs + @('cp', $localWrapperPath, "${ContainerName}:${containerWrapperSql}"))
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to copy atomic wrapper to container"
    }
    Write-Host '   Staged migration SQL and atomic wrapper inside container.' -ForegroundColor Green

    Write-Step '9. Executing atomic migration + history recording (--single-transaction -f)...'
    $applyOut = & docker @($script:dockerTargetArgs + @('exec', '-i', $ContainerName, 'psql', '-U', $User, '-d', $Database, '-X', '-v', 'ON_ERROR_STOP=1', '--single-transaction', '-f', $containerWrapperSql)) 2>&1
    $applyExitCode = $LASTEXITCODE

    if ($applyExitCode -ne 0) {
        # A. Execute inspection queries in a safe try/catch capturing success/failure
        $inspectionSuccess = $false
        $inspectionError = $null
        $hasHistoryRow = $false
        $isRoutineInvoker = $false
        $isAnonRevoked = $false

        try {
            $histOut = (& docker @($script:dockerTargetArgs + @('exec', '-i', $ContainerName, 'psql', '-U', $User, '-d', $Database, '-X', '-t', '-A', '-c', "SELECT CASE WHEN count(*) > 0 THEN 'YES' ELSE 'NO' END FROM supabase_migrations.schema_migrations WHERE version LIKE '${versionTimestamp}%';")) 2>&1 | Out-String).Trim()
            if ($LASTEXITCODE -eq 0) {
                $hasHistoryRow = ($histOut -eq 'YES')
            } else {
                throw "History check query failed ($LASTEXITCODE): $histOut"
            }

            $procOut = (& docker @($script:dockerTargetArgs + @('exec', '-i', $ContainerName, 'psql', '-U', $User, '-d', $Database, '-X', '-t', '-A', '-c', "SELECT CASE WHEN prosecdef = false THEN 'INVOKER' ELSE 'DEFINER' END FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'public' AND p.proname = 'list_stock_transfers' AND pg_get_function_identity_arguments(p.oid) = 'p_business_id uuid';")) 2>&1 | Out-String).Trim()
            if ($LASTEXITCODE -eq 0) {
                $isRoutineInvoker = ($procOut -eq 'INVOKER')
            } else {
                throw "Routine inspection query failed ($LASTEXITCODE): $procOut"
            }

            $aclOut = (& docker @($script:dockerTargetArgs + @('exec', '-i', $ContainerName, 'psql', '-U', $User, '-d', $Database, '-X', '-t', '-A', '-c', "SELECT CASE WHEN has_function_privilege('anon', 'public.list_stock_transfers(uuid)', 'EXECUTE') THEN 'GRANTED' ELSE 'REVOKED' END;")) 2>&1 | Out-String).Trim()
            if ($LASTEXITCODE -eq 0) {
                $isAnonRevoked = ($aclOut -eq 'REVOKED')
            } else {
                throw "ACL inspection query failed ($LASTEXITCODE): $aclOut"
            }

            $inspectionSuccess = $true
        } catch {
            $inspectionSuccess = $false
            $inspectionError = $_.ToString()
        }

        # B & C. Classify observed state outside inspection catch and record primary error
        $outcome = Classify-MigrationOutcome `
            -ApplyExitCode $applyExitCode `
            -ApplyOut $applyOut `
            -InspectionSuccess $inspectionSuccess `
            -InspectionError $inspectionError `
            -HasHistoryRow $hasHistoryRow `
            -IsRoutineInvoker $isRoutineInvoker `
            -IsAnonRevoked $isAnonRevoked

        $script:executionPhase = $outcome.Phase
        $script:primaryError = $outcome.Error
        throw $script:primaryError
    }

    $script:executionPhase = 'COMMITTED'
    Write-Host '   Atomic transaction committed successfully: function updated AND history recorded together.' -ForegroundColor Green

    # -------------------------------------------------------------------------
    # RELOAD POSTGREST CACHE (Only after confirmed commit)
    # -------------------------------------------------------------------------
    Write-Step '10. Reloading PostgREST schema cache after successful commit...'
    Invoke-PsqlQuery "NOTIFY pgrst, 'reload schema';" | Out-Null
    Start-Sleep -Seconds 1
    Write-Host '   PostgREST schema reload signal dispatched.' -ForegroundColor Green

    # -------------------------------------------------------------------------
    # POST-APPLICATION VERIFICATION
    # -------------------------------------------------------------------------
    Write-Step '11. Running post-application function and baseline checks...'

    # Check function is SECURITY INVOKER using explicit SQL CASE
    $funcSecdef = Invoke-PsqlQuery @"
SELECT CASE WHEN prosecdef = false THEN 'INVOKER' ELSE 'DEFINER' END
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public' AND p.proname = 'list_stock_transfers';
"@
    if ($funcSecdef -ne 'INVOKER') {
        throw "Post-check failed: function list_stock_transfers is $funcSecdef (expected INVOKER)."
    }
    Write-Host '   [PASS] Function public.list_stock_transfers is SECURITY INVOKER.' -ForegroundColor Green

    # Check ACL using explicit SQL CASE: anon REVOKED, authenticated GRANTED
    $anonExec = Invoke-PsqlQuery @"
SELECT CASE WHEN has_function_privilege('anon', 'public.list_stock_transfers(uuid)', 'EXECUTE') THEN 'GRANTED' ELSE 'REVOKED' END;
"@
    $authExec = Invoke-PsqlQuery @"
SELECT CASE WHEN has_function_privilege('authenticated', 'public.list_stock_transfers(uuid)', 'EXECUTE') THEN 'GRANTED' ELSE 'REVOKED' END;
"@
    if ($anonExec -ne 'REVOKED') { throw "Post-check failed: role anon EXECUTE is $anonExec (expected REVOKED)!" }
    if ($authExec -ne 'GRANTED') { throw "Post-check failed: role authenticated EXECUTE is $authExec (expected GRANTED)!" }
    Write-Host '   [PASS] Function ACL verified: anon REVOKED, authenticated GRANTED.' -ForegroundColor Green

    # Check pilot baseline preserved post-application
    Assert-PilotBaseline -PhaseDescription 'Post-Application'

    # Check migration history recorded
    $historyCheck = Invoke-PsqlQuery @"
SELECT count(*)::text
FROM supabase_migrations.schema_migrations
WHERE version LIKE '$versionTimestamp%';
"@
    if ([int]$historyCheck -ne 1) {
        throw "Post-check failed: Migration 066 not found in schema_migrations (count: $historyCheck)!"
    }
    Write-Host "   [PASS] Migration 066 confirmed recorded in supabase_migrations.schema_migrations." -ForegroundColor Green

    $script:executionPhase = 'COMPLETED'
    Write-Host "`n====================================================================" -ForegroundColor Green
    Write-Host ' MIGRATION 066 APPLIED AND VERIFIED SUCCESSFULLY LOCALLY' -ForegroundColor Green
    Write-Host '====================================================================' -ForegroundColor Green
}
catch {
    if (-not $script:primaryError) {
        if ($script:executionPhase -eq 'PREFLIGHT') {
            $script:executionPhase = 'PREFLIGHT_FAILED'
            $script:primaryError = "Preflight check failed (no migration attempted): $_"
        } elseif ($script:executionPhase -eq 'COMMITTED') {
            $script:executionPhase = 'COMMITTED_VERIFICATION_FAILED'
            $script:primaryError = "Migration committed in database, but post-commit check/cache reload failed: $_"
        } else {
            $script:primaryError = $_.ToString()
        }
    }
}
finally {
    # Clean up container and host temporary files without obscuring primary error
    try {
        & docker @($script:dockerTargetArgs + @('exec', $ContainerName, 'rm', '-f', $containerTempSql, $containerWrapperSql)) 2>&1 | Out-Null
    } catch {
        Write-Warning "Failed to remove temporary files in container: $_"
    }
    if ($localWrapperPath -and (Test-Path $localWrapperPath)) {
        try {
            Remove-Item $localWrapperPath -Force -ErrorAction SilentlyContinue
        } catch {
            Write-Warning "Failed to remove local temporary wrapper: $_"
        }
    }

    if ($script:primaryError) {
        Write-Host "`n====================================================================" -ForegroundColor Red
        Write-Host " EXECUTION TERMINATED WITH ERROR [Phase: $($script:executionPhase)]" -ForegroundColor Red
        Write-Host " Primary Error: $($script:primaryError)" -ForegroundColor Red
        Write-Host '====================================================================' -ForegroundColor Red
        exit 1
    }
}
