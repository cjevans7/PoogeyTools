# Poogey Tools auto-update: keeps this PoogeyTools folder (a git checkout on
# the "live" branch) up to date with GitHub, so every PC gets new builds by
# itself. Set-Up-Auto-Update.bat sets it up; you never need to run this by hand.
#
# It only ever touches this addon folder, through git. It never reads or
# writes WTF or SavedVariables, and it never forces anything: if the update
# can't go through cleanly (files edited by hand, local commits, no internet)
# it leaves the code alone and writes why in AutoUpdate.log. It also adds an
# empty PoogeyWebData.lua / PCSyncData.lua when missing (Add-MissingDataFiles).
#
# While WoW is running it still updates the addon's code (a /reload picks it
# up), but it waits with an update that adds or removes files, because the
# game only reads the file list at start-up and a /reload would then break.
#
# Usage (Set-Up-Auto-Update.bat does this for you):
#   AutoUpdate.ps1               update once and say what happened
#   AutoUpdate.ps1 -Quiet        update once, log only (the scheduled task uses this)
#   AutoUpdate.ps1 -Play         update (gives up within a minute), then
#                                open Battle.net (the "Play WoW" desktop shortcut)
#   AutoUpdate.ps1 -Install      update every 15 minutes in the background, add the
#                                "Play WoW" desktop shortcut, and update now
#   AutoUpdate.ps1 -Uninstall    stop the background updates, remove the shortcut

