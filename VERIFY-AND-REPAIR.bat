@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title ROB RUN - verify game files

echo ==========================================================
echo   ROB RUN - Steam file verification
echo ==========================================================
echo.
echo  This asks Steam to check the game files. Steam restores the
echo  original EOS SDK, so run FIX-AND-PLAY.bat afterwards to put
echo  the emulator back.
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FixAndPlay.ps1" -Verify %*
if errorlevel 1 (
    echo.
    echo Could not trigger the Steam check.
    echo.
    pause
    exit /b 1
)

echo.
pause
exit /b 0
