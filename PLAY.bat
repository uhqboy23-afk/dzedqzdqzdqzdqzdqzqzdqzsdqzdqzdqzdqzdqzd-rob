@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title ROB RUN - EOS Emulator

echo ==========================================================
echo   ROB RUN - EOS / EasyAntiCheat emulator
echo ==========================================================
echo.
echo  Starting the local EOS server, then the game.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Play.ps1" %*
if errorlevel 1 (
    echo.
    echo Could not start. If this is the first run, execute SETUPONCE.bat.
    echo.
    pause
    exit /b 1
)

exit /b 0
