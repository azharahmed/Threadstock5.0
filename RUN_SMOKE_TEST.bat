@echo off
rem Quick check: opens the app and tests the login / sign-up / forgot-password screens.
rem Makes no backend changes (no accounts, products or sales are created).
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "tool\run_tests.ps1" -Smoke
echo.
pause
