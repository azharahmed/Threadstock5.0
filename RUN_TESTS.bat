@echo off
rem Double-click to run the full automated test suite (needs a TEST Supabase project).
rem First run creates integration_test\test_settings.json for you to fill in.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tool\run_tests.ps1" %*
echo.
pause
