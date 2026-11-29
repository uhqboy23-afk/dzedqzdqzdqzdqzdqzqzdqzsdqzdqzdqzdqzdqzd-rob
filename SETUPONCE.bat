@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title ROB RUN - EOS Emulator Setup

echo ==========================================================
echo   ROB RUN - EOS / EasyAntiCheat emulator
echo ==========================================================
echo.
echo  Installs the proxy into the ROB RUN folder, backs up the
echo  original EOS SDK, and prepares the local server.
echo.
echo  Close the game before continuing.
echo.

set "LAUNCH="
set /p "ANSWER=Install and launch the game when done? [Y/n] "
if /i not "%ANSWER%"=="N" set "LAUNCH=-Launch"

echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1" %LAUNCH% %*
if errorlevel 1 (
    echo.
    echo Setup failed - read the message above.
    echo.
    pause
    exit /b 1
)

echo.
echo Setup finished.
echo   Next time just double-click PLAY.bat
echo   Logs   : eos-proxy.log and EACEmulator\eac-emulator-server.log
echo   Remove : double-click UNINSTALL.bat
echo.
pause
exit /b 0
