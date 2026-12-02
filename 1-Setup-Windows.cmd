@echo off
rem ---------------------------------------------------------------------------
rem  Double-click this file. It runs the one-time Windows setup as administrator.
rem  Every message is also written to setup-windows-log.txt next to this file, so
rem  nothing is lost if the window ever closes early.
rem
rem  Written with Windows line endings and without multi-line ( ) blocks on
rem  purpose: cmd.exe mis-parses those in a file saved with Unix line endings,
rem  which makes the window flash and vanish.
rem ---------------------------------------------------------------------------
setlocal
set "HERE=%~dp0"
set "SCRIPT=%HERE%1-setup-windows.ps1"
set "LOG=%HERE%setup-windows-log.txt"
title Shared drive setup

if not exist "%SCRIPT%" goto :noscript

net session >nul 2>&1
if errorlevel 1 goto :relaunch

echo Starting the setup. This window stays open until it finishes.
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :failed
goto :done

:relaunch
echo Asking Windows for administrator rights.
echo Click "Yes" on the prompt.
echo.
echo If no prompt appears: right-click this file and choose
echo    "Run as administrator".
powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs -ArgumentList '%*'"
goto :end

:failed
echo.
echo The setup did not finish.
echo The reason is in the text above, and in:
echo    %LOG%
goto :done

:done
echo.
echo Press any key to close this window.
pause >nul
goto :end

:noscript
echo.
echo 1-setup-windows.ps1 is missing from this folder.
echo Keep both files in the same folder and try again.
echo.
pause >nul

:end
endlocal
