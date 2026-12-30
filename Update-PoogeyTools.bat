@echo off
rem Updates Poogey Tools to the newest code on GitHub, for a PoogeyTools
rem folder that is a git checkout. Double-click it, then /reload in game.
rem It never forces anything: if the update can't go through cleanly it
rem stops and says why.
setlocal
title Update Poogey Tools
rem cmd reads a batch file line by line while it runs, and git may replace
rem this very file. So run a copy from the temp folder instead.
if /i "%~1"=="--run" goto run
copy /y "%~f0" "%TEMP%\PoogeyToolsUpdate.bat" >nul
if errorlevel 1 goto run_here
call "%TEMP%\PoogeyToolsUpdate.bat" --run "%~dp0." & exit /b

:run_here
cd /d "%~dp0"
goto start

:run
cd /d "%~2"

:start
echo Updating Poogey Tools in %CD%
echo.

where git >nul 2>nul
if errorlevel 1 goto nogit
if not exist ".git" goto notgit

for /f "delims=" %%b in ('git rev-parse --abbrev-ref HEAD 2^>nul') do set "BRANCH=%%b"
if /i not "%BRANCH%"=="live" echo Note: this folder is on the "%BRANCH%" branch, not "live". Updating that branch anyway.

for /f "delims=" %%h in ('git rev-parse HEAD 2^>nul') do set "OLD=%%h"
rem PC sync and Get-Raid-Logs.bat write these on each PC; the game reports an
rem error when one is missing, so add empty ones. A file that is there is kept.
set "ADDED="
if not exist "PCSyncData.lua" set "ADDED=1"
if not exist "PCSyncData.lua" >"PCSyncData.lua" echo local _, ns = ...; ns.pcSyncInbox = {}
if not exist "RaidLogData.lua" set "ADDED=1"
if not exist "RaidLogData.lua" >"RaidLogData.lua" echo local _, ns = ...; ns.raidLogs = {}
git pull --ff-only
if errorlevel 1 goto pullfailed
for /f "delims=" %%h in ('git rev-parse HEAD 2^>nul') do set "NEW=%%h"
rem The raid website link (Raid Sync) is gone since Dec 2026: take away its
rem hidden task on a PC that had it, but only when its script is gone too.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-ScheduledTask -TaskName 'Poogey Raid Sync' -EA 0; if($t -and ([string]@($t.Actions)[0].Arguments) -match '([A-Za-z]:\\.*RaidSync\.vbs)' -and -not (Test-Path -LiteralPath $Matches[1])){Unregister-ScheduledTask -TaskName 'Poogey Raid Sync' -Confirm:$false}" >nul 2>nul

echo.
if "%OLD%"=="%NEW%" goto uptodate
echo What's new:
git --no-pager log --oneline --no-decorate %OLD%..%NEW%
echo.
git diff --quiet %OLD% %NEW% -- PoogeyTools.toc Bindings.xml
if errorlevel 1 goto restart
if defined ADDED goto restart
echo Done. In game, type /reload to load the new version.
goto end

:restart
echo Done. This update adds or changes files the game only reads at start up,
echo so fully QUIT and restart WoW this time. A /reload isn't enough.
goto end

:uptodate
if defined ADDED goto addedonly
echo Already up to date. Nothing to do.
goto end

:addedonly
echo The code was already up to date, but a file the game looks for was missing.
echo An empty one is there now: fully QUIT and restart WoW once.
goto end

:pullfailed
echo.
echo The update did not go through, and the code was not changed.
echo Git's message above says why: often files in this folder were edited by
echo hand, or there's no internet. Ask Claude to sort it out, then try again.
goto end

:notgit
echo This PoogeyTools folder is not a git checkout, so it can't update itself.
echo Opening the download page: get the newest zip and unzip it over this folder.
start "" "https://github.com/cjevans7/PoogeyTools/releases"
goto end

:nogit
echo Git is not installed, or not on your PATH. GitHub Desktop's own git does
echo not count. Install Git for Windows with this command, then run this again:
echo     winget install --id Git.Git -e
echo Opening the download page in the meantime.
start "" "https://github.com/cjevans7/PoogeyTools/releases"
goto end

:end
echo.
pause
