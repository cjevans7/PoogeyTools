# PoogeyTools PC sync: passes Demand and Sales between your PCs through a
# shared folder (OneDrive by default), for PCs that are never in game at the
# same time (the in-game sync needs both online).
#
#   Export  copies this PC's saved data (WTF\Account\*\SavedVariables\
#           PoogeyTools.lua) to the shared folder as <PC>-<account>.lua,
#           only while WoW is closed (WoW writes that file when you log out).
#   Import  puts the other PCs' copies into PCSyncData.lua in this addon
#           folder. The addon reads it when you log in (PCSync.lua) and
#           merges their Demand and Sales; nothing else is taken from it.
#
# It never writes to WTF or SavedVariables: it only reads them.
#
# Usage (Set-Up-PC-Sync.bat does this for you):
#   PCSync.ps1               sync once and say what happened
#   PCSync.ps1 -Quiet        sync once, log only (the scheduled task uses this)
#   PCSync.ps1 -Install      sync every 5 minutes in the background, and now
#   PCSync.ps1 -Uninstall    stop the background sync
#   PCSync.ps1 -Folder <dir> use <dir> as the shared folder from now on

param(
    [switch]$Quiet,
    [switch]$Install,
    [switch]$Uninstall,
    [string]$Folder = ''
)

$ErrorActionPreference = 'Stop'
$addon = $PSScriptRoot
$forever = (Resolve-Path (Join-Path $addon '..\..\..')).ProviderPath
$wowRoot = (Split-Path $forever -Parent).TrimEnd('\') + '\'   # the WoW install folder
$cfgFile = Join-Path $addon 'PCSync.cfg'
$logFile = Join-Path $addon 'PCSync.log'
$dataFile = Join-Path $addon 'PCSyncData.lua'
$taskName = 'PoogeyTools PC Sync'
$pc = ($env:COMPUTERNAME -replace '[^A-Za-z0-9_.-]', '_')
$latin1 = [Text.Encoding]::GetEncoding(28591)   # one char per byte, both ways

function Write-Log([string]$msg) {
    $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $msg
    if (-not $Quiet) { Write-Host $msg }
    try {
        $old = @()
        if (Test-Path $logFile) { $old = @(Get-Content $logFile -Tail 300) }
        Set-Content -Path $logFile -Value ($old + $line) -Encoding UTF8
    } catch { }
}

# The shared folder: PCSync.cfg if set, else OneDrive.
function Get-ShareFolder {
    if ($Folder) {
        $Folder = $Folder.Trim().Trim([char]34).TrimEnd([char]92)
        Set-Content -Path $cfgFile -Value $Folder -Encoding UTF8
        return $Folder
    }
    if (Test-Path $cfgFile) {
        $f = (Get-Content $cfgFile -TotalCount 1).Trim()
        if ($f) { return $f }
    }
    $od = $env:OneDrive
    if (-not $od) { $od = $env:OneDriveConsumer }
    if (-not $od) { throw 'OneDrive is not set up on this PC. Run Set-Up-PC-Sync.bat and type a shared folder instead.' }
    return (Join-Path $od 'PoogeyTools PC Sync')
}

function Test-WowRunning {
    return [bool](Get-Process -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessName -match '^Wow(Classic|ClassicT|ClassicB|T|B|-64)?$' -or
            ($_.Path -and $_.Path.StartsWith($wowRoot, [StringComparison]::OrdinalIgnoreCase) -and
             $_.ProcessName -notmatch 'Launcher|Error|Crash') })   # the launcher can stay open: not the game
}

function Test-SameBytes([string]$a, [string]$b) {
    if (-not (Test-Path $b)) { return $false }
    if ((Get-Item $a).Length -ne (Get-Item $b).Length) { return $false }
    $ha = (Get-FileHash -Path $a -Algorithm SHA256).Hash
    $hb = (Get-FileHash -Path $b -Algorithm SHA256).Hash
    return $ha -eq $hb
}

