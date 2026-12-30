# PoogeyTools PC sync: keeps all your Poogey Tools saved data the same on
# every PC, through a shared folder (OneDrive by default), for PCs that are
# never in game at the same time (the in-game sync needs both online).
#
# For each WoW account folder, while WoW is closed (WoW reads the file when
# it starts and writes it when you log out):
#   - this PC changed it since the last sync, the shared copy didn't: send it
#     (Saved\<account>.lua in the shared folder);
#   - the shared copy changed, this PC's didn't: take it (this PC's file is
#     backed up first);
#   - both changed (a session on each PC that didn't sync in between): the
#     newer file wins, and the other is backed up and also put in
#     PCSyncData.lua, so the addon merges its newer characters back in at
#     login (PCSync.lua).
#   - the first sync on a PC whose data differs from the shared copy: take
#     the shared copy, and the addon merges this PC's old characters, bags,
#     Demand and Sales into it at login.
# Backups go to _forever_\PoogeyTools Backups (the last 30 per account).
# It only ever touches PoogeyTools.lua in SavedVariables, never other files.
#
# Usage (Set-Up-PC-Sync.bat does this for you):
#   PCSync.ps1               sync once and say what happened
#   PCSync.ps1 -Quiet        sync once, log only (the scheduled task uses this)
#   PCSync.ps1 -Install      sync every 5 minutes in the background, and now
#   PCSync.ps1 -Uninstall    stop the background sync
#   PCSync.ps1 -Folder <dir> use <dir> as the shared folder from now on
#   PCSync.ps1 -Watch        keep running and sync the moment WoW starts (before
#                            you pick a character, which is when WoW reads the
#                            file) and again as soon as it closes. -Install
#                            starts it at every Windows sign-in.
#   PCSync.ps1 -Starting     sync once even though WoW has just started (the
#                            watcher uses this; only within 20 s of its start)

