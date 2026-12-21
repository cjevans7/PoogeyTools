' Runs RaidSync.ps1 -Auto with no window, so it never pops up over the
' game. Started by the "Poogey Raid Sync" scheduled task (RaidSync.bat -Install).
Dim fso, dir
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
' Waits for it to finish, so the task's "one at a time" and time limit apply.
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\RaidSync.ps1"" -Auto", 0, True
