@echo off
:: ===================================================================
::  SystemTuneUp launcher
::  Double-click this file. It will request Administrator rights and
::  run the diagnostic in SCAN mode (no changes made).
::
::  To apply safe fixes instead, change "Scan" below to "Fix" or "Auto".
:: ===================================================================

set "MODE=Scan"

:: Re-launch this script elevated if not already admin
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting Administrator privileges...
    powershell -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

set "SCRIPT=%~dp0SystemTuneUp.ps1"
echo Running SystemTuneUp (Mode=%MODE%) ...
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -Mode %MODE%

echo.
echo ===================================================================
echo  Finished. Review the report above.
echo  To apply safe fixes, run:  SystemTuneUp.ps1 -Mode Fix
echo ===================================================================
pause
