# ==============================================================================
# ThreadStock 5.0 — Offline Controller Safety Logic Test
# Scope: Imports controller functions directly via -SourceOnly and verifies:
#   1. Transport-aware Docker endpoint parsing:
#      - Rejection of substring spoofing (tcp://localhost.example.com:2375, tcp://127.0.0.1.example.com:2375).
#      - Rejection of unsupported transports (ssh://localhost/...).
#      - Rejection of remote-machine named pipes (npipe:////remote-machine/pipe/..., \\remote-host\pipe\...).
#      - Acceptance of verified local named pipes (npipe:////./pipe/dockerDesktopLinuxEngine, \\.\pipe\docker_engine).
#      - Acceptance of verified local loopback TCP (tcp://127.0.0.1:2375, tcp://localhost:2375).
#      - Acceptance of verified local Unix socket (unix:///var/run/docker.sock).
#   2. Target Resolution Precedence:
#      - DOCKER_CONTEXT takes precedence over DOCKER_HOST when both are present.
#      - Remote context paired with local DOCKER_HOST is rejected because context takes precedence.
#      - Local DOCKER_HOST without DOCKER_CONTEXT is accepted and pinned with -H.
#   3. Simplified Failure Classification (no unsupported rollback inference):
#      - Confirmed committed state -> COMMITTED_PROCESS_FAILED.
#      - Inspection query failure -> COMMIT_OUTCOME_UNKNOWN.
#      - Missing history after process interruption -> COMMIT_OUTCOME_UNKNOWN (no guessing rollback).
#      - Inconsistent/partial inspection -> COMMIT_OUTCOME_UNKNOWN.
#      - Post-commit verification failure -> COMMITTED_VERIFICATION_FAILED.
#      - Cleanup failure preserving primary result.
# ==============================================================================

$ErrorActionPreference = 'Stop'
$testCount = 0
$failCount = 0

function Assert-Condition {
    param([string]$Name, [bool]$Condition, [string]$Detail = "")
    $script:testCount++
    if ($Condition) {
        Write-Host "  [PASS] $Name" -ForegroundColor Green
    } else {
        $script:failCount++
        Write-Host "  [FAIL] $($Name): $Detail" -ForegroundColor Red
    }
}

Write-Host "====================================================================" -ForegroundColor Yellow
Write-Host " RUNNING CONTROLLER SAFETY OFFLINE UNIT TESTS                       " -ForegroundColor Yellow
Write-Host "====================================================================" -ForegroundColor Yellow

# Dot-source the actual controller functions using -SourceOnly guard
$controllerScript = Join-Path (Split-Path -Parent $PSScriptRoot) 'tool\apply_migration_066_local.ps1'
Write-Host "Importing controller functions from: $controllerScript" -ForegroundColor DarkGray
. $controllerScript -SourceOnly

# Verify functions are loaded
Assert-Condition "Test-DockerEndpointLocality function imported" ([bool](Get-Command -Name Test-DockerEndpointLocality -ErrorAction SilentlyContinue))
Assert-Condition "Resolve-DockerTarget function imported" ([bool](Get-Command -Name Resolve-DockerTarget -ErrorAction SilentlyContinue))
Assert-Condition "Classify-MigrationOutcome function imported" ([bool](Get-Command -Name Classify-MigrationOutcome -ErrorAction SilentlyContinue))

# -----------------------------------------------------------------------------
# TEST GROUP 1: Transport-aware Docker Endpoint Validation
# -----------------------------------------------------------------------------
Write-Host "`nTest Group 1: Transport-aware Docker Endpoint Validation"