param(
    [switch]$Quiet,
    [switch]$Play,
    [switch]$Install,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
$addon = $PSScriptRoot
$forever = (Resolve-Path (Join-Path $addon '..\..\..')).ProviderPath.TrimEnd('\')   # the _forever_ folder
$wowRoot = Split-Path $forever -Parent                                              # the WoW install folder
$logFile = Join-Path $addon 'AutoUpdate.log'
$vbs = Join-Path $addon 'AutoUpdate.vbs'
$taskName = 'PoogeyTools Auto Update'
$shortcutNames = @('Play WoW.lnk', 'Play WoW (Poogey Tools).lnk')   # the second if you already have your own "Play WoW"
$branch = 'live'
$gitTimeout = 60   # seconds for each git step; -Play makes it shorter
if ($Play) { $Quiet = $true; $gitTimeout = 5 }

# Never let git stop and wait for a password or a sign-in window: the repo is
# public, so pulling needs neither, and a hidden prompt would hang forever.
$env:GIT_TERMINAL_PROMPT = '0'
$env:GCM_INTERACTIVE = 'never'

function Write-Log([string]$msg) {
    $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $msg
    if (-not $Quiet) { Write-Host $msg }
    try {
        $old = @()
        if (Test-Path $logFile) { $old = @(Get-Content $logFile -Tail 300) }
        Set-Content -Path $logFile -Value ($old + $line) -Encoding UTF8
    } catch { }
}

# Background runs would repeat the same line every 15 minutes: log it once.
function Write-LogOnce([string]$msg) {
    if ($Quiet -and (Test-Path $logFile)) {
        $last = @(Get-Content $logFile -Tail 1)
        if ($last.Count -gt 0 -and $last[0].EndsWith('  ' + $msg)) { return }
    }
    Write-Log $msg
}

# Runs git in the addon folder and returns @{ Code; Out }. Gives up (and
# kills git) after $seconds, so a dead network never holds anything up.
function Invoke-Git([string[]]$gitArgs, [int]$seconds = 0) {
    if ($seconds -le 0) { $seconds = $gitTimeout }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'git'
    $psi.Arguments = ($gitArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $psi.WorkingDirectory = $addon
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $p =[System.Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($seconds * 1000)) {
        try { $p.Kill() } catch { }
        return @{ Code = -1; Out = ''; Msg = "git took longer than $seconds seconds and was stopped" }
    }
    $p.WaitForExit()
    # Out is what git printed as its answer; Msg adds its warnings and errors, for the log.
    $out = $outTask.Result.Trim()
    return @{ Code = $p.ExitCode; Out = $out; Msg = ($out + ' ' + $errTask.Result.Trim()).Trim() }
}

# Turns a git error into a plain-language line for the log.
function Get-GitProblem([string]$out) {
    if ($out -match 'dubious ownership') {
        return ('Git does not trust this folder yet. Run this once in PowerShell, then try again: git config --global --add safe.directory "' + ($addon -replace '\\', '/') + '"')
    }
    if ($out -match 'index\.lock') { return 'Another update was running at the same moment; trying again later.' }
    if ($out -match 'Permission denied|Access is denied') { return 'Windows did not allow changing files in this folder: ' + $out }
    return $out
}

# Is the WoW client from this install running right now? A WoW whose folder
# can't be read (started as administrator) counts as running, to be safe.
function Test-GameRunning {
    $wows = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -like 'Wow*' -and $_.Name -notlike 'WowUp*' -and $_.Name -ne 'WowVoiceProxy' })
    foreach ($p in $wows) {
        $path = $null
        try { $path = $p.Path } catch { }
        if (-not $path) { return $true }
        if ($path.StartsWith($forever + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# The .toc lists two files that are made on each PC and never come from git:
# Raid Sync and PC sync write them. Without them the game reports an "Error
# loading" at every login, so a PC that uses neither gets empty ones (the
# release zip ships empty ones too). CreateNew never replaces a file that is there.
function Add-MissingDataFiles {
    $stubs = @{
        'PoogeyWebData.lua' = "-- Empty until Raid Sync writes the raid website's data here.`n"
        'PCSyncData.lua'    = "local _, ns = ...`nns.pcSyncInbox = {}`n"
    }
    foreach ($name in $stubs.Keys) {
        $path = Join-Path $addon $name
        if (Test-Path -LiteralPath $path) { continue }
        try {
            $bytes = [Text.Encoding]::ASCII.GetBytes($stubs[$name])
            $fs = [IO.File]::Open($path, [IO.FileMode]::CreateNew)
            try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
            Write-Log "Added an empty $name (quit and restart WoW once if it is open: the game only looks for new files at start-up)."
        } catch { Write-LogOnce ("Could not add an empty ${name}: " + $_.Exception.Message) }
    }
}

# One update. Everything it does goes to the log.
function Invoke-Update([int]$fetchSeconds) {
    Add-MissingDataFiles
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        Write-LogOnce 'Not updating: Git for Windows is not installed (winget install --id Git.Git -e).'
        return
    }
    if (-not (Test-Path (Join-Path $addon '.git'))) {
        Write-LogOnce 'Not updating: this PoogeyTools folder is not a git checkout.'
        return
    }
    $cur = Invoke-Git @('rev-parse', '--abbrev-ref', 'HEAD')
    if ($cur.Code -ne 0) { Write-LogOnce ('Not updating: ' + (Get-GitProblem $cur.Msg)); return }
    if ($cur.Out -ne $branch) {
        Write-LogOnce "Not updating: this folder is on the '$($cur.Out)' branch, not '$branch'."
        return
    }

    # Files edited by hand, or work in progress on this PC: leave them alone.
    $dirty = Invoke-Git @('status', '--porcelain', '--untracked-files=no')
    if ($dirty.Code -ne 0) { Write-LogOnce ('Not updating: ' + (Get-GitProblem $dirty.Msg)); return }
    if ($dirty.Out) {
        Write-LogOnce 'Not updating: some files in this folder have changes that are not committed (work in progress?). It updates again once they are committed or undone.'
        return
    }

    # A fetch stopped half way (timeout) can leave a lock file that would make
    # every later fetch fail. Clear old ones; a fresh one may be a running fetch.
    $refDir = Join-Path $addon '.git\refs\remotes\origin'
    if (Test-Path -LiteralPath $refDir) {
        Get-ChildItem -LiteralPath $refDir -Filter '*.lock' -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt (Get-Date).AddMinutes(-10) } |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -ErrorAction SilentlyContinue }
    }

    $f = Invoke-Git @('fetch', '--quiet', 'origin', $branch) $fetchSeconds
    if ($f.Code -ne 0) { Write-LogOnce ('Could not reach GitHub, trying again later: ' + (Get-GitProblem $f.Msg)); return }

    $o = Invoke-Git @('rev-parse', 'HEAD')
    $n = Invoke-Git @('rev-parse', "origin/$branch")
    if ($o.Code -ne 0 -or $n.Code -ne 0) {
        Write-LogOnce ('Not updating: ' + (Get-GitProblem ($o.Msg + ' ' + $n.Msg)))
        return
    }
    $old = $o.Out
    $new = $n.Out
    if ($old -eq $new) {
        if (-not $Quiet) { Write-Log 'Already up to date.' }
        return
    }

    $anc = Invoke-Git @('merge-base', '--is-ancestor', 'HEAD', "origin/$branch")
    if ($anc.Code -ne 0) {
        Write-LogOnce 'Not updating: this folder has its own commits that are not on GitHub. Ask Claude to sort it out.'
        return
    }

    # The game reads the file list (PoogeyTools.toc) and key bindings only at
    # start-up. If those change while it's running, a /reload would load the
    # new code without the new files, so wait until the game is closed.
    $d = Invoke-Git @('diff', '--name-only', $old, $new, '--', 'PoogeyTools.toc', 'Bindings.xml')
    $addsFiles = ($d.Code -ne 0) -or [bool]$d.Out   # if git can't tell, assume it does
    if ($addsFiles -and (Test-GameRunning)) {
        Write-LogOnce 'An update is waiting that adds new files, so it goes in once WoW is closed.'
        return
    }

    # A long limit: stopping git half way through changing files would leave
    # the folder a mix of two versions.
    $m = Invoke-Git @('merge', '--ff-only', '--quiet', "origin/$branch") 180
    if ($m.Code -ne 0) {
        Write-Log ('The update did not go through and nothing was changed: ' + (Get-GitProblem $m.Msg))
        return
    }
    $log = (Invoke-Git @('--no-pager', 'log', '--oneline', '--no-decorate', "$old..$new")).Out
    Write-Log ("Updated. What's new:`r`n" + $log)
    if (Test-GameRunning) { Write-Log 'WoW is open: type /reload in game to load the new version.' }
}

function Get-LaunchTarget {
    # Battle.net remembers which game you had selected, so opening it lands
    # on WoW with the Play button ready. Starting Wow.exe directly would skip
    # the Battle.net sign-in.
    foreach ($key in @('HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Battle.net',
                       'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Battle.net')) {
        try {
            $loc = (Get-ItemProperty -Path $key -ErrorAction Stop).InstallLocation
            if ($loc) {
                $bnet = Join-Path $loc 'Battle.net.exe'
                if (Test-Path -LiteralPath $bnet) { return $bnet }
            }
        } catch { }
    }
    foreach ($c in @((Join-Path ${env:ProgramFiles(x86)} 'Battle.net\Battle.net.exe'),
                     (Join-Path $env:ProgramFiles 'Battle.net\Battle.net.exe'),
                     (Join-Path $wowRoot 'World of Warcraft Launcher.exe'))) {
        if ($c -and (Test-Path -LiteralPath $c)) { return $c }
    }
    return $null
}

# Is the shortcut at $lnk one this script made (it runs AutoUpdate.vbs)?
function Test-OurShortcut([string]$lnk) {
    try {
        $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        return ($s.Arguments -like '*AutoUpdate.vbs*')
    } catch { return $false }
}

function Install-Task {
    $action = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('//B //Nologo "' + $vbs + '"')
    $every = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Minutes 15)
    $logon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit (New-TimeSpan -Minutes 5) -MultipleInstances IgnoreNew
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger @($every, $logon) -Settings $settings `
        -Principal $principal -Description 'Keeps the Poogey Tools addon up to date from GitHub (AutoUpdate.ps1 in the addon folder).' -Force | Out-Null
    Write-Log 'Background updates are on: every 15 minutes, and when you sign in to Windows.'

    # Use "Play WoW", unless you already have a "Play WoW" of your own.
    $desktop = [Environment]::GetFolderPath('Desktop')
    $lnk = $null
    foreach ($n in $shortcutNames) {
        $p = Join-Path $desktop $n
        if (-not (Test-Path -LiteralPath $p) -or (Test-OurShortcut $p)) { $lnk = $p; break }
    }
    if (-not $lnk) {
        Write-Log 'Did not add a Play WoW shortcut: your desktop already has shortcuts with those names.'
        return
    }
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $s.TargetPath = Join-Path $env:WINDIR 'System32\wscript.exe'
    $s.Arguments = '//B //Nologo "' + $vbs + '" -Play'
    $s.WorkingDirectory = $addon
    $wow = Join-Path $forever 'Wow.exe'
    if (Test-Path -LiteralPath $wow) { $s.IconLocation = $wow + ',0' }
    $s.Description = 'Updates Poogey Tools, then opens Battle.net to play'
    $s.Save()
    Write-Log ("Added the '" + ([IO.Path]::GetFileNameWithoutExtension($lnk)) + "' shortcut to your desktop: it updates Poogey Tools, then opens Battle.net.")
}

try {
    if ($Uninstall) {
        if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
            Write-Log 'Background updates are off.'
        } else {
            Write-Log 'Background updates were not on.'
        }
        $desktop = [Environment]::GetFolderPath('Desktop')
        foreach ($n in $shortcutNames) {
            $p = Join-Path $desktop $n
            if ((Test-Path -LiteralPath $p) -and (Test-OurShortcut $p)) {
                Remove-Item -LiteralPath $p
                Write-Log ("Removed the '" + ([IO.Path]::GetFileNameWithoutExtension($p)) + "' shortcut from your desktop.")
            }
        }
        Write-Log 'Update-PoogeyTools.bat still works for updating by hand.'
        exit 0
    }
    if ($Install) { Install-Task }
    if ($Play) {
        # Keep the wait short: playing matters more than updating.
        try { Invoke-Update 15 } catch { Write-Log ('Update before playing failed: ' + $_.Exception.Message) }
        # PC sync set up here? Take the newest saved data before WoW starts.
        $pcSync = Join-Path $addon 'PCSync.ps1'
        if ((Test-Path -LiteralPath $pcSync) -and
            (Get-ScheduledTask -TaskName 'PoogeyTools PC Sync' -ErrorAction SilentlyContinue)) {
            try {
                $p = Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -PassThru -ArgumentList @(
                    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $pcSync + '"'), '-Quiet')
                if (-not $p.WaitForExit(60000)) { Write-Log 'PC sync before playing took too long; starting anyway.' }
            } catch { Write-Log ('PC sync before playing failed: ' + $_.Exception.Message) }
        }
        # Raid Sync set up on this PC? Sync with the raid website now, and
        # again once the game closes (it waits in the background, hidden).
        $raidSync = Join-Path $addon 'RaidSync.ps1'
        # (Not when Raid Sync already runs by itself: its task covers it.)
        if ((Test-Path -LiteralPath $raidSync) -and
            -not (Get-ScheduledTask -TaskName 'Poogey Raid Sync' -ErrorAction SilentlyContinue) -and
            (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'PoogeyRaidSync\settings.txt')) -and
            (Select-String -LiteralPath (Join-Path $env:LOCALAPPDATA 'PoogeyRaidSync\settings.txt') -Pattern '^token=' -Quiet)) {
            try {
                Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @(
                    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $raidSync + '"'), '-AfterGame') | Out-Null
            } catch { Write-Log ('Raid Sync before playing failed: ' + $_.Exception.Message) }
        }
        $target = Get-LaunchTarget
        if ($target) {
            # Its own folder, so Battle.net doesn't keep the addon folder in use.
            Start-Process -FilePath $target -WorkingDirectory (Split-Path $target -Parent)
        } else {
            Write-Log 'Could not find Battle.net. Start the game the usual way.'
        }
        exit 0
    }
    Invoke-Update 120
    exit 0
}
catch {
    Write-Log ('Auto-update failed: ' + $_.Exception.Message)
    exit 1
}
