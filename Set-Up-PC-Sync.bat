@echo off
rem Sets up Poogey Tools PC sync on this PC: all your Poogey Tools saved data stays the same between
rem your PCs through a shared folder (OneDrive by default), even though the
rem PCs are never in game at the same time. Double-click it once on each PC.
setlocal
title Poogey Tools PC sync
cd /d "%~dp0"
set "PS=powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0PCSync.ps1""

echo Poogey Tools PC sync
echo.
echo  1  Turn on background sync (when WoW starts and closes, every 5 minutes) and sync now
echo  2  Sync now only
echo  3  Use a different shared folder (instead of OneDrive)
echo  4  Turn off background sync
echo.
choice /c 1234 /n /m "Pick 1, 2, 3 or 4: "
if errorlevel 4 goto off
if errorlevel 3 goto folder
if errorlevel 2 goto once

%PS% -Install
goto done

:once
%PS%
goto done

:folder
echo.
echo Type the full path of a folder both PCs can reach (for example a
echo Dropbox or Google Drive folder), then press Enter.
set /p "DIR=Folder: "
set "DIR=%DIR:"=%"
if "%DIR%"=="" goto done
%PS% -Install -Folder "%DIR%"
goto done

:off
%PS% -Uninstall
goto done

:done
echo.
echo Data from your other PC is merged in game the next time you log in or /reload.
echo The first time, fully restart WoW: a /reload can't load the new files.
pause