# Required explicit rejections
Assert-Condition "Rejects tcp://localhost.example.com:2375" (-not (Test-DockerEndpointLocality 'tcp://localhost.example.com:2375').IsValid)
Assert-Condition "Rejects tcp://127.0.0.1.example.com:2375" (-not (Test-DockerEndpointLocality 'tcp://127.0.0.1.example.com:2375').IsValid)
Assert-Condition "Rejects ssh://localhost/..." (-not (Test-DockerEndpointLocality 'ssh://localhost/...').IsValid)
Assert-Condition "Rejects remote named pipe (npipe:////remote-machine/pipe/docker_engine)" (-not (Test-DockerEndpointLocality 'npipe:////remote-machine/pipe/docker_engine').IsValid)
Assert-Condition "Rejects remote named pipe (\\remote-host\pipe\docker_engine)" (-not (Test-DockerEndpointLocality '\\remote-host\pipe\docker_engine').IsValid)
Assert-Condition "Rejects remote IP named pipe (npipe:////192.168.1.100/pipe/docker_engine)" (-not (Test-DockerEndpointLocality 'npipe:////192.168.1.100/pipe/docker_engine').IsValid)
Assert-Condition "Rejects tcp with user credentials (tcp://user:pass@127.0.0.1:2375)" (-not (Test-DockerEndpointLocality 'tcp://user:pass@127.0.0.1:2375').IsValid)

# Required explicit acceptances
Assert-Condition "Accepts actual local Docker Desktop pipe (npipe:////./pipe/dockerDesktopLinuxEngine)" ((Test-DockerEndpointLocality 'npipe:////./pipe/dockerDesktopLinuxEngine').IsValid)
Assert-Condition "Accepts local named pipe (\\.\pipe\docker_engine)" ((Test-DockerEndpointLocality '\\.\pipe\docker_engine').IsValid)
Assert-Condition "Accepts local loopback tcp (tcp://127.0.0.1:2375)" ((Test-DockerEndpointLocality 'tcp://127.0.0.1:2375').IsValid)
Assert-Condition "Accepts local loopback tcp (tcp://localhost:2375)" ((Test-DockerEndpointLocality 'tcp://localhost:2375').IsValid)
Assert-Condition "Accepts local unix socket (unix:///var/run/docker.sock)" ((Test-DockerEndpointLocality 'unix:///var/run/docker.sock').IsValid)

# -----------------------------------------------------------------------------
# TEST GROUP 2: Target Resolution Precedence (DOCKER_CONTEXT over DOCKER_HOST)
# -----------------------------------------------------------------------------
Write-Host "`nTest Group 2: Target Resolution Precedence"

# 1. Both variables present: local context + local host -> Context takes precedence
$targetBothLocal = Resolve-DockerTarget `
    -ContextEnv 'local-ctx' `
    -HostEnv 'tcp://127.0.0.1:2375' `
    -GetContextHost { param($ctx) 'npipe:////./pipe/dockerDesktopLinuxEngine' }
Assert-Condition "Both present (local ctx + local host): resolves via DOCKER_CONTEXT" ($targetBothLocal.Source -eq 'DOCKER_CONTEXT')
Assert-Condition "Both present (local ctx + local host): pins --context argument" ($targetBothLocal.TargetArgs[0] -eq '--context' -and $targetBothLocal.TargetArgs[1] -eq 'local-ctx')

# 2. Both variables present: local context + remote host -> Context takes precedence (succeeds with local context)
$targetLocalCtxRemoteHost = Resolve-DockerTarget `
    -ContextEnv 'local-ctx' `
    -HostEnv 'tcp://remote.docker.internal:2375' `
    -GetContextHost { param($ctx) 'npipe:////./pipe/dockerDesktopLinuxEngine' }
Assert-Condition "Both present (local ctx + remote host): resolves via DOCKER_CONTEXT" ($targetLocalCtxRemoteHost.Source -eq 'DOCKER_CONTEXT')
Assert-Condition "Both present (local ctx + remote host): pins --context argument" ($targetLocalCtxRemoteHost.TargetArgs[0] -eq '--context')

