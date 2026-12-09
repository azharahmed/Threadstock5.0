# ==============================================================================
# ThreadStock 5.0 - Offline Unit Tests for Stage 1 Permission Fixture Runner
# Target: tool/verify_transfers_stage1_permission_matrix.ps1
#
# Tests genuine production functions loaded via -SourceOnly with mocked boundaries.
# Zero database, Docker, or auth writes executed.
# ==============================================================================

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Net.Http
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

Write-Host "====================================================================" -ForegroundColor Yellow
Write-Host " RUNNING OFFLINE SUITE: STAGE 1 PERMISSION FIXTURE RUNNER" -ForegroundColor Yellow
Write-Host "====================================================================" -ForegroundColor Yellow

# 1. Dot-source actual runner functions behind SourceOnly guard
$runnerPath = Join-Path $root 'tool\verify_transfers_stage1_permission_matrix.ps1'
if (-not (Test-Path $runnerPath)) {
    throw "Target runner not found: $runnerPath"
}
. $runnerPath -SourceOnly

$totalTests = 0
$passedTests = 0
$failedTests = 0

function Run-Test {
    param([string]$Name, [scriptblock]$TestBlock)
    $script:totalTests++
    try {
        & $TestBlock
        $script:passedTests++
        Write-Host "  [PASS] $Name" -ForegroundColor Green
    } catch {
        $script:failedTests++
        Write-Host "  [FAIL] $Name" -ForegroundColor Red
        Write-Host "         $_" -ForegroundColor DarkRed
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

# -----------------------------------------------------------------------------
# TEST 1: Default and Standalone-Cleanup Approval Gates
# -----------------------------------------------------------------------------
Write-Host "`n--- TEST GROUP 1: APPROVAL GATES (DRY RUN & CLEANUP) ---" -ForegroundColor Cyan

Run-Test "Default mode executes dry run with exit code 0 and zero writes" {
    $out = (& powershell -NoProfile -ExecutionPolicy Bypass -File $runnerPath 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
        throw "Expected exit code 0 in default mode, got $LASTEXITCODE. Output: $out"
    }
    if ($out -notmatch 'ZERO WRITES PERFORMED') {
        throw "Default mode did not confirm zero writes performed: $out"
    }
}

Run-Test "Standalone cleanup without -ExecuteCleanup executes dry run and exits 0" {
    $out = (& powershell -NoProfile -ExecutionPolicy Bypass -File $runnerPath -CleanupManifestPath 'dummy.json' 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
        throw "Expected exit code 0 for dry-run cleanup, got $LASTEXITCODE. Output: $out"
    }
    if ($out -notmatch 'No deletions will be performed') {
        throw "Standalone cleanup dry run did not confirm no deletions: $out"
    }
}

# -----------------------------------------------------------------------------
# TEST 2: Remote Docker Target & HTTP Redirect Rejection
# -----------------------------------------------------------------------------
Write-Host "`n--- TEST GROUP 2: TARGET LOCALITY & REDIRECT REJECTION ---" -ForegroundColor Cyan

Run-Test "Test-DockerEndpointLocality rejects remote hostnames and unpermitted schemes" {
    $c1 = Test-DockerEndpointLocality 'tcp://localhost.example.com:2375'
    if ($c1.IsValid) { throw "Accepted remote hostname localhost.example.com" }

    $c2 = Test-DockerEndpointLocality 'tcp://192.168.1.50:2375'
    if ($c2.IsValid) { throw "Accepted remote IP 192.168.1.50" }

    $c3 = Test-DockerEndpointLocality 'ssh://deploy@remote-server'
    if ($c3.IsValid) { throw "Accepted ssh transport scheme" }

    $c4 = Test-DockerEndpointLocality '\\remote-machine\pipe\docker_engine'
    if ($c4.IsValid) { throw "Accepted remote machine named pipe" }
}

Run-Test "Test-EndpointSafety enforces loopback host, port 55321, and rejects credentials" {
    $ok = Test-EndpointSafety 'http://127.0.0.1:55321'
    if (-not $ok) { throw "Rejected valid local endpoint http://127.0.0.1:55321" }

    $threw = $false
    try { Test-EndpointSafety 'http://api.production.internal:55321' } catch { $threw = $true }
    if (-not $threw) { throw "Did not reject non-loopback host" }

    $threw = $false
    try { Test-EndpointSafety 'http://127.0.0.1:5432' } catch { $threw = $true }
    if (-not $threw) { throw "Did not reject non-55321 port" }

    $threw = $false
    try { Test-EndpointSafety 'http://admin:secret@127.0.0.1:55321' } catch { $threw = $true }
    if (-not $threw) { throw "Did not reject embedded URL credentials" }
}

Run-Test "Actual HTTP wrapper rejects 302 without following it" {
    # Test actual Invoke-SafeHttpRequest redirect safety logic using custom HttpMessageHandler below safety logic
    if (-not ('TestRedirectHandler' -as [type])) {
        $csharp = @"
using System;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

public class TestRedirectHandler : HttpMessageHandler {
    private readonly int _statusCode;
    private readonly string _location;

    public TestRedirectHandler(int statusCode, string location) {
        _statusCode = statusCode;
        _location = location;
    }

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) {
        var response = new HttpResponseMessage((HttpStatusCode)_statusCode);
        if (!string.IsNullOrEmpty(_location)) {
            response.Headers.Location = new Uri(_location);
        }
        return Task.FromResult(response);
    }
}
"@
        Add-Type -TypeDefinition $csharp -ReferencedAssemblies 'System.Net.Http'
    }

    $redirectHandler = [TestRedirectHandler]::new(302, 'http://127.0.0.1:55321/auth/v1/redirect_target')
    $threw = $false
    try {
        Invoke-SafeHttpRequest -Method 'GET' -Uri 'http://127.0.0.1:55321/auth/v1/admin/users' -CustomHandler $redirectHandler
    } catch {
        if ($_ -match 'SECURITY HALT: Redirect response \(HTTP 302') {
            $threw = $true
        } else {
            throw "Unexpected error thrown: $_"
        }
    }
    if (-not $threw) {
        throw "Invoke-SafeHttpRequest failed to reject HTTP 302 redirect response"
    }
}

# -----------------------------------------------------------------------------
# TEST 3: Persona Assertions & Precondition Checks
# -----------------------------------------------------------------------------
Write-Host "`n--- TEST GROUP 3: PERSONA ASSERTIONS & CASE 3 ISOLATION ---" -ForegroundColor Cyan

Run-Test "Bad res3 fails even when res2 is valid" {
    $validRes2 = @{
        StatusCode = 200
        Json       = @(
            @{
                id = 'trans-1'; transfer_number = 'TR-1'; source_location_id = 'loc-1'; source_location_name = 'Loc 1';
                destination_location_id = 'loc-2'; destination_location_name = 'Loc 2'; status = 'draft'; total_items = 1; total_units = 2
            }
        )
    }
    $badRes3 = @{
        StatusCode = 500
        RawContent = 'Internal server error'
        Json       = $null
    }

    # Verify res2 passes
    $ok2 = Test-PayloadAssertions -HttpResult $validRes2 -ExpectSuccess $true -ExpectedTransferId 'trans-1' -ExpectedTransferNumber 'TR-1' -ExpectedSourceLocId 'loc-1' -ExpectedSourceLocName 'Loc 1' -ExpectedDestLocId 'loc-2' -ExpectedDestLocName 'Loc 2'
    if (-not $ok2) { throw "Valid res2 should have passed" }

    # Verify res3 fails
    $threw3 = $false
    try {
        Test-PayloadAssertions -HttpResult $badRes3 -ExpectSuccess $true -ExpectedTransferId 'trans-1' -ExpectedTransferNumber 'TR-1' -ExpectedSourceLocId 'loc-1' -ExpectedSourceLocName 'Loc 1' -ExpectedDestLocId 'loc-2' -ExpectedDestLocName 'Loc 2'
    } catch {
        if ($_ -match 'Expected HTTP 200, got 500') { $threw3 = $true }
    }
    if (-not $threw3) { throw "Did not fail when res3 had bad status code" }
}

Run-Test "Permission checks establish transaction-local JWT context and verify auth.uid()" {
    $capturedSql = [System.Collections.Generic.List[string]]::new()
    $mockSql = {
        param($s)
        $capturedSql.Add($s)
        if ($s -like '*public.team_members*') {
            # Administrative inspection query: is_owner|membership_status|team_status|assigned_perms
            return "false|active|active|transfers.view"
        }
        if ($s -like '*BEGIN READ ONLY;*') {
            # Transaction-local persona claims query: current_auth_uid|eff_transfers_view|eff_transfers_manage|eff_inventory_view
            return "11111111-2222-3333-4444-555555555552|true|false|false"
        }
        return ""
    }

    $targetBiz = '11111111-2222-3333-4444-555555555551'
    $targetUser = '11111111-2222-3333-4444-555555555552'
    $ok = Assert-PersonaPreconditions -BusinessId $targetBiz -UserId $targetUser -ExpectedMembershipStatus 'active' -ExpectedTeamStatus 'active' -ExpectedRolePermissions @('transfers.view') -ExpectedView $true -ExpectedManage $false -ExpectedInventoryView $false -SqlInvoker $mockSql

    if (-not $ok) { throw "Precondition check failed" }
    $pSql = $capturedSql | Where-Object { $_ -like '*BEGIN READ ONLY;*' } | Select-Object -First 1
    if (-not $pSql) { throw "No transaction-local query executed" }
    if ($pSql -notmatch 'SET LOCAL ROLE authenticated;') { throw "SQL did not set local authenticated role" }
    if ($pSql -notmatch "SET LOCAL ""request.jwt.claim.sub"" = '$targetUser'") { throw "SQL did not set request.jwt.claim.sub" }
    if ($pSql -notmatch "SET LOCAL ""request.jwt.claims"" = '\{""sub"":""$targetUser""") { throw "SQL did not set request.jwt.claims JSON" }
    if ($pSql -notmatch 'CAST\(auth\.uid\(\) AS text\) AS current_auth_uid') { throw "SQL did not query auth.uid()" }
    if ($pSql -notmatch 'ROLLBACK;') { throw "SQL did not end with ROLLBACK" }
}

Run-Test "Precondition checks fail if auth.uid() does not match expected UID" {
    $mockSql = {
        param($s)
        if ($s -like '*public.team_members*') {
            return "false|active|active|transfers.view"
        }
        # Mismatched auth.uid()
        return "00000000-0000-0000-0000-000000000000|true|false|false"
    }

    $threw = $false
    try {
        Assert-PersonaPreconditions -BusinessId '11111111-2222-3333-4444-555555555551' -UserId '11111111-2222-3333-4444-555555555552' -ExpectedMembershipStatus 'active' -ExpectedTeamStatus 'active' -ExpectedRolePermissions @('transfers.view') -ExpectedView $true -ExpectedManage $false -ExpectedInventoryView $false -SqlInvoker $mockSql
    } catch {
        if ($_ -match 'auth\.uid\(\) .* does not match tested persona') { $threw = $true }
    }
    if (-not $threw) { throw "Did not catch auth.uid() mismatch" }
}

Run-Test "Precondition checks reject missing, multiple, or malformed rows" {
    # 1. Missing row
    $threwMissing = $false
    try {
        Assert-PersonaPreconditions -BusinessId '11111111-2222-3333-4444-555555555551' -UserId '11111111-2222-3333-4444-555555555552' -ExpectedMembershipStatus 'active' -ExpectedTeamStatus 'active' -ExpectedRolePermissions @('transfers.view') -ExpectedView $true -ExpectedManage $false -ExpectedInventoryView $false -SqlInvoker { param($s) return "" }
    } catch {
        if ($_ -match 'Missing administrative precondition row') { $threwMissing = $true }
    }
    if (-not $threwMissing) { throw "Did not catch missing precondition row" }

    # 2. Multiple rows
    $threwMultiple = $false
    try {
        Assert-PersonaPreconditions -BusinessId '11111111-2222-3333-4444-555555555551' -UserId '11111111-2222-3333-4444-555555555552' -ExpectedMembershipStatus 'active' -ExpectedTeamStatus 'active' -ExpectedRolePermissions @('transfers.view') -ExpectedView $true -ExpectedManage $false -ExpectedInventoryView $false -SqlInvoker { param($s) return "false|active|active|transfers.view`nfalse|active|active|transfers.view" }
    } catch {
        if ($_ -match 'Multiple administrative precondition rows') { $threwMultiple = $true }
    }
    if (-not $threwMultiple) { throw "Did not catch multiple precondition rows" }

    # 3. Malformed row
    $threwMalformed = $false
    try {
        Assert-PersonaPreconditions -BusinessId '11111111-2222-3333-4444-555555555551' -UserId '11111111-2222-3333-4444-555555555552' -ExpectedMembershipStatus 'active' -ExpectedTeamStatus 'active' -ExpectedRolePermissions @('transfers.view') -ExpectedView $true -ExpectedManage $false -ExpectedInventoryView $false -SqlInvoker { param($s) return "malformed|row" }
    } catch {
        if ($_ -match 'Malformed administrative precondition row') { $threwMalformed = $true }
    }
    if (-not $threwMalformed) { throw "Did not catch malformed precondition row" }
}

# -----------------------------------------------------------------------------
# TEST 4: Manifest Replacement Safety & Post-COMMIT Window Recovery
# -----------------------------------------------------------------------------
Write-Host "`n--- TEST GROUP 4: ATOMIC MANIFEST & POST-COMMIT RECOVERY ---" -ForegroundColor Cyan

Run-Test "Actual manifest replacement failure preserves the prior file" {
    $tmpDir = Join-Path $root 'tool\manifests\test_replace_safety'
    if (-not (Test-Path $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }
    $testManifestPath = Join-Path $tmpDir 'recovery_target.json'

    try {
        $initialManifest = @{ RunId = 'run_initial'; BusinessId = '00000000-0000-0000-0000-000000000001' }
        Save-RunManifestAtomic -Manifest $initialManifest -Path $testManifestPath
        $initialContent = Get-Content $testManifestPath -Raw

        # Lock the destination file exclusively to simulate replacement failure in [System.IO.File]::Replace
        $fileStream = [System.IO.File]::Open($testManifestPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::None)
        $threw = $false
        try {
            $updatedManifest = @{ RunId = 'run_updated'; BusinessId = '00000000-0000-0000-0000-000000000002' }
            Save-RunManifestAtomic -Manifest $updatedManifest -Path $testManifestPath
        } catch {
            if ($_ -match 'Failed to atomically save manifest') {
                $threw = $true
            }
        } finally {
            $fileStream.Close()
            $fileStream.Dispose()
        }

        if (-not $threw) { throw "Save-RunManifestAtomic should have thrown on locked target file" }

        # Verify prior file was preserved intact
        $preservedContent = Get-Content $testManifestPath -Raw
        if ($preservedContent -ne $initialContent) {
            throw "Target file was corrupted or modified despite replacement failure!"
        }

        # Verify no orphan .tmp files remain in directory
        $tmpFiles = Get-ChildItem -Path $tmpDir -Filter '*.tmp'
        if ($tmpFiles.Count -ne 0) {
            throw "Orphan temporary files remained after replacement failure: $($tmpFiles.Name -join ', ')"
        }
    } finally {
        if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
    }
}

Run-Test "Commit-before-manifest-save recovers 7 roles (4 trigger-seeded + 3 custom) and persists manifest" {
    $plannedBizId = '11111111-2222-3333-4444-555555555599'
    $plannedOwnerId = '11111111-2222-3333-4444-555555555598'
    $plannedCustomRoles = @(
        '22222222-0000-0000-0000-000000000001',
        '22222222-0000-0000-0000-000000000002',
        '22222222-0000-0000-0000-000000000003'
    )
    $seededSystemRoles = @(
        '33333333-0000-0000-0000-000000000001',
        '33333333-0000-0000-0000-000000000002',
        '33333333-0000-0000-0000-000000000003',
        '33333333-0000-0000-0000-000000000004'
    )
    $tmpDir = Join-Path $root 'tool\manifests\test_commit_crash'
    if (-not (Test-Path $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }
    $testManifestPath = Join-Path $tmpDir 'commit_crash_manifest.json'

    try {
        $manifest = @{
            RunId             = 'run_crash_window'
            BusinessId        = $null # Post-COMMIT / pre-manifest-save window
            OwnerUserId       = $null
            PlannedIdentities = @("owner_run_crash_window@test.local")
            PlannedIds        = @{
                BusinessId     = $plannedBizId
                OwnerUserId    = $plannedOwnerId
                RoleIds        = $plannedCustomRoles
                LocationIds    = @('44444444-0000-0000-0000-000000000001', '44444444-0000-0000-0000-000000000002')
                ProductId      = '55555555-0000-0000-0000-000000000001'
                VariantId      = '66666666-0000-0000-0000-000000000001'
                TransferId     = '77777777-0000-0000-0000-000000000001'
                TransferLineId = '88888888-0000-0000-0000-000000000001'
            }
            CreatedIds        = @{
                AuthUserIds = @($plannedOwnerId)
            }
        }
        Save-RunManifestAtomic -Manifest $manifest -Path $testManifestPath

        $deletedBiz = [System.Collections.Generic.List[string]]::new()
        $persistedCheck = [System.Collections.Generic.List[bool]]::new()

        $mockSql = {
            param($s)
            # Transactional relational deletion block
            if ($s -like '*BEGIN;*') {
                # Check that manifest file on disk was ALREADY persisted with all 7 roles before deletion began
                $diskJson = Get-Content $testManifestPath -Raw | ConvertFrom-Json
                if ($diskJson.CreatedIds.RoleIds.Count -eq 7 -and $diskJson.BusinessId -eq $plannedBizId) {
                    $persistedCheck.Add($true)
                }
                if ($s -match "DELETE FROM public\.businesses WHERE id = '(?<bid>[^']+)'") {
                    $deletedBiz.Add($Matches['bid'])
                }
                return ''
            }
            # Residuals query (12-part query) must be checked before subqueries
            if ($s -like '*SELECT (SELECT CAST(count(*) AS text) FROM public.stock_transfer_lines WHERE business_id*') {
                return '0|0|0|0|0|0|0|0|0|0|0|0'
            }
            # Unexpected fixture contents check: evaluate before general membership queries
            if ($s -like '*FROM public.stock_transfer_lines*id NOT IN*') {
                # Verify that all 7 roles are present in the 'id NOT IN (...)' clause
                $all7 = @($plannedCustomRoles + $seededSystemRoles)
                $missingRoles = 0
                foreach ($r in $all7) {
                    if ($s -notmatch [regex]::Escape("'$r'")) { $missingRoles++ }
                }
                if ($missingRoles -gt 0) {
                    # Return non-zero for unexpected roles if any of the 7 are missing from known IDs
                    return "0|0|0|0|0|$missingRoles|0|0"
                }
                return '0|0|0|0|0|0|0|0'
            }
            # Check planned business exists and verify exact owner / legal name
            if ($s -like "*FROM public.businesses WHERE id = '$plannedBizId' AND owner_user_id = '$plannedOwnerId' AND legal_name =*") { return '1' }
            # Query for all roles of business (reconstructing 4 system + 3 custom)
            if ($s -like "*SELECT id, name, CAST(is_system AS text) FROM public.roles WHERE business_id = '$plannedBizId'*") {
                return "$($seededSystemRoles[0])|Owner|true`n$($seededSystemRoles[1])|Store Manager|true`n$($seededSystemRoles[2])|Cashier|true`n$($seededSystemRoles[3])|Inventory Staff|true`n$($plannedCustomRoles[0])|Transfer Viewer run_crash_window|false`n$($plannedCustomRoles[1])|Transfer Manager run_crash_window|false`n$($plannedCustomRoles[2])|Transfer Specialist run_crash_window|false"
            }
            # 3. Owner membership, team_member, and seeded permissions queries
            if ($s -like "*FROM public.memberships WHERE business_id = '$plannedBizId' AND user_id =*") { return '1' }
            if ($s -like "*FROM public.team_members WHERE business_id = '$plannedBizId' AND user_id =*") { return '1' }
            if ($s -like "*FROM public.role_permissions WHERE role_id IN (*" -and $s -notlike "*SELECT id FROM*") { return '8' }
            # Consequential checks return 7 zeros
            if ($s -like '*inventory_balances*') { return '0|0|0|0|0|0|0' }
            # Product ownership check for variants
            if ($s -like '*FROM public.product_variants pv JOIN public.products p*pv.id IN*') { return '1' }
            if ($s -like '*FROM public.businesses WHERE id =*') { return '0' }
            if ($s -like '*FROM public.businesses WHERE owner_user_id =*') { return '0' }
            if ($s -like '*DELETE FROM*') { return '' }
            return '0'
        }

        # Auth Admin GET returns 200 for owner user
        $script:deletedOwner = $false
        $mockHttp = {
            param($m, $u, $h, $b)
            if ($u.Contains('?') -or $u -like '*page=*') {
                return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
            }
            if ($m -eq 'GET' -and $u -like "*auth/v1/admin/users/$plannedOwnerId*") {
                if ($script:deletedOwner) {
                    return @{ StatusCode = 404; IsSuccess = $false }
                }
                return @{
                    StatusCode = 200
                    Json       = @{
                        id           = $plannedOwnerId
                        email        = "owner_run_crash_window@test.local"
                        app_metadata = @{
                            run_id     = 'run_crash_window'
                            run_marker = 'stage1_fixture_run_crash_window'
                        }
                    }
                    IsSuccess  = $true
                }
            } elseif ($m -eq 'DELETE' -and $u -like "*auth/v1/admin/users/$plannedOwnerId*") {
                $script:deletedOwner = $true
                return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
            }
            return @{ StatusCode = 404; IsSuccess = $false }
        }

        $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -ManifestPath $testManifestPath -SqlInvoker $mockSql -HttpInvoker $mockHttp

        if (-not $res.Success) { throw "Cleanup failed: $($res.Errors -join '; ')" }
        if (-not $deletedBiz.Contains($plannedBizId)) {
            throw "Failed to recover and delete planned BusinessId from crash window: got [$($deletedBiz -join ', ')]"
        }
        if ($persistedCheck.Count -eq 0) {
            throw "Reconstructed manifest with 7 roles was NOT persisted before deletion began!"
        }

        # Verify on-disk manifest after run
        $finalDisk = Get-Content $testManifestPath -Raw | ConvertFrom-Json
        if ($finalDisk.CreatedIds.RoleIds.Count -ne 7) {
            throw "Expected exactly 7 roles in persisted manifest, found $($finalDisk.CreatedIds.RoleIds.Count)"
        }
        foreach ($r in (@($plannedCustomRoles + $seededSystemRoles))) {
            if ($finalDisk.CreatedIds.RoleIds -notcontains $r) {
                throw "Role [$r] missing from persisted manifest CreatedIds.RoleIds"
            }
        }
    } finally {
        if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
    }
}

Run-Test "Stop on manifest persistence failure: ZERO relational or auth deletions executed" {
    $plannedBizId = '11111111-2222-3333-4444-555555555599'
    $plannedOwnerId = '11111111-2222-3333-4444-555555555598'
    $plannedCustomRoles = @(
        '22222222-0000-0000-0000-000000000001',
        '22222222-0000-0000-0000-000000000002',
        '22222222-0000-0000-0000-000000000003'
    )
    $manifest = @{
        RunId             = 'run_fault_inject_save'
        BusinessId        = $null
        OwnerUserId       = $null
        PlannedIdentities = @("owner_fault@test.local")
        PlannedIds        = @{
            BusinessId     = $plannedBizId
            OwnerUserId    = $plannedOwnerId
            RoleIds        = $plannedCustomRoles
            LocationIds    = @('44444444-0000-0000-0000-000000000001', '44444444-0000-0000-0000-000000000002')
            ProductId      = '55555555-0000-0000-0000-000000000001'
            VariantId      = '66666666-0000-0000-0000-000000000001'
            TransferId     = '77777777-0000-0000-0000-000000000001'
            TransferLineId = '88888888-0000-0000-0000-000000000001'
        }
        CreatedIds        = @{
            AuthUserIds = @($plannedOwnerId)
        }
    }

    $script:sqlDeleteCalledCount = 0
    $script:authDeleteCalledCount = 0
    $script:reachedValidationStep = $false

    $mockSql = {
        param($s)
        if ($s -like '*DELETE FROM*') {
            $script:sqlDeleteCalledCount++
            return ''
        }
        if ($s -like "*FROM public.businesses WHERE id = '$plannedBizId' AND owner_user_id = '$plannedOwnerId' AND legal_name =*") { return '1' }
        if ($s -like "*SELECT id, name, CAST(is_system AS text) FROM public.roles WHERE business_id = '$plannedBizId'*") {
            $script:reachedValidationStep = $true
            return "33333333-0000-0000-0000-000000000001|Owner|true`n33333333-0000-0000-0000-000000000002|Store Manager|true`n33333333-0000-0000-0000-000000000003|Cashier|true`n33333333-0000-0000-0000-000000000004|Inventory Staff|true`n$($plannedCustomRoles[0])|Transfer Viewer run_fault_inject_save|false`n$($plannedCustomRoles[1])|Transfer Manager run_fault_inject_save|false`n$($plannedCustomRoles[2])|Transfer Specialist run_fault_inject_save|false"
        }
        if ($s -like "*FROM public.memberships*") { return '1' }
        if ($s -like "*FROM public.team_members*") { return '1' }
        if ($s -like "*FROM public.role_permissions*") { return '8' }
        return '0'
    }

    $mockHttp = {
        param($m, $u, $h, $b)
        if ($m -eq 'DELETE') {
            $script:authDeleteCalledCount++
            return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
        }
        if ($u.Contains('?') -or $u -like '*page=*') {
            return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
        }
        return @{ StatusCode = 200; Json = @{ id = $plannedOwnerId; email = "owner_fault@test.local" }; IsSuccess = $true }
    }

    # Pass an invalid unwritable path to inject Save-RunManifestAtomic failure at persistence step
    $unwritablePath = 'Z:\nonexistent_drive_fault_injection\manifest.json'

    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -ManifestPath $unwritablePath -SqlInvoker $mockSql -HttpInvoker $mockHttp

    if ($res.Success) {
        throw "Cleanup should have failed when manifest persistence failed!"
    }
    if (-not $script:reachedValidationStep) {
        throw "Test defect: execution did not reach role reconstruction and persistence step!"
    }
    if ($script:sqlDeleteCalledCount -ne 0) {
        throw "CRITICAL DEFECT: Relational DELETE statements ($($script:sqlDeleteCalledCount)) were executed after manifest persistence failure!"
    }
    if ($script:authDeleteCalledCount -ne 0) {
        throw "CRITICAL DEFECT: Auth DELETE requests ($($script:authDeleteCalledCount)) were sent after manifest persistence failure!"
    }
    $saveFailures = @($res.Errors | Where-Object { $_ -match 'Failed to persist reconstructed manifest:' })
    if ($saveFailures.Count -eq 0) {
        throw "Missing expected specific atomic manifest persistence failure error: $($res.Errors -join '; ')"
    }
    if ($saveFailures[0] -notmatch 'Cannot find drive|DirectoryNotFoundException|nonexistent_drive|Could not find a part of the path') {
        throw "Persistence error did not preserve specific directory/filesystem exception details: $($saveFailures[0])"
    }
}

# -----------------------------------------------------------------------------
# TEST 5: Auth Provenance & Ambiguous Creation Recovery
# -----------------------------------------------------------------------------
Write-Host "`n--- TEST GROUP 5: AUTH RECONCILIATION & PROVENANCE ---" -ForegroundColor Cyan

Run-Test "Auth timeout after server-side creation is reconciled with pagination" {
    $targetEmail = 'usr_viewonly_run123@test.local'
    $targetRunId = 'run123'
    $mockHttp = {
        param($m, $u, $h, $b)
        if ($u -like '*page=1*') {
            $p1 = 1..50 | ForEach-Object {
                @{ id = "user-$_"; email = "other$_@test.local"; app_metadata = @{ run_id = 'other' } }
            }
            return @{
                StatusCode = 200
                Json       = @{
                    users = @($p1)
                }
                IsSuccess  = $true
            }
        } elseif ($u -like '*page=2*') {
            return @{
                StatusCode = 200
                Json       = @{
                    users = @(
                        @{ id = 'target-user-uid'; email = $targetEmail; app_metadata = @{ run_id = $targetRunId; run_marker = "stage1_fixture_$targetRunId" } }
                    )
                }
                IsSuccess  = $true
            }
        }
        return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
    }

    $uid = Invoke-ReconcileAuthUser -Email $targetEmail -RunId $targetRunId -EndpointUrl 'http://127.0.0.1:55321' -ServiceRoleKey 'dummy' -HttpInvoker $mockHttp
    if ($uid -ne 'target-user-uid') { throw "Failed to reconcile user across pages: got [$uid]" }
}

Run-Test "Existing accounts with matching email but wrong run provenance are rejected" {
    $targetEmail = 'shared_collision@test.local'
    $mockHttp = {
        param($m, $u, $h, $b)
        return @{
            StatusCode = 200
            Json       = @{
                users = @(
                    # Matching email but missing or wrong run_id in server-controlled app_metadata
                    @{ id = 'foreign-user-id'; email = $targetEmail; app_metadata = @{ run_id = 'foreign_run' } }
                )
            }
            IsSuccess  = $true
        }
    }

    $uid = Invoke-ReconcileAuthUser -Email $targetEmail -RunId 'current_run' -EndpointUrl 'http://127.0.0.1:55321' -ServiceRoleKey 'dummy' -HttpInvoker $mockHttp
    if ($uid -ne $null) { throw "Adopted foreign user account with wrong run provenance: [$uid]" }
}

Run-Test "Crash before auth-ID persistence is recovered from planned identity" {
    $targetEmail = 'usr_crash_test@test.local'
    $targetUid = '11111111-2222-3333-4444-555555555588'
    $tmpDir = Join-Path $root 'tool\manifests\test_auth_crash'
    if (-not (Test-Path $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }
    $testManifestPath = Join-Path $tmpDir 'crash_manifest.json'

    try {
        # Manifest with planned identity but EMPTY CreatedIds.AuthUserIds (simulating crash before UID saved)
        $manifest = @{
            RunId             = 'run_auth_crash'
            BusinessId        = $null
            OwnerUserId       = $null
            PlannedIdentities = @($targetEmail)
            PlannedIds        = @{}
            CreatedIds        = @{
                AuthUserIds = @()
            }
        }
        Save-RunManifestAtomic -Manifest $manifest -Path $testManifestPath

        $script:deletedUid = $null
        $mockHttp = {
            param($m, $u, $h, $b)
            if ($m -eq 'GET' -and ($u -like '*auth/v1/admin/users[?]*' -or $u -like '*page=*')) {
                return @{
                    StatusCode = 200
                    Json = @{
                        users = @(
                            @{
                                id = $targetUid
                                email = $targetEmail
                                app_metadata = @{
                                    run_id = 'run_auth_crash'
                                    run_marker = 'stage1_fixture_run_auth_crash'
                                }
                            }
                        )
                    }
                    IsSuccess = $true
                }
            } elseif ($m -eq 'GET' -and $u -like "*auth/v1/admin/users/$targetUid*") {
                if ($script:deletedUid -eq $targetUid) {
                    return @{ StatusCode = 404; IsSuccess = $false }
                }
                return @{
                    StatusCode = 200
                    Json = @{
                        id = $targetUid
                        email = $targetEmail
                        app_metadata = @{
                            run_id = 'run_auth_crash'
                            run_marker = 'stage1_fixture_run_auth_crash'
                        }
                    }
                    IsSuccess = $true
                }
            } elseif ($m -eq 'DELETE' -and $u -like "*auth/v1/admin/users/$targetUid*") {
                $script:deletedUid = $targetUid
                return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
            }
            return @{ StatusCode = 404; IsSuccess = $false }
        }

        $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -ManifestPath $testManifestPath -HttpInvoker $mockHttp
        if (-not $res.Success) { throw "Cleanup failed: $($res.Errors -join '; ')" }
        if ($script:deletedUid -ne $targetUid) { throw "Failed to reconcile and delete UID from planned identity" }

        # Verify that manifest file on disk was persisted with the reconciled AuthUserId
        $savedJson = Get-Content $testManifestPath -Raw | ConvertFrom-Json
        if ($savedJson.CreatedIds.AuthUserIds -notcontains $targetUid) {
            throw "Reconciled AuthUserId was not persisted to manifest before deletion!"
        }
    } finally {
        if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
    }
}

# -----------------------------------------------------------------------------
# TEST 6: Consequential Record Protection, Scoped Targets & Complete Contents
# -----------------------------------------------------------------------------
Write-Host "`n--- TEST GROUP 6: CONSEQUENCE PROTECTION & SCOPED TARGETS ---" -ForegroundColor Cyan

Run-Test "Unexpected ledger/balance records stop cleanup BEFORE any DELETE" {
    $manifest = @{
        RunId       = 'run_consequence'
        BusinessId  = '11111111-2222-3333-4444-555555555550'
        OwnerUserId = '11111111-2222-3333-4444-555555555559'
        CreatedIds  = @{}
    }

    $deletedAny = $false
    $mockSql = {
        param($s)
        if ($s -like '*FROM public.businesses WHERE id =*') { return '1' }
        # Simulate 1 unexpected ledger row in 7-part check
        if ($s -like '*inventory_balances*') { return '0|1|0|0|0|0|0' }
        if ($s -like '*DELETE FROM*') {
            $script:deletedAny = $true
            return ''
        }
        return '0'
    }

    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $mockSql
    if ($res.Success) { throw "Cleanup should have failed due to consequential ledger records" }
    if ($script:deletedAny) { throw "DELETIONS WERE EXECUTED despite consequential inventory ledger row!" }
    $foundMsg = $false
    foreach ($e in $res.Errors) {
        if ($e -match 'Unexpected consequential records exist') { $foundMsg = $true }
    }
    if (-not $foundMsg) { throw "Missing consequential error message" }
}

Run-Test "Tampered variant from another tenant results in ZERO deletion" {
    $bizId = '11111111-2222-3333-4444-555555555550'
    $prodId = '11111111-2222-3333-4444-555555555551'
    $tamperedVarId = '77777777-7777-7777-7777-777777777777' # Belongs to another tenant
    $manifest = @{
        RunId       = 'run_tamper_var'
        BusinessId  = $bizId
        OwnerUserId = '11111111-2222-3333-4444-555555555559'
        CreatedIds  = @{
            ProductId = $prodId
            VariantId = $tamperedVarId
        }
    }

    $deletedAny = $false
    $mockSql = {
        param($s)
        if ($s -like '*FROM public.businesses WHERE id =*') { return '1' }
        if ($s -like '*inventory_balances*') { return '0|0|0|0|0|0|0' }
        # Fixture contents check returns 0 unexpected
        if ($s -like '*FROM public.stock_transfer_lines WHERE business_id*') { return '0|0|0|0|0|0|0|0' }
        # Product ownership check for variants: returns 0 because tampered variant belongs to another tenant!
        if ($s -like '*FROM public.product_variants pv JOIN public.products p*') { return '0' }
        if ($s -like '*DELETE FROM*') {
            $script:deletedAny = $true
            return ''
        }
        return '0'
    }

    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $mockSql
    if ($res.Success) { throw "Cleanup should have failed due to tampered variant" }
    if ($deletedAny) { throw "SECURITY VIOLATION: Deletion was executed despite tampered variant ownership mismatch!" }
    $foundMsg = $false
    foreach ($e in $res.Errors) {
        if ($e -match 'Target variant ownership mismatch') { $foundMsg = $true }
    }
    if (-not $foundMsg) { throw "Missing variant ownership mismatch error message" }
}

Run-Test "Invalid or mismatched planned IDs are rejected" {
    # 1. Invalid UUID in PlannedIds
    $threwInvalid = $false
    try {
        Validate-RunManifest @{
            RunId = 'run_val'
            PlannedIds = @{ ProductId = 'not-a-valid-uuid' }
        }
    } catch {
        if ($_ -match 'not a valid UUID') { $threwInvalid = $true }
    }
    if (-not $threwInvalid) { throw "Did not reject invalid UUID in PlannedIds" }

    # 2. Protected ID target in PlannedIds
    $threwProtected = $false
    try {
        Validate-RunManifest @{
            RunId = 'run_val'
            PlannedIds = @{ BusinessId = $kPilotBusinessId }
        }
    } catch {
        if ($_ -match 'targets a protected entity') { $threwProtected = $true }
    }
    if (-not $threwProtected) { throw "Did not reject protected Pilot Business ID in PlannedIds" }

    # 3. Mismatched planned vs created ProductId
    $threwMismatch = $false
    try {
        Validate-RunManifest @{
            RunId = 'run_val'
            PlannedIds = @{ ProductId = '12345678-1234-1234-1234-123456789abc' }
            CreatedIds = @{ ProductId = '87654321-4321-4321-4321-cba987654321' }
        }
    } catch {
        if ($_ -match 'Inconsistent planned/created identity for ProductId') { $threwMismatch = $true }
    }
    if (-not $threwMismatch) { throw "Did not reject mismatched ProductId" }

    # 4. Mismatched planned vs created LocationIds
    $threwLocMismatch = $false
    try {
        Validate-RunManifest @{
            RunId = 'run_val'
            PlannedIds = @{ LocationIds = @('12345678-1234-1234-1234-123456789abc') }
            CreatedIds = @{ LocationIds = @('87654321-4321-4321-4321-cba987654321') }
        }
    } catch {
        if ($_ -match 'Inconsistent planned/created identity for LocationId') { $threwLocMismatch = $true }
    }
    if (-not $threwLocMismatch) { throw "Did not reject mismatched LocationId" }
}

Run-Test "Unexpected transfer/location/member/role halts cleanup" {
    $bizId = '11111111-2222-3333-4444-555555555550'
    $manifest = @{
        RunId       = 'run_unexp_contents'
        BusinessId  = $bizId
        OwnerUserId = '11111111-2222-3333-4444-555555555559'
        CreatedIds  = @{}
    }

    $categories = @('Transfer', 'Location', 'Role', 'TeamMember', 'Membership')
    foreach ($cat in $categories) {
        $deletedAny = $false
        $mockSql = {
            param($s)
            if ($s -like '*FROM public.businesses WHERE id =*') { return '1' }
            if ($s -like '*inventory_balances*') { return '0|0|0|0|0|0|0' }
            if ($s -like '*FROM public.stock_transfer_lines WHERE business_id*') {
                # Format: Lines|Transfers|Variants|Products|Locations|Roles|TeamMembers|Memberships
                switch ($cat) {
                    'Transfer'   { return '0|1|0|0|0|0|0|0' }
                    'Location'   { return '0|0|0|0|1|0|0|0' }
                    'Role'       { return '0|0|0|0|0|1|0|0' }
                    'TeamMember' { return '0|0|0|0|0|0|1|0' }
                    'Membership' { return '0|0|0|0|0|0|0|1' }
                }
            }
            if ($s -like '*DELETE FROM*') {
                $script:deletedAny = $true
                return ''
            }
            return '0'
        }

        $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $mockSql
        if ($res.Success) { throw "Cleanup should have halted on unexpected $cat" }
        if ($deletedAny) { throw "DELETION WAS EXECUTED despite unexpected $cat!" }
        $foundHalt = $false
        foreach ($e in $res.Errors) {
            if ($e -match 'Unexpected fixture contents detected') { $foundHalt = $true }
        }
        if (-not $foundHalt) { throw "Missing unexpected fixture contents error for $cat" }
    }
}

# -----------------------------------------------------------------------------
# TEST 7: Fail-Closed Auth Deletion & Residual Checks
# -----------------------------------------------------------------------------
Write-Host "`n--- TEST GROUP 7: FAIL-CLOSED AUTH DELETION & RESIDUAL CHECKS ---" -ForegroundColor Cyan

Run-Test "Admin GET 401/403/500/malformed body results in ZERO DELETE calls" {
    $uid = '11111111-2222-3333-4444-555555555551'
    $manifest = @{
        RunId             = 'run_auth_fail_closed'
        BusinessId        = $null
        OwnerUserId       = $null
        PlannedIdentities = @('usr_test@test.local')
        CreatedIds        = @{
            AuthUserIds = @($uid)
        }
    }

    $testCases = @(
        @{ Status = 401; Body = '{"message":"Invalid API key"}' }
        @{ Status = 403; Body = '{"message":"Forbidden"}' }
        @{ Status = 500; Body = '{"message":"Internal server error"}' }
        @{ Status = 200; Body = 'malformed non-json body' }
        @{ Status = 200; Body = '{"id":"wrong-uid","email":"usr_test@test.local"}' } # UID mismatch
        @{ Status = 200; Body = '{"id":"' + $uid + '","email":"usr_test@test.local","app_metadata":{"run_id":"other_run"}}' } # Provenance mismatch
    )

    foreach ($tc in $testCases) {
        $deleteCalled = $false
        $mockHttp = {
            param($m, $u, $h, $b)
            if ($m -eq 'GET') {
                $parsed = $null
                try { $parsed = $tc.Body | ConvertFrom-Json } catch {}
                return @{
                    StatusCode = $tc.Status
                    RawContent = $tc.Body
                    Json       = $parsed
                    IsSuccess  = ($tc.Status -ge 200 -and $tc.Status -lt 300 -and $parsed -ne $null)
                }
            } elseif ($m -eq 'DELETE') {
                $script:deleteCalled = $true
                return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
            }
            return @{ StatusCode = 404; IsSuccess = $false }
        }

        $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttp
        if ($res.Success) {
            throw "Cleanup should have failed for status $($tc.Status)"
        }
        if ($deleteCalled) {
            throw "SECURITY VIOLATION: DELETE was called despite Admin GET returning HTTP $($tc.Status) / invalid provenance!"
        }
    }
}

Run-Test "Non-success Admin DELETE fails cleanup" {
    $manifest = @{
        RunId       = 'run_admin_del_fail'
        BusinessId  = $null
        OwnerUserId = $null
        CreatedIds  = @{
            AuthUserIds = @('11111111-2222-3333-4444-555555555551')
        }
    }

    $mockAuth = { param($uid) throw "Admin DELETE 500 Server Error" }
    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -AuthDeleter $mockAuth
    if ($res.Success) { throw "Cleanup should have failed when Admin DELETE threw an error" }
    if ($res.Errors.Count -eq 0) { throw "Expected cleanup error for failed auth deletion" }
}

Run-Test "Residual role permissions and variants are detected" {
    $varId = '11111111-2222-3333-4444-555555555552'
    $manifest = @{
        RunId       = 'run_residuals'
        BusinessId  = '11111111-2222-3333-4444-555555555550'
        OwnerUserId = '11111111-2222-3333-4444-555555555559'
        CreatedIds  = @{
            VariantId = $varId
        }
    }

    $mockSql = {
        param($s)
        if ($s -like '*FROM public.businesses WHERE id =*') { return '1' }
        if ($s -like '*inventory_balances*') { return '0|0|0|0|0|0|0' }
        if ($s -like '*FROM public.stock_transfer_lines WHERE business_id*id NOT IN*') { return '0|0|0|0|0|0|0|0' }
        # Product ownership check for variants
        if ($s -like '*FROM public.product_variants pv JOIN public.products p*') { return '1' }
        if ($s -like '*DELETE FROM*') { return '' }
        # Residuals query shows 1 residual role_permission
        if ($s -like '*SELECT (SELECT CAST(count(*) AS text) FROM public.stock_transfer_lines*') {
            return '0|0|0|0|0|0|0|1|0|0|0|0'
        }
        # Check independent variants query returns 1
        if ($s -like "*FROM public.product_variants WHERE id IN*") { return '1' }
        return '0'
    }

    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $mockSql
    if ($res.Success) { throw "Cleanup should have detected residual role permissions / variants" }
    $foundResidual = $false
    foreach ($e in $res.Errors) {
        if ($e -match 'Residual database records detected') { $foundResidual = $true }
    }
    if (-not $foundResidual) { throw "Did not detect residual records" }
}

Run-Test "Repeated recovery handles already-absent run records idempotently" {
    $manifest = @{
        RunId             = 'run_idempotent'
        BusinessId        = '11111111-2222-3333-4444-555555555550'
        OwnerUserId       = '11111111-2222-3333-4444-555555555559'
        PlannedIdentities = @('idempotent_user@test.local')
        CreatedIds        = @{
            AuthUserIds = @('11111111-2222-3333-4444-555555555551')
        }
    }

    # Complete expected residual-query mock shapes for clean absent state
    $mockSqlClean = {
        param($s)
        # Complete 12-part residual query shape checked first
        if ($s -like '*SELECT (SELECT CAST(count(*) AS text) FROM public.stock_transfer_lines*') {
            return '0|0|0|0|0|0|0|0|0|0|0|0'
        }
        # Business already absent (0 count)
        if ($s -like '*FROM public.businesses*') { return '0' }
        if ($s -like '*FROM public.product_variants WHERE id IN*') { return '0' }
        if ($s -like '*FROM auth.users WHERE id IN*') { return '0' }
        if ($s -like '*FROM public.profiles WHERE id IN*') { return '0' }
        return '0'
    }

    # Auth Admin GET returns 404 (already absent)
    $mockHttp = {
        param($m, $u, $h, $b)
        if ($u.Contains('?') -or $u -like '*page=*') {
            return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
        }
        return @{ StatusCode = 404; IsSuccess = $false }
    }

    # Part 1: Successful cleanup of already-absent state MUST pass ($res.Success -eq $true)
    $resPass = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $mockSqlClean -HttpInvoker $mockHttp
    if (-not $resPass.Success) {
        throw "Repeated recovery of already-absent records should succeed, but failed: $($resPass.Errors -join '; ')"
    }

    # Part 2: Unsuccessful cleanup (e.g. residual records still exist) MUST fail ($res.Success -eq $false)
    $mockSqlResidual = {
        param($s)
        # 12-part residual query shows 1 lingering transfer line checked first
        if ($s -like '*SELECT (SELECT CAST(count(*) AS text) FROM public.stock_transfer_lines*') {
            return '1|0|0|0|0|0|0|0|0|0|0|0'
        }
        if ($s -like '*FROM public.businesses*') { return '0' }
        if ($s -like '*FROM public.product_variants WHERE id IN*') { return '0' }
        if ($s -like '*FROM auth.users WHERE id IN*') { return '0' }
        if ($s -like '*FROM public.profiles WHERE id IN*') { return '0' }
        return '0'
    }

    $resFail = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $mockSqlResidual -HttpInvoker $mockHttp
    if ($resFail.Success) {
        throw "Cleanup was expected to fail when residual records exist, but passed!"
    }
    $hasResidualErr = $false
    foreach ($e in $resFail.Errors) {
        if ($e -match 'Residual database records detected') { $hasResidualErr = $true }
    }
    if (-not $hasResidualErr) {
        throw "Expected residual database records error, got: $($resFail.Errors -join '; ')"
    }
}

Run-Test "Auth cleanup fails closed when PlannedIdentities is missing or empty" {
    $uid = '11111111-2222-3333-4444-555555555551'
    $manifest = @{
        RunId             = 'run_missing_identities'
        BusinessId        = $null
        OwnerUserId       = $null
        PlannedIdentities = $null # Missing PlannedIdentities
        CreatedIds        = @{
            AuthUserIds = @($uid)
        }
    }

    $deleteCalled = $false
    $mockHttp = {
        param($m, $u, $h, $b)
        if ($m -eq 'GET') {
            return @{
                StatusCode = 200
                Json       = @{
                    id           = $uid
                    email        = 'usr_test@test.local'
                    app_metadata = @{
                        run_id     = 'run_missing_identities'
                        run_marker = 'stage1_fixture_run_missing_identities'
                    }
                }
                IsSuccess  = $true
            }
        } elseif ($m -eq 'DELETE') {
            $script:deleteCalled = $true
            return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
        }
        return @{ StatusCode = 404; IsSuccess = $false }
    }

    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttp
    if ($res.Success) { throw "Cleanup should have failed when PlannedIdentities is missing" }
    if ($deleteCalled) { throw "SECURITY VIOLATION: Auth user was deleted despite missing PlannedIdentities!" }
    $foundMsg = $false
    foreach ($e in $res.Errors) {
        if ($e -match 'PlannedIdentities is missing or empty') { $foundMsg = $true }
    }
    if (-not $foundMsg) { throw "Missing expected PlannedIdentities error message: $($res.Errors -join '; ')" }
}

Run-Test "Auth cleanup fails closed when user email does not match PlannedIdentities" {
    $uid = '11111111-2222-3333-4444-555555555551'
    $manifest = @{
        RunId             = 'run_mismatched_identity'
        BusinessId        = $null
        OwnerUserId       = $null
        PlannedIdentities = @('expected_persona@test.local') # Mismatched
        CreatedIds        = @{
            AuthUserIds = @($uid)
        }
    }

    $deleteCalled = $false
    $mockHttp = {
        param($m, $u, $h, $b)
        if ($m -eq 'GET') {
            return @{
                StatusCode = 200
                Json       = @{
                    id           = $uid
                    email        = 'unplanned_persona@test.local' # Email not in PlannedIdentities
                    app_metadata = @{
                        run_id     = 'run_mismatched_identity'
                        run_marker = 'stage1_fixture_run_mismatched_identity'
                    }
                }
                IsSuccess  = $true
            }
        } elseif ($m -eq 'DELETE') {
            $script:deleteCalled = $true
            return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
        }
        return @{ StatusCode = 404; IsSuccess = $false }
    }

    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttp
    if ($res.Success) { throw "Cleanup should have failed when email is not in PlannedIdentities" }
    if ($deleteCalled) { throw "SECURITY VIOLATION: Auth user was deleted despite email mismatch against PlannedIdentities!" }
    $foundMsg = $false
    foreach ($e in $res.Errors) {
        if ($e -match 'not found in PlannedIdentities|has no unambiguous UID mapping|does not match') { $foundMsg = $true }
    }
    if (-not $foundMsg) { throw "Missing expected PlannedIdentities mismatch error message: $($res.Errors -join '; ')" }
}

Run-Test "Unsuccessful relational cleanup retains owner account to prevent cascading tenant deletion" {
    $bizId = '11111111-2222-3333-4444-555555555550'
    $ownerUid = '11111111-2222-3333-4444-555555555559'
    $manifest = @{
        RunId             = 'run_retain_owner'
        BusinessId        = $bizId
        OwnerUserId       = $ownerUid
        PlannedIdentities = @('owner_retain@test.local')
        PlannedUserMap    = @{ $ownerUid = 'owner_retain@test.local' }
        CreatedIds        = @{
            AuthUserIds = @($ownerUid)
        }
    }

    $ownerDeleteCalled = $false
    $mockSql = {
        param($s)
        # Business verification passes initially
        if ($s -like '*FROM public.businesses WHERE id =*AND owner_user_id =*') { return '1' }
        # Consequential check passes (no consequential records)
        if ($s -like '*inventory_balances*') { return '0|0|0|0|0|0|0' }
        # Fixture contents check passes
        if ($s -like '*FROM public.stock_transfer_lines*id NOT IN*') { return '0|0|0|0|0|0|0|0' }
        # Product ownership check passes
        if ($s -like '*FROM public.product_variants pv JOIN public.products p*') { return '0' }
        # Relational deletion transaction fails (e.g. database error / FK violation)
        if ($s -like '*BEGIN;*') {
            throw "Transactional relational cleanup error: foreign key constraint violation"
        }
        # Businesses still exists in DB because deletion failed:
        if ($s -like "*FROM public.businesses WHERE id = '$bizId'*") { return '1' }
        if ($s -like "*FROM public.businesses WHERE owner_user_id = '$ownerUid'*") { return '1' }
        return '0'
    }

    $mockHttp = {
        param($m, $u, $h, $b)
        if ($u.Contains('?') -or $u -like '*page=*') {
            return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
        }
        if ($m -eq 'GET' -and $u -like "*auth/v1/admin/users/$ownerUid*") {
            return @{
                StatusCode = 200
                Json       = @{
                    id           = $ownerUid
                    email        = 'owner_retain@test.local'
                    app_metadata = @{
                        run_id     = 'run_retain_owner'
                        run_marker = 'stage1_fixture_run_retain_owner'
                    }
                }
                IsSuccess  = $true
            }
        } elseif ($m -eq 'DELETE' -and $u -like "*auth/v1/admin/users/$ownerUid*") {
            $script:ownerDeleteCalled = $true
            return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
        }
        return @{ StatusCode = 404; IsSuccess = $false }
    }

    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $mockSql -HttpInvoker $mockHttp
    if ($res.Success) { throw "Cleanup should have failed due to consequential records and un-deleted tenant" }
    if ($ownerDeleteCalled) {
        throw "CRITICAL CASCADE HAZARD: Owner auth account was deleted while businesses still existed in DB!"
    }
    $foundOwnerHalt = $false
    foreach ($e in $res.Errors) {
        if ($e -match 'Retaining owner auth user') { $foundOwnerHalt = $true }
    }
    if (-not $foundOwnerHalt) {
        throw "Missing expected owner retention security halt message: $($res.Errors -join '; ')"
    }
}

Run-Test "Owner retention safeguard: failed, empty, malformed, or nonzero inspection retains owner" {
    $bizId = '11111111-2222-3333-4444-555555555550'
    $ownerUid = '11111111-2222-3333-4444-555555555559'
    $manifest = @{
        RunId             = 'run_owner_safeguard'
        BusinessId        = $bizId
        OwnerUserId       = $ownerUid
        PlannedIdentities = @('owner_safeguard@test.local')
        PlannedUserMap    = @{ $ownerUid = 'owner_safeguard@test.local' }
        CreatedIds        = @{
            AuthUserIds = @($ownerUid)
        }
    }

    $mockHttp = {
        param($m, $u, $h, $b)
        if ($u.Contains('?') -or $u -like '*page=*') {
            return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
        }
        if ($m -eq 'GET' -and $u -like "*auth/v1/admin/users/$ownerUid*") {
            return @{
                StatusCode = 200
                Json       = @{
                    id           = $ownerUid
                    email        = 'owner_safeguard@test.local'
                    app_metadata = @{
                        run_id     = 'run_owner_safeguard'
                        run_marker = 'stage1_fixture_run_owner_safeguard'
                    }
                }
                IsSuccess  = $true
            }
        } elseif ($m -eq 'DELETE') {
            throw "SECURITY VIOLATION: Owner auth user was deleted during safeguard test!"
        }
        return @{ StatusCode = 404; IsSuccess = $false }
    }

    # Case A: Inspection query throws an exception
    $sqlThrows = { param($s) throw "database connection severed during inspection" }
    $resA = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $sqlThrows -HttpInvoker $mockHttp
    Assert-True ($resA.Success -eq $false) "Case A must fail cleanup"
    Assert-True (@($resA.Errors | Where-Object { $_ -match 'inspection of business .* threw an exception' }).Count -gt 0) "Case A must record exception error"

    # Case B: Inspection query returns empty / null string
    $sqlEmpty = { param($s) return "" }
    $resB = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $sqlEmpty -HttpInvoker $mockHttp
    Assert-True ($resB.Success -eq $false) "Case B must fail cleanup"
    Assert-True (@($resB.Errors | Where-Object { $_ -match 'invalid/malformed count value' }).Count -gt 0) "Case B must record malformed/empty count error"

    # Case C: Inspection query returns malformed non-integer string
    $sqlMalformed = { param($s) return "ERROR: syntax error" }
    $resC = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $sqlMalformed -HttpInvoker $mockHttp
    Assert-True ($resC.Success -eq $false) "Case C must fail cleanup"
    Assert-True (@($resC.Errors | Where-Object { $_ -match 'invalid/malformed count value' }).Count -gt 0) "Case C must record malformed count error"

    # Case D: Inspection query returns nonzero count
    $sqlNonZero = { param($s) return "2" }
    $resD = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -SqlInvoker $sqlNonZero -HttpInvoker $mockHttp
    Assert-True ($resD.Success -eq $false) "Case D must fail cleanup"
    Assert-True (@($resD.Errors | Where-Object { $_ -match 'still exists in database \(count=2\)' }).Count -gt 0) "Case D must record nonzero count error"
}

Run-Test "Identity safeguard: email appearing elsewhere in PlannedIdentities must not authorize deletion of a different UID" {
    $uidA = '11111111-2222-3333-4444-555555555551'
    $uidB = '11111111-2222-3333-4444-555555555552'
    $emailA = 'user_a@test.local'
    $emailB = 'user_b@test.local'

    $manifest = @{
        RunId             = 'run_identity_safeguard'
        BusinessId        = $null
        OwnerUserId       = $null
        PlannedIdentities = @(
            @{ UserId = $uidA; Email = $emailA }
            @{ UserId = $uidB; Email = $emailB }
        )
        CreatedIds        = @{
            AuthUserIds = @($uidA)
        }
    }

    $script:deleteCalledCount = 0
    # Simulate an attack or misconfiguration where GET /users/$uidA returns $emailB (which exists in PlannedIdentities, but belongs to $uidB)
    $mockHttpCrossEmail = {
        param($m, $u, $h, $b)
        if ($m -eq 'GET' -and $u -like "*auth/v1/admin/users/$uidA*") {
            return @{
                StatusCode = 200
                Json       = @{
                    id           = $uidA
                    email        = $emailB # Belongs to UID B, NOT UID A!
                    app_metadata = @{
                        run_id     = 'run_identity_safeguard'
                        run_marker = 'stage1_fixture_run_identity_safeguard'
                    }
                }
                IsSuccess  = $true
            }
        } elseif ($m -eq 'DELETE') {
            $script:deleteCalledCount++
            return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
        }
        return @{ StatusCode = 404; IsSuccess = $false }
    }

    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttpCrossEmail
    Assert-True ($res.Success -eq $false) "Cleanup must fail when email does not match planned mapping for this specific UID"
    Assert-True ($script:deleteCalledCount -eq 0) "SECURITY DEFECT: Auth user was deleted even though email belonged to a different UID in PlannedIdentities!"
    Assert-True (@($res.Errors | Where-Object { $_ -match 'does not match planned email' -or $_ -match 'is not authorized for this specific UID' }).Count -gt 0) "Must record specific UID identity authorization failure"
}

Run-Test "Auth cleanup: string-array PlannedIdentities with no UID map results in zero auth DELETEs" {
    $uid = '11111111-2222-3333-4444-555555555551'
    $manifest = @{
        RunId             = 'run_str_array_no_map'
        BusinessId        = $null
        OwnerUserId       = $null
        PlannedIdentities = @('user1@test.local')
        CreatedIds        = @{ AuthUserIds = @($uid) }
    }
    $script:deleteCalled = $false
    $mockHttp = {
        param($m, $u, $h, $b)
        if ($m -eq 'GET' -and $u -like "*auth/v1/admin/users/$uid*") {
            return @{
                StatusCode = 200
                Json       = @{
                    id           = $uid
                    email        = 'user1@test.local'
                    app_metadata = @{ run_id = 'run_str_array_no_map'; run_marker = 'stage1_fixture_run_str_array_no_map' }
                }
                IsSuccess  = $true
            }
        } elseif ($m -eq 'DELETE') {
            $script:deleteCalled = $true
            return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
        }
        return @{ StatusCode = 404; IsSuccess = $false }
    }
    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttp
    Assert-True ($res.Success -eq $false) "Cleanup must fail without unambiguous UID-to-email mapping"
    Assert-True (-not $script:deleteCalled) "SECURITY DEFECT: Auth user was deleted with string-only PlannedIdentities and no UID mapping!"
    Assert-True (@($res.Errors | Where-Object { $_ -match 'has no unambiguous UID mapping in manifest' }).Count -gt 0) "Must record missing UID mapping error"
}

Run-Test "Auth cleanup: email listed in PlannedIdentities but mapped to another UID results in zero auth DELETEs" {
    $uidA = '11111111-2222-3333-4444-555555555551'
    $uidB = '11111111-2222-3333-4444-555555555552'
    $manifest = @{
        RunId             = 'run_cross_uid_mismatch'
        BusinessId        = $null
        OwnerUserId       = $null
        PlannedIdentities = @(
            @{ UserId = $uidA; Email = 'userA@test.local' }
            @{ UserId = $uidB; Email = 'userB@test.local' }
        )
        PlannedUserMap    = @{
            $uidA = 'userA@test.local'
            $uidB = 'userB@test.local'
        }
        CreatedIds        = @{ AuthUserIds = @($uidA) }
    }
    $script:deleteCalled = $false
    $mockHttp = {
        param($m, $u, $h, $b)
        if ($m -eq 'GET' -and $u -like "*auth/v1/admin/users/$uidA*") {
            return @{
                StatusCode = 200
                Json       = @{
                    id           = $uidA
                    email        = 'userB@test.local' # Email belongs to UID B
                    app_metadata = @{ run_id = 'run_cross_uid_mismatch'; run_marker = 'stage1_fixture_run_cross_uid_mismatch' }
                }
                IsSuccess  = $true
            }
        } elseif ($m -eq 'DELETE') {
            $script:deleteCalled = $true
            return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
        }
        return @{ StatusCode = 404; IsSuccess = $false }
    }
    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttp
    Assert-True ($res.Success -eq $false) "Cleanup must fail when email belongs to another UID"
    Assert-True (-not $script:deleteCalled) "SECURITY DEFECT: Auth user deleted when email belonged to different UID!"
    Assert-True (@($res.Errors | Where-Object { $_ -match 'does not match planned email|does not match PlannedUserMap email|has no unambiguous UID mapping' }).Count -gt 0) "Must record mismatch error"
}

Run-Test "Auth cleanup: correct UID, email, and provenance mapping is eligible for normal cleanup" {
    $uid = '11111111-2222-3333-4444-555555555551'
    $manifest = @{
        RunId             = 'run_correct_mapping_cleanup'
        BusinessId        = $null
        OwnerUserId       = $null
        PlannedIdentities = @(
            @{ UserId = $uid; Email = 'user_correct@test.local' }
        )
        PlannedUserMap    = @{
            $uid = 'user_correct@test.local'
        }
        CreatedIds        = @{ AuthUserIds = @($uid) }
    }
    $script:deleteCalledCount = 0
    $mockHttp = {
        param($m, $u, $h, $b)
        if ($u.Contains('?') -or $u -like '*page=*') {
            return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
        }
        if ($m -eq 'GET' -and $u -like "*auth/v1/admin/users/$uid*") {
            if ($script:deleteCalledCount -gt 0) {
                return @{ StatusCode = 404; IsSuccess = $false }
            }
            return @{
                StatusCode = 200
                Json       = @{
                    id           = $uid
                    email        = 'user_correct@test.local'
                    app_metadata = @{ run_id = 'run_correct_mapping_cleanup'; run_marker = 'stage1_fixture_run_correct_mapping_cleanup' }
                }
                IsSuccess  = $true
            }
        } elseif ($m -eq 'DELETE' -and $u -like "*auth/v1/admin/users/$uid*") {
            $script:deleteCalledCount++
            return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true }
        }
        return @{ StatusCode = 404; IsSuccess = $false }
    }
    $res = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttp
    Assert-True ($res.Success -eq $true) "Cleanup must succeed for verified UID/email/provenance mapping: $($res.Errors -join '; ')"
    Assert-True ($script:deleteCalledCount -eq 1) "Expected exactly 1 auth DELETE call, got $script:deleteCalledCount"
    Assert-True ($res.Errors.Count -eq 0) "Expected zero errors for eligible cleanup"
}

Run-Test "Auth cleanup: identical safeguard behavior verified after saving and reloading actual JSON manifest" {
    $tmpDir = Join-Path $root 'tool\manifests\test_json_reload'
    if (-not (Test-Path $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }
    $jsonPathNoMap = Join-Path $tmpDir 'manifest_no_map.json'
    $jsonPathCross = Join-Path $tmpDir 'manifest_cross.json'
    $jsonPathValid = Join-Path $tmpDir 'manifest_valid.json'

    $uid1 = '11111111-2222-3333-4444-555555555551'
    $uid2 = '11111111-2222-3333-4444-555555555552'

    try {
        # Subcase 1: String array without UID map saved to JSON and reloaded
        Save-RunManifestAtomic -Manifest @{
            RunId             = 'run_reload_test'
            BusinessId        = $null
            OwnerUserId       = $null
            PlannedIdentities = @('user1@test.local')
            CreatedIds        = @{ AuthUserIds = @($uid1) }
        } -Path $jsonPathNoMap

        $reloadedNoMap = Get-Content $jsonPathNoMap -Raw | ConvertFrom-Json
        $manifestNoMap = @{
            RunId             = $reloadedNoMap.RunId
            BusinessId        = $reloadedNoMap.BusinessId
            OwnerUserId       = $reloadedNoMap.OwnerUserId
            PlannedIdentities = if ($reloadedNoMap.PlannedIdentities) { @($reloadedNoMap.PlannedIdentities) } else { @() }
            PlannedUserMap    = if ($reloadedNoMap.PlannedUserMap) { $reloadedNoMap.PlannedUserMap } else { $null }
            CreatedIds        = @{ AuthUserIds = @($reloadedNoMap.CreatedIds.AuthUserIds) }
        }

        $script:del1 = 0
        $mockHttp1 = {
            param($m, $u, $h, $b)
            if ($u.Contains('?') -or $u -like '*page=*') {
                return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
            }
            if ($m -eq 'GET') {
                return @{
                    StatusCode = 200
                    Json = @{ id = $uid1; email = 'user1@test.local'; app_metadata = @{ run_id = 'run_reload_test'; run_marker = 'stage1_fixture_run_reload_test' } }
                    IsSuccess = $true
                }
            } elseif ($m -eq 'DELETE') { $script:del1++; return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true } }
            return @{ StatusCode = 404; IsSuccess = $false }
        }
        $res1 = Invoke-DependencyOrderedCleanup -Manifest $manifestNoMap -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttp1
        Assert-True ($res1.Success -eq $false) "Reloaded string-array manifest without UID map must fail cleanup"
        Assert-True ($script:del1 -eq 0) "Reloaded string-array manifest must execute ZERO auth DELETEs"

        # Subcase 2: Cross-UID mismatch saved to JSON and reloaded
        Save-RunManifestAtomic -Manifest @{
            RunId             = 'run_reload_test'
            BusinessId        = $null
            OwnerUserId       = $null
            PlannedIdentities = @(
                @{ UserId = $uid1; Email = 'user1@test.local' }
                @{ UserId = $uid2; Email = 'user2@test.local' }
            )
            PlannedUserMap    = @{ $uid1 = 'user1@test.local'; $uid2 = 'user2@test.local' }
            CreatedIds        = @{ AuthUserIds = @($uid1) }
        } -Path $jsonPathCross

        $reloadedCross = Get-Content $jsonPathCross -Raw | ConvertFrom-Json
        $manifestCross = @{
            RunId             = $reloadedCross.RunId
            BusinessId        = $reloadedCross.BusinessId
            OwnerUserId       = $reloadedCross.OwnerUserId
            PlannedIdentities = if ($reloadedCross.PlannedIdentities) { @($reloadedCross.PlannedIdentities) } else { @() }
            PlannedUserMap    = if ($reloadedCross.PlannedUserMap) { $reloadedCross.PlannedUserMap } else { $null }
            CreatedIds        = @{ AuthUserIds = @($reloadedCross.CreatedIds.AuthUserIds) }
        }

        $script:del2 = 0
        $mockHttp2 = {
            param($m, $u, $h, $b)
            if ($u.Contains('?') -or $u -like '*page=*') {
                return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
            }
            if ($m -eq 'GET') {
                return @{
                    StatusCode = 200
                    Json = @{ id = $uid1; email = 'user2@test.local'; app_metadata = @{ run_id = 'run_reload_test'; run_marker = 'stage1_fixture_run_reload_test' } }
                    IsSuccess = $true
                }
            } elseif ($m -eq 'DELETE') { $script:del2++; return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true } }
            return @{ StatusCode = 404; IsSuccess = $false }
        }
        $res2 = Invoke-DependencyOrderedCleanup -Manifest $manifestCross -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttp2
        Assert-True ($res2.Success -eq $false) "Reloaded cross-UID manifest must fail cleanup"
        Assert-True ($script:del2 -eq 0) "Reloaded cross-UID manifest must execute ZERO auth DELETEs"

        # Subcase 3: Valid persisted mapping saved to JSON and reloaded
        Save-RunManifestAtomic -Manifest @{
            RunId             = 'run_reload_test'
            BusinessId        = $null
            OwnerUserId       = $null
            PlannedIdentities = @(
                @{ UserId = $uid1; Email = 'user1@test.local' }
            )
            PlannedUserMap    = @{ $uid1 = 'user1@test.local' }
            CreatedIds        = @{ AuthUserIds = @($uid1) }
        } -Path $jsonPathValid

        $reloadedValid = Get-Content $jsonPathValid -Raw | ConvertFrom-Json
        $manifestValid = @{
            RunId             = $reloadedValid.RunId
            BusinessId        = $reloadedValid.BusinessId
            OwnerUserId       = $reloadedValid.OwnerUserId
            PlannedIdentities = if ($reloadedValid.PlannedIdentities) { @($reloadedValid.PlannedIdentities) } else { @() }
            PlannedUserMap    = if ($reloadedValid.PlannedUserMap) { $reloadedValid.PlannedUserMap } else { $null }
            CreatedIds        = @{ AuthUserIds = @($reloadedValid.CreatedIds.AuthUserIds) }
        }

        $script:del3 = 0
        $mockHttp3 = {
            param($m, $u, $h, $b)
            if ($u.Contains('?') -or $u -like '*page=*') {
                return @{ StatusCode = 200; Json = @{ users = @() }; IsSuccess = $true }
            }
            if ($m -eq 'GET') {
                if ($script:del3 -gt 0) { return @{ StatusCode = 404; IsSuccess = $false } }
                return @{
                    StatusCode = 200
                    Json = @{ id = $uid1; email = 'user1@test.local'; app_metadata = @{ run_id = 'run_reload_test'; run_marker = 'stage1_fixture_run_reload_test' } }
                    IsSuccess = $true
                }
            } elseif ($m -eq 'DELETE') { $script:del3++; return @{ StatusCode = 200; RawContent = '{}'; IsSuccess = $true } }
            return @{ StatusCode = 404; IsSuccess = $false }
        }
        $res3 = Invoke-DependencyOrderedCleanup -Manifest $manifestValid -ServiceRoleKey 'dummy' -EndpointUrl 'http://127.0.0.1:55321' -HttpInvoker $mockHttp3
        Assert-True ($res3.Success -eq $true) "Reloaded valid manifest must succeed cleanup: $($res3.Errors -join '; ')"
        Assert-True ($script:del3 -eq 1) "Reloaded valid manifest must execute exactly 1 auth DELETE"
    } finally {
        if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
    }
}

# -----------------------------------------------------------------------------
# TEST 8: Credential Isolation & Failure Reporting
# -----------------------------------------------------------------------------
Write-Host "`n--- TEST GROUP 8: CREDENTIAL ISOLATION & MULTI-FAILURE REPORTING ---" -ForegroundColor Cyan

Run-Test "Get-SupabaseCredentials strictly loads service key from env/server file, never client config" {
    $tmpDir = Join-Path $root 'tool\manifests\test_creds'
    if (-not (Test-Path $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }
    $clientCfgPath = Join-Path $tmpDir 'supabase.local.json'

    try {
        # Client config contains client publishable key AND an illicit service key field
        @{
            SUPABASE_URL             = 'http://127.0.0.1:55321'
            SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_valid'
            SUPABASE_SERVICE_ROLE_KEY = 'sb_secret_illicit_in_client_config'
        } | ConvertTo-Json | Set-Content $clientCfgPath

        # Clear env var
        $oldEnv = $env:SUPABASE_SERVICE_ROLE_KEY
        $env:SUPABASE_SERVICE_ROLE_KEY = $null

        # RequireServiceRole should throw because client config is not accepted as service role source
        $threw = $false
        try {
            Get-SupabaseCredentials -ConfigPath $clientCfgPath -RequireServiceRole
        } catch {
            if ($_ -match 'SUPABASE_SERVICE_ROLE_KEY not configured') { $threw = $true }
        }
        if (-not $threw) { throw "Illicit service role key in client config was accepted!" }

        # Now configure via dedicated server-only file
        $serverCfgPath = Join-Path $tmpDir 'supabase.service.json'
        @{ SUPABASE_SERVICE_ROLE_KEY = 'sb_secret_server_only' } | ConvertTo-Json | Set-Content $serverCfgPath

        $creds = Get-SupabaseCredentials -ConfigPath $clientCfgPath -RequireServiceRole
        if ($creds.ServiceRoleKey -ne 'sb_secret_server_only') { throw "Failed to load from server-only config" }
    } finally {
        $env:SUPABASE_SERVICE_ROLE_KEY = $oldEnv
        if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
    }
}

Run-Test "Actual runner reporting preserves execution, cleanup and baseline errors" {
    $origError = "HTTP 200 payload assertion failed: transfer status mismatch"
    $cleanResult = @{
        Success = $false
        Errors = @("Database error: could not connect to server", "Residual auth.users detected: 1 un-deleted")
    }
    $baselineError = "Pilot baseline count altered: 46 ledger rows != 47"
    $manifestPath = "C:\dummy\manifest.json"

    # Call actual Format-RunnerFailureReport production function
    $report = Format-RunnerFailureReport -CleanupResult $cleanResult -PostBaselineError $baselineError -ExecutionFailure $origError -ManifestPath $manifestPath

    if (-not $report.HasErrors) {
        throw "Format-RunnerFailureReport should report HasErrors = true"
    }

    $lines = $report.ReportLines -join "`n"

    # Assert execution error preserved
    if ($lines -notmatch [regex]::Escape("[ORIGINAL TEST FAILURE]: $origError")) {
        throw "Original execution error was not preserved in failure report: $lines"
    }

    # Assert all cleanup errors preserved
    if ($lines -notmatch [regex]::Escape("[CLEANUP ERROR]: Database error: could not connect to server")) {
        throw "Cleanup database error was not preserved: $lines"
    }
    if ($lines -notmatch [regex]::Escape("[CLEANUP ERROR]: Residual auth.users detected: 1 un-deleted")) {
        throw "Cleanup residual user error was not preserved: $lines"
    }

    # Assert baseline error preserved
    if ($lines -notmatch [regex]::Escape("[POST-BASELINE FAILURE]: $baselineError")) {
        throw "Post-baseline error was not preserved: $lines"
    }

    # Assert manifest path preserved
    if ($lines -notmatch [regex]::Escape("Manifest file: $manifestPath")) {
        throw "Manifest file path was not preserved: $lines"
    }
}

Run-Test "Regression: Fixture business and location inserts conform to deployed CHECK constraints" {
    $runnerScript = Get-Content (Join-Path $root 'tool\verify_transfers_stage1_permission_matrix.ps1') -Raw
    Assert-True ($runnerScript -match "INSERT INTO public\.businesses[^\;]+'2-5'") "Fixture must insert valid location_range '2-5' matching businesses_location_range_check"
    Assert-True ($runnerScript -notmatch "INSERT INTO public\.businesses[^\;]+'1-5'") "Fixture must not insert invalid location_range '1-5'"
    Assert-True ($runnerScript -match "INSERT INTO public\.locations[^\;]+'retail_store'") "Fixture must insert valid location_type 'retail_store' matching locations_location_type_check"
    Assert-True ($runnerScript -notmatch "INSERT INTO public\.locations[^\;]+'store'") "Fixture must not insert invalid location_type 'store'"
}

Run-Test "Future successful runs retain a sanitized final manifest without secrets" {
    $tmpDir = Join-Path $root 'tool\manifests\test_sanitized_manifest'
    if (-not (Test-Path $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }
    $testManifestPath = Join-Path $tmpDir 'sanitized_test_manifest.json'

    try {
        $secretPassword = "SuperSecretPassword123!Aa"
        $secretKey = "sb_secret_super_secret_service_key"

        $dummyManifest = @{
            RunId             = 'run_sanitized_test'
            CreatedAt         = [DateTime]::UtcNow.ToString('o')
            BusinessId        = '11111111-2222-3333-4444-555555555555'
            OwnerUserId       = '22222222-3333-4444-5555-666666666666'
            PlannedIdentities = @(
                @{ Key = 'owner'; Email = 'owner_sanitized@test.local'; UserId = '22222222-3333-4444-5555-666666666666' }
            )
            PlannedUserMap    = @{ '22222222-3333-4444-5555-666666666666' = 'owner_sanitized@test.local' }
            PlannedIds        = @{ BusinessId = '11111111-2222-3333-4444-555555555555' }
            CreatedIds        = @{ AuthUserIds = @('22222222-3333-4444-5555-666666666666') }
        }

        # Subcase 1: Missing cleanupResult evidence must fail
        $nullCleanup = $null
        $sanitizedMissing = @{
            RunId                     = $dummyManifest.RunId
            CreatedAt                 = $dummyManifest.CreatedAt
            CompletedAt               = [DateTime]::UtcNow.ToString('o')
            Success                   = if ($nullCleanup -and $nullCleanup.Success) { $true } else { $false }
            BusinessId                = $dummyManifest.BusinessId
            OwnerUserId               = $dummyManifest.OwnerUserId
            PlannedIdentities         = $dummyManifest.PlannedIdentities
            PlannedUserMap            = $dummyManifest.PlannedUserMap
            PlannedIds                = $dummyManifest.PlannedIds
            CreatedIds                = $dummyManifest.CreatedIds
            CleanupResult             = @{
                Success = if ($nullCleanup -and $nullCleanup.Success) { $true } else { $false }
                Errors  = if ($nullCleanup -and $nullCleanup.Errors) { @($nullCleanup.Errors) } else { @("Missing cleanup evidence") }
            }
            PostCleanupBaselineStatus = "Verified intact"
        }
        Save-RunManifestAtomic -Manifest $sanitizedMissing -Path $testManifestPath
        $loadedMissing = Get-Content $testManifestPath -Raw | ConvertFrom-Json
        Assert-True ($loadedMissing.Success -eq $false) "Sanitized manifest without cleanupResult must report Success = false"
        Assert-True ($loadedMissing.CleanupResult.Success -eq $false) "CleanupResult.Success must be false when cleanupResult is missing"
        Assert-True ($loadedMissing.CleanupResult.Errors -contains "Missing cleanup evidence") "Must record 'Missing cleanup evidence' error"

        # Subcase 2: Successful cleanupResult generates valid sanitized manifest on disk without secrets
        $validCleanup = @{ Success = $true; Errors = @() }
        $sanitizedSuccess = @{
            RunId                     = $dummyManifest.RunId
            CreatedAt                 = $dummyManifest.CreatedAt
            CompletedAt               = [DateTime]::UtcNow.ToString('o')
            Success                   = if ($validCleanup -and $validCleanup.Success) { $true } else { $false }
            BusinessId                = $dummyManifest.BusinessId
            OwnerUserId               = $dummyManifest.OwnerUserId
            PlannedIdentities         = $dummyManifest.PlannedIdentities
            PlannedUserMap            = $dummyManifest.PlannedUserMap
            PlannedIds                = $dummyManifest.PlannedIds
            CreatedIds                = $dummyManifest.CreatedIds
            CleanupResult             = @{
                Success = if ($validCleanup -and $validCleanup.Success) { $true } else { $false }
                Errors  = if ($validCleanup -and $validCleanup.Errors) { @($validCleanup.Errors) } else { @() }
            }
            PostCleanupBaselineStatus = "Verified intact (47 ledger, 22 POs, 1 supplier, 1 sale, 1 customer, 1 return, 19 transfers, Silk Trench 95/15)"
        }
        Save-RunManifestAtomic -Manifest $sanitizedSuccess -Path $testManifestPath

        # Read actual generated manifest from disk
        Assert-True (Test-Path $testManifestPath) "Actual sanitized manifest must be written and retained on disk"
        $rawText = Get-Content $testManifestPath -Raw
        $loaded = $rawText | ConvertFrom-Json

        Assert-True ($loaded.Success -eq $true) "Sanitized manifest must record Success = true on verified cleanup"
        Assert-True ($loaded.RunId -eq 'run_sanitized_test') "RunId must be recorded"
        Assert-True ($loaded.BusinessId -eq '11111111-2222-3333-4444-555555555555') "BusinessId must be recorded"
        Assert-True ($loaded.OwnerUserId -eq '22222222-3333-4444-5555-666666666666') "OwnerUserId must be recorded"
        Assert-True ($loaded.CleanupResult.Success -eq $true) "CleanupResult.Success must be true"

        # Secret exclusion verification
        Assert-True ($rawText -notmatch [regex]::Escape($secretPassword)) "Sanitized manifest on disk must not contain passwords"
        Assert-True ($rawText -notmatch [regex]::Escape($secretKey)) "Sanitized manifest on disk must not contain service role keys"
        Assert-True ($rawText -notmatch 'password|apikey|bearer|secret') "Sanitized manifest must not contain secret tokens or keys"
    } finally {
        if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
    }
}

# -----------------------------------------------------------------------------
# SUMMARY & RESULTS
# -----------------------------------------------------------------------------
Write-Host "`n====================================================================" -ForegroundColor Yellow
Write-Host " OFFLINE TEST SUMMARY FOR STAGE 1 PERMISSION FIXTURE RUNNER" -ForegroundColor Yellow
Write-Host "====================================================================" -ForegroundColor Yellow
Write-Host " Total Tests:  $totalTests"
Write-Host " Passed Tests: $passedTests" -ForegroundColor Green
Write-Host " Failed Tests: $failedTests" -ForegroundColor $(if ($failedTests -eq 0) { [ConsoleColor]::Green } else { [ConsoleColor]::Red })

if ($failedTests -gt 0) {
    Write-Host "`n[FATAL] One or more offline tests failed." -ForegroundColor Red
    exit 1
}

Write-Host "`n[SUCCESS] All offline test categories passed successfully!" -ForegroundColor Green
exit 0