param(
    [switch]$Quiet,
    [switch]$Install,
    [switch]$Uninstall,
    [switch]$Watch,
    [switch]$Starting,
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
$watchTask = 'PoogeyTools PC Sync Watcher'
$startWindow = 20   # seconds after WoW starts that -Starting may still sync
$pc = ($env:COMPUTERNAME -replace '[^A-Za-z0-9_.-]', '_')
$latin1 = [Text.Encoding]::GetEncoding(28591)   # one char per byte, both ways
$backupRoot = Join-Path $forever 'PoogeyTools Backups'
$rescueDir = Join-Path $backupRoot 'Rescue'
$stateFile = Join-Path $backupRoot ('sync-state-' + $pc + '.txt')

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

# A network share answers (port 445 within 3 s) and the folder is there.
function Test-ShareUp([string]$share) {
    $hostName = $share.TrimStart('\').Split('\')[0]
    $c = New-Object Net.Sockets.TcpClient
    try {
        $r = $c.BeginConnect($hostName, 445, $null, $null)
        if (-not $r.AsyncWaitHandle.WaitOne(3000) -or -not $c.Connected) { return $false }
    } catch { return $false } finally { $c.Close() }
    return (Test-Path -LiteralPath $share)
}

function Get-WowProcess {
    # Only names with "wow" in them get their path read (reading every
    # process's path costs real CPU when the watcher polls).
    return @(Get-Process -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessName -match '^Wow(Classic|ClassicT|ClassicB|T|B|-64)?$' -or
            ($_.ProcessName -match 'wow' -and $_.Path -and $_.Path.StartsWith($wowRoot, [StringComparison]::OrdinalIgnoreCase) -and
             $_.ProcessName -notmatch 'Launcher|Error|Crash') })   # the launcher can stay open: not the game
}

# WoW reads Poogey Tools' file only when you enter the world with a
# character, so with -Starting a game started in the last 20 seconds (still
# on the login or character screen) doesn't count.
function Test-WowRunning {
    foreach ($p in Get-WowProcess) {
        if (-not $Starting) { return $true }
        $t0 = $null
        try { $t0 = $p.StartTime } catch { }
        if (-not $t0 -or $t0 -lt (Get-Date).AddSeconds(-$startWindow)) { return $true }
    }
    return $false
}

# Writes bytes to $path through a temp file, so a reader never sees half a
# file and the file is never missing.
function Write-Atomic([string]$path, [byte[]]$bytes) {
    $tmp = $path + '.' + $PID + '.tmp'
    [IO.File]::WriteAllBytes($tmp, $bytes)
    if (Test-Path -LiteralPath $path) {
        try {
            [IO.File]::Replace($tmp, $path, [NullString]::Value)
        } catch {
            # Some network shares (a Mac's) can't do that: overwrite instead.
            [IO.File]::Copy($tmp, $path, $true)
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
    } else {
        Move-Item -LiteralPath $tmp -Destination $path -Force
    }
}

function Get-Hash([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
}

# A whole saved-data file (not one WoW or OneDrive is still writing).
function Test-Complete([string]$path) {
    $text = $latin1.GetString([IO.File]::ReadAllBytes($path))
    return ($text -match '^\s*PoogeyToolsDB\s*=\s*\{' -and $text -match '\}\s*$')
}

# The install ID inside a saved-data file ('none' if it has none yet).
function Get-InstallId([string]$path) {
    $m = [regex]::Match($latin1.GetString([IO.File]::ReadAllBytes($path)), '(?m)^\["accountId"\] = "([0-9a-fA-F]{1,32})"')
    if ($m.Success) { return $m.Groups[1].Value }
    return 'none'
}

# State: account -> hash of the file both sides had at the last sync.
function Read-State {
    $s = @{}
    if (Test-Path -LiteralPath $stateFile) {
        foreach ($l in Get-Content -LiteralPath $stateFile) {
            $p = $l.Split('=', 2)
            if ($p.Count -eq 2 -and $p[0]) { $s[$p[0]] = $p[1] }
        }
    }
    return $s
}
function Save-State($s) {
    if (-not (Test-Path -LiteralPath $backupRoot)) { New-Item -ItemType Directory -Path $backupRoot | Out-Null }
    $lines = @($s.Keys | Sort-Object | ForEach-Object { $_ + '=' + $s[$_] })
    Set-Content -LiteralPath $stateFile -Value $lines -Encoding ASCII
}

# 'before-update' backups rotate (the last 30 per account); first-sync and
# clash backups are kept for good in <account>\Kept.
function Backup-File([string]$path, [string]$acct, [string]$why) {
    $dir = Join-Path $backupRoot $acct
    if ($why -ne 'before-update') { $dir = Join-Path $dir 'Kept' }
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $dest = Join-Path $dir ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $why + '.lua')
    Copy-Item -LiteralPath $path -Destination $dest -Force
    if ($why -eq 'before-update') {
        Get-ChildItem -LiteralPath $dir -Filter '*.lua' -File | Sort-Object Name -Descending |
            Select-Object -Skip 30 | Remove-Item -Force -ErrorAction SilentlyContinue
    }
    return $dest
}

# A copy the addon merges back in at login (PCSync.lua). $owner is the
# install ID in the file this PC keeps for that account: both WoW accounts
# load the same inbox, and only that account merges it.
function Save-Rescue([string]$path, [string]$acct, [string]$why, [string]$owner) {
    if (-not (Test-Path -LiteralPath $rescueDir)) { New-Item -ItemType Directory -Path $rescueDir | Out-Null }
    $name = $pc + '-' + $acct + '-' + $why + '-' + (Get-Date -Format 'yyyyMMddHHmmss') + '-' + $owner + '.lua'
    $dest = Join-Path $rescueDir $name
    Copy-Item -LiteralPath $path -Destination $dest -Force
    (Get-Item -LiteralPath $dest).LastWriteTime = Get-Date   # its 14 days start now
}

# The shared copy's .meta: line 1 "PC|time saved", line 2 the hashes of
# every version it grew from, oldest first (its lineage). $null if the meta
# doesn't match the copy yet (OneDrive syncs the two files separately).
function Read-Meta([string]$remote, [string]$hR) {
    $meta = $remote + '.meta'
    if (-not (Test-Path -LiteralPath $meta)) {
        # Lost or never made: treat the copy as having no history, so a
        # difference counts as a clash (both sides kept) rather than stalling.
        return @{ At = (Get-Item -LiteralPath $remote).LastWriteTimeUtc; Hist = @($hR) }
    }
    $l = @(Get-Content -LiteralPath $meta)
    if ($l.Count -eq 0 -or -not $l[0]) { return $null }
    $p = $l[0].Split('|')
    $at = 0L
    if ($p.Count -lt 2 -or -not [int64]::TryParse($p[1], [ref]$at)) { return $null }
    $hist = @()
    if ($l.Count -ge 2) { $hist = @($l[1].Split(' ') | Where-Object { $_ }) }
    if ($hist.Count -eq 0) {
        # Written by the first version of this script (only ever on one PC).
        $hist = @($hR)
    } elseif ($hist[-1] -ne $hR) {
        return $null
    }
    return @{ At = ([datetime]'1970-01-01' + [timespan]::FromSeconds($at)); Hist = $hist }
}

function Send-File([string]$local, [string]$remote, [string[]]$hist) {
    $h = Get-Hash $local
    $hist = @($hist | Where-Object { $_ -and $_ -ne $h }) + @($h)
    if ($hist.Count -gt 200) { $hist = $hist[($hist.Count - 200)..($hist.Count - 1)] }
    $at = [int64](((Get-Item -LiteralPath $local).LastWriteTimeUtc - [datetime]'1970-01-01').TotalSeconds)
    Write-Atomic $remote ([IO.File]::ReadAllBytes($local))
    Write-Atomic ($remote + '.meta') ([Text.Encoding]::ASCII.GetBytes($pc + '|' + $at + "`r`n" + ($hist -join ' ') + "`r`n"))
}

# Takes the shared copy. Its file time becomes the time it was saved on the
# other PC (not now), so a later clash compares real play times.
function Get-File([string]$remote, [string]$local, $at) {
    $bytes = [IO.File]::ReadAllBytes($remote)   # read first: a slow share can't delay the write past the check
    if (Test-WowRunning) { throw 'WoW started while syncing' }
    Write-Atomic $local $bytes
    if ($at) { (Get-Item -LiteralPath $local).LastWriteTimeUtc = $at }
}

function Sync-Account([string]$acct, [string]$svDir, [string]$saved, $state) {
    $local = Join-Path $svDir 'PoogeyTools.lua'
    $remote = Join-Path $saved ($acct + '.lua')
    $hasL = Test-Path -LiteralPath $local
    $hasR = Test-Path -LiteralPath $remote
    if (-not $hasL -and -not $hasR) { return }
    if ($hasL -and -not (Test-Complete $local)) { Write-Log "$acct`: this PC's saved data doesn't look complete, skipped."; return }
    if ($hasR -and -not (Test-Complete $remote)) { Write-Log "$acct`: the shared copy is still syncing, trying again later."; return }
    # OneDrive keeps both when two PCs send at once ("<account>-<PC>.lua"):
    # that case is handled below (lineage), the extra copy is only noted.
    foreach ($c in @(Get-ChildItem -LiteralPath $saved -Filter ($acct + '-*.lua') -File -ErrorAction SilentlyContinue)) {
        Write-Log "$acct`: OneDrive kept a second copy ($($c.Name)); it isn't used, and is safe to delete."
    }
    $hL = Get-Hash $local
    $hR = Get-Hash $remote
    $base = $state[$acct]
    if ($hL -eq $hR) { $state[$acct] = $hL; return }
    if (-not $hasR) {
        Send-File $local $remote @()
        $state[$acct] = $hL
        Write-Log "$acct`: sent this PC's data to the shared folder."
        return
    }
    $meta = Read-Meta $remote $hR
    if (-not $meta) { Write-Log "$acct`: the shared copy is still syncing, trying again later."; return }
    if (-not $hasL) {
        Get-File $remote $local $meta.At
        $state[$acct] = $hR
        Write-Log "$acct`: took the shared data (this PC had none)."
        return
    }
    if (-not $base) {
        # First sync on this PC: take the shared data, merge ours in at login.
        $bk = Backup-File $local $acct 'before-first-sync'
        Save-Rescue $local $acct 'first' (Get-InstallId $remote)
        Get-File $remote $local $meta.At
        $state[$acct] = $hR
        Write-Log "$acct`: first sync: took the shared data. This PC's own characters (with their chats and ledger), bags, Demand and Sales are merged in when you next log in to that account here (within 14 days) (backup: $bk)."
        return
    }
    $grewFromOurs = $meta.Hist -contains $base
    if ($hL -eq $base -and $grewFromOurs) {
        Backup-File $local $acct 'before-update' | Out-Null
        Get-File $remote $local $meta.At
        $state[$acct] = $hR
        Write-Log "$acct`: took newer data from your other PC."
        return
    }
    if ($hR -eq $base) {
        Send-File $local $remote $meta.Hist
        $state[$acct] = $hL
        Write-Log "$acct`: sent this PC's data to the shared folder."
        return
    }
    # Both changed since the last sync (or the shared copy didn't grow from
    # what this PC last had): the newer one wins, the other is backed up and
    # its newer characters are merged back in at the next login here.
    $tL = (Get-Item -LiteralPath $local).LastWriteTimeUtc
    if ($tL -ge $meta.At) {
        $bk = Backup-File $remote $acct 'clash-other-pc'
        Save-Rescue $remote $acct 'clash' (Get-InstallId $local)
        Send-File $local $remote $meta.Hist
        $state[$acct] = $hL
        Write-Log "$acct`: both PCs changed it; kept this PC's (newer). The other PC's newer characters are merged in at your next login on this PC (backup: $bk)."
    } else {
        $bk = Backup-File $local $acct 'clash-this-pc'
        Save-Rescue $local $acct 'clash' (Get-InstallId $remote)
        Get-File $remote $local $meta.At
        $state[$acct] = $hR
        Write-Log "$acct`: both PCs changed it; took the other PC's (newer). This PC's newer characters are merged in at your next login on this PC (backup: $bk)."
    }
}

# The shared folder is in OneDrive but OneDrive isn't running: nothing would
# reach the other PC. Start it (in the background) and say so.
function Start-OneDriveIfNeeded([string]$share) {
    $od = $env:OneDrive
    if (-not $od) { $od = $env:OneDriveConsumer }
    if (-not $od -or -not $share.StartsWith($od, [StringComparison]::OrdinalIgnoreCase)) { return }
    if (Get-Process -Name 'OneDrive' -ErrorAction SilentlyContinue) { return }
    $exe = @((Join-Path $env:LOCALAPPDATA 'Microsoft\OneDrive\OneDrive.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft OneDrive\OneDrive.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft OneDrive\OneDrive.exe')) |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($exe) {
        try {
            Start-Process -FilePath $exe -ArgumentList '/background'
            Write-Log 'OneDrive was not running, so your data could not reach your other PC: started it.'
            return
        } catch { }
    }
    Write-Log 'OneDrive is not running, so your data cannot reach your other PC. Start OneDrive (and let it start with Windows).'
}

function Invoke-Sync([string]$share) {
    Start-OneDriveIfNeeded $share
    if (Test-WowRunning) {
        Write-Log 'WoW is running: syncing once it closes.'
        return
    }
    $saved = Join-Path $share 'Saved'
    if (-not (Test-Path -LiteralPath $saved)) { New-Item -ItemType Directory -Path $saved | Out-Null }
    $state = Read-State
    $dirs = @(Get-ChildItem -Path (Join-Path $forever 'WTF\Account') -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'SavedVariables') })
    if ($dirs.Count -eq 0) { Write-Log 'No WoW account folders on this PC yet (log in once first).' }
    foreach ($d in $dirs) {
        $acct = $d.Name -replace '[^A-Za-z0-9_.-]', '_'
        try {
            Sync-Account $acct (Join-Path $d.FullName 'SavedVariables') $saved $state
        } catch {
            Write-Log ("$acct`: sync failed: " + $_.Exception.Message)
        }
        Save-State $state
    }
}

