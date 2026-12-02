@echo off
rem ---------------------------------------------------------------------------
rem  Double-click this file. It asks how much space you want, then runs the
rem  one-time Windows setup as administrator.
rem
rem  Everything is also written to setup-windows-log.txt next to this file.
rem
rem  Written with Windows line endings and without multi-line ( ) blocks on
rem  purpose: cmd.exe mis-parses those in a file saved with Unix line endings,
rem  which makes the window flash and vanish.
rem ---------------------------------------------------------------------------
setlocal
set "HERE=%~dp0"
set "SCRIPT=%HERE%1-setup-windows.ps1"
set "LOG=%HERE%setup-windows-log.txt"
set "FROM_MENU=0"
set "SIZEGB=30"
set "ARGS=%*"
title Shared drive setup

if not exist "%SCRIPT%" goto :noscript

if not "%~1"=="" goto :haveargs
call :ask
set "ARGS=-SizeGB %SIZEGB%"

:haveargs
net session >nul 2>&1
if errorlevel 1 goto :relaunch

echo.
if "%FROM_MENU%"=="1" echo Starting the setup with %SIZEGB% GB for the shared drive.
if not "%FROM_MENU%"=="1" echo Starting the setup.
echo This window stays open until it finishes.
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %ARGS%
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :failed
goto :done

:ask
echo.
echo   ==========================================================
echo    How much space should the shared drive get?
echo   ==========================================================
echo.
for /f %%A in ('powershell -NoProfile -Command "[int][math]::Floor((Get-Volume -DriveLetter C).SizeRemaining/1GB)"') do set "FREEGB=%%A"
if not "%FREEGB%"=="" echo    Windows has about %FREEGB% GB free on C: right now.
echo.
echo      [1]  10 GB    documents only
echo      [2]  20 GB    documents and photos
echo      [3]  30 GB    also music, some video        [default]
echo      [4]  40 GB    video projects
echo.
echo    The space comes out of C:. Nothing is deleted or moved.
echo.
set "PICK="
set /p "PICK=   Type 1, 2, 3 or 4 then press Enter (Enter alone = 30 GB): "
if "%PICK%"=="1" set "SIZEGB=10"
if "%PICK%"=="2" set "SIZEGB=20"
if "%PICK%"=="3" set "SIZEGB=30"
if "%PICK%"=="4" set "SIZEGB=40"
set "FROM_MENU=1"
if "%PICK%"=="1" echo    Chosen: 10 GB
if "%PICK%"=="2" echo    Chosen: 20 GB
if "%PICK%"=="3" echo    Chosen: 30 GB
if "%PICK%"=="4" echo    Chosen: 40 GB
if "%PICK%"=="" echo    Chosen: 30 GB (default)
if not "%PICK%"=="" if not "%PICK%"=="1" if not "%PICK%"=="2" if not "%PICK%"=="3" if not "%PICK%"=="4" echo    Not a menu number - using 30 GB.
goto :eof

:relaunch
echo Asking Windows for administrator rights.
echo Click "Yes" on the prompt.
echo.
echo If no prompt appears: right-click this file and choose
echo    "Run as administrator".
powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs -ArgumentList '%ARGS%'"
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
