@echo off
rem Sets up automatic Poogey Tools updates on this PC: the addon pulls the
rem newest build from GitHub every 15 minutes in the background, and a
rem "Play WoW" desktop shortcut updates it before opening Battle.net.
rem Double-click it once on each PC. It never touches WTF or SavedVariables.
setlocal
title Poogey Tools auto-update
rem cmd reads a batch file line by line while it runs, and an update may
rem replace this very file. So run a copy from the temp folder instead.
if /i "%~1"=="--run" goto run
copy /y "%~f0" "%TEMP%\PoogeyToolsAutoSetup.bat" >nul
if errorlevel 1 goto run_here
call "%TEMP%\PoogeyToolsAutoSetup.bat" --run "%~dp0." & exit /b

:run_here
cd /d "%~dp0"
goto start

:run
cd /d "%~2"

:start
set "PS=powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%CD%\AutoUpdate.ps1""

echo Poogey Tools auto-update
echo.
echo  1  Turn on auto-update (every 15 minutes + Play WoW shortcut) and update now
echo  2  Update now only
echo  3  Turn off auto-update (removes the shortcut too)
echo.
choice /c 123 /n /m "Pick 1, 2 or 3: "
if errorlevel 3 goto off
if errorlevel 2 goto once
if errorlevel 1 goto install
goto done

:install
%PS% -Install
goto done

:once
%PS%
goto done

:off
%PS% -Uninstall
goto done

:done
echo.
echo If WoW is open, type /reload to load an update. What happened in the
echo background is written to AutoUpdate.log in this folder.
pause
