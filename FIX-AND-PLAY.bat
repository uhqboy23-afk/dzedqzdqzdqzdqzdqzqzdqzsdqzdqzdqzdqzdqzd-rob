@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title ROB RUN - repair and play

echo ==========================================================
echo   ROB RUN - EAC emulator repair
echo ==========================================================
echo.
echo  Repairs the proxy, the backup, the server and the port,
echo  checks the EU region, launches the game and starts the
echo  anti-loop watchdog.
echo.
echo  Close the game before continuing.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FixAndPlay.ps1" %*
if errorlevel 1 (
    echo.
    echo Repair failed - read the message above.
    echo.
    pause
    exit /b 1
)

echo.
pause
exit /b 0
