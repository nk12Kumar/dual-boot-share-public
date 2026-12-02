@echo off
rem ---------------------------------------------------------------------------
rem  Double-click this file to change the size of the Shared drive.
rem  It asks how big you want it, then rebuilds the drive with your files
rem  copied across.  Everything is also written to resize-shared.log.
rem
rem  Windows line endings and no multi-line ( ) blocks on purpose: cmd.exe
rem  mis-parses those in a file saved with Unix line endings.
rem ---------------------------------------------------------------------------
setlocal
set "HERE=%~dp0"
set "SCRIPT=%HERE%3-change-shared-size.ps1"
set "LOG=%HERE%resize-shared.log"
title Change the Shared drive size

if not exist "%SCRIPT%" goto :noscript

net session >nul 2>&1
if errorlevel 1 goto :relaunch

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
echo Nothing was changed, or the message above says what to do next.
echo The full log is here:
echo    %LOG%
goto :done

:done
echo.
echo Press any key to close this window.
pause >nul
goto :end

:noscript
echo.
echo 3-change-shared-size.ps1 is missing from this folder.
echo Keep the files together and try again.
echo.
pause >nul

:end
endlocal
