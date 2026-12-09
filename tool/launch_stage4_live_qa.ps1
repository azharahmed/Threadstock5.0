# ==============================================================================
# THREADSTOCK 5.0 — AUTHORIZED STAGE 4 SINGLE BOUNDED LOCAL QA LAUNCHER
# Scope: Single lifecycle, 1 transfer, Ship 5, Receive 2->4, Resolve 1, Recover 1
# ==============================================================================
[CmdletBinding()]
param (
    [string]$ConfigPath = "config\supabase.local.json",
    [string]$AuthEndpoint = "http://127.0.0.1:55321/auth/v1/token?grant_type=password",
    [string]$HarnessPath = "tool\transfers_stage4_live_harness.dart",
    [string]$WorkerPath = "tool\stage4_live_process_worker.dart",
    [System.Security.SecureString]$InjectedPassword = $null,
    [object]$InjectedHttpHandler = $null,
    [scriptblock]$InjectedGitApply = $null,
    [scriptblock]$InjectedAnalyze = $null,
    [scriptblock]$InjectedFlutterTest = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Assert-FileSha256 {
    param (
        [string]$Path,
        [string]$ExpectedHash,
        [string]$Label
    )
    if (-not (Test-Path -Path $Path -PathType Leaf)) {
        throw "ABORT: Required file not found for ${Label}: $Path"
    }
    $actualHash = (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $ExpectedHash.ToLowerInvariant()) {
        throw "ABORT: Hash mismatch for ${Label} ($Path)`n  Expected: $ExpectedHash`n  Actual:   $actualHash"
    }
    Write-Host "[OK] Verified $Label SHA-256" -ForegroundColor Green
}

function Assert-ValidAuthEndpoint {
    param ([string]$UriString)
    if ([string]::IsNullOrWhiteSpace($UriString)) {
        throw "ABORT: Authentication endpoint is missing or empty."
    }
    $parsedUri = $null
    if (-not [System.Uri]::TryCreate($UriString, [System.UriKind]::Absolute, [ref]$parsedUri)) {
        throw "ABORT: Authentication endpoint is not a valid absolute URI."
    }
    if ($parsedUri.Scheme -ne "http") {
        throw "ABORT: Authentication endpoint scheme must be 'http'. Got '$($parsedUri.Scheme)'."
    }
    if ($parsedUri.Host -ne "127.0.0.1") {
        throw "ABORT: Authentication endpoint host must be strictly loopback '127.0.0.1'. Got '$($parsedUri.Host)'."
    }
    if ($parsedUri.Port -ne 55321) {
        throw "ABORT: Authentication endpoint port must be 55321. Got '$($parsedUri.Port)'."
    }
    if ($parsedUri.AbsolutePath -ne "/auth/v1/token") {
        throw "ABORT: Authentication endpoint path must be '/auth/v1/token'. Got '$($parsedUri.AbsolutePath)'."
    }
    if ($parsedUri.Query -ne "?grant_type=password") {
        throw "ABORT: Authentication endpoint query must be '?grant_type=password'. Got '$($parsedUri.Query)'."
    }
    if (-not [string]::IsNullOrEmpty($parsedUri.UserInfo)) {
        throw "ABORT: Authentication endpoint must not contain userinfo/credentials."
    }
    if (-not [string]::IsNullOrEmpty($parsedUri.Fragment)) {
        throw "ABORT: Authentication endpoint must not contain a fragment."
    }
}

function Assert-ValidPublishableKey {
    param ([string]$Key)
    if ([string]::IsNullOrWhiteSpace($Key)) {
        throw "ABORT: Publishable key is missing or empty."
    }
    $trimmed = $Key.Trim()

    # Reject explicit secret key formats
    if ($trimmed.StartsWith("sb_secret_", [System.StringComparison]::OrdinalIgnoreCase) -or
        $trimmed.StartsWith("secret_", [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "ABORT: Secret key format detected. Only public/publishable keys are permitted."
    }

    # Supported format 1: Supabase publishable key format
    if ($trimmed.StartsWith("sb_publishable_", [System.StringComparison]::Ordinal) -and $trimmed.Length -gt 15) {
        return
    }

    # Supported format 2: Legacy Supabase anon JWT
    $parts = $trimmed.Split('.')
    if ($parts.Length -eq 3) {
        $claims = $null
        try {
            $payloadBase64 = $parts[1].Replace('-', '+').Replace('_', '/')
            switch ($payloadBase64.Length % 4) {
                2 { $payloadBase64 += '==' }
                3 { $payloadBase64 += '=' }
            }
            $payloadBytes = [System.Convert]::FromBase64String($payloadBase64)
            $payloadJson = [System.Text.Encoding]::UTF8.GetString($payloadBytes)
            $claims = $payloadJson | ConvertFrom-Json
        } catch {
            throw "ABORT: Malformed or unparseable key JWT."
        }

        if ($null -eq $claims -or -not ($claims.PSObject.Properties['role']) -or $null -eq $claims.role) {
            throw "ABORT: Key JWT missing role claim."
        }
        if ($claims.role -eq "anon") {
            return
        }
        if ($claims.role -eq "service_role") {
            throw "ABORT: Privileged service_role key detected. Only public anon keys are permitted."
        }
        throw "ABORT: Key JWT role '$($claims.role)' is invalid. Expected 'anon'."
    }

    throw "ABORT: Unsupported public key format. Expected 'sb_publishable_*' or legacy anon JWT."
}

Set-Location -Path "D:\Threadstock5.0"
# Initialize sensitive variables and disposable references before try block
$secPassword   = $null
$httpClient    = $null
$httpContent   = $null
$httpResponse  = $null
$loginPayload  = $null
$rawBytes      = $null
$authData      = $null
$tokenPlain    = $null
$tokenParts    = $null
$payloadBytes  = $null
$claims        = $null
$bstr          = [System.IntPtr]::Zero
$plainPassword = $null

try {
    # 1. Enforce Exact Approved Production Authentication Destination (Before password entry or network activity)
    Write-Host "`n=== STEP 1: AUTHENTICATION DESTINATION GUARD ===" -ForegroundColor Cyan
    Assert-ValidAuthEndpoint -UriString $AuthEndpoint
    Write-Host "[OK] Enforced exact approved production destination: $AuthEndpoint" -ForegroundColor Green

    # 2. Load Local Supabase Configuration & Validate Publishable Key
    Write-Host "`n=== STEP 2: CONFIGURATION & PUBLISHABLE KEY VERIFICATION ===" -ForegroundColor Cyan
    if (-not (Test-Path -Path $ConfigPath -PathType Leaf)) {
        throw "ABORT: Local configuration file missing at $ConfigPath"
    }
    $configJson = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
    $publishableKey = $configJson.SUPABASE_PUBLISHABLE_KEY
    Assert-ValidPublishableKey -Key $publishableKey
    Write-Host "[OK] Verified non-privileged local publishable key from $ConfigPath" -ForegroundColor Green

    # 3. Source Hash Verification (Already-activated state)
    Write-Host "`n=== STEP 3: SOURCE INTEGRITY VERIFICATION ===" -ForegroundColor Cyan
    Assert-FileSha256 $HarnessPath "4c310948503b5cfa2eb80793347138485d1c49d86988da01092ac17eac8b7deb" "Activated harness"
    Assert-FileSha256 $WorkerPath  "b4da2ac0b8a816137b5b1d6531e33b735636d78f46e0a3d57dae001871a01856" "Frozen worker"

    # 4. Focused Static Analysis Before Authentication
    Write-Host "`n=== STEP 4: FOCUSED STATIC ANALYSIS ===" -ForegroundColor Cyan
    if ($null -ne $InjectedAnalyze) {
        & $InjectedAnalyze
    } else {
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & flutter analyze --no-fatal-infos tool/transfers_stage4_live_harness.dart tool/stage4_live_process_worker.dart
        $analysisExit = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        if ($analysisExit -ne 0) {
            throw "ABORT: Focused static analysis failed with exit code $analysisExit. Halting before authentication."
        }
    }
    Write-Host "[OK] Focused static analysis passed cleanly." -ForegroundColor Green

    # 5. Concealed Password Entry & Single In-Memory Password-to-Session Exchange
    Write-Host "`n=== STEP 5: CONCEALED OWNER PASSWORD ENTRY & LOCAL SESSION EXCHANGE ===" -ForegroundColor Cyan
    $expectedEmail  = "owner@pilot.local"
    $expectedUserId = "b5859677-b28c-4154-8f10-444b2232770c"

    if ($null -ne $InjectedPassword) {
        $secPassword = $InjectedPassword
    } else {
        $secPassword = Read-Host -Prompt "Enter ordinary owner password for $expectedEmail ($expectedUserId)" -AsSecureString
    }
    if ($null -eq $secPassword -or $secPassword.Length -eq 0) {
        throw "ABORT: No password entered. Password is required for authorized session acquisition."
    }

    # Prepare HTTP client: disabled redirects, bounded 10s timeout, no automatic retries
    Add-Type -AssemblyName System.Net.Http
    if ($null -ne $InjectedHttpHandler) {
        $httpClient = New-Object System.Net.Http.HttpClient($InjectedHttpHandler)
    } else {
        $httpHandler = New-Object System.Net.Http.HttpClientHandler
        $httpHandler.AllowAutoRedirect = $false
        $httpClient = New-Object System.Net.Http.HttpClient($httpHandler)
    }
    $httpClient.Timeout = [TimeSpan]::FromSeconds(10)
    $httpClient.DefaultRequestHeaders.Add("apikey", $publishableKey)

    # Convert SecureString to transient plain string within protected BSTR try/finally
    try {
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPassword)
        $plainPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        if ($bstr -ne [System.IntPtr]::Zero) {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
            $bstr = [System.IntPtr]::Zero
        }
    }

    try {
        $loginPayload = @{
            email    = $expectedEmail
            password = $plainPassword
        } | ConvertTo-Json -Compress
    } finally {
        $plainPassword = $null
    }

    $httpContent = New-Object System.Net.Http.StringContent($loginPayload, [System.Text.Encoding]::UTF8, "application/json")
    $loginPayload = $null # Release serialized payload reference immediately

    # Exactly one login request
    try {
        $httpResponse = $httpClient.PostAsync($AuthEndpoint, $httpContent).GetAwaiter().GetResult()
    } catch [System.Threading.Tasks.TaskCanceledException] {
        throw "ABORT: Authentication request timed out after 10 seconds."
    } catch {
        throw "ABORT: Authentication request failed (network or host unreachable)."
    }

    $statusCode = [int]$httpResponse.StatusCode
    if ($statusCode -ge 300 -and $statusCode -lt 400) {
        throw "ABORT: Authentication endpoint returned forbidden redirect (HTTP $statusCode)."
    }
    if ($statusCode -ne 200) {
        throw "ABORT: Authentication failed with HTTP $statusCode (invalid credentials or service unavailable)."
    }

    try {
        $rawBytes = $httpResponse.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        $respString = [System.Text.Encoding]::UTF8.GetString($rawBytes)
        $authData = $respString | ConvertFrom-Json
        $respString = $null
    } catch {
        throw "ABORT: Failed to decode authentication response JSON."
    }

    if ($null -eq $authData -or -not ($authData.PSObject.Properties['access_token']) -or [string]::IsNullOrWhiteSpace($authData.access_token)) {
        throw "ABORT: Authentication response missing access_token."
    }
    if (-not ($authData.PSObject.Properties['user']) -or $null -eq $authData.user -or -not ($authData.user.PSObject.Properties['id']) -or $authData.user.id -ne $expectedUserId) {
        throw "ABORT: Authenticated user ID mismatch (expected $expectedUserId)."
    }
    if (-not ($authData.user.PSObject.Properties['email']) -or $authData.user.email.ToLowerInvariant() -ne $expectedEmail.ToLowerInvariant()) {
        throw "ABORT: Authenticated user email mismatch (expected $expectedEmail)."
    }

    # 4. In-Memory Claims Validation of the Exchanged Token
    $tokenPlain = $authData.access_token
    $tokenParts = $tokenPlain.Split('.')
    if ($tokenParts.Length -ne 3) {
        throw "ABORT: Malformed JWT structure in session response (expected 3 parts)."
    }

    try {
        $payloadBase64 = $tokenParts[1].Replace('-', '+').Replace('_', '/')
        switch ($payloadBase64.Length % 4) {
            2 { $payloadBase64 += '==' }
            3 { $payloadBase64 += '=' }
        }
        $payloadBytes = [System.Convert]::FromBase64String($payloadBase64)
        $claims = [System.Text.Encoding]::UTF8.GetString($payloadBytes) | ConvertFrom-Json
    } catch {
        throw "ABORT: Failed to decode JWT payload in session response."
    }

    if ($null -eq $claims -or -not ($claims.PSObject.Properties['sub']) -or $claims.sub -ne $expectedUserId) {
        throw "ABORT: Token sub does not match required owner '$expectedUserId'."
    }
    if (-not ($claims.PSObject.Properties['role']) -or $claims.role -ne "authenticated") {
        throw "ABORT: Token role '$($claims.role)' is not 'authenticated'."
    }
    if (-not ($claims.PSObject.Properties['exp']) -or $null -eq $claims.exp) {
        throw "ABORT: Token is missing 'exp' claim."
    }
    $expVal = $claims.exp
    if (-not ($expVal -is [int] -or $expVal -is [long])) {
        throw "ABORT: Token 'exp' is not an integer."
    }
    $expLong = [long]$expVal
    $nowSec = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if ($expLong -le $nowSec) {
        throw "ABORT: Token has expired (exp: $expLong, current UTC: $nowSec)."
    }

    # Assign token strictly to the launcher process tree
    $env:THREADSTOCK_PILOT_USER_TOKEN = $tokenPlain
    Write-Host "[OK] Local session acquired and verified: sub matches $expectedUserId, role=authenticated, integer exp > now." -ForegroundColor Green

    # 6. Single Live Execution Against Local QA
    Write-Host "`n=== STEP 6: EXECUTING AUTHORIZED SINGLE BOUNDED LIVE QA RUN ===" -ForegroundColor Cyan
    $runId = (Get-Date).ToString("yyyyMMdd_HHmmss")
    $outputDir = "test_reports/transfers_stage4_live_execution_$runId"
    New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
    Write-Host "Evidence Output Directory: $outputDir" -ForegroundColor Yellow

    $flutterExitCode = 0
    if ($null -ne $InjectedFlutterTest) {
        & $InjectedFlutterTest $outputDir
        $flutterExitCode = $LASTEXITCODE
    } else {
        & flutter test tool/transfers_stage4_live_harness.dart `
          --dart-define=MODE=live `
          --dart-define="OUTPUT_DIR=$outputDir"
        $flutterExitCode = $LASTEXITCODE
    }

    # Dual Failure Verification: Process Exit Code + Evidence Output Audit
    $hasEvidenceFailure = $false
    $evidenceFailureReasons = [System.Collections.Generic.List[string]]::new()

    $manifestFile = Join-Path $outputDir "evidence_manifest.json"
    $auditFile    = Join-Path $outputDir "scenario_audit.json"
    $logFile      = Join-Path $outputDir "harness_execution_log.json"
    $summaryFile  = Join-Path $outputDir "execution_summary.md"

    # Identity trackers for cross-artifact validation
    $manifestPid = $null
    $manifestJournalPath = $null
    $manifestGuardPath = $null
    $manifestRunId = $null

    # 1. Structural Manifest & Retained Evidence Verification
    if (Test-Path $manifestFile) {
        try {
            $manifestJson = Get-Content -Path $manifestFile -Raw | ConvertFrom-Json
            if ($null -eq $manifestJson) {
                $hasEvidenceFailure = $true
                $evidenceFailureReasons.Add("Manifest is null or invalid JSON.")
            } else {
                if ($manifestJson.has_evidence_failure -ne $false) {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("Manifest declares has_evidence_failure = true.")
                }
                if ($manifestJson.PSObject.Properties['export_error'] -and -not [string]::IsNullOrWhiteSpace($manifestJson.export_error)) {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("Manifest records export_error: $($manifestJson.export_error)")
                }
                if ($manifestJson.PSObject.Properties['failure_reason'] -and -not [string]::IsNullOrWhiteSpace($manifestJson.failure_reason)) {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("Manifest records failure_reason: $($manifestJson.failure_reason)")
                }
                if ($manifestJson.PSObject.Properties['harness_pid']) {
                    $manifestPid = [int]$manifestJson.harness_pid
                } else {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("Manifest missing harness_pid property.")
                }

                # Verify Journal retention record, file presence, and matching checksum
                if (-not ($manifestJson.PSObject.Properties['journal'])) {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("Manifest missing journal retention record.")
                } else {
                    $jRec = $manifestJson.journal
                    if ($jRec.copied -ne $true -or $jRec.status -ne 'COPIED') {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("Manifest journal record status='$($jRec.status)', copied=$($jRec.copied) (expected COPIED/true).")
                    }
                    if ([string]::IsNullOrWhiteSpace($jRec.checksum) -or $jRec.checksum.Length -ne 64) {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("Manifest journal record has missing or invalid 64-char checksum.")
                    }
                    $manifestJournalPath = $jRec.source_path
                    $retainedJournalFile = Join-Path $outputDir "retained_journal.json"
                    if (-not (Test-Path $retainedJournalFile)) {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("retained_journal.json is missing on disk.")
                    } else {
                        $actualJournalSha = (Get-FileHash -Path $retainedJournalFile -Algorithm SHA256).Hash.ToLowerInvariant()
                        if ($actualJournalSha -ne $jRec.checksum.ToLowerInvariant()) {
                            $hasEvidenceFailure = $true
                            $evidenceFailureReasons.Add("retained_journal.json checksum mismatch: expected $($jRec.checksum), got $actualJournalSha.")
                        }
                    }
                }

                # Verify Guard State retention record, file presence, and matching checksum
                if (-not ($manifestJson.PSObject.Properties['guard_state'])) {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("Manifest missing guard_state retention record.")
                } else {
                    $gRec = $manifestJson.guard_state
                    if ($gRec.copied -ne $true -or $gRec.status -ne 'COPIED') {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("Manifest guard_state record status='$($gRec.status)', copied=$($gRec.copied) (expected COPIED/true).")
                    }
                    if ([string]::IsNullOrWhiteSpace($gRec.checksum) -or $gRec.checksum.Length -ne 64) {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("Manifest guard_state record has missing or invalid 64-char checksum.")
                    }
                    $manifestGuardPath = $gRec.source_path
                    $retainedGuardFile = Join-Path $outputDir "retained_guard_state.json"
                    if (-not (Test-Path $retainedGuardFile)) {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("retained_guard_state.json is missing on disk.")
                    } else {
                        $actualGuardSha = (Get-FileHash -Path $retainedGuardFile -Algorithm SHA256).Hash.ToLowerInvariant()
                        if ($actualGuardSha -ne $gRec.checksum.ToLowerInvariant()) {
                            $hasEvidenceFailure = $true
                            $evidenceFailureReasons.Add("retained_guard_state.json checksum mismatch: expected $($gRec.checksum), got $actualGuardSha.")
                        } else {
                            try {
                                $guardData = Get-Content -Path $retainedGuardFile -Raw | ConvertFrom-Json
                                if ($guardData.PSObject.Properties['run_id']) {
                                    $manifestRunId = [string]$guardData.run_id
                                }
                            } catch {}
                        }
                    }
                }
            }
        } catch {
            $hasEvidenceFailure = $true
            $evidenceFailureReasons.Add("Failed to parse evidence_manifest.json: $_")
        }
    } else {
        $hasEvidenceFailure = $true
        $evidenceFailureReasons.Add("evidence_manifest.json is missing.")
    }

    # 2. Structural Scenario Audit Validation & Completion Details
    $auditPid = $null
    if (Test-Path $auditFile) {
        try {
            $auditJson = Get-Content -Path $auditFile -Raw | ConvertFrom-Json
            if ($null -eq $auditJson -or -not ($auditJson.PSObject.Properties['scenarios'])) {
                $hasEvidenceFailure = $true
                $evidenceFailureReasons.Add("scenario_audit.json is missing scenarios property.")
            } else {
                if ($auditJson.PSObject.Properties['harness_pid']) {
                    $auditPid = [int]$auditJson.harness_pid
                } else {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("scenario_audit.json is missing harness_pid property.")
                }

                $scenarios = @($auditJson.scenarios)
                if ($scenarios.Count -ne 1) {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("scenario_audit.json must contain exactly 1 lifecycle scenario record (found $($scenarios.Count)).")
                } else {
                    $lifecycleScenario = $scenarios[0]
                    if ($lifecycleScenario.scenario_id -ne 'L4-SCENARIO-1') {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("Scenario ID is '$($lifecycleScenario.scenario_id)' (expected L4-SCENARIO-1).")
                    }
                    if ($lifecycleScenario.status -ne 'PASS') {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("Lifecycle scenario L4-SCENARIO-1 status is '$($lifecycleScenario.status)' (expected PASS).")
                    }
                    # Affirmative completion details: timestamps
                    if ([string]::IsNullOrWhiteSpace($lifecycleScenario.started_at) -or [string]::IsNullOrWhiteSpace($lifecycleScenario.completed_at)) {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("Lifecycle scenario missing started_at or completed_at timestamps.")
                    }
                    # Affirmative completion details: measured results
                    if (-not ($lifecycleScenario.PSObject.Properties['authoritative_reads'])) {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("Lifecycle scenario missing authoritative_reads.")
                    } else {
                        $reads = $lifecycleScenario.authoritative_reads
                        if ([string]::IsNullOrWhiteSpace($reads.transfer_id) -or [string]::IsNullOrWhiteSpace($reads.line_id)) {
                            $hasEvidenceFailure = $true
                            $evidenceFailureReasons.Add("authoritative_reads missing transfer_id or line_id.")
                        }
                        if ($reads.rcv_cumulative -ne 4 -or $reads.recovered -ne 1) {
                            $hasEvidenceFailure = $true
                            $evidenceFailureReasons.Add("authoritative_reads unexpected values: rcv_cumulative=$($reads.rcv_cumulative), recovered=$($reads.recovered).")
                        }
                    }
                    if (-not ($lifecycleScenario.PSObject.Properties['expected_vs_actual_deltas'])) {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("Lifecycle scenario missing expected_vs_actual_deltas.")
                    } else {
                        $deltas = $lifecycleScenario.expected_vs_actual_deltas
                        if ($deltas.conserved_total -ne 65) {
                            $hasEvidenceFailure = $true
                            $evidenceFailureReasons.Add("expected_vs_actual_deltas conserved_total=$($deltas.conserved_total) (expected 65).")
                        }
                    }

                    # Check journal snapshots path consistency
                    if ($lifecycleScenario.PSObject.Properties['journal_snapshots']) {
                        $auditJournalPath = $lifecycleScenario.journal_snapshots.journal_path
                        if (-not [string]::IsNullOrWhiteSpace($manifestJournalPath) -and -not [string]::IsNullOrWhiteSpace($auditJournalPath)) {
                            if ($manifestJournalPath.Trim() -ne $auditJournalPath.Trim()) {
                                $hasEvidenceFailure = $true
                                $evidenceFailureReasons.Add("Journal path mismatch between manifest ($manifestJournalPath) and audit ($auditJournalPath).")
                            }
                        }
                    }
                }

                $failedScenarios = @($scenarios | Where-Object { $_.status -in @('FAIL', 'FATAL', 'AUTH_FAILED', 'PREFLIGHT_FAILED') })
                if ($failedScenarios.Count -gt 0) {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("Audit contains failed scenario(s): $(($failedScenarios | ForEach-Object { $_.scenario_id + ':' + $_.status }) -join ', ')")
                }
            }
        } catch {
            $hasEvidenceFailure = $true
            $evidenceFailureReasons.Add("Failed to parse scenario_audit.json: $_")
        }
    } else {
        $hasEvidenceFailure = $true
        $evidenceFailureReasons.Add("scenario_audit.json is missing.")
    }

    # 3. Structural Execution Log Validation & Affirmative Lifecycle Completion
    $logPid = $null
    if (Test-Path $logFile) {
        try {
            $rawLog = Get-Content -Path $logFile -Raw
            if ([string]::IsNullOrWhiteSpace($rawLog)) {
                $hasEvidenceFailure = $true
                $evidenceFailureReasons.Add("harness_execution_log.json is empty.")
            } else {
                $logEntries = $rawLog | ConvertFrom-Json
                # Enforce array of entries (reject null, empty, non-array object)
                if ($null -eq $logEntries -or -not ($logEntries -is [System.Array])) {
                    $hasEvidenceFailure = $true
                    $evidenceFailureReasons.Add("harness_execution_log.json must be a JSON array.")
                } else {
                    $logList = @($logEntries)
                    if ($logList.Count -eq 0) {
                        $hasEvidenceFailure = $true
                        $evidenceFailureReasons.Add("harness_execution_log.json is an empty array.")
                    } else {
                        if ($logList[0].PSObject.Properties['pid']) {
                            $logPid = [int]$logList[0].pid
                        }
                        foreach ($entry in $logList) {
                            if ($entry.PSObject.Properties['phase'] -and $entry.phase -in @('CRITICAL_RUNNER_FAILURE', 'FATAL', 'SECURITY_FATAL', 'FATAL_EVIDENCE_FAILURE', 'FATAL_EVIDENCE_EXPORT')) {
                                $hasEvidenceFailure = $true
                                $evidenceFailureReasons.Add("Log contains fatal phase: $($entry.phase)")
                                break
                            }
                        }
                        # Affirmative lifecycle completion: must contain LIVE_EXECUTION PASS completion entry
                        $completionEntries = @($logList | Where-Object { $_.phase -eq 'LIVE_EXECUTION' -and ($_.message -like '*PASS: Live transfers lifecycle scenario verified cleanly*' -or $_.message -like '*PASS:*') })
                        if ($completionEntries.Count -eq 0) {
                            $hasEvidenceFailure = $true
                            $evidenceFailureReasons.Add("Execution log does not contain affirmative LIVE_EXECUTION PASS completion entry.")
                        }
                    }
                }
            }
        } catch {
            $hasEvidenceFailure = $true
            $evidenceFailureReasons.Add("Failed to parse harness_execution_log.json: $_")
        }
    } else {
        $hasEvidenceFailure = $true
        $evidenceFailureReasons.Add("harness_execution_log.json is missing.")
    }

    # 4. Evidence Identity Consistency Across Manifest, Audit, and Log
    if ($null -ne $manifestPid -and $null -ne $auditPid -and $manifestPid -ne $auditPid) {
        $hasEvidenceFailure = $true
        $evidenceFailureReasons.Add("Harness PID mismatch between manifest ($manifestPid) and audit ($auditPid).")
    }
    if ($null -ne $manifestPid -and $null -ne $logPid -and $manifestPid -ne $logPid) {
        $hasEvidenceFailure = $true
        $evidenceFailureReasons.Add("Harness PID mismatch between manifest ($manifestPid) and log ($logPid).")
    }
    if (-not [string]::IsNullOrWhiteSpace($manifestRunId)) {
        if (-not [string]::IsNullOrWhiteSpace($manifestJournalPath) -and -not $manifestJournalPath.Contains($manifestRunId)) {
            $hasEvidenceFailure = $true
            $evidenceFailureReasons.Add("Run ID ($manifestRunId) not found in manifest journal path ($manifestJournalPath).")
        }
        if (-not [string]::IsNullOrWhiteSpace($manifestGuardPath) -and -not $manifestGuardPath.Contains($manifestRunId)) {
            $hasEvidenceFailure = $true
            $evidenceFailureReasons.Add("Run ID ($manifestRunId) not found in manifest guard path ($manifestGuardPath).")
        }
    }

    # 5. Summary File Existence
    if (-not (Test-Path $summaryFile) -or (Get-Item $summaryFile).Length -eq 0) {
        $hasEvidenceFailure = $true
        $evidenceFailureReasons.Add("execution_summary.md is missing or empty.")
    }

    # 10. Result Handling & Preservation
    if ($flutterExitCode -ne 0 -or $hasEvidenceFailure) {
        $effectiveCode = if ($flutterExitCode -ne 0) { $flutterExitCode } else { 1 }
        $reasonsStr = if ($evidenceFailureReasons.Count -gt 0) { " [Reasons: $($evidenceFailureReasons -join '; ')]" } else { "" }
        [Console]::WriteLine("[FAIL] Live verification failed (exit code: $effectiveCode, evidence failure: $hasEvidenceFailure)$reasonsStr.")
        Write-Host "`n[FAIL] Live verification failed (exit code: $effectiveCode, evidence failure: $hasEvidenceFailure)$reasonsStr." -ForegroundColor Red
        Write-Host "Preserving evidence in $outputDir without automatic rerun, state revert, or corrective mutations." -ForegroundColor Yellow
        exit $effectiveCode
    } else {
        [Console]::WriteLine("[SUCCESS] Single bounded Stage 4 QA run completed successfully (exit code 0).")
        Write-Host "`n[SUCCESS] Single bounded Stage 4 QA run completed successfully (exit code 0)." -ForegroundColor Green
        Write-Host "Evidence recorded in: $outputDir" -ForegroundColor Green
    }
}
finally {
    # 7. Guaranteed Environment Teardown & Credential Disposal
    Write-Host "`n=== STEP 7: TEARDOWN & CREDENTIAL REMOVAL ===" -ForegroundColor Cyan
    Remove-Item Env:\THREADSTOCK_PILOT_USER_TOKEN -ErrorAction SilentlyContinue
    if ($null -ne $secPassword) {
        $secPassword.Dispose()
        $secPassword = $null
    }
    if ($bstr -ne [System.IntPtr]::Zero) {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        $bstr = [System.IntPtr]::Zero
    }
    if ($null -ne $httpContent) {
        $httpContent.Dispose()
        $httpContent = $null
    }
    if ($null -ne $httpResponse) {
        $httpResponse.Dispose()
        $httpResponse = $null
    }
    if ($null -ne $httpClient) {
        $httpClient.Dispose()
        $httpClient = $null
    }

    $plainPassword = $null
    $loginPayload  = $null
    $rawBytes      = $null
    $authData      = $null
    $tokenPlain    = $null
    $tokenParts    = $null
    $payloadBytes  = $null
    $claims        = $null

    [System.GC]::Collect()
    Write-Host "[OK] Environment token removed, HTTP resources and SecureString disposed, credential references cleared." -ForegroundColor Green
    Write-Host "(Note: Managed runtime memory cleanup is requested; absolute zeroization of immutable strings cannot be guaranteed by .NET runtime)." -ForegroundColor Gray
}