# Puts the rescue copies (first sync, clashes) into PCSyncData.lua for the
# addon to merge at login. Each is read once (PCSync.lua remembers it) and
# deleted after 14 days.
function Invoke-Import {
    if (Test-Path -LiteralPath $rescueDir) {
        Get-ChildItem -LiteralPath $rescueDir -Filter '*.lua' -File |
            Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-14) } |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }
    $others = @(Get-ChildItem -LiteralPath $rescueDir -Filter '*.lua' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Length -lt 50MB } | Sort-Object Name)
    $parts = New-Object 'System.Collections.Generic.List[byte[]]'
    $head = "-- Made by PCSync.ps1 from backups of Poogey Tools data to merge back in.`n" +
        "-- Don't edit it: it is rebuilt every few minutes. Safe to delete.`n" +
        "local _, ns = ...`nns.pcSyncInbox = {`n"
    $parts.Add($latin1.GetBytes($head))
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
        $owner = ($from -split '-')[-1] -replace '[^0-9a-zA-Z]', ''
        $parts.Add($latin1.GetBytes("{ from = `"$from`", at = $at, rescue = true, owner = `"$owner`", text = [$eq[`n"))
        $parts.Add($bytes)
        $parts.Add($latin1.GetBytes("`n]$eq] },`n"))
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
        -Principal $principal -Description 'Keeps Poogey Tools saved data the same on your PCs (PCSync.ps1 in the addon folder).' -Force | Out-Null
    # The watcher: runs all the time you're signed in, so starting WoW from
    # Battle.net (or anywhere) syncs first.
    $wAction = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('//B //Nologo "' + $vbs + '" -Watch')
    $wSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $watchTask -Action $wAction -Trigger @($logon) -Settings $wSettings `
        -Principal $principal -Description 'Syncs Poogey Tools saved data the moment WoW starts and when it closes (PCSync.ps1 -Watch).' -Force | Out-Null
    Start-ScheduledTask -TaskName $watchTask
    Write-Log "Background sync is on: when WoW starts and closes, every 5 minutes, and when you sign in to Windows."
}

