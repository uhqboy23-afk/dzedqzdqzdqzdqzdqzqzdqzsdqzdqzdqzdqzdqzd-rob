@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title ROB RUN - EOS Emulator Uninstall

echo ==========================================================
echo   ROB RUN - EOS / EasyAntiCheat emulator - uninstall
echo ==========================================================
echo.
echo  Restores the original EOS SDK, removes EACEmulator\,
echo  config.json, steam_appid.txt and the proxy logs.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Uninstall.ps1" %*
if errorlevel 1 (
    echo.
    echo Uninstall failed - read the message above.
    echo If the original SDK is gone, verify the game files in Steam.
    echo.
    pause
    exit /b 1
)

echo.
echo Removed. If Steam verification is ever needed:
echo   Steam - ROB RUN - Properties - Installed Files - Verify integrity
echo.
pause
exit /b 0
