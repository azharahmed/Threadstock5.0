<#
.SYNOPSIS
  Runs ThreadStock 5.0 Section 7.1 quantitative performance baselines.
.DESCRIPTION
  1. Executes Flutter pagination, Realtime coalescing, leak guard, and
     virtualized 1,000-SKU scroll frame-timing tests.
  2. Optionally executes tool/perf_benchmark_10k_100k.sql against a staging
     PostgreSQL connection string (NEVER run synthetic 100K inserts against
     a constrained production Nano database).
#>
param(
  [string]$StagingDbUrl = ""
)

$ErrorActionPreference = "Stop"

$env:NO_PROXY = "127.0.0.1,localhost"
$env:no_proxy = "127.0.0.1,localhost"
$env:HTTP_PROXY = ""
$env:HTTPS_PROXY = ""
$env:http_proxy = ""
$env:https_proxy = ""

Write-Host "=== 1. Running Flutter Performance Guard & Baseline Suite ===" -ForegroundColor Cyan
flutter test --no-pub `
  test/core_pagination_and_query_bounds_test.dart `
  test/core_performance_baseline_7_1_test.dart `
  test/core_realtime_sync_service_test.dart

if ($LASTEXITCODE -ne 0) {
  exit $LASTEXITCODE
}

if ($StagingDbUrl -ne "") {
  Write-Host "`n=== 2. Running 10K-SKU / 100K-Sales EXPLAIN (ANALYZE, BUFFERS) on Staging DB ===" -ForegroundColor Cyan
  psql $StagingDbUrl -v ON_ERROR_STOP=1 -f tool/perf_benchmark_10k_100k.sql
  if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
  }
} else {
  Write-Host "`n[INFO] Skipped SQL 10K/100K EXPLAIN benchmark (pass -StagingDbUrl to run against a staging PG 17 instance)." -ForegroundColor Yellow
}
