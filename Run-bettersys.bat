@echo off
REM ===========================================================================
REM  Run bettersys WITHOUT building an EXE.
REM  Double-click this file to launch the app directly with Python.
REM  It auto-installs the one small dependency (psutil) the first time.
REM ===========================================================================
setlocal
cd /d "%~dp0"

where python >nul 2>&1
if %errorlevel%==0 ( set "PY=python" ) else (
    where py >nul 2>&1
    if %errorlevel%==0 ( set "PY=py" ) else (
        echo  Python was not found. Install it from https://www.python.org/downloads/
        echo  (tick "Add python.exe to PATH" during setup), then run this again.
        pause
        exit /b 1
    )
)

REM Ensure psutil is present (quiet, one-time).
%PY% -c "import psutil" 2>nul
if %errorlevel% neq 0 (
    echo  Installing one small dependency (psutil)...
    %PY% -m pip install psutil
)

start "" %PY% "bettersys_gui.py"
endlocal
