# Run Stage 4 Cold-Restart Multi-Process Verification
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "STAGE 4: REAL WINDOWS COLD PROCESS TERMINATION & RELAUNCH" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# Step 1: Worker A in Process 1
Write-Host "`n--> Launching OS Process 1: Worker A (Pre-dispatch persistence & cold exit)..." -ForegroundColor Yellow
flutter test test/inventory_stage4_cold_restart_worker_test.dart --plain-name "Worker A"
if ($LASTEXITCODE -ne 0) {
    Write-Host "FAILED: Process 1 (Worker A) failed with exit code $LASTEXITCODE" -ForegroundColor Red
    exit 1
}
Write-Host "Process 1 terminated cleanly." -ForegroundColor Green

# Step 2: Worker B in Process 2 (New OS Process)
Write-Host "`n--> Launching OS Process 2: Worker B (Cold boot, recover op1, mark resolved, stage op2)..." -ForegroundColor Yellow
flutter test test/inventory_stage4_cold_restart_worker_test.dart --plain-name "Worker B"
if ($LASTEXITCODE -ne 0) {
    Write-Host "FAILED: Process 2 (Worker B) failed with exit code $LASTEXITCODE" -ForegroundColor Red
    exit 1
}
Write-Host "Process 2 terminated cleanly." -ForegroundColor Green

# Step 3: Worker C in Process 3 (New OS Process)
Write-Host "`n--> Launching OS Process 3: Worker C (Cold boot, multi-op survival, tenant isolation)..." -ForegroundColor Yellow
flutter test test/inventory_stage4_cold_restart_worker_test.dart --plain-name "Worker C"
if ($LASTEXITCODE -ne 0) {
    Write-Host "FAILED: Process 3 (Worker C) failed with exit code $LASTEXITCODE" -ForegroundColor Red
    exit 1
}
Write-Host "Process 3 terminated cleanly." -ForegroundColor Green

# Step 4: Worker D in Process 4 (Corruption recovery & atomic fallback)
Write-Host "`n--> Launching OS Process 4: Worker D (Corrupted storage recovery & atomic backup)..." -ForegroundColor Yellow
flutter test test/inventory_stage4_cold_restart_worker_test.dart --plain-name "Worker D"
if ($LASTEXITCODE -ne 0) {
    Write-Host "FAILED: Process 4 (Worker D) failed with exit code $LASTEXITCODE" -ForegroundColor Red
    exit 1
}
Write-Host "Process 4 terminated cleanly." -ForegroundColor Green

Write-Host "`n==========================================================" -ForegroundColor Cyan
Write-Host "ALL 4 SEPARATE OS PROCESSES PASSED COLD-RESTART VERIFICATION" -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Cyan