# Runs one sync in its own process and waits for it (at most a minute).
function Invoke-Child([string[]]$extra) {
    $args2 = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden',
        '-File', ('"' + (Join-Path $addon 'PCSync.ps1') + '"'), '-Quiet') + $extra
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $args2 -WindowStyle Hidden -PassThru
    if (-not $p.WaitForExit(60000)) { Write-Log 'A sync took over a minute; carrying on.' }
}

# Polls for WoW every 2 seconds. Only the moments it starts and closes
# count: a game already running when the watcher starts is left alone.
# Stops when PC sync is turned off, and restarts itself when this script is
# updated.
function Invoke-Watch {
    $one = New-Object Threading.Mutex($false, 'Local\PoogeyToolsPCSyncWatch')
    $got = $false
    try { $got = $one.WaitOne(0) } catch [Threading.AbandonedMutexException] { $got = $true }
    if (-not $got) { return }   # a watcher is running already
    $me = Join-Path $addon 'PCSync.ps1'
    $myTime = (Get-Item -LiteralPath $me).LastWriteTimeUtc
    Write-Log 'Watching for WoW: syncs when it starts and when it closes.'
    $was = (Get-WowProcess).Count -gt 0
    $tick = 0
    while ($true) {
        Start-Sleep -Seconds 2
        try {
            $now = (Get-WowProcess).Count -gt 0
            if ($now -and -not $was) {
                Invoke-Child @('-Starting')
                # Also bring the addon up to date, if auto-update is set up here.
                $au = Join-Path $addon 'AutoUpdate.ps1'
                if ((Test-Path -LiteralPath $au) -and (Get-ScheduledTask -TaskName 'PoogeyTools Auto Update' -ErrorAction SilentlyContinue)) {
                    Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile', '-NonInteractive',
                        '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $au + '"'), '-Quiet') | Out-Null
                }
            } elseif ($was -and -not $now) {
                Start-Sleep -Seconds 5   # let WoW finish writing its files
                if ((Get-WowProcess).Count -eq 0) { Invoke-Child @() } else { $now = $true }
            }
            $was = $now
            $tick++
            if (-not $now -and $tick % 30 -eq 0) {
                if (-not (Get-ScheduledTask -TaskName $watchTask -ErrorAction SilentlyContinue)) {
                    Write-Log 'PC sync was turned off: the watcher stops.'
                    return
                }
                if ((Get-Item -LiteralPath $me).LastWriteTimeUtc -ne $myTime) {
                    $one.ReleaseMutex()
                    Start-Process -FilePath 'wscript.exe' -ArgumentList @('//B', '//Nologo', ('"' + (Join-Path $addon 'PCSync.vbs') + '"'), '-Watch')
                    Write-Log 'PC sync was updated: the watcher restarts.'
                    return
                }
            }
        } catch {
            Write-Log ('Watcher: ' + $_.Exception.Message)
        }
    }
}

