' Runs PCSync.ps1 with no window, so the background sync never pops up
' over the game. Started by the "PoogeyTools PC Sync" scheduled task.
Dim fso, dir
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\PCSync.ps1"" -Quiet", 0, False