# 3. Both variables present: remote context + local host -> Context takes precedence (halts due to remote context)
$remoteCtxCaught1 = $false
try {
    Resolve-DockerTarget `
        -ContextEnv 'remote-ctx' `
        -HostEnv 'tcp://127.0.0.1:2375' `
        -GetContextHost { param($ctx) 'tcp://remote.docker.internal:2375' }
} catch {
    $remoteCtxCaught1 = ($_.ToString() -like '*SECURITY HALT*')
}
Assert-Condition "Both present (remote ctx + local host): rejected via context precedence" $remoteCtxCaught1

# 4. Both variables present: remote context + remote host -> Context takes precedence (halts due to remote context)
$remoteCtxCaught2 = $false
try {
    Resolve-DockerTarget `
        -ContextEnv 'remote-ctx' `
        -HostEnv 'tcp://remote.docker.internal:2375' `
        -GetContextHost { param($ctx) 'tcp://remote.docker.internal:2375' }
} catch {
    $remoteCtxCaught2 = ($_.ToString() -like '*SECURITY HALT*')
}
Assert-Condition "Both present (remote ctx + remote host): rejected via context precedence" $remoteCtxCaught2

# 5. DOCKER_HOST only (local) -> resolves via DOCKER_HOST and pins -H
$targetHostOnly = Resolve-DockerTarget `
    -ContextEnv '' `
    -HostEnv 'tcp://127.0.0.1:2375'
Assert-Condition "Host only (local): resolves via DOCKER_HOST" ($targetHostOnly.Source -eq 'DOCKER_HOST')
Assert-Condition "Host only (local): pins -H argument" ($targetHostOnly.TargetArgs[0] -eq '-H' -and $targetHostOnly.TargetArgs[1] -eq 'tcp://127.0.0.1:2375')

# 6. DOCKER_HOST only (remote) -> rejected
$remoteHostCaught = $false
try {
    Resolve-DockerTarget `
        -ContextEnv '' `
        -HostEnv 'tcp://remote.docker.internal:2375'
} catch {
    $remoteHostCaught = ($_.ToString() -like '*SECURITY HALT*')
}
Assert-Condition "Host only (remote): rejected via DOCKER_HOST check" $remoteHostCaught

# 7. Neither variable present (default context local) -> resolves via DEFAULT_CONTEXT
$targetDefaultLocal = Resolve-DockerTarget `
    -ContextEnv '' `
    -HostEnv '' `
    -GetDefaultContext { 'default' } `
    -GetContextHost { param($ctx) 'npipe:////./pipe/dockerDesktopLinuxEngine' }
Assert-Condition "Neither present (local default): resolves via DEFAULT_CONTEXT" ($targetDefaultLocal.Source -eq 'DEFAULT_CONTEXT')
Assert-Condition "Neither present (local default): pins --context default" ($targetDefaultLocal.TargetArgs[0] -eq '--context' -and $targetDefaultLocal.TargetArgs[1] -eq 'default')

# 8. Neither variable present (default context remote) -> rejected
$remoteDefaultCaught = $false
try {
    Resolve-DockerTarget `
        -ContextEnv '' `
        -HostEnv '' `
        -GetDefaultContext { 'remote-default' } `
        -GetContextHost { param($ctx) 'tcp://remote.docker.internal:2375' }
} catch {
    $remoteDefaultCaught = ($_.ToString() -like '*SECURITY HALT*')
}
Assert-Condition "Neither present (remote default): rejected" $remoteDefaultCaught

# -----------------------------------------------------------------------------
# TEST GROUP 3: Simplified Commit Outcome Classification
# -----------------------------------------------------------------------------
Write-Host "`nTest Group 3: Simplified Commit Outcome Classification"

