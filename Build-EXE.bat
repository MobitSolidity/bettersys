@echo off
REM ===========================================================================
REM  bettersys (Python edition) - one-click EXE builder for Windows.
REM
REM  Double-click this file. It will:
REM    1. Make sure Python is installed (tells you how to get it if not).
REM    2. Install PyInstaller + psutil (one time, needs internet THIS step only).
REM    3. Build a single self-contained  dist\bettersys.exe
REM
REM  The resulting bettersys.exe runs fully OFFLINE and needs no Python.
REM ===========================================================================
setlocal
cd /d "%~dp0"

echo.
echo  ============================================================
echo    Building bettersys.exe ...
echo  ============================================================
echo.

REM --- Find Python ----------------------------------------------------------
where python >nul 2>&1
if %errorlevel%==0 (
    set "PY=python"
) else (
    where py >nul 2>&1
    if %errorlevel%==0 (
        set "PY=py"
    ) else (
        echo  [!] Python was not found.
        echo      Please install Python 3.9+ from https://www.python.org/downloads/
        echo      During install, TICK "Add python.exe to PATH".
        echo.
        pause
        exit /b 1
    )
)

echo  [1/3] Using Python: 
%PY% --version

echo.
echo  [2/3] Installing build tools (PyInstaller, psutil)...
%PY% -m pip install --upgrade pip >nul
%PY% -m pip install pyinstaller psutil
if %errorlevel% neq 0 (
    echo  [!] Could not install build tools. Check your internet connection.
    pause
    exit /b 1
)

echo.
echo  [3/3] Compiling bettersys.exe (this can take a minute)...
%PY% -m PyInstaller --noconfirm bettersys.spec
if %errorlevel% neq 0 (
    echo  [!] Build failed. See the messages above.
    pause
    exit /b 1
)

echo.
echo  ============================================================
echo    DONE!  Your program is here:
echo        %cd%\dist\bettersys.exe
echo.
echo    Double-click it to run. It works offline and needs no Python.
echo  ============================================================
echo.
pause
endlocal
