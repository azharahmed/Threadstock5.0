# ==============================================================================
# ThreadStock 5.0 - Stage 1 Authorization Fixture & Verification Runner
# Target: Genuine Authenticated HTTP Verification for Remaining 5 Personas
#
# STRICT OPERATIONAL SAFETY INVARIANTS:
# 1. Local-only Docker Supabase execution. Enforces loopback port 55321.
# 2. Imports and reuses Resolve-DockerTarget and Test-DockerEndpointLocality from apply_migration_066_local.ps1.
# 3. DEFAULT MODE IS DRY-RUN / NO-OP. Requires explicit -Execute switch to run.
# 4. Standalone cleanup also requires explicit -ExecuteCleanup switch.
# 5. Dedicated ephemeral business owned by dedicated ephemeral owner.
#    Test members NEVER own the tenant.
# 6. Ephemeral auth users created exclusively via Admin Auth API (zero direct auth.users SQL).
# 7. Uses publishable key for password login and RPC calls; service role key exclusively for Admin API.
# 8. Shared HTTP wrapper disables redirects, captures exact HTTP status, parses JSON.
# 9. Minimal data: exactly 1 draft transfer, 1 line, quantity 2.
# 10. Zero inventory balances, zero ledger rows, zero financial or stock movements.
# 11. Run manifest persisted atomically to disk tracking all planned and created IDs.
# 12. Full residual checks across ALL created entity types.
# 13. Asserts protected shared pilot baselines before and after execution.
#
# PROCESS TERMINATION NOTICE:
# Abrupt process termination (e.g. SIGKILL, power loss) bypasses PowerShell's finally block.
# Any interrupted run must be recovered using the persisted manifest:
#   .\tool\verify_transfers_stage1_permission_matrix.ps1 -CleanupManifestPath <path> -ExecuteCleanup
# ==============================================================================

[CmdletBinding()]
param(
    [switch]$Execute,
    [switch]$ExecuteCleanup,
    [switch]$SourceOnly,
    [string]$CleanupManifestPath,
    [string]$ContainerName = 'supabase_db_threadstock',
    [string]$Database = 'postgres',
    [string]$User = 'postgres'
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Net.Http
$root = Split-Path -Parent $PSScriptRoot

# -----------------------------------------------------------------------------
# PROTECTED ENTITY BASELINE CONSTANTS
# -----------------------------------------------------------------------------
$kEnforcedPort = 55321
$kEnforcedHost = '127.0.0.1'
$kPilotBusinessId = '11111111-1111-1111-1111-111111111111'
$kRivalBusinessId = '99999999-9999-9999-9999-999999999999'
$kSilkTrenchBusinessId = '88889999-aaaa-bbbb-cccc-179198600006'
$kSilkTrenchVariantId  = 'dddd9999-eeee-ffff-0000-179198600006'
$kSilkTrenchLocationId = 'aaaa9999-bbbb-cccc-dddd-179198600006'

# Protected shared user IDs
$kProtectedUserIds = @(
    'b5859677-b28c-4154-8f10-444b2232770c', # owner@pilot.local
    '2983b54b-ef61-47b5-929d-a24d78cec5fa', # cashier@pilot.local
    '331e8d2b-d28f-4e3f-a9d9-07900fc4f97c', # rival@pilot.local
    'd441f230-7e8f-4cd0-a1a0-60634db22fda'  # disposable.profile.test@pilot.local
)

$manifestDir = Join-Path $root 'tool\manifests'

$isSourceOnly = $SourceOnly.IsPresent

# -----------------------------------------------------------------------------
# IMPORT REVIEWED CONTROLLER FUNCTIONS BEHIND SOURCE-ONLY GUARD
# -----------------------------------------------------------------------------
$controllerPath = Join-Path $root 'tool\apply_migration_066_local.ps1'
if (Test-Path $controllerPath) {
    . { . $controllerPath -SourceOnly }
    $SourceOnly = $isSourceOnly
}

$script:dockerTargetArgs = @()

function Write-Step {
    param([string]$Text, [ConsoleColor]$Color = [ConsoleColor]::Cyan)
    Write-Host "`n[$([DateTime]::Now.ToString('HH:mm:ss'))] $Text" -ForegroundColor $Color
}

function Test-EndpointSafety {
    param([string]$EndpointUrl)
    if ([string]::IsNullOrWhiteSpace($EndpointUrl)) {
        throw "SECURITY HALT: Empty endpoint URL."
    }
    $uri = [System.Uri]$EndpointUrl
    if ($uri.Scheme -ne 'http' -and $uri.Scheme -ne 'https') {
        throw "SECURITY HALT: Invalid endpoint scheme [$($uri.Scheme)]. Only HTTP/HTTPS permitted."
    }
    $hostLower = $uri.DnsSafeHost.ToLowerInvariant()
    if ($hostLower -ne '127.0.0.1' -and $hostLower -ne 'localhost') {
        throw "SECURITY HALT: Non-loopback host [$hostLower] rejected. Only local loopback permitted."
    }
    if ($uri.Port -ne $kEnforcedPort) {
        throw "SECURITY HALT: Port [$($uri.Port)] rejected. Permitted local port is strictly $kEnforcedPort."
    }
    if (-not [string]::IsNullOrEmpty($uri.UserInfo)) {
        throw "SECURITY HALT: Embedded URL credentials strictly forbidden."
    }
    return $true
}

function Assert-TargetContainerIdentity {
    param(
        [string[]]$DockerArgs,
        [string]$TargetContainer,
        [scriptblock]$DockerInvoker = $null
    )
    $inspectCmd = {
        param($fmt)
        if ($DockerInvoker) {
            & $DockerInvoker $DockerArgs $TargetContainer $fmt
        } else {
            (& docker @($DockerArgs + @('inspect', $TargetContainer, '--format', $fmt)) 2>&1 | Out-String).Trim()
        }
    }

    $imageName = (& $inspectCmd '{{.Config.Image}}').ToLower()
    if ([string]::IsNullOrWhiteSpace($imageName)) {
        throw "SECURITY HALT: Docker container [$TargetContainer] not running or inspection failed."
    }
    if ($imageName -notlike '*supabase/postgres*') {
        throw "SECURITY HALT: Target container image [$imageName] is not a Supabase Postgres image."
    }

    $labelsJson = & $inspectCmd '{{json .Config.Labels}}'
    $labelsObj = $labelsJson | ConvertFrom-Json
    $projectLabel = $labelsObj.'com.supabase.cli.project'
    if ($projectLabel) { $projectLabel = $projectLabel.ToString().Trim().ToLower() }
    if ($projectLabel -ne 'threadstock') {
        throw "SECURITY HALT: Container project label [$projectLabel] does not match 'threadstock'."
    }
    return $true
}

function Invoke-SafeHttpRequest {
    param(
        [string]$Method,
        [string]$Uri,
        [hashtable]$Headers = @{},
        [string]$Body = $null,
        [System.Net.Http.HttpMessageHandler]$CustomHandler = $null,
        [scriptblock]$MockHandler = $null
    )
    if ($MockHandler) {
        return & $MockHandler $Method $Uri $Headers $Body
    }

    Test-EndpointSafety $Uri | Out-Null

    $handler = if ($CustomHandler) { $CustomHandler } else {
        $h = [System.Net.Http.HttpClientHandler]::new()
        $h.AllowAutoRedirect = $false
        $h
    }
    $client = [System.Net.Http.HttpClient]::new($handler)

    $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::$Method, $Uri)
    foreach ($k in $Headers.Keys) {
        if ($k -eq 'Content-Type') {
            # Handled in StringContent
        } else {
            $request.Headers.TryAddWithoutValidation($k, [string]$Headers[$k]) | Out-Null
        }
    }
    if ($Body) {
        $request.Content = [System.Net.Http.StringContent]::new($Body, [System.Text.Encoding]::UTF8, 'application/json')
    }

    try {
        $response = $client.SendAsync($request).GetAwaiter().GetResult()
        $statusCode = [int]$response.StatusCode

        if ($response.Headers.Location -or ($statusCode -ge 300 -and $statusCode -lt 400)) {
            $loc = if ($response.Headers.Location) { $response.Headers.Location.ToString() } else { 'unknown' }
            throw "SECURITY HALT: Redirect response (HTTP $statusCode to $loc) is forbidden. Redirects are treated as failures."
        }

        $rawContent = if ($response.Content) { $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() } else { '' }

        $parsedJson = $null
        if (-not [string]::IsNullOrWhiteSpace($rawContent)) {
            try {
                $parsedJson = $rawContent | ConvertFrom-Json
            } catch {
                # Non-JSON content
            }
        }

        return @{
            StatusCode = $statusCode
            RawContent = $rawContent
            Json       = $parsedJson
            IsSuccess  = ($statusCode -ge 200 -and $statusCode -lt 300)
        }
    } finally {
        $client.Dispose()
        $handler.Dispose()
    }
}

function Get-SupabaseCredentials {
    param(
        [string]$ConfigPath,
        [switch]$RequireServiceRole
    )
    # 1. Publishable Key and URL from supported config/supabase.local.json
    if (-not (Test-Path $ConfigPath)) {
        throw "Configuration file not found at: $ConfigPath"
    }
    $cfgContent = Get-Content $ConfigPath -Raw | ConvertFrom-Json
    $url = $cfgContent.SUPABASE_URL
    $publishableKey = $cfgContent.SUPABASE_PUBLISHABLE_KEY

    if ([string]::IsNullOrWhiteSpace($url) -or [string]::IsNullOrWhiteSpace($publishableKey)) {
        throw "Invalid configuration in $($ConfigPath): SUPABASE_URL or SUPABASE_PUBLISHABLE_KEY missing."
    }

    # 2. Service Role Key loaded strictly from environment or server-only config (never from Flutter client config)
    $serviceRoleKey = $env:SUPABASE_SERVICE_ROLE_KEY
    if ([string]::IsNullOrWhiteSpace($serviceRoleKey)) {
        $serviceCfg = Join-Path (Split-Path -Parent $ConfigPath) 'supabase.service.json'
        if (Test-Path $serviceCfg) {
            $sJson = Get-Content $serviceCfg -Raw | ConvertFrom-Json
            $serviceRoleKey = $sJson.SUPABASE_SERVICE_ROLE_KEY
        }
    }

    if ($RequireServiceRole -and [string]::IsNullOrWhiteSpace($serviceRoleKey)) {
        throw "SECURITY HALT: SUPABASE_SERVICE_ROLE_KEY not configured. Set environment variable SUPABASE_SERVICE_ROLE_KEY or add to config/supabase.service.json."
    }

    return @{
        Url            = $url.Trim()
        PublishableKey = $publishableKey.Trim()
        ServiceRoleKey = if ($serviceRoleKey) { $serviceRoleKey.Trim() } else { $null }
    }
}

function Invoke-RunnerPsql {
    param(
        [string]$Sql,
        [string[]]$DockerArgs = $script:dockerTargetArgs,
        [string]$TargetContainer = $ContainerName,
        [string]$TargetDb = $Database,
        [string]$TargetUser = $User
    )
    $allArgs = $DockerArgs + @('exec', '-i', $TargetContainer, 'psql', '-U', $TargetUser, '-d', $TargetDb, '-X', '-v', 'ON_ERROR_STOP=1', '-t', '-A')
    $out = $Sql | & docker @allArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "psql query failed: $out`nSQL was: $Sql"
    }
    return ($out | Out-String).Trim()
}

function Assert-PilotBaseline {
    param([string]$Phase, [scriptblock]$SqlInvoker = { param($s) Invoke-RunnerPsql $s })
    Write-Host "   Asserting protected pilot baseline ($Phase)..." -ForegroundColor DarkGray
    $tc = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.stock_transfers WHERE business_id = '$kPilotBusinessId';"
    if ([int]$tc -ne 19) { throw "SAFETY HALT: stock_transfers count ($tc) != 19 ($Phase)!" }

    $ilc = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.inventory_ledger WHERE business_id = '$kPilotBusinessId';"
    if ([int]$ilc -ne 47) { throw "SAFETY HALT: inventory_ledger count ($ilc) != 47 ($Phase)!" }

    $poc = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.purchase_orders WHERE business_id = '$kPilotBusinessId';"
    if ([int]$poc -ne 22) { throw "SAFETY HALT: purchase_orders count ($poc) != 22 ($Phase)!" }

    $sc = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.suppliers WHERE business_id = '$kPilotBusinessId';"
    if ([int]$sc -ne 1) { throw "SAFETY HALT: suppliers count ($sc) != 1 ($Phase)!" }

    $slc = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.sales WHERE business_id = '$kPilotBusinessId';"
    if ([int]$slc -ne 1) { throw "SAFETY HALT: sales count ($slc) != 1 ($Phase)!" }

    $cc = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.customers WHERE business_id = '$kPilotBusinessId';"
    if ([int]$cc -ne 1) { throw "SAFETY HALT: customers count ($cc) != 1 ($Phase)!" }

    $src = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.sale_returns WHERE business_id = '$kPilotBusinessId';"
    if ([int]$src -ne 1) { throw "SAFETY HALT: sale_returns count ($src) != 1 ($Phase)!" }

    $stBalance = & $SqlInvoker "SELECT available_qty || ':' || damaged_qty FROM public.inventory_balances WHERE business_id = '$kSilkTrenchBusinessId' AND variant_id = '$kSilkTrenchVariantId' AND location_id = '$kSilkTrenchLocationId';"
    if ($stBalance -ne '95:15') { throw "SAFETY HALT: Silk Trench balance ($stBalance) != 95:15 ($Phase)!" }
    Write-Host "   [PASS] Pilot baseline intact: 47 ledger, 22 POs, 1 supplier, 1 sale, 1 customer, 1 return, 19 transfers, Silk Trench (95/15)." -ForegroundColor Green
}