# Writes bytes to $path through a temp file, so a reader never sees half a file.
function Write-Atomic([string]$path, [byte[]]$bytes) {
    $tmp = $path + '.' + $PID + '.tmp'
    [IO.File]::WriteAllBytes($tmp, $bytes)
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

function Invoke-Export([string]$share) {
    if (Test-WowRunning) {
        Write-Log 'WoW is running: not sending this PC''s data until it closes.'
        return
    }
    $files = @(Get-ChildItem -Path (Join-Path $forever 'WTF\Account') -Directory -ErrorAction SilentlyContinue |
        ForEach-Object { Join-Path $_.FullName 'SavedVariables\PoogeyTools.lua' } |
        Where-Object { Test-Path -LiteralPath $_ })
    if ($files.Count -eq 0) { Write-Log 'No Poogey Tools saved data on this PC yet (log in once first).' }
    foreach ($src in $files) {
        $acct = Split-Path (Split-Path (Split-Path $src -Parent) -Parent) -Leaf
        $acct = $acct -replace '[^A-Za-z0-9_.-]', '_'
        $dest = Join-Path $share ($pc + '-' + $acct + '.lua')
        if (Test-SameBytes $src $dest) { continue }
        $bytes = [IO.File]::ReadAllBytes($src)
        # A file WoW is still writing, or an empty one, isn't worth sending.
        $text = $latin1.GetString($bytes)
        if ($text -notmatch 'PoogeyToolsDB\s*=\s*\{' -or $text -notmatch '\}\s*$') {
            Write-Log "Skipped $acct's saved data: it doesn't look complete."
            continue
        }
        Write-Atomic $dest $bytes
        Write-Log "Sent this PC's data ($acct) to the shared folder."
    }
}

function Invoke-Import([string]$share) {
    # The names this PC's export uses (exactly, so "GAMER" never skips "GAMER-2").
    $mine = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    Get-ChildItem -Path (Join-Path $forever 'WTF\Account') -Directory -ErrorAction SilentlyContinue |
        ForEach-Object { [void]$mine.Add($pc + '-' + ($_.Name -replace '[^A-Za-z0-9_.-]', '_') + '.lua') }
    $others = @(Get-ChildItem -LiteralPath $share -Filter '*.lua' -File -ErrorAction SilentlyContinue |
        Where-Object { -not $mine.Contains($_.Name) -and $_.Length -lt 50MB } |
        Sort-Object Name)
    $parts = New-Object 'System.Collections.Generic.List[byte[]]'
    $head = "-- Made by PCSync.ps1 from your other PCs' Poogey Tools data. Don't edit it:`n" +
        "-- it is rebuilt every few minutes. Safe to delete (it is made again).`n" +
        "local _, ns = ...`nns.pcSyncInbox = {`n"
    $parts.Add($latin1.GetBytes($head))
    $names = @()
    foreach ($f in $others) {
        $bytes = [IO.File]::ReadAllBytes($f.FullName)
        $text = $latin1.GetString($bytes)
        # A long bracket that never occurs in the text: one more "=" than
        # the longest closing bracket in it.
        $level = 1
        foreach ($m in [regex]::Matches($text, '\](=*)\]')) {
            if ($m.Groups[1].Length -ge $level) { $level = $m.Groups[1].Length + 1 }
        }
        $eq = '=' * $level
        $from = [IO.Path]::GetFileNameWithoutExtension($f.Name) -replace '[^A-Za-z0-9_.-]', '_'
        $at = [int64](($f.LastWriteTimeUtc - [datetime]'1970-01-01').TotalSeconds)
        $parts.Add($latin1.GetBytes("{ from = `"$from`", at = $at, text = [$eq[`n"))
        $parts.Add($bytes)
        $parts.Add($latin1.GetBytes("`n]$eq] },`n"))
        $names += $from
    }
    $parts.Add($latin1.GetBytes("}`n"))
    $ms = New-Object IO.MemoryStream
    foreach ($p in $parts) { $ms.Write($p, 0, $p.Length) }
    $new = $ms.ToArray()
    if (Test-Path $dataFile) {
        $old = [IO.File]::ReadAllBytes($dataFile)
        if ($old.Length -eq $new.Length -and [Convert]::ToBase64String($old) -eq [Convert]::ToBase64String($new)) { return }
    }
    Write-Atomic $dataFile $new
    if ($names.Count -gt 0) {
        Write-Log ('Got data from ' + ($names -join ', ') + '. It is merged in game when you next log in or /reload.')
    } else {
        Write-Log 'No other PC has sent data to the shared folder yet.'
    }
}

function Install-Task {
    $vbs = Join-Path $addon 'PCSync.vbs'
    $action = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('//B //Nologo "' + $vbs + '"')
    $every = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5)
    $logon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit (New-TimeSpan -Minutes 5) -MultipleInstances IgnoreNew
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger @($every, $logon) -Settings $settings `
        -Principal $principal -Description 'Passes Poogey Tools Demand and Sales between your PCs (PCSync.ps1 in the addon folder).' -Force | Out-Null
    Write-Log "Background sync is on: every 5 minutes, and when you sign in to Windows."
}

try {
    if ($Uninstall) {
        if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
            Write-Log 'Background sync is off. Your data and the shared folder are left as they are.'
        } else {
            Write-Log 'Background sync was not on.'
        }
        exit 0
    }
    $share = Get-ShareFolder
    if (-not (Test-Path -LiteralPath $share)) { New-Item -ItemType Directory -Path $share | Out-Null }
    if ($Install) { Install-Task }
    Invoke-Export $share
    Invoke-Import $share
    exit 0
}
catch {
    Write-Log ('PC sync failed: ' + $_.Exception.Message)
    exit 1
}
