@echo off
rem Raid Sync: sends your raid results to the raid planner website and gets
rem the upcoming raids for the game (forever.poogeyspalace.com/raids).
rem Double-click it after you /reload or log out; it closes by itself.
rem The first time, it asks your name and the raid planner password.
title Raid Sync
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0RaidSync.ps1" %*
