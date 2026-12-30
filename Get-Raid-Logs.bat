@echo off
rem Puts your raid boss kills (from your combat logs, and Warcraft Logs if you
rem add a key) into Poogey Tools. Double-click it after a raid, then /reload.
setlocal
title Poogey Tools raid logs
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RaidLogs.ps1"
if errorlevel 1 pause