# Stops a running watcher (turning PC sync off).
function Stop-Watcher {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*PCSync.ps1*-Watch*' -and $_.ProcessId -ne $PID } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

try {
    if ($Uninstall) {
        $any = $false
        foreach ($n in @($watchTask, $taskName)) {
            if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) {
                Unregister-ScheduledTask -TaskName $n -Confirm:$false
                $any = $true
            }
        }
        Stop-Watcher
        if ($any) {
            Write-Log 'Background sync is off. Your data and the shared folder are left as they are.'
        } else {
            Write-Log 'Background sync was not on.'
        }
        exit 0
    }
    if ($Watch) { Invoke-Watch; exit 0 }
    # One run at a time (the task, the watcher, the Play WoW shortcut and the
    # .bat can overlap). The sync at WoW's start waits only a few seconds:
    # after that it would be too late to change the file safely.
    $mutex = New-Object Threading.Mutex($false, 'Local\PoogeyToolsPCSync')
    $wait = 0
    if ($Starting) { $wait = 6000 }
    $got = $false
    try { $got = $mutex.WaitOne($wait) } catch [Threading.AbandonedMutexException] { $got = $true }
    if (-not $got) { Write-Log 'Another PC sync is running; skipped this one.'; exit 0 }
    try {
        $share = Get-ShareFolder
        if ($share.StartsWith('\\') -and -not (Test-ShareUp $share)) {
            # A network folder (the Mac mini): asleep, off or not signed in.
            if ($Install) { Install-Task }
            Write-Log "Can't reach the shared folder $share (is that computer asleep or off, or has Windows not saved its password? Open it once in File Explorer). Nothing synced; trying again later." 
            exit 0
        }
        if (-not (Test-Path -LiteralPath $share)) { New-Item -ItemType Directory -Path $share | Out-Null }
        if ($Install) { Install-Task }
        Invoke-Sync $share
        Invoke-Import
    } finally {
        $mutex.ReleaseMutex()
    }
    exit 0
}
catch {
    Write-Log ('PC sync failed: ' + $_.Exception.Message)
    exit 1
}