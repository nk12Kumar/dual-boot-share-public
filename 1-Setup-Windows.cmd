@echo off
rem Double-click this file. It runs the one-time Windows setup as administrator.
setlocal
set "SCRIPT=%~dp01-setup-windows.ps1"

net session >nul 2>&1
if errorlevel 1 (
    echo Requesting administrator rights - click "Yes" on the Windows prompt.
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs -ArgumentList '%*'"
    exit /b
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo.
    echo The setup did not finish. Read the messages above for the reason.
)
echo.
pause