function Save-RunManifestAtomic {
    param(
        [hashtable]$Manifest,
        [string]$Path
    )
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmpPath = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
    $bakPath = "$Path.bak"
    $json = $Manifest | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($tmpPath, $json, [System.Text.Encoding]::UTF8)

    try {
        if (Test-Path $Path) {
            # Atomic same-volume replacement; preserves previous file if replacement fails
            [System.IO.File]::Replace($tmpPath, $Path, $bakPath, $true)
            if (Test-Path $bakPath) { Remove-Item $bakPath -Force -ErrorAction SilentlyContinue }
        } else {
            [System.IO.File]::Move($tmpPath, $Path)
        }
    } catch {
        if (Test-Path $tmpPath) { Remove-Item $tmpPath -Force -ErrorAction SilentlyContinue }
        throw "Failed to atomically save manifest: $_"
    }
}

function Validate-GuidString {
    param([string]$GuidStr)
    $parsed = [Guid]::Empty
    return [Guid]::TryParse($GuidStr, [ref]$parsed)
}

function Validate-RunManifest {
    param([hashtable]$Manifest)

    if (-not $Manifest.RunId -or $Manifest.RunId -notmatch '^[a-zA-Z0-9_\-]+$') {
        throw "MANIFEST REJECTED: Invalid or missing RunId."
    }

    # Protected exclusions
    $protectedIds = @($kPilotBusinessId, $kRivalBusinessId, $kSilkTrenchBusinessId, $kSilkTrenchVariantId, $kSilkTrenchLocationId) + $kProtectedUserIds

    # Helper to validate a GUID and ensure it's not protected
    $assertValidId = {
        param([string]$Id, [string]$Field)
        if (-not (Validate-GuidString $Id)) {
            throw "MANIFEST REJECTED: $Field [$Id] is not a valid UUID."
        }
        if ($protectedIds -contains $Id) {
            throw "MANIFEST REJECTED: $Field targets a protected entity."
        }
    }

    # Helper to assert consistency
    $assertMatch = {
        param([string]$Planned, [string]$Created, [string]$Field)
        if ($Planned -and $Created -and $Planned -ne $Created) {
            throw "MANIFEST REJECTED: Inconsistent planned/created identity for $Field (Planned=[$Planned], Created=[$Created])."
        }
    }

    # Validate Business & Owner
    if ($Manifest.BusinessId) { & $assertValidId $Manifest.BusinessId "BusinessId" }
    if ($Manifest.OwnerUserId) { & $assertValidId $Manifest.OwnerUserId "OwnerUserId" }
    if ($Manifest.BusinessId -and -not $Manifest.OwnerUserId) {
        throw "MANIFEST REJECTED: Inconsistent manifest - BusinessId present but OwnerUserId is missing."
    }

    # Validate PlannedIds
    if ($Manifest.PlannedIds) {
        $p = $Manifest.PlannedIds
        if ($p.BusinessId) { & $assertValidId $p.BusinessId "PlannedIds.BusinessId" }
        if ($p.OwnerUserId) { & $assertValidId $p.OwnerUserId "PlannedIds.OwnerUserId" }
        if ($p.ProductId) { & $assertValidId $p.ProductId "PlannedIds.ProductId" }
        if ($p.VariantId) { & $assertValidId $p.VariantId "PlannedIds.VariantId" }
        if ($p.TransferId) { & $assertValidId $p.TransferId "PlannedIds.TransferId" }
        if ($p.TransferLineId) { & $assertValidId $p.TransferLineId "PlannedIds.TransferLineId" }
        if ($p.LocationIds) {
            foreach ($lid in $p.LocationIds) { if ($lid) { & $assertValidId $lid "PlannedIds.LocationId" } }
        }
        if ($p.RoleIds) {
            foreach ($rid in $p.RoleIds) { if ($rid) { & $assertValidId $rid "PlannedIds.RoleId" } }
        }

        # Cross-validate Planned vs Manifest top-level
        & $assertMatch $p.BusinessId $Manifest.BusinessId "BusinessId"
        & $assertMatch $p.OwnerUserId $Manifest.OwnerUserId "OwnerUserId"
    }

    # Validate CreatedIds
    if ($Manifest.CreatedIds) {
        $c = $Manifest.CreatedIds
        if ($c.AuthUserIds) {
            foreach ($uid in $c.AuthUserIds) { if ($uid) { & $assertValidId $uid "CreatedIds.AuthUserId" } }
        }
        if ($c.LocationIds) {
            foreach ($lid in $c.LocationIds) { if ($lid) { & $assertValidId $lid "CreatedIds.LocationId" } }
        }
        if ($c.RoleIds) {
            foreach ($rid in $c.RoleIds) { if ($rid) { & $assertValidId $rid "CreatedIds.RoleId" } }
        }
        if ($c.TeamMemberIds) {
            foreach ($tmid in $c.TeamMemberIds) { if ($tmid) { & $assertValidId $tmid "CreatedIds.TeamMemberId" } }
        }
        if ($c.MembershipIds) {
            foreach ($mid in $c.MembershipIds) { if ($mid) { & $assertValidId $mid "CreatedIds.MembershipId" } }
        }
        if ($c.ProductId) { & $assertValidId $c.ProductId "CreatedIds.ProductId" }
        if ($c.VariantId) { & $assertValidId $c.VariantId "CreatedIds.VariantId" }
        if ($c.TransferId) { & $assertValidId $c.TransferId "CreatedIds.TransferId" }
        if ($c.TransferLineId) { & $assertValidId $c.TransferLineId "CreatedIds.TransferLineId" }

        # Cross-validate Planned vs Created
        if ($Manifest.PlannedIds) {
            & $assertMatch $Manifest.PlannedIds.ProductId $c.ProductId "ProductId"
            & $assertMatch $Manifest.PlannedIds.VariantId $c.VariantId "VariantId"
            & $assertMatch $Manifest.PlannedIds.TransferId $c.TransferId "TransferId"
            & $assertMatch $Manifest.PlannedIds.TransferLineId $c.TransferLineId "TransferLineId"

            if ($Manifest.PlannedIds.LocationIds -and $c.LocationIds) {
                foreach ($plid in $Manifest.PlannedIds.LocationIds) {
                    if ($plid -and $c.LocationIds -notcontains $plid) {
                        throw "MANIFEST REJECTED: Inconsistent planned/created identity for LocationId [$plid]."
                    }
                }
            }
            if ($Manifest.PlannedIds.RoleIds -and $c.RoleIds) {
                foreach ($prid in $Manifest.PlannedIds.RoleIds) {
                    if ($prid -and $c.RoleIds -notcontains $prid) {
                        throw "MANIFEST REJECTED: Inconsistent planned/created identity for RoleId [$prid]."
                    }
                }
            }
        }
    }

    return $true
}

function Invoke-ReconcileAuthUser {
    param(
        [string]$Email,
        [string]$RunId,
        [string]$EndpointUrl,
        [string]$ServiceRoleKey,
        [scriptblock]$HttpInvoker = $null,
        [int]$PerPage = 50
    )
    $page = 1
    $expectedMarker = "stage1_fixture_$RunId"

    while ($true) {
        $listUrl = "$EndpointUrl/auth/v1/admin/users?page=$page&per_page=$PerPage"
        $headers = @{
            'apikey'        = $ServiceRoleKey
            'Authorization' = "Bearer $ServiceRoleKey"
        }

        $resp = if ($HttpInvoker) {
            & $HttpInvoker 'GET' $listUrl $headers $null
        } else {
            Invoke-SafeHttpRequest -Method 'GET' -Uri $listUrl -Headers $headers
        }

        if (-not $resp.IsSuccess -or -not $resp.Json -or $null -eq $resp.Json.users) {
            throw "Admin list users failed on page $($page): HTTP $($resp.StatusCode) ($($resp.RawContent))"
        }

        $users = $resp.Json.users
        if ($users.Count -eq 0) {
            break
        }

        foreach ($u in $users) {
            if ($u.email -eq $Email) {
                # Verify exact run provenance via server-controlled app_metadata
                $meta = $u.app_metadata
                $uRunId = if ($meta) { $meta.run_id } else { $null }
                $uMarker = if ($meta) { $meta.run_marker } else { $null }

                if ($uRunId -eq $RunId -and $uMarker -eq $expectedMarker) {
                    return $u.id
                } else {
                    Write-Host "   [WARN] Account with email [$Email] exists but belongs to run [$uRunId] (marker: [$uMarker]), expected [$RunId]. Rejecting adoption." -ForegroundColor Yellow
                    return $null
                }
            }
        }

        if ($users.Count -lt $PerPage) {
            break
        }
        $page++
    }
    return $null
}

