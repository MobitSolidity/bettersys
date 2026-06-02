@echo off
:: ===================================================================
::  SystemTuneUp GUI launcher
::  Double-click this file. It opens the graphical app and the script
::  itself will request Administrator rights (UAC prompt).
:: ===================================================================
set "SCRIPT=%~dp0SystemTuneUp-GUI.ps1"
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%SCRIPT%"
exit /b