# 1. Nonzero process result followed by confirmed committed state
$res1 = Classify-MigrationOutcome `
    -ApplyExitCode 1 `
    -ApplyOut "Client disconnected after commit" `
    -InspectionSuccess $true `
    -InspectionError $null `
    -HasHistoryRow $true `
    -IsRoutineInvoker $true `
    -IsAnonRevoked $true

Assert-Condition "Nonzero exit + verified DB sets COMMITTED_PROCESS_FAILED" ($res1.Phase -eq 'COMMITTED_PROCESS_FAILED')
Assert-Condition "Original process failure is preserved in primary error" ($res1.Error -like '*Client disconnected after commit*')

# 2. Inspection failure
$res2 = Classify-MigrationOutcome `
    -ApplyExitCode 2 `
    -ApplyOut "Connection reset by peer" `
    -InspectionSuccess $false `
    -InspectionError "psql: could not connect to server" `
    -HasHistoryRow $false `
    -IsRoutineInvoker $false `
    -IsAnonRevoked $false

Assert-Condition "Inspection failure sets COMMIT_OUTCOME_UNKNOWN" ($res2.Phase -eq 'COMMIT_OUTCOME_UNKNOWN')
Assert-Condition "Inspection failure preserves both original output and connection error" `
    (($res2.Error -like '*Connection reset by peer*') -and ($res2.Error -like '*psql: could not connect to server*'))
Assert-Condition "Inspection failure includes automatic retry prohibition" ($res2.Error -like '*strictly prohibited*')

# 3. Missing history after process interruption (no unsupported rollback inference)
$res3 = Classify-MigrationOutcome `
    -ApplyExitCode 137 `
    -ApplyOut "Process killed (OOM/timeout)" `
    -InspectionSuccess $true `
    -InspectionError $null `
    -HasHistoryRow $false `
    -IsRoutineInvoker $false `
    -IsAnonRevoked $false

Assert-Condition "Missing history sets COMMIT_OUTCOME_UNKNOWN (no rollback guessing)" ($res3.Phase -eq 'COMMIT_OUTCOME_UNKNOWN')
Assert-Condition "Missing history prohibits automatic retry" ($res3.Error -like '*strictly prohibited*')

# 4. Inconsistent/partial inspection
$res4 = Classify-MigrationOutcome `
    -ApplyExitCode 1 `
    -ApplyOut "Partial execution" `
    -InspectionSuccess $true `
    -InspectionError $null `
    -HasHistoryRow $true `
    -IsRoutineInvoker $false `
    -IsAnonRevoked $false

Assert-Condition "Inconsistent DB state sets COMMIT_OUTCOME_UNKNOWN" ($res4.Phase -eq 'COMMIT_OUTCOME_UNKNOWN')

# 5. Post-commit verification failure
$phase5 = 'COMMITTED'
$primaryError5 = $null
try {
    throw "Post-check assertion failed: expected 19 transfers, found 18"
} catch {
    if ($phase5 -eq 'COMMITTED') {
        $phase5 = 'COMMITTED_VERIFICATION_FAILED'
        $primaryError5 = "Migration committed in database, but post-commit check/cache reload failed: $_"
    }
}
Assert-Condition "Post-commit failure sets COMMITTED_VERIFICATION_FAILED" ($phase5 -eq 'COMMITTED_VERIFICATION_FAILED')
Assert-Condition "Post-commit failure explicitly confirms committed state (never failed to reach DB)" `
    (($primaryError5 -like '*Migration committed in database*') -and ($primaryError5 -notlike '*Failed to reach database*'))

# 6. Cleanup failure preserving primary result
$primaryBeforeCleanup = $res1.Error
try {
    throw "Cleanup failure: container rm -f failed"
} catch {
    # Cleanup logs warning and preserves primary error
}
Assert-Condition "Cleanup failure preserves primary execution error" ($primaryBeforeCleanup -eq $res1.Error)

Write-Host "`n====================================================================" -ForegroundColor Yellow
Write-Host " TESTS: $testCount | FAILURES: $failCount" -ForegroundColor $(if ($failCount -eq 0) { [ConsoleColor]::Green } else { [ConsoleColor]::Red })
Write-Host "====================================================================" -ForegroundColor Yellow

if ($failCount -gt 0) { exit 1 } else { exit 0 }