function Assert-PersonaPreconditions {
    param(
        [string]$BusinessId,
        [string]$UserId,
        [string]$ExpectedMembershipStatus,
        [string]$ExpectedTeamStatus,
        [string[]]$ExpectedRolePermissions,
        [bool]$ExpectedView,
        [bool]$ExpectedManage,
        [bool]$ExpectedInventoryView,
        [scriptblock]$SqlInvoker = { param($s) Invoke-RunnerPsql $s }
    )
    if (-not (Validate-GuidString $BusinessId)) { throw "PRECONDITION FAILED: Invalid BusinessId [$BusinessId]" }
    if (-not (Validate-GuidString $UserId)) { throw "PRECONDITION FAILED: Invalid UserId [$UserId]" }

    # 1. Administrative inspection (as superuser) for fixture structure, status, assigned perms
    $adminSql = @"
SELECT
    CAST(b.owner_user_id = tm.user_id AS text) AS is_owner,
    m.status AS membership_status,
    tm.status AS team_status,
    (SELECT string_agg(p.code, ',' ORDER BY p.code) FROM public.role_permissions rp JOIN public.permissions p ON p.id = rp.permission_id WHERE rp.role_id = tm.role_id) AS assigned_perms
FROM public.team_members tm
JOIN public.businesses b ON b.id = tm.business_id
JOIN public.memberships m ON m.business_id = tm.business_id AND m.user_id = tm.user_id
WHERE tm.business_id = '$BusinessId' AND tm.user_id = '$UserId';
"@
    $adminRes = & $SqlInvoker $adminSql
    if ([string]::IsNullOrWhiteSpace($adminRes)) {
        throw "PRECONDITION FAILED: Missing administrative precondition row for persona [$UserId] in business [$BusinessId]."
    }
    $adminLines = @($adminRes -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($adminLines.Count -eq 0) {
        throw "PRECONDITION FAILED: Missing administrative precondition row for persona [$UserId] in business [$BusinessId]."
    }
    if ($adminLines.Count -gt 1) {
        throw "PRECONDITION FAILED: Multiple administrative precondition rows ($($adminLines.Count)) returned for persona [$UserId] in business [$BusinessId]."
    }
    $adminParts = @($adminLines[0] -split '\|' | ForEach-Object { $_.Trim() })
    if ($adminParts.Count -lt 4) {
        throw "PRECONDITION FAILED: Malformed administrative precondition row: [$($adminLines[0])]."
    }

    $isOwner = ($adminParts[0] -eq 'true' -or $adminParts[0] -eq 't')
    $memStatus = $adminParts[1]
    $teamStatus = $adminParts[2]
    $assignedPerms = if ($adminParts[3]) { ($adminParts[3] -split ',' | ForEach-Object { $_.Trim() }) } else { @() }

    if ($isOwner) {
        throw "PRECONDITION FAILED: Tested persona [$UserId] is owner of business [$BusinessId]. Test members must NOT own the tenant."
    }
    if ($memStatus -ne $ExpectedMembershipStatus) {
        throw "PRECONDITION FAILED: Membership status [$memStatus] != expected [$ExpectedMembershipStatus]."
    }
    if ($teamStatus -ne $ExpectedTeamStatus) {
        throw "PRECONDITION FAILED: Team status [$teamStatus] != expected [$ExpectedTeamStatus]."
    }
    if ($ExpectedRolePermissions) {
        $expSorted = ($ExpectedRolePermissions | Sort-Object) -join ','
        $actSorted = ($assignedPerms | Sort-Object) -join ','
        if ($expSorted -ne $actSorted) {
            throw "PRECONDITION FAILED: Assigned role permissions [$actSorted] != expected [$expSorted]."
        }
    }

    # 2. Transaction-local persona claims check (does NOT read team_members or memberships under RLS)
    $personaSql = @"
BEGIN READ ONLY;
SET LOCAL ROLE authenticated;
SET LOCAL "request.jwt.claim.sub" = '$UserId';
SET LOCAL "request.jwt.claim.role" = 'authenticated';
SET LOCAL "request.jwt.claims" = '{"sub":"$UserId","role":"authenticated"}';

SELECT
    CAST(auth.uid() AS text) AS current_auth_uid,
    CAST(public.has_business_permission('$BusinessId', 'transfers.view') AS text) AS eff_transfers_view,
    CAST(public.has_business_permission('$BusinessId', 'transfers.manage') AS text) AS eff_transfers_manage,
    CAST(public.has_business_permission('$BusinessId', 'inventory.view') AS text) AS eff_inventory_view;

ROLLBACK;
"@
    $personaRes = & $SqlInvoker $personaSql
    if ([string]::IsNullOrWhiteSpace($personaRes)) {
        throw "PRECONDITION FAILED: Missing persona permission evaluation row for [$UserId]."
    }
    $personaLines = @($personaRes -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^(BEGIN|SET|ROLLBACK)' })
    if ($personaLines.Count -eq 0) {
        throw "PRECONDITION FAILED: Missing persona permission evaluation row for [$UserId]."
    }
    if ($personaLines.Count -gt 1) {
        throw "PRECONDITION FAILED: Multiple persona permission rows ($($personaLines.Count)) returned for [$UserId]."
    }
    $personaParts = @($personaLines[0] -split '\|' | ForEach-Object { $_.Trim() })
    if ($personaParts.Count -lt 4) {
        throw "PRECONDITION FAILED: Malformed persona permission row returned: [$($personaLines[0])]."
    }

    $authUid = $personaParts[0]
    $effView = ($personaParts[1] -eq 'true' -or $personaParts[1] -eq 't')
    $effManage = ($personaParts[2] -eq 'true' -or $personaParts[2] -eq 't')
    $effInvView = ($personaParts[3] -eq 'true' -or $personaParts[3] -eq 't')

    if ($authUid -ne $UserId) {
        throw "PRECONDITION FAILED: auth.uid() [$authUid] does not match tested persona [$UserId]."
    }
    if ($effView -ne $ExpectedView) {
        throw "PRECONDITION FAILED: Effective transfers.view [$effView] != expected [$ExpectedView]."
    }
    if ($effManage -ne $ExpectedManage) {
        throw "PRECONDITION FAILED: Effective transfers.manage [$effManage] != expected [$ExpectedManage]."
    }
    if ($effInvView -ne $ExpectedInventoryView) {
        throw "PRECONDITION FAILED: Effective inventory.view [$effInvView] != expected [$ExpectedInventoryView]."
    }
    return $true
}

function Test-PayloadAssertions {
    param(
        [hashtable]$HttpResult,
        [bool]$ExpectSuccess,
        [string]$ExpectedTransferId,
        [string]$ExpectedTransferNumber,
        [string]$ExpectedSourceLocId,
        [string]$ExpectedSourceLocName,
        [string]$ExpectedDestLocId,
        [string]$ExpectedDestLocName
    )
    if ($ExpectSuccess) {
        if ($HttpResult.StatusCode -ne 200) {
            throw "PAYLOAD ASSERTION FAILED: Expected HTTP 200, got $($HttpResult.StatusCode) ($($HttpResult.RawContent))."
        }
        $list = $HttpResult.Json
        if (-not $list -or $list.Count -ne 1) {
            throw "PAYLOAD ASSERTION FAILED: Expected exactly 1 transfer record in array, got $($list.Count)."
        }
        $t = $list[0]
        if ($t.id -ne $ExpectedTransferId) { throw "PAYLOAD ASSERTION FAILED: Transfer ID mismatch [$($t.id)] != [$ExpectedTransferId]." }
        if ($t.transfer_number -ne $ExpectedTransferNumber) { throw "PAYLOAD ASSERTION FAILED: Transfer number mismatch [$($t.transfer_number)] != [$ExpectedTransferNumber]." }
        if ($t.source_location_id -ne $ExpectedSourceLocId) { throw "PAYLOAD ASSERTION FAILED: Source location ID mismatch [$($t.source_location_id)] != [$ExpectedSourceLocId]." }
        if ($t.source_location_name -ne $ExpectedSourceLocName) { throw "PAYLOAD ASSERTION FAILED: Source location name mismatch [$($t.source_location_name)] != [$ExpectedSourceLocName]." }
        if ($t.destination_location_id -ne $ExpectedDestLocId) { throw "PAYLOAD ASSERTION FAILED: Destination location ID mismatch [$($t.destination_location_id)] != [$ExpectedDestLocId]." }
        if ($t.destination_location_name -ne $ExpectedDestLocName) { throw "PAYLOAD ASSERTION FAILED: Destination location name mismatch [$($t.destination_location_name)] != [$ExpectedDestLocName]." }
        if ($t.status -ne 'draft') { throw "PAYLOAD ASSERTION FAILED: Transfer status [$($t.status)] != expected 'draft'." }
        if ($t.total_items -ne 1) { throw "PAYLOAD ASSERTION FAILED: total_items [$($t.total_items)] != 1." }
        if ($t.total_units -ne 2) { throw "PAYLOAD ASSERTION FAILED: total_units [$($t.total_units)] != 2." }
    } else {
        if ($HttpResult.StatusCode -ne 403) {
            throw "PAYLOAD ASSERTION FAILED: Expected HTTP 403 denial, got $($HttpResult.StatusCode). HTTP 400 is strictly rejected."
        }
        if (-not $HttpResult.Json -or $HttpResult.Json.code -ne '42501') {
            throw "PAYLOAD ASSERTION FAILED: Expected parsed JSON error code '42501', got [$($HttpResult.Json.code)]."
        }
    }
    return $true
}

function Format-RunnerFailureReport {
    param(
        [hashtable]$CleanupResult,
        [string]$PostBaselineError,
        [string]$ExecutionFailure,
        [string]$ManifestPath
    )
    $lines = [System.Collections.Generic.List[string]]::new()
    $hasErrors = $false

    if (-not $CleanupResult -or -not $CleanupResult.Success) {
        $hasErrors = $true
        $lines.Add("CLEANUP FAILURE DETECTED - RECOVERY MANIFEST PRESERVED")
        $lines.Add("Manifest file: $ManifestPath")
        if (-not $CleanupResult) {
            $lines.Add("[CLEANUP ERROR]: Missing cleanup evidence. Cleanup was not executed or returned null.")
        } else {
            foreach ($err in $CleanupResult.Errors) {
                $lines.Add("[CLEANUP ERROR]: $err")
            }
        }
    }

    if ($PostBaselineError) {
        $hasErrors = $true
        $lines.Add("[POST-BASELINE FAILURE]: $PostBaselineError")
    }

    if ($ExecutionFailure) {
        $hasErrors = $true
        $lines.Add("[ORIGINAL TEST FAILURE]: $ExecutionFailure")
    }

    return @{
        HasErrors   = $hasErrors
        ReportLines = $lines
    }
}

function Invoke-DependencyOrderedCleanup {
    param(
        [hashtable]$Manifest,
        [string]$ServiceRoleKey,
        [string]$EndpointUrl,
        [string]$ManifestPath = $null,
        [scriptblock]$SqlInvoker = { param($s) Invoke-RunnerPsql $s },
        [scriptblock]$AuthDeleter = $null,
        [scriptblock]$HttpInvoker = $null
    )
    Validate-RunManifest $Manifest | Out-Null
    $runId = $Manifest.RunId
    $cleanupErrors = [System.Collections.Generic.List[string]]::new()

    Write-Step "Executing verified dependency-ordered cleanup for Run ID [$runId]..." -Color Yellow

    # Reconcile unrecorded planned identities if any exist
    if ($Manifest.PlannedIdentities -and $Manifest.PlannedIdentities.Count -gt 0 -and $ServiceRoleKey -and $EndpointUrl) {
        $reconciledAny = $false
        foreach ($pIdEntry in $Manifest.PlannedIdentities) {
            $pEmail = if ($pIdEntry -is [hashtable] -or $pIdEntry -is [System.Collections.IDictionary]) {
                if ($pIdEntry.ContainsKey('Email')) { $pIdEntry['Email'] } else { $null }
            } elseif ($pIdEntry.PSObject.Properties['Email']) {
                $pIdEntry.Email
            } else {
                $pIdEntry.ToString()
            }

            if (-not $pEmail) { continue }

            try {
                $recUid = Invoke-ReconcileAuthUser -Email $pEmail -RunId $runId -EndpointUrl $EndpointUrl -ServiceRoleKey $ServiceRoleKey -HttpInvoker $HttpInvoker
                if ($recUid) {
                    if (-not $Manifest.CreatedIds.AuthUserIds) {
                        $Manifest.CreatedIds.AuthUserIds = @()
                    }
                    if ($Manifest.CreatedIds.AuthUserIds -notcontains $recUid) {
                        $Manifest.CreatedIds.AuthUserIds += $recUid
                        $reconciledAny = $true
                    }
                    # Persist unambiguous association between $recUid and $pEmail before deletion
                    if (-not $Manifest.PlannedUserMap) {
                        $Manifest.PlannedUserMap = @{}
                    }
                    $isMapDict = ($Manifest.PlannedUserMap -is [System.Collections.IDictionary] -or $Manifest.PlannedUserMap -is [hashtable])
                    $existingMapEmail = if ($isMapDict) { $Manifest.PlannedUserMap[$recUid] } elseif ($Manifest.PlannedUserMap.PSObject.Properties[$recUid]) { $Manifest.PlannedUserMap.PSObject.Properties[$recUid].Value } else { $null }
                    if ($existingMapEmail -ne $pEmail) {
                        if ($isMapDict) {
                            $Manifest.PlannedUserMap[$recUid] = $pEmail
                        } else {
                            $Manifest.PlannedUserMap | Add-Member -MemberType NoteProperty -Name $recUid -Value $pEmail -Force
                        }
                        $reconciledAny = $true
                    }
                    # If pIdEntry is an identity object, bind UserId
                    if ($pIdEntry -is [hashtable]) {
                        if ($pIdEntry['UserId'] -ne $recUid) {
                            $pIdEntry['UserId'] = $recUid
                            $reconciledAny = $true
                        }
                    } elseif ($pIdEntry.PSObject.Properties['UserId']) {
                        if ($pIdEntry.UserId -ne $recUid) {
                            $pIdEntry.UserId = $recUid
                            $reconciledAny = $true
                        }
                    }
                }
            } catch {
                # A failed lookup is not proof of absence.
                # Keep unresolved cases as cleanup failures with the manifest retained.
                $cleanupErrors.Add("Failed to reconcile planned auth identity [$pEmail]: $_")
            }
        }
        if ($reconciledAny) {
            if (-not $ManifestPath) {
                $cleanupErrors.Add("CRITICAL: Reconciled auth users cannot be saved because ManifestPath is missing. Halting cleanup before deletion.")
                return @{ Success = $false; Errors = $cleanupErrors }
            }
            try {
                Save-RunManifestAtomic -Manifest $Manifest -Path $ManifestPath
                Write-Host "   [RECOVERY] Persisted reconciled AuthUserIds and UID-to-email mapping to manifest before deletion." -ForegroundColor Yellow
            } catch {
                $cleanupErrors.Add("Failed to persist reconciled manifest: $_")
                return @{ Success = $false; Errors = $cleanupErrors }
            }
        }
    }

    # Handle post-COMMIT crash recovery window: adopt planned IDs if relational transaction committed
    $bId = $Manifest.BusinessId
    $ownerUid = $Manifest.OwnerUserId
    if (-not $bId -and $Manifest.PlannedIds -and $Manifest.PlannedIds.BusinessId) {
        $pBiz = $Manifest.PlannedIds.BusinessId
        $pOwner = if ($ownerUid) { $ownerUid } else { $Manifest.PlannedIds.OwnerUserId }
        if (Validate-GuidString $pBiz) {
            # Verify exact tenant and owner against reviewed seed definition
            $chkPlanned = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.businesses WHERE id = '$pBiz' AND owner_user_id = '$pOwner' AND legal_name = 'Ephemeral Stage1 Test Tenant $runId';"
            if ([int]$chkPlanned -eq 1) {
                $bId = $pBiz
                if (-not $ownerUid) { $ownerUid = $pOwner }
                Write-Host "   [RECOVERY] Relational transaction committed before manifest save. Recovering planned BusinessId [$bId]." -ForegroundColor Yellow

                # Safe reconstruction of exact expected trigger records:
                # 1. Query all roles for the business and validate the exact 7-role set
                $allRolesRaw = & $SqlInvoker "SELECT id, name, CAST(is_system AS text) FROM public.roles WHERE business_id = '$bId';"
                $allRoleLines = @($allRolesRaw -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                
                $expectedSysRoleNames = @('Owner', 'Store Manager', 'Cashier', 'Inventory Staff')
                $expectedCustomRoleMap = @{}
                if ($Manifest.PlannedRoles -and $Manifest.PlannedRoles.Count -eq 3) {
                    foreach ($pr in $Manifest.PlannedRoles) {
                        $expectedCustomRoleMap[$pr.Id] = @{ Name = $pr.Name; IsSystem = "false" }
                    }
                } else {
                    # Fallback to standard planned custom role names based on planned RoleIds and runId
                    $pRoles = @($Manifest.PlannedIds.RoleIds)
                    if ($pRoles.Count -eq 3) {
                        $expectedCustomRoleMap[$pRoles[0]] = @{ Name = "Transfer Viewer $runId"; IsSystem = "false" }
                        $expectedCustomRoleMap[$pRoles[1]] = @{ Name = "Transfer Manager $runId"; IsSystem = "false" }
                        $expectedCustomRoleMap[$pRoles[2]] = @{ Name = "Transfer Specialist $runId"; IsSystem = "false" }
                    }
                }

                $reconstructedSysRoleIds = [System.Collections.Generic.List[string]]::new()
                $reconstructedCustomRoleIds = [System.Collections.Generic.List[string]]::new()
                $seenRoleIds = [System.Collections.Generic.HashSet[string]]::new()
                $seenSysRoleNames = [System.Collections.Generic.HashSet[string]]::new()

                foreach ($line in $allRoleLines) {
                    $parts = @($line -split '\|' | ForEach-Object { $_.Trim() })
                    if ($parts.Count -lt 3) {
                        $cleanupErrors.Add("RECOVERY FAILED: Malformed role record [$line] returned from database.")
                        return @{ Success = $false; Errors = $cleanupErrors }
                    }
                    $rId = $parts[0]
                    $rName = $parts[1]
                    $rIsSys = $parts[2].ToLowerInvariant()

                    if (-not (Validate-GuidString $rId)) {
                        $cleanupErrors.Add("RECOVERY FAILED: Malformed role UUID [$rId] in database.")
                        return @{ Success = $false; Errors = $cleanupErrors }
                    }
                    if ($seenRoleIds.Contains($rId)) {
                        $cleanupErrors.Add("RECOVERY FAILED: Duplicate role ID [$rId] detected in database.")
                        return @{ Success = $false; Errors = $cleanupErrors }
                    }
                    $seenRoleIds.Add($rId) | Out-Null

                    if ($rIsSys -eq 'true') {
                        if ($expectedSysRoleNames -contains $rName) {
                            if ($seenSysRoleNames.Contains($rName)) {
                                $cleanupErrors.Add("RECOVERY FAILED: Duplicate system role [$rName] found for business [$bId].")
                                return @{ Success = $false; Errors = $cleanupErrors }
                            }
                            $seenSysRoleNames.Add($rName) | Out-Null
                            $reconstructedSysRoleIds.Add($rId)
                        } else {
                            $cleanupErrors.Add("RECOVERY FAILED: Unexpected system role [$rName] found for business [$bId].")
                            return @{ Success = $false; Errors = $cleanupErrors }
                        }
                    } elseif ($rIsSys -eq 'false') {
                        if ($expectedCustomRoleMap.ContainsKey($rId)) {
                            $exp = $expectedCustomRoleMap[$rId]
                            if ($rName -ne $exp.Name) {
                                $cleanupErrors.Add("RECOVERY FAILED: Custom role [$rId] name mismatch (got [$rName], expected [$($exp.Name)]).")
                                return @{ Success = $false; Errors = $cleanupErrors }
                            }
                            $reconstructedCustomRoleIds.Add($rId)
                        } else {
                            $cleanupErrors.Add("RECOVERY FAILED: Unexpected custom role ID [$rId] (name: [$rName]) found for business [$bId].")
                            return @{ Success = $false; Errors = $cleanupErrors }
                        }
                    } else {
                        $cleanupErrors.Add("RECOVERY FAILED: Malformed is_system boolean [$rIsSys] for role [$rId].")
                        return @{ Success = $false; Errors = $cleanupErrors }
                    }
                }

                if ($reconstructedSysRoleIds.Count -ne 4) {
                    $cleanupErrors.Add("RECOVERY FAILED: Expected exactly 4 canonical trigger-seeded system roles (Owner, Store Manager, Cashier, Inventory Staff) with is_system=true, found $($reconstructedSysRoleIds.Count).")
                    return @{ Success = $false; Errors = $cleanupErrors }
                }
                if ($reconstructedCustomRoleIds.Count -ne 3) {
                    $cleanupErrors.Add("RECOVERY FAILED: Expected exactly 3 planned custom roles with is_system=false matching planned UUIDs, found $($reconstructedCustomRoleIds.Count).")
                    return @{ Success = $false; Errors = $cleanupErrors }
                }
                if ($seenRoleIds.Count -ne 7) {
                    $cleanupErrors.Add("RECOVERY FAILED: Expected exactly 7 total roles in database for business [$bId], found $($seenRoleIds.Count).")
                    return @{ Success = $false; Errors = $cleanupErrors }
                }

                # 3. Owner membership, team assignment, and seeded permission links
                $ownerMemCount = [int](& $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.memberships WHERE business_id = '$bId' AND user_id = '$ownerUid';")
                $ownerTeamCount = [int](& $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.team_members WHERE business_id = '$bId' AND user_id = '$ownerUid';")
                $sysRolesIn = ($reconstructedSysRoleIds | ForEach-Object { "'$_'" }) -join ','
                $seededPermCount = [int](& $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.role_permissions WHERE role_id IN ($sysRolesIn);")
                if ($ownerMemCount -lt 1 -or $ownerTeamCount -lt 1 -or $seededPermCount -lt 1) {
                    $cleanupErrors.Add("RECOVERY FAILED: Missing owner membership ($ownerMemCount), team assignment ($ownerTeamCount), or seeded permission links ($seededPermCount) for business [$bId].")
                    return @{ Success = $false; Errors = $cleanupErrors }
                }

                # Safe reconstruction of manifest created state
                $Manifest.BusinessId = $bId
                $Manifest.OwnerUserId = $ownerUid
                if (-not $Manifest.CreatedIds) { $Manifest.CreatedIds = @{} }
                
                # All 7 roles are now known
                $all7RoleIds = @($reconstructedSysRoleIds + $reconstructedCustomRoleIds) | Select-Object -Unique
                $Manifest.CreatedIds.RoleIds = @($all7RoleIds)
                
                if ($Manifest.PlannedIds.LocationIds) { $Manifest.CreatedIds.LocationIds = @($Manifest.PlannedIds.LocationIds) }
                if ($Manifest.PlannedIds.ProductId) { $Manifest.CreatedIds.ProductId = $Manifest.PlannedIds.ProductId }
                if ($Manifest.PlannedIds.VariantId) { $Manifest.CreatedIds.VariantId = $Manifest.PlannedIds.VariantId }
                if ($Manifest.PlannedIds.TransferId) { $Manifest.CreatedIds.TransferId = $Manifest.PlannedIds.TransferId }
                if ($Manifest.PlannedIds.TransferLineId) { $Manifest.CreatedIds.TransferLineId = $Manifest.PlannedIds.TransferLineId }
                if (-not $Manifest.CreatedIds.AuthUserIds) { $Manifest.CreatedIds.AuthUserIds = @() }
                if ($ownerUid -and $Manifest.CreatedIds.AuthUserIds -notcontains $ownerUid) {
                    $Manifest.CreatedIds.AuthUserIds += $ownerUid
                }
                if (-not $Manifest.PlannedUserMap) { $Manifest.PlannedUserMap = @{} }
                if ($ownerUid -and $Manifest.PlannedIdentities -and $Manifest.PlannedIdentities.Count -gt 0) {
                    $firstPi = $Manifest.PlannedIdentities[0]
                    $ownerEmail = if ($firstPi -is [hashtable] -or $firstPi -is [System.Collections.IDictionary]) {
                        if ($firstPi.ContainsKey('Email')) { $firstPi['Email'] } else { $null }
                    } elseif ($firstPi.PSObject.Properties['Email']) {
                        $firstPi.Email
                    } else {
                        $firstPi.ToString()
                    }
                    if ($ownerEmail) {
                        if ($Manifest.PlannedUserMap -is [System.Collections.IDictionary] -or $Manifest.PlannedUserMap -is [hashtable]) {
                            $Manifest.PlannedUserMap[$ownerUid] = $ownerEmail
                        } else {
                            $Manifest.PlannedUserMap | Add-Member -MemberType NoteProperty -Name $ownerUid -Value $ownerEmail -Force
                        }
                    }
                }

                # Persist the reconstructed manifest before deletion
                if (-not $ManifestPath) {
                    $cleanupErrors.Add("CRITICAL: Reconstructed manifest cannot be saved because ManifestPath is missing. Halting cleanup before deletion.")
                    return @{ Success = $false; Errors = $cleanupErrors }
                }
                try {
                    Save-RunManifestAtomic -Manifest $Manifest -Path $ManifestPath
                    Write-Host "   [RECOVERY] Persisted reconstructed manifest with 7 roles to [$ManifestPath] before deletion." -ForegroundColor Yellow
                } catch {
                    $cleanupErrors.Add("Failed to persist reconstructed manifest: $_")
                    return @{ Success = $false; Errors = $cleanupErrors }
                }
            }
        }
    }

    # Relational cleanup if business was created / committed
    if ($bId) {
        if (-not (Validate-GuidString $bId)) {
            $cleanupErrors.Add("Invalid BusinessId [$bId]. Halting cleanup.")
            return @{ Success = $false; Errors = $cleanupErrors }
        }

        # 1. Verify exact tenant identity and dedicated owner without loose legal_name LIKE
        $chkBiz = 0
        try {
            $rawChk = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.businesses WHERE id = '$bId' AND owner_user_id = '$ownerUid' AND legal_name = 'Ephemeral Stage1 Test Tenant $runId';"
            [int]::TryParse($rawChk.ToString().Trim(), [ref]$chkBiz) | Out-Null
        } catch {
            $cleanupErrors.Add("Relational inspection error for business [$bId]: $_")
        }
        if ($chkBiz -eq 1) {
            # 2. Check unexpected financial / stock / catalog dependencies BEFORE deleting anything
            $depCheck = & $SqlInvoker "SELECT (SELECT CAST(count(*) AS text) FROM public.inventory_balances WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.inventory_ledger WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.sales WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.purchase_orders WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.suppliers WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.customers WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.sale_returns WHERE business_id = '$bId');"
            $depParts = $depCheck -split '\|' | ForEach-Object { [int]$_.Trim() }
            if ($depParts[0] -gt 0 -or $depParts[1] -gt 0 -or $depParts[2] -gt 0 -or $depParts[3] -gt 0 -or $depParts[4] -gt 0 -or $depParts[5] -gt 0 -or $depParts[6] -gt 0) {
                $cleanupErrors.Add("CRITICAL INVARIANT VIOLATION: Unexpected consequential records exist in business [$bId] (Balances=$($depParts[0]), Ledger=$($depParts[1]), Sales=$($depParts[2]), POs=$($depParts[3]), Suppliers=$($depParts[4]), Customers=$($depParts[5]), Returns=$($depParts[6])). Halting cleanup before any deletion!")
                return @{ Success = $false; Errors = $cleanupErrors }
            }

            # 3. Known ID sets for fixture contents
            $targetLineIds = @($Manifest.CreatedIds.TransferLineId, $Manifest.PlannedIds.TransferLineId) | Where-Object { $_ -and (Validate-GuidString $_) } | Select-Object -Unique
            $lineIn = if ($targetLineIds.Count -gt 0) { ($targetLineIds | ForEach-Object { "'$_'" }) -join ',' } else { "'00000000-0000-0000-0000-000000000000'" }

            $targetTransIds = @($Manifest.CreatedIds.TransferId, $Manifest.PlannedIds.TransferId) | Where-Object { $_ -and (Validate-GuidString $_) } | Select-Object -Unique
            $transIn = if ($targetTransIds.Count -gt 0) { ($targetTransIds | ForEach-Object { "'$_'" }) -join ',' } else { "'00000000-0000-0000-0000-000000000000'" }

            $targetProdIds = @($Manifest.CreatedIds.ProductId, $Manifest.PlannedIds.ProductId) | Where-Object { $_ -and (Validate-GuidString $_) } | Select-Object -Unique
            $prodIn = if ($targetProdIds.Count -gt 0) { ($targetProdIds | ForEach-Object { "'$_'" }) -join ',' } else { "'00000000-0000-0000-0000-000000000000'" }

            $targetVarIds = @($Manifest.CreatedIds.VariantId, $Manifest.PlannedIds.VariantId) | Where-Object { $_ -and (Validate-GuidString $_) } | Select-Object -Unique
            $varIn = if ($targetVarIds.Count -gt 0) { ($targetVarIds | ForEach-Object { "'$_'" }) -join ',' } else { "'00000000-0000-0000-0000-000000000000'" }

            $targetLocIds = @($Manifest.CreatedIds.LocationIds + $Manifest.PlannedIds.LocationIds) | Where-Object { $_ -and (Validate-GuidString $_) } | Select-Object -Unique
            $locIn = if ($targetLocIds.Count -gt 0) { ($targetLocIds | ForEach-Object { "'$_'" }) -join ',' } else { "'00000000-0000-0000-0000-000000000000'" }

            $targetRoleIds = @($Manifest.CreatedIds.RoleIds + $Manifest.PlannedIds.RoleIds) | Where-Object { $_ -and (Validate-GuidString $_) } | Select-Object -Unique
            $roleIn = if ($targetRoleIds.Count -gt 0) { ($targetRoleIds | ForEach-Object { "'$_'" }) -join ',' } else { "'00000000-0000-0000-0000-000000000000'" }

            $targetUserIds = @($Manifest.CreatedIds.AuthUserIds) | Where-Object { $_ -and (Validate-GuidString $_) } | Select-Object -Unique
            $userIn = if ($targetUserIds.Count -gt 0) { ($targetUserIds | ForEach-Object { "'$_'" }) -join ',' } else { "'00000000-0000-0000-0000-000000000000'" }

            # 4. Complete expected fixture contents check: unexpected rows halt cleanup
            $unexpCheck = & $SqlInvoker "SELECT (SELECT CAST(count(*) AS text) FROM public.stock_transfer_lines WHERE business_id = '$bId' AND id NOT IN ($lineIn)) || '|' || (SELECT CAST(count(*) AS text) FROM public.stock_transfers WHERE business_id = '$bId' AND id NOT IN ($transIn)) || '|' || (SELECT CAST(count(*) AS text) FROM public.product_variants pv JOIN public.products p ON pv.product_id = p.id WHERE p.business_id = '$bId' AND pv.id NOT IN ($varIn)) || '|' || (SELECT CAST(count(*) AS text) FROM public.products WHERE business_id = '$bId' AND id NOT IN ($prodIn)) || '|' || (SELECT CAST(count(*) AS text) FROM public.locations WHERE business_id = '$bId' AND id NOT IN ($locIn)) || '|' || (SELECT CAST(count(*) AS text) FROM public.roles WHERE business_id = '$bId' AND id NOT IN ($roleIn)) || '|' || (SELECT CAST(count(*) AS text) FROM public.team_members WHERE business_id = '$bId' AND user_id NOT IN ($userIn)) || '|' || (SELECT CAST(count(*) AS text) FROM public.memberships WHERE business_id = '$bId' AND user_id NOT IN ($userIn));"
            $unexpParts = $unexpCheck -split '\|' | ForEach-Object { [int]$_.Trim() }
            if ($unexpParts[0] -gt 0 -or $unexpParts[1] -gt 0 -or $unexpParts[2] -gt 0 -or $unexpParts[3] -gt 0 -or $unexpParts[4] -gt 0 -or $unexpParts[5] -gt 0 -or $unexpParts[6] -gt 0 -or $unexpParts[7] -gt 0) {
                $cleanupErrors.Add("SAFETY HALT: Unexpected fixture contents detected in business [$bId] (Lines=$($unexpParts[0]), Transfers=$($unexpParts[1]), Variants=$($unexpParts[2]), Products=$($unexpParts[3]), Locations=$($unexpParts[4]), Roles=$($unexpParts[5]), TeamMembers=$($unexpParts[6]), Memberships=$($unexpParts[7])). Halting cleanup before any deletion.")
                return @{ Success = $false; Errors = $cleanupErrors }
            }

            # 5. Verify product ownership for all target variants before deletion
            if ($targetVarIds.Count -gt 0) {
                $varOwnerCount = [int](& $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.product_variants pv JOIN public.products p ON pv.product_id = p.id WHERE p.business_id = '$bId' AND pv.id IN ($varIn);")
                if ($varOwnerCount -ne $targetVarIds.Count) {
                    $cleanupErrors.Add("SECURITY HALT: Target variant ownership mismatch in business [$bId] (expected $($targetVarIds.Count), verified $varOwnerCount). Halting deletion.")
                    return @{ Success = $false; Errors = $cleanupErrors }
                }
            }

            # 6. Perform coherent relational deletion transactionally
            try {
                $txnSql = @"
BEGIN;
DELETE FROM public.stock_transfer_lines WHERE business_id = '$bId' AND id IN ($lineIn);
DELETE FROM public.stock_transfers WHERE business_id = '$bId' AND id IN ($transIn);
DELETE FROM public.product_variants WHERE id IN ($varIn) AND product_id IN (SELECT id FROM public.products WHERE business_id = '$bId');
DELETE FROM public.products WHERE business_id = '$bId' AND id IN ($prodIn);
DELETE FROM public.locations WHERE business_id = '$bId' AND id IN ($locIn);
DELETE FROM public.team_members WHERE business_id = '$bId' AND user_id IN ($userIn);
DELETE FROM public.memberships WHERE business_id = '$bId' AND user_id IN ($userIn);
DELETE FROM public.role_permissions WHERE role_id IN (SELECT id FROM public.roles WHERE business_id = '$bId' AND id IN ($roleIn));
DELETE FROM public.roles WHERE business_id = '$bId' AND id IN ($roleIn);
DELETE FROM public.businesses WHERE id = '$bId';
COMMIT;
"@
                & $SqlInvoker $txnSql | Out-Null
            } catch {
                $cleanupErrors.Add("Transactional relational cleanup error: $_")
            }
        } else {
            # Business already absent (idempotent recovery) or ownership mismatch
            try {
                $anyBizRaw = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.businesses WHERE id = '$bId';"
                $anyBiz = 0
                if ([int]::TryParse($anyBizRaw.ToString().Trim(), [ref]$anyBiz) -and $anyBiz -gt 0) {
                    $cleanupErrors.Add("Business verification failed: Business [$bId] exists but does not match exact ownership/identity for RunId [$runId].")
                }
            } catch {
                $cleanupErrors.Add("Relational verification query error for business [$bId]: $_")
            }
        }
    }

    # 7. Independent auth user cleanup with fail-closed verification
    $targetAuthIds = @($Manifest.CreatedIds.AuthUserIds) | Where-Object { $_ -and (Validate-GuidString $_) } | Select-Object -Unique
    foreach ($uid in $targetAuthIds) {
        try {
            # Inspect owner foreign-key behavior: businesses.owner_user_id has ON DELETE CASCADE.
            # Retain owner auth account while run-owned relational dependencies remain to prevent cascade-deleting unresolved tenant.
            $bCheckId = if ($bId) { $bId } elseif ($Manifest.PlannedIds -and $Manifest.PlannedIds.BusinessId) { $Manifest.PlannedIds.BusinessId } else { $null }
            if ($ownerUid -and $uid -eq $ownerUid -and $bCheckId) {
                $bizCheckSql = "SELECT CAST(count(*) AS text) FROM public.businesses WHERE id = '$bCheckId';"
                $bizCountResult = $null
                $bizInspectionError = $null
                try {
                    $bizCountResult = & $SqlInvoker $bizCheckSql
                } catch {
                    $bizInspectionError = $_.ToString()
                }

                $bizCountStr = if ($bizCountResult) { $bizCountResult.ToString().Trim() } else { "" }
                $bizParsedCount = -1

                if (-not [string]::IsNullOrEmpty($bizInspectionError)) {
                    $cleanupErrors.Add("SECURITY HALT: Retaining owner auth user [$uid] because inspection of business [$bCheckId] threw an exception: $bizInspectionError. Deleting owner would risk cascading tenant deletion.")
                    continue
                }

                if (-not [int]::TryParse($bizCountStr, [ref]$bizParsedCount)) {
                    $cleanupErrors.Add("SECURITY HALT: Retaining owner auth user [$uid] because inspection of business [$bCheckId] returned invalid/malformed count value [$bizCountStr]. Deleting owner would risk cascading tenant deletion.")
                    continue
                }

                if ($bizParsedCount -ne 0) {
                    $cleanupErrors.Add("SECURITY HALT: Retaining owner auth user [$uid] because run-owned business [$bCheckId] still exists in database (count=$bizParsedCount). Deleting owner would cascade-delete unresolved tenant.")
                    continue
                }
            }

            if ($AuthDeleter) {
                & $AuthDeleter $uid
            } elseif ($ServiceRoleKey -and $EndpointUrl) {
                $userUrl = "$EndpointUrl/auth/v1/admin/users/$uid"
                $headers = @{
                    'apikey'        = $ServiceRoleKey
                    'Authorization' = "Bearer $ServiceRoleKey"
                }

                # Admin GET to verify exact UID, planned email and server-controlled run provenance
                $chkResp = if ($HttpInvoker) { & $HttpInvoker 'GET' $userUrl $headers $null } else { Invoke-SafeHttpRequest -Method 'GET' -Uri $userUrl -Headers $headers }
                
                # 404: already absent - idempotent success
                if ($chkResp.StatusCode -eq 404) {
                    continue
                }

                # Successful valid response (HTTP 200 with JSON)
                if ($chkResp.IsSuccess -and $chkResp.Json -and $chkResp.Json.id) {
                    # Verify exact UID
                    if ($chkResp.Json.id -ne $uid) {
                        $cleanupErrors.Add("SECURITY HALT: Auth GET returned id [$($chkResp.Json.id)] != expected UID [$uid]. Skipping deletion.")
                        continue
                    }

                    # Verify planned email - FAIL CLOSED: require PlannedIdentities to exist
                    $userEmail = $chkResp.Json.email
                    if (-not $Manifest.PlannedIdentities -or $Manifest.PlannedIdentities.Count -eq 0) {
                        $cleanupErrors.Add("SECURITY HALT: Auth user [$uid] cannot be deleted because PlannedIdentities is missing or empty. Skipping deletion.")
                        continue
                    }

                    # UID-specific planned identity check:
                    # Require an unambiguous persisted association between the specific UID and its expected email.
                    # An email appearing elsewhere in PlannedIdentities must NOT authorize deletion of this UID.
                    # Missing mapping must retain the user and report cleanup failure.
                    $isAuthorizedForThisUid = $false

                    # 1. Check PlannedIdentities if it contains persona objects mapping UID to email
                    if ($Manifest.PlannedIdentities -and $Manifest.PlannedIdentities.Count -gt 0) {
                        if ($Manifest.PlannedIdentities[0] -is [hashtable] -or $Manifest.PlannedIdentities[0] -is [System.Collections.IDictionary] -or $Manifest.PlannedIdentities[0].PSObject.Properties['Email']) {
                            foreach ($pi in $Manifest.PlannedIdentities) {
                                $piEmail = if ($pi -is [System.Collections.IDictionary] -or $pi -is [hashtable]) {
                                    if ($pi.ContainsKey('Email')) { $pi['Email'] } else { $null }
                                } elseif ($pi.PSObject.Properties['Email']) {
                                    $pi.Email
                                } else { $null }

                                $piUid = if ($pi -is [System.Collections.IDictionary] -or $pi -is [hashtable]) {
                                    if ($pi.ContainsKey('UserId')) { $pi['UserId'] } elseif ($pi.ContainsKey('Id')) { $pi['Id'] } else { $null }
                                } elseif ($pi.PSObject.Properties['UserId']) {
                                    $pi.UserId
                                } elseif ($pi.PSObject.Properties['Id']) {
                                    $pi.Id
                                } else { $null }

                                if ($piUid -and $piUid -eq $uid) {
                                    if ($piEmail -eq $userEmail) {
                                        $isAuthorizedForThisUid = $true
                                        break
                                    } else {
                                        $cleanupErrors.Add("SECURITY HALT: Auth user [$uid] email [$userEmail] does not match planned email [$piEmail] for this UID. Skipping deletion.")
                                        break
                                    }
                                }
                            }
                        }
                    }

                    # 2. Check PlannedUserMap dictionary / object for exact UID -> email mapping
                    if (-not $isAuthorizedForThisUid -and $Manifest.PlannedUserMap) {
                        $mappedEmail = $null
                        if ($Manifest.PlannedUserMap -is [System.Collections.IDictionary] -or $Manifest.PlannedUserMap -is [hashtable]) {
                            if ($Manifest.PlannedUserMap.ContainsKey($uid)) {
                                $mappedEmail = $Manifest.PlannedUserMap[$uid]
                            }
                        } elseif ($Manifest.PlannedUserMap.PSObject.Properties[$uid]) {
                            $mappedEmail = $Manifest.PlannedUserMap.PSObject.Properties[$uid].Value
                        }
                        if ($mappedEmail) {
                            if ($mappedEmail -eq $userEmail) {
                                $isAuthorizedForThisUid = $true
                            } else {
                                $cleanupErrors.Add("SECURITY HALT: Auth user [$uid] email [$userEmail] does not match PlannedUserMap email [$mappedEmail] for this specific UID. Skipping deletion.")
                                continue
                            }
                        }
                    }

                    # FAIL CLOSED: Missing or unambiguous mapping must retain the user and report cleanup failure.
                    # The email-only authorization fallback has been completely removed.
                    if (-not $isAuthorizedForThisUid) {
                        $cleanupErrors.Add("SECURITY HALT: Auth user [$uid] email [$userEmail] has no unambiguous UID mapping in manifest. Skipping deletion.")
                        continue
                    }

                    # Verify server-controlled app_metadata run provenance
                    $meta = $chkResp.Json.app_metadata
                    $uRunId = if ($meta) { $meta.run_id } else { $null }
                    $uMarker = if ($meta) { $meta.run_marker } else { $null }
                    if ($uRunId -ne $runId -or $uMarker -ne "stage1_fixture_$runId") {
                        $cleanupErrors.Add("SECURITY HALT: Auth user [$uid] provenance mismatch in app_metadata (run_id: [$uRunId], marker: [$uMarker]). Skipping deletion.")
                        continue
                    }

                    # Verified: execute DELETE
                    $delResp = if ($HttpInvoker) { & $HttpInvoker 'DELETE' $userUrl $headers $null } else { Invoke-SafeHttpRequest -Method 'DELETE' -Uri $userUrl -Headers $headers }
                    if (-not $delResp.IsSuccess -and $delResp.StatusCode -ne 404) {
                        $cleanupErrors.Add("Admin DELETE failed for user [$uid]: HTTP $($delResp.StatusCode) ($($delResp.RawContent))")
                        continue
                    }

                    # Post-DELETE verification: assert absence (must return 404)
                    $postChk = if ($HttpInvoker) { & $HttpInvoker 'GET' $userUrl $headers $null } else { Invoke-SafeHttpRequest -Method 'GET' -Uri $userUrl -Headers $headers }
                    if ($postChk.StatusCode -ne 404) {
                        $cleanupErrors.Add("POST-DELETE VERIFICATION FAILED: Auth user [$uid] still exists after DELETE (HTTP $($postChk.StatusCode)).")
                    }
                } else {
                    # Any other status (401, 403, 500, etc.) or malformed response: record failure; DO NOT DELETE
                    $cleanupErrors.Add("Admin GET failed/malformed for user [$uid]: HTTP $($chkResp.StatusCode) ($($chkResp.RawContent)). Deletion skipped.")
                    continue
                }
            }
        } catch {
            $cleanupErrors.Add("Auth user deletion exception for UID [$uid]: $_")
        }
    }

    # Verify residuals across ALL created entity types
    if ($bId) {
        try {
            $residuals = & $SqlInvoker "SELECT (SELECT CAST(count(*) AS text) FROM public.stock_transfer_lines WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.stock_transfers WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.product_variants WHERE product_id IN (SELECT id FROM public.products WHERE business_id = '$bId')) || '|' || (SELECT CAST(count(*) AS text) FROM public.products WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.locations WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.team_members WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.memberships WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.role_permissions WHERE role_id IN (SELECT id FROM public.roles WHERE business_id = '$bId')) || '|' || (SELECT CAST(count(*) AS text) FROM public.roles WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.businesses WHERE id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.inventory_balances WHERE business_id = '$bId') || '|' || (SELECT CAST(count(*) AS text) FROM public.inventory_ledger WHERE business_id = '$bId');"
            $rParts = $residuals -split '\|' | ForEach-Object { [int]$_.Trim() }

            # Check variants independently of products
            $indVarCount = 0
            $targetVarIds = @($Manifest.CreatedIds.VariantId, $Manifest.PlannedIds.VariantId) | Where-Object { $_ -and (Validate-GuidString $_) } | Select-Object -Unique
            if ($targetVarIds.Count -gt 0) {
                $varIn = ($targetVarIds | ForEach-Object { "'$_'" }) -join ','
                $indVarCount = [int](& $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.product_variants WHERE id IN ($varIn);")
            }

            if (($rParts | Measure-Object -Sum).Sum -ne 0 -or $indVarCount -ne 0) {
                $cleanupErrors.Add("Residual database records detected: Lines=$($rParts[0]), Trans=$($rParts[1]), Variants=$($rParts[2]), Prods=$($rParts[3]), Locs=$($rParts[4]), Team=$($rParts[5]), Mems=$($rParts[6]), RolePerms=$($rParts[7]), Roles=$($rParts[8]), Biz=$($rParts[9]), Balances=$($rParts[10]), Ledger=$($rParts[11]), IndependentVariants=$indVarCount")
            }
        } catch {
            $cleanupErrors.Add("Residual entity verification error: $_")
        }
    }

    # Verify residual auth users and profiles
    if ($targetAuthIds.Count -gt 0) {
        try {
            $uList = ($targetAuthIds | ForEach-Object { "'$_'" }) -join ','
            $remAuth = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM auth.users WHERE id IN ($uList);"
            if ([int]$remAuth -ne 0) {
                $cleanupErrors.Add("Residual auth.users detected: $remAuth un-deleted test user accounts.")
            }
            $remProf = & $SqlInvoker "SELECT CAST(count(*) AS text) FROM public.profiles WHERE id IN ($uList);"
            if ([int]$remProf -ne 0) {
                $cleanupErrors.Add("Residual public.profiles detected: $remProf un-deleted profile accounts.")
            }
        } catch {
            $cleanupErrors.Add("Residual auth/profile verification error: $_")
        }
    }

    return @{
        Success = ($cleanupErrors.Count -eq 0)
        Errors  = $cleanupErrors
    }
}

# -----------------------------------------------------------------------------
# GUARD ENTRY POINT FOR SOURCE-ONLY UNIT TESTING
# -----------------------------------------------------------------------------
if ($isSourceOnly) {
    return
}

# -----------------------------------------------------------------------------
# STANDALONE RECOVERY CLEANUP MODE
# -----------------------------------------------------------------------------
if ($CleanupManifestPath) {
    if (-not $ExecuteCleanup) {
        Write-Host "`n[DRY RUN] Standalone cleanup requested without -ExecuteCleanup." -ForegroundColor Cyan
        Write-Host "Manifest [$CleanupManifestPath] validated. No deletions will be performed." -ForegroundColor Cyan
        exit 0
    }

    Write-Host "Resolving verified Docker target..." -ForegroundColor DarkGray
    $tgt = Resolve-DockerTarget -ContextEnv $env:DOCKER_CONTEXT -HostEnv $env:DOCKER_HOST
    $script:dockerTargetArgs = $tgt.TargetArgs
    Assert-TargetContainerIdentity -DockerArgs $script:dockerTargetArgs -TargetContainer $ContainerName | Out-Null

    $mJson = Get-Content $CleanupManifestPath -Raw | ConvertFrom-Json
    $manifestObj = @{
        RunId             = $mJson.RunId
        BusinessId        = $mJson.BusinessId
        OwnerUserId       = $mJson.OwnerUserId
        PlannedIdentities = if ($mJson.PlannedIdentities) { @($mJson.PlannedIdentities) } else { @() }
        PlannedUserMap    = if ($mJson.PlannedUserMap) {
            $uMap = @{}
            foreach ($prop in $mJson.PlannedUserMap.PSObject.Properties) {
                $uMap[$prop.Name] = $prop.Value
            }
            $uMap
        } else { $null }
        PlannedIds        = @{
            BusinessId     = $mJson.PlannedIds.BusinessId
            OwnerUserId    = $mJson.PlannedIds.OwnerUserId
            RoleIds        = @($mJson.PlannedIds.RoleIds)
            LocationIds    = @($mJson.PlannedIds.LocationIds)
            ProductId      = $mJson.PlannedIds.ProductId
            VariantId      = $mJson.PlannedIds.VariantId
            TransferId     = $mJson.PlannedIds.TransferId
            TransferLineId = $mJson.PlannedIds.TransferLineId
        }
        CreatedIds        = @{
            AuthUserIds    = if ($mJson.CreatedIds.AuthUserIds) { @($mJson.CreatedIds.AuthUserIds) } else { @() }
            RoleIds        = if ($mJson.CreatedIds.RoleIds) { @($mJson.CreatedIds.RoleIds) } else { @() }
            TeamMemberIds  = if ($mJson.CreatedIds.TeamMemberIds) { @($mJson.CreatedIds.TeamMemberIds) } else { @() }
            MembershipIds  = if ($mJson.CreatedIds.MembershipIds) { @($mJson.CreatedIds.MembershipIds) } else { @() }
            LocationIds    = if ($mJson.CreatedIds.LocationIds) { @($mJson.CreatedIds.LocationIds) } else { @() }
            ProductId      = $mJson.CreatedIds.ProductId
            VariantId      = $mJson.CreatedIds.VariantId
            TransferId     = $mJson.CreatedIds.TransferId
            TransferLineId = $mJson.CreatedIds.TransferLineId
        }
    }
    $creds = Get-SupabaseCredentials -ConfigPath (Join-Path $root 'config\supabase.local.json') -RequireServiceRole

    $clnRes = Invoke-DependencyOrderedCleanup -Manifest $manifestObj -ServiceRoleKey $creds.ServiceRoleKey -EndpointUrl $creds.Url -ManifestPath $CleanupManifestPath
    if (-not $clnRes.Success) {
        Write-Host "`nCLEANUP FAILED:" -ForegroundColor Red
        foreach ($e in $clnRes.Errors) { Write-Host " - $e" -ForegroundColor Red }
        exit 1
    }
    Assert-PilotBaseline -Phase "Post-Standalone-Cleanup"
    Write-Host "Standalone manifest cleanup completed successfully." -ForegroundColor Green
    exit 0
}

# -----------------------------------------------------------------------------
# DRY-RUN / APPROVAL GATE CHECK
# -----------------------------------------------------------------------------
Write-Host '====================================================================' -ForegroundColor Yellow
Write-Host ' THREADSTOCK 5.0 - STAGE 1 PERMISSION FIXTURE & HTTP RUNNER         ' -ForegroundColor Yellow
Write-Host ' Target: Genuine Authenticated HTTP Verification (5 Personas)       ' -ForegroundColor Yellow
Write-Host '====================================================================' -ForegroundColor Yellow

if (-not $Execute) {
    Write-Host "`n[DRY RUN / PROPOSAL MODE] Explicit -Execute switch was NOT provided." -ForegroundColor Cyan
    Write-Host "No fixtures, businesses, users, roles, or records will be created." -ForegroundColor Cyan

    Write-Host "`n--- VERIFYING LOCAL OPERATIONAL ENVIRONMENT ---" -ForegroundColor DarkGray
    $tgt = Resolve-DockerTarget -ContextEnv $env:DOCKER_CONTEXT -HostEnv $env:DOCKER_HOST
    $script:dockerTargetArgs = $tgt.TargetArgs
    Write-Host " [PASS] Local Docker target: $($tgt.Endpoint) (Transport: $($tgt.Transport))" -ForegroundColor Green

    Assert-TargetContainerIdentity -DockerArgs $script:dockerTargetArgs -TargetContainer $ContainerName | Out-Null
    Write-Host " [PASS] Target container verified: $ContainerName (Supabase Postgres threadstock)" -ForegroundColor Green

    $creds = Get-SupabaseCredentials -ConfigPath (Join-Path $root 'config\supabase.local.json')
    Test-EndpointSafety $creds.Url | Out-Null
    Write-Host " [PASS] Local endpoint safety verified: $($creds.Url)" -ForegroundColor Green

    Assert-PilotBaseline -Phase "Dry-Run Safety Assertion"

    Write-Host "`n--- PROPOSED EXECUTION SPECIFICATION ---" -ForegroundColor DarkGray
    Write-Host " Run-Owned Tenant: Dedicated ephemeral business owned by dedicated ephemeral owner."
    Write-Host " Test Members:     5 non-owner personas created via Admin Auth API."
    Write-Host " Fixture Volume:   2 locations, 1 product, 1 variant, 1 draft transfer, 1 line (qty 2)."
    Write-Host " Stock Invariant:  ZERO ledger rows, ZERO inventory balances, ZERO stock movement."
    Write-Host " Cleanup Policy:   Strict manifest-owned dependency-ordered teardown in finally block."

    Write-Host "`n--------------------------------------------------------------------" -ForegroundColor Yellow
    Write-Host " RUNNER READY FOR OPERATOR APPROVAL - ZERO WRITES PERFORMED" -ForegroundColor Yellow
    Write-Host " To execute after formal approval: run with -Execute" -ForegroundColor Yellow
    Write-Host "--------------------------------------------------------------------" -ForegroundColor Yellow
    exit 0
}

# -----------------------------------------------------------------------------
# ACTIVE EXECUTION MODE (Only executes if -Execute is passed)
# -----------------------------------------------------------------------------
$runId = [Guid]::NewGuid().ToString('N').Substring(0, 8)
if (-not (Test-Path $manifestDir)) { New-Item -ItemType Directory -Path $manifestDir -Force | Out-Null }
$manifestPath = Join-Path $manifestDir "stage1_permission_fixture_${runId}.json"

$manifest = @{
    RunId             = $runId
    CreatedAt         = [DateTime]::UtcNow.ToString('o')
    BusinessId        = $null
    OwnerUserId       = $null
    PlannedIdentities = @()
    PlannedUserMap    = @{}
    PlannedIds        = @{}
    CreatedIds        = @{
        AuthUserIds    = @()
        RoleIds        = @()
        LocationIds    = @()
        TeamMemberIds  = @()
        MembershipIds  = @()
        ProductId      = $null
        VariantId      = $null
        TransferId     = $null
        TransferLineId = $null
    }
}

$tgt = Resolve-DockerTarget -ContextEnv $env:DOCKER_CONTEXT -HostEnv $env:DOCKER_HOST
$script:dockerTargetArgs = $tgt.TargetArgs
Assert-TargetContainerIdentity -DockerArgs $script:dockerTargetArgs -TargetContainer $ContainerName | Out-Null

$creds = Get-SupabaseCredentials -ConfigPath (Join-Path $root 'config\supabase.local.json') -RequireServiceRole
$endpointUrl = $creds.Url
Test-EndpointSafety $endpointUrl | Out-Null

$executionFailure = $null

try {
    Write-Step "1. Enforcing pre-execution pilot baseline..."
    Assert-PilotBaseline -Phase "Pre-Fixture"

    Write-Step "2. Staging planned identities and creating ephemeral users via Admin Auth API..."
    $passwords = @{}
    $personas = @(
        @{ Key = 'owner'; Email = "owner_${runId}@test.local" }
        @{ Key = 'view_only'; Email = "usr_viewonly_${runId}@test.local" }
        @{ Key = 'manage_only'; Email = "usr_manageonly_${runId}@test.local" }
        @{ Key = 'both_transfers'; Email = "usr_bothtransfers_${runId}@test.local" }
        @{ Key = 'inactive_mem'; Email = "usr_inactmem_${runId}@test.local" }
        @{ Key = 'inactive_team'; Email = "usr_inactteam_${runId}@test.local" }
    )

    $manifest.PlannedIdentities = @($personas | ForEach-Object { @{ Key = $_.Key; Email = $_.Email } })
    Save-RunManifestAtomic -Manifest $manifest -Path $manifestPath

    $userIds = @{}
    $adminHeaders = @{
        'apikey'        = $creds.ServiceRoleKey
        'Authorization' = "Bearer $($creds.ServiceRoleKey)"
    }

    foreach ($p in $personas) {
        $pBytes = New-Object byte[] 24
        [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($pBytes)
        $pwd = [Convert]::ToBase64String($pBytes) + "Aa1!"
        $passwords[$p.Key] = $pwd

        $bodyJson = @{
            email         = $p.Email
            password      = $pwd
            email_confirm = $true
            app_metadata  = @{
                run_id      = $runId
                run_marker  = "stage1_fixture_$runId"
                persona_key = $p.Key
            }
        } | ConvertTo-Json

        $uid = $null
        $createError = $null
        try {
            $resp = Invoke-SafeHttpRequest -Method 'POST' -Uri "$endpointUrl/auth/v1/admin/users" -Headers $adminHeaders -Body $bodyJson
            if ($resp.IsSuccess -and $resp.Json -and $resp.Json.id) {
                $uid = $resp.Json.id
            } else {
                $createError = if ($resp) { $resp.RawContent } else { "HTTP non-success" }
            }
        } catch {
            $createError = $_.ToString()
        }

        if (-not $uid) {
            # Handle ambiguous creation by reconciling exact planned email and verified run marker
            $uid = Invoke-ReconcileAuthUser -Email $p.Email -RunId $runId -EndpointUrl $endpointUrl -ServiceRoleKey $creds.ServiceRoleKey
            if (-not $uid) {
                throw "AUTH CREATION FAILED for [$($p.Email)]: $createError"
            }
        }

        $userIds[$p.Key] = $uid
        $manifest.CreatedIds.AuthUserIds += $uid
        if ($p.Key -eq 'owner') { $manifest.OwnerUserId = $uid }
        if (-not $manifest.PlannedUserMap) { $manifest.PlannedUserMap = @{} }
        $manifest.PlannedUserMap[$uid] = $p.Email
        foreach ($pi in $manifest.PlannedIdentities) {
            $piEmail = if ($pi.Email) { $pi.Email } else { $pi['Email'] }
            if ($piEmail -eq $p.Email) {
                if ($pi -is [hashtable]) { $pi['UserId'] = $uid } else { $pi.UserId = $uid }
            }
        }
        Save-RunManifestAtomic -Manifest $manifest -Path $manifestPath
    }
    Write-Host "   Created 6 ephemeral auth users via Admin Auth API (0 direct auth.users SQL)." -ForegroundColor Green

    Write-Step "3. Creating run-owned business and staging full relational fixture atomically..."
    $ownerUid = $userIds['owner']
    $bizId = [Guid]::NewGuid().ToString()

    $viewRoleId = [Guid]::NewGuid().ToString()
    $manageRoleId = [Guid]::NewGuid().ToString()
    $bothRoleId = [Guid]::NewGuid().ToString()

    $loc1Id = [Guid]::NewGuid().ToString()
    $loc2Id = [Guid]::NewGuid().ToString()

    $prodId = [Guid]::NewGuid().ToString()
    $varId = [Guid]::NewGuid().ToString()
    $transId = [Guid]::NewGuid().ToString()
    $lineId = [Guid]::NewGuid().ToString()

    $manifest.PlannedIds = @{
        BusinessId     = $bizId
        OwnerUserId    = $ownerUid
        RoleIds        = @($viewRoleId, $manageRoleId, $bothRoleId)
        LocationIds    = @($loc1Id, $loc2Id)
        ProductId      = $prodId
        VariantId      = $varId
        TransferId     = $transId
        TransferLineId = $lineId
    }
    Save-RunManifestAtomic -Manifest $manifest -Path $manifestPath

    $viewOnlyUid = $userIds['view_only']
    $manageOnlyUid = $userIds['manage_only']
    $bothTransfersUid = $userIds['both_transfers']
    $inactiveMemUid = $userIds['inactive_mem']
    $inactiveTeamUid = $userIds['inactive_team']

    # Atomic single-transaction relational fixture setup
    $relationalSetupSql = @"
BEGIN;
/* 1. Business */
INSERT INTO public.businesses (id, owner_user_id, legal_name, business_type, country_code, currency_code, location_range)
VALUES ('$bizId', '$ownerUid', 'Ephemeral Stage1 Test Tenant $runId', 'boutique', 'US', 'USD', '2-5');

/* 2. Custom Roles */
INSERT INTO public.roles (id, business_id, name, description, is_system)
VALUES ('$viewRoleId', '$bizId', 'Transfer Viewer $runId', 'View only transfers', false);
INSERT INTO public.role_permissions (role_id, permission_id)
SELECT '$viewRoleId', id FROM public.permissions WHERE code = 'transfers.view';

INSERT INTO public.roles (id, business_id, name, description, is_system)
VALUES ('$manageRoleId', '$bizId', 'Transfer Manager $runId', 'Manage only transfers', false);
INSERT INTO public.role_permissions (role_id, permission_id)
SELECT '$manageRoleId', id FROM public.permissions WHERE code = 'transfers.manage';

INSERT INTO public.roles (id, business_id, name, description, is_system)
VALUES ('$bothRoleId', '$bizId', 'Transfer Specialist $runId', 'Both transfer perms', false);
INSERT INTO public.role_permissions (role_id, permission_id)
SELECT '$bothRoleId', id FROM public.permissions WHERE code IN ('transfers.view', 'transfers.manage');

/* 3. Memberships & Team Members */
INSERT INTO public.memberships (business_id, user_id, status) VALUES ('$bizId', '$viewOnlyUid', 'active');
INSERT INTO public.team_members (business_id, user_id, role_id, status) VALUES ('$bizId', '$viewOnlyUid', '$viewRoleId', 'active');

INSERT INTO public.memberships (business_id, user_id, status) VALUES ('$bizId', '$manageOnlyUid', 'active');
INSERT INTO public.team_members (business_id, user_id, role_id, status) VALUES ('$bizId', '$manageOnlyUid', '$manageRoleId', 'active');

INSERT INTO public.memberships (business_id, user_id, status) VALUES ('$bizId', '$bothTransfersUid', 'active');
INSERT INTO public.team_members (business_id, user_id, role_id, status) VALUES ('$bizId', '$bothTransfersUid', '$bothRoleId', 'active');

INSERT INTO public.memberships (business_id, user_id, status) VALUES ('$bizId', '$inactiveMemUid', 'inactive');
INSERT INTO public.team_members (business_id, user_id, role_id, status) VALUES ('$bizId', '$inactiveMemUid', '$viewRoleId', 'active');

INSERT INTO public.memberships (business_id, user_id, status) VALUES ('$bizId', '$inactiveTeamUid', 'active');
INSERT INTO public.team_members (business_id, user_id, role_id, status) VALUES ('$bizId', '$inactiveTeamUid', '$viewRoleId', 'inactive');

/* 4. Locations */
INSERT INTO public.locations (id, business_id, name, location_type, status)
VALUES ('$loc1Id', '$bizId', 'Source Atelier $runId', 'warehouse', 'active');
INSERT INTO public.locations (id, business_id, name, location_type, status)
VALUES ('$loc2Id', '$bizId', 'Dest Depo $runId', 'retail_store', 'active');

/* 5. Product & Variant */
INSERT INTO public.products (id, business_id, name, status, tags, track_stock_levels)
VALUES ('$prodId', '$bizId', 'Fixture Silk Blouse $runId', 'active', CAST('{}' AS text[]), false);
INSERT INTO public.product_variants (id, product_id, sku, status, retail_price_cents, cost_price_cents)
VALUES ('$varId', '$prodId', 'SKU-FIX-$runId', 'active', 12000, 6000);

/* 6. Draft Transfer & Line (Qty 2) */
INSERT INTO public.stock_transfers (id, business_id, transfer_number, source_location_id, destination_location_id, status)
VALUES ('$transId', '$bizId', 'TR-FIX-$runId', '$loc1Id', '$loc2Id', 'draft');

INSERT INTO public.stock_transfer_lines (id, transfer_id, business_id, variant_id, product_name, sku, quantity, received_quantity)
VALUES ('$lineId', '$transId', '$bizId', '$varId', 'Fixture Silk Blouse $runId', 'SKU-FIX-$runId', 2, 0);

COMMIT;
"@
    Invoke-RunnerPsql $relationalSetupSql | Out-Null

    # Record created IDs including trigger-created roles and memberships
    $manifest.BusinessId = $bizId
    $manifest.CreatedIds.LocationIds += @($loc1Id, $loc2Id)
    $manifest.CreatedIds.ProductId = $prodId
    $manifest.CreatedIds.VariantId = $varId
    $manifest.CreatedIds.TransferId = $transId
    $manifest.CreatedIds.TransferLineId = $lineId

    $allRoles = (Invoke-RunnerPsql "SELECT id FROM public.roles WHERE business_id = '$bizId';") -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    $manifest.CreatedIds.RoleIds = @($allRoles)

    $allTeams = (Invoke-RunnerPsql "SELECT id FROM public.team_members WHERE business_id = '$bizId';") -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    $manifest.CreatedIds.TeamMemberIds = @($allTeams)

    $allMems = (Invoke-RunnerPsql "SELECT id FROM public.memberships WHERE business_id = '$bizId';") -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    $manifest.CreatedIds.MembershipIds = @($allMems)

    Save-RunManifestAtomic -Manifest $manifest -Path $manifestPath
    Write-Host "   Staged draft transfer TR-FIX-$runId in atomic transaction with zero stock or ledger side-effects." -ForegroundColor Green

    # -------------------------------------------------------------------------
    # AUTHORIZATION PRECONDITION CHECKS & AUTHENTICATED HTTP VERIFICATION
    # -------------------------------------------------------------------------
    Write-Step "4. Running genuine authenticated HTTP tests across the 5 personas..."

    function Get-PersonaToken {
        param([string]$Email, [string]$Password, [string]$ExpectedUserId)
        $tokenUrl = "$endpointUrl/auth/v1/token?grant_type=password"
        $tokenBody = @{
            email    = $Email
            password = $Password
        } | ConvertTo-Json
        $headers = @{
            'apikey'       = $creds.PublishableKey
            'Content-Type' = 'application/json'
        }
        $resp = Invoke-SafeHttpRequest -Method 'POST' -Uri $tokenUrl -Headers $headers -Body $tokenBody
        if (-not $resp.IsSuccess -or -not $resp.Json -or -not $resp.Json.access_token) {
            throw "LOGIN FAILED for persona [$Email]: $($resp.RawContent)"
        }
        if ($resp.Json.user.id -ne $ExpectedUserId) {
            throw "LOGIN IDENTITY MISMATCH for [$Email]: Token user ID [$($resp.Json.user.id)] != expected [$ExpectedUserId]."
        }
        return $resp.Json.access_token
    }

    function Call-ListStockTransfersRpc {
        param([string]$AccessToken)
        $rpcUrl = "$endpointUrl/rest/v1/rpc/list_stock_transfers"
        $rpcBody = @{ p_business_id = $bizId } | ConvertTo-Json
        $headers = @{
            'apikey'        = $creds.PublishableKey
            'Authorization' = "Bearer $AccessToken"
            'Content-Type'  = 'application/json'
        }
        return Invoke-SafeHttpRequest -Method 'POST' -Uri $rpcUrl -Headers $headers -Body $rpcBody
    }

    # Case 1: View-only
    Write-Host "   [CASE 1/5] transfers.view only, no transfers.manage, no inventory.view..." -ForegroundColor DarkGray
    Assert-PersonaPreconditions -BusinessId $bizId -UserId $viewOnlyUid -ExpectedMembershipStatus 'active' -ExpectedTeamStatus 'active' -ExpectedRolePermissions @('transfers.view') -ExpectedView $true -ExpectedManage $false -ExpectedInventoryView $false
    $tok1 = Get-PersonaToken -Email "usr_viewonly_${runId}@test.local" -Password $passwords['view_only'] -ExpectedUserId $viewOnlyUid
    $res1 = Call-ListStockTransfersRpc -AccessToken $tok1
    Test-PayloadAssertions -HttpResult $res1 -ExpectSuccess $true -ExpectedTransferId $transId -ExpectedTransferNumber "TR-FIX-$runId" -ExpectedSourceLocId $loc1Id -ExpectedSourceLocName "Source Atelier $runId" -ExpectedDestLocId $loc2Id -ExpectedDestLocName "Dest Depo $runId"
    Write-Host "   [PASS] Case 1 (View-only): HTTP 200, exactly 1 transfer (1 item, 2 units)." -ForegroundColor Green

    # Case 2: Manage-only
    Write-Host "   [CASE 2/5] transfers.manage only, no transfers.view, no inventory.view..." -ForegroundColor DarkGray
    Assert-PersonaPreconditions -BusinessId $bizId -UserId $manageOnlyUid -ExpectedMembershipStatus 'active' -ExpectedTeamStatus 'active' -ExpectedRolePermissions @('transfers.manage') -ExpectedView $false -ExpectedManage $true -ExpectedInventoryView $false
    $tok2 = Get-PersonaToken -Email "usr_manageonly_${runId}@test.local" -Password $passwords['manage_only'] -ExpectedUserId $manageOnlyUid
    $res2 = Call-ListStockTransfersRpc -AccessToken $tok2
    Test-PayloadAssertions -HttpResult $res2 -ExpectSuccess $true -ExpectedTransferId $transId -ExpectedTransferNumber "TR-FIX-$runId" -ExpectedSourceLocId $loc1Id -ExpectedSourceLocName "Source Atelier $runId" -ExpectedDestLocId $loc2Id -ExpectedDestLocName "Dest Depo $runId"
    Write-Host "   [PASS] Case 2 (Manage-only): HTTP 200, exactly 1 transfer (1 item, 2 units)." -ForegroundColor Green

    # Case 3: Both transfers (validates res3)
    Write-Host "   [CASE 3/5] Both transfer permissions, no inventory.view..." -ForegroundColor DarkGray
    Assert-PersonaPreconditions -BusinessId $bizId -UserId $bothTransfersUid -ExpectedMembershipStatus 'active' -ExpectedTeamStatus 'active' -ExpectedRolePermissions @('transfers.manage', 'transfers.view') -ExpectedView $true -ExpectedManage $true -ExpectedInventoryView $false
    $tok3 = Get-PersonaToken -Email "usr_bothtransfers_${runId}@test.local" -Password $passwords['both_transfers'] -ExpectedUserId $bothTransfersUid
    $res3 = Call-ListStockTransfersRpc -AccessToken $tok3
    Test-PayloadAssertions -HttpResult $res3 -ExpectSuccess $true -ExpectedTransferId $transId -ExpectedTransferNumber "TR-FIX-$runId" -ExpectedSourceLocId $loc1Id -ExpectedSourceLocName "Source Atelier $runId" -ExpectedDestLocId $loc2Id -ExpectedDestLocName "Dest Depo $runId"
    Write-Host "   [PASS] Case 3 (Both transfers): HTTP 200, exactly 1 transfer (1 item, 2 units)." -ForegroundColor Green

    # Case 4: Inactive membership
    Write-Host "   [CASE 4/5] Inactive membership, active team assignment..." -ForegroundColor DarkGray
    Assert-PersonaPreconditions -BusinessId $bizId -UserId $inactiveMemUid -ExpectedMembershipStatus 'inactive' -ExpectedTeamStatus 'active' -ExpectedRolePermissions @('transfers.view') -ExpectedView $false -ExpectedManage $false -ExpectedInventoryView $false
    $tok4 = Get-PersonaToken -Email "usr_inactmem_${runId}@test.local" -Password $passwords['inactive_mem'] -ExpectedUserId $inactiveMemUid
    $res4 = Call-ListStockTransfersRpc -AccessToken $tok4
    Test-PayloadAssertions -HttpResult $res4 -ExpectSuccess $false
    Write-Host "   [PASS] Case 4 (Inactive membership): Correctly denied with HTTP 403 / code 42501." -ForegroundColor Green

    # Case 5: Inactive team
    Write-Host "   [CASE 5/5] Active membership, inactive team assignment..." -ForegroundColor DarkGray
    Assert-PersonaPreconditions -BusinessId $bizId -UserId $inactiveTeamUid -ExpectedMembershipStatus 'active' -ExpectedTeamStatus 'inactive' -ExpectedRolePermissions @('transfers.view') -ExpectedView $false -ExpectedManage $false -ExpectedInventoryView $false
    $tok5 = Get-PersonaToken -Email "usr_inactteam_${runId}@test.local" -Password $passwords['inactive_team'] -ExpectedUserId $inactiveTeamUid
    $res5 = Call-ListStockTransfersRpc -AccessToken $tok5
    Test-PayloadAssertions -HttpResult $res5 -ExpectSuccess $false
    Write-Host "   [PASS] Case 5 (Inactive team): Correctly denied with HTTP 403 / code 42501." -ForegroundColor Green

} catch {
    $executionFailure = $_.ToString()
    Write-Host "`n[EXECUTION ERROR]: $executionFailure" -ForegroundColor Red
} finally {
    # -------------------------------------------------------------------------
    # DEPENDENCY-ORDERED CLEANUP
    # -------------------------------------------------------------------------
    $cleanupResult = $null
    if ($manifest.BusinessId -or ($manifest.PlannedIds -and $manifest.PlannedIds.BusinessId) -or $manifest.CreatedIds.AuthUserIds.Count -gt 0 -or ($manifest.PlannedIdentities -and $manifest.PlannedIdentities.Count -gt 0)) {
        try {
            $cleanupResult = Invoke-DependencyOrderedCleanup -Manifest $manifest -ServiceRoleKey $creds.ServiceRoleKey -EndpointUrl $endpointUrl -ManifestPath $manifestPath
        } catch {
            $cleanupResult = @{ Success = $false; Errors = @($_.ToString()) }
        }
    }

    # Assert pilot baseline after cleanup
    $postBaselineError = $null
    try {
        Assert-PilotBaseline -Phase "Post-Cleanup"
    } catch {
        $postBaselineError = $_.ToString()
    }

    $report = Format-RunnerFailureReport -CleanupResult $cleanupResult -PostBaselineError $postBaselineError -ExecutionFailure $executionFailure -ManifestPath $manifestPath

    if ($report.HasErrors) {
        Write-Host "`n====================================================================" -ForegroundColor Red
        foreach ($line in $report.ReportLines) {
            Write-Host " $line" -ForegroundColor Red
        }
        if ($cleanupResult -and -not $cleanupResult.Success) {
            Write-Host " Run manual recovery: .\tool\verify_transfers_stage1_permission_matrix.ps1 -CleanupManifestPath '$manifestPath' -ExecuteCleanup" -ForegroundColor Yellow
        }
        Write-Host "====================================================================" -ForegroundColor Red
        exit 1
    } else {
        # Retain a sanitized final manifest containing IDs, outcomes, and cleanup verification results (no secrets)
        $sanitizedManifest = @{
            RunId                     = $manifest.RunId
            CreatedAt                 = $manifest.CreatedAt
            CompletedAt               = [DateTime]::UtcNow.ToString('o')
            Success                   = if ($cleanupResult -and $cleanupResult.Success) { $true } else { $false }
            BusinessId                = $manifest.BusinessId
            OwnerUserId               = $manifest.OwnerUserId
            PlannedIdentities         = @($manifest.PlannedIdentities | ForEach-Object {
                if ($_ -is [hashtable]) {
                    @{ Key = $_['Key']; Email = $_['Email']; UserId = $_['UserId'] }
                } elseif ($_ -is [System.Management.Automation.PSCustomObject]) {
                    @{ Key = $_.Key; Email = $_.Email; UserId = $_.UserId }
                } else {
                    $_
                }
            })
            PlannedUserMap            = $manifest.PlannedUserMap
            PlannedIds                = $manifest.PlannedIds
            CreatedIds                = $manifest.CreatedIds
            CleanupResult             = @{
                Success = if ($cleanupResult -and $cleanupResult.Success) { $true } else { $false }
                Errors  = if ($cleanupResult -and $cleanupResult.Errors) { @($cleanupResult.Errors) } else { @("Missing cleanup evidence") }
            }
            PostCleanupBaselineStatus = "Verified intact (47 ledger, 22 POs, 1 supplier, 1 sale, 1 customer, 1 return, 19 transfers, Silk Trench 95/15)"
        }
        Save-RunManifestAtomic -Manifest $sanitizedManifest -Path $manifestPath
    }
}

Write-Host "`n====================================================================" -ForegroundColor Green
Write-Host " ALL 5 REMAINING PERSONAS VERIFIED SUCCESSFULLY VIA GENUINE HTTP" -ForegroundColor Green
Write-Host " All fixture entities deleted. Zero residual state. Baseline preserved." -ForegroundColor Green
Write-Host "====================================================================" -ForegroundColor Green
