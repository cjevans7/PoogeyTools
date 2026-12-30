' Runs PCSync.ps1 with no window, so the background sync never pops up
' over the game. Started by the "PoogeyTools PC Sync" and "PoogeyTools PC Sync
' Watcher" scheduled tasks.
Dim fso, dir
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
' -Watch (the watcher task) is passed on.
Dim extra, i
extra = ""
For i = 0 To WScript.Arguments.Count - 1
    If LCase(WScript.Arguments(i)) = "-watch" Then extra = extra & " " & WScript.Arguments(i)
Next
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\PCSync.ps1"" -Quiet" & extra, 0, False
