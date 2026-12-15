' Runs AutoUpdate.ps1 with no window, so background updates never pop up
' over the game. Started by the "PoogeyTools Auto Update" scheduled task,
' and with -Play by the "Play WoW" desktop shortcut.
Dim fso, dir, extra
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
extra = " -Quiet"
If WScript.Arguments.Count > 0 Then
    If LCase(WScript.Arguments(0)) = "-play" Then extra = " -Play"
End If
' Waits for it to finish, so the scheduled task's "one at a time" and time
' limit settings apply.
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & dir & "\AutoUpdate.ps1""" & extra, 0, True
