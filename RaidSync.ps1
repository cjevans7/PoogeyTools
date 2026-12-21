# Raid Sync: trades raid plans between the game and the raid planner website
# (forever.poogeyspalace.com/raids). WoW addons can't reach the internet, so
# this runs outside the game, does one sync and closes:
#   up:   reads the "webOut" text Poogey Tools / Poogey Raid saved at your last
#         /reload or logout (your whisper results, marks and "came with"
#         links; never whisper text) from WTF\...\SavedVariables and sends it;
#   down: fetches the upcoming raids and writes PoogeyWebData.lua into the
#         PoogeyTools and PoogeyRaid addon folders. The game reads it at the
#         next login or /reload.
# It only reads WTF, never writes it. It writes nothing but PoogeyWebData.lua
# and its own settings (%LOCALAPPDATA%\PoogeyRaidSync\settings.txt: your
# picked name and the website's sign-in token, never the password).
#
# Usage (RaidSync.bat does the first one for you):
#   RaidSync.ps1             sync once, say what happened, close after a few seconds
#   RaidSync.ps1 -Quiet      sync once without asking or waiting (needs a sign-in already)
#   RaidSync.ps1 -AfterGame  sync, wait for the game to start and close, sync again
#                            (the Play WoW shortcut starts this when Raid Sync is set up)
#   RaidSync.ps1 -Reset      forget the sign-in and ask again
#   RaidSync.ps1 -Install    sync by itself: a hidden Windows task runs -Auto
#                            every 3 minutes and when you sign in to Windows
#   RaidSync.ps1 -Uninstall  stop syncing by itself
#   RaidSync.ps1 -Auto       what that task runs: sends only when the game has
#                            saved something new, and rewrites PoogeyWebData.lua
#                            only when the website's raids changed

param(
    [switch]$Quiet,
    [switch]$AfterGame,
    [switch]$Reset,
    [switch]$Auto,
    [switch]$Install,
    [switch]$Uninstall,
    [string]$Site = 'https://forever.poogeyspalace.com'   # for testing against a copy of the site
)

$ErrorActionPreference = 'Stop'
$site = $Site.TrimEnd('/')
$addon = $PSScriptRoot
$addons = Split-Path $addon -Parent
$forever = (Resolve-Path (Join-Path $addon '..\..\..')).ProviderPath
$cfgDir = Join-Path $env:LOCALAPPDATA 'PoogeyRaidSync'
$cfgFile = Join-Path $cfgDir 'settings.txt'
$logFile = Join-Path $cfgDir 'RaidSync.log'
$utf8 = New-Object Text.UTF8Encoding($false)
$taskName = 'Poogey Raid Sync'
$vbs = Join-Path $addon 'RaidSync.vbs'
if ($AfterGame -or $Auto) { $Quiet = $true }
$script:newSignIn = $false

try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

function Write-Log([string]$msg) {
    if (-not $Quiet) { Write-Host $msg }
    try {
        if (-not (Test-Path $cfgDir)) { New-Item -ItemType Directory -Path $cfgDir | Out-Null }
        $old = @()
        if (Test-Path $logFile) { $old = @(Get-Content $logFile -Tail 200) }
        $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $msg
        Set-Content -Path $logFile -Value ($old + $line) -Encoding UTF8
    } catch { }
}

function Get-Settings {
    $s = @{}
    if (Test-Path $cfgFile) {
        foreach ($line in [IO.File]::ReadAllLines($cfgFile, $utf8)) {
            $i = $line.IndexOf('=')
            if ($i -gt 0) { $s[$line.Substring(0, $i)] = $line.Substring($i + 1) }
        }
    }
    return $s
}

function Save-Settings($s) {
    if (-not (Test-Path $cfgDir)) { New-Item -ItemType Directory -Path $cfgDir | Out-Null }
    $lines = @($s.Keys | ForEach-Object { $_ + '=' + $s[$_] })
    [IO.File]::WriteAllLines($cfgFile, [string[]]$lines, $utf8)
}

# The response body as UTF-8 text (Windows PowerShell would guess Latin-1).
function Invoke-Site([string]$method, [string]$path, [string]$body, [string]$type, [string]$token) {
    $req = [Net.HttpWebRequest]::Create($site + $path)
    $req.Method = $method
    $req.UserAgent = 'PoogeyRaidSync/1'
    $req.Timeout = 20000
    $req.ReadWriteTimeout = 20000
    if ($token) { $req.Headers['Authorization'] = 'Bearer ' + $token }
    if ($body -ne $null -and $body -ne '') {
        $bytes = $utf8.GetBytes($body)
        $req.ContentType = $type
        $req.ContentLength = $bytes.Length
        $out = $req.GetRequestStream()
        try { $out.Write($bytes, 0, $bytes.Length) } finally { $out.Close() }
    }
    try {
        $resp = $req.GetResponse()
    } catch {
        # PowerShell wraps the WebException: find it to read the status code.
        $ex = $_.Exception
        while ($ex -and -not ($ex -is [Net.WebException])) { $ex = $ex.InnerException }
        $r = if ($ex) { $ex.Response } else { $null }
        if ($r) {
            $code = [int]$r.StatusCode
            $r.Close()
            throw ('HTTP ' + $code)
        }
        throw ('could not reach the website (' + $_.Exception.Message + ')')
    }
    try {
        $reader = New-Object IO.StreamReader($resp.GetResponseStream(), $utf8)
        try { return $reader.ReadToEnd() } finally { $reader.Close() }
    } finally { $resp.Close() }
}

function ConvertTo-JsonString([string]$s) {
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($ch in $s.ToCharArray()) {
        $c = [int]$ch
        if ($ch -eq '"') { [void]$sb.Append('\"') }
        elseif ($ch -eq '\') { [void]$sb.Append('\\') }
        elseif ($c -lt 32) { [void]$sb.Append(('\u{0:x4}' -f $c)) }
        else { [void]$sb.Append($ch) }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

# Asks for your name and the shared password once, keeps only the token.
function Get-Token($s) {
    if ($s['token'] -and -not $Reset) { return $s['token'] }
    if ($Quiet) { throw 'not signed in yet: double-click RaidSync.bat once first.' }
    Write-Host 'Raid Sync: first time on this PC.'
    $name = ''
    while (-not $name) { $name = (Read-Host 'Your name on the raid planner (for example Chris)').Trim() }
    $sec = Read-Host 'The raid planner password' -AsSecureString
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { $pw = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
    $json = '{"password":' + (ConvertTo-JsonString $pw) + ',"name":' + (ConvertTo-JsonString $name) + '}'
    $pw = $null
    try {
        $reply = Invoke-Site 'POST' '/api/raids/sync/token' $json 'application/json' $null
    } catch {
        if ("$_" -match 'HTTP 40[13]') { throw 'wrong password (or too many tries: wait 10 minutes).' }
        throw
    }
    $m = [regex]::Match($reply, '"token"\s*:\s*"([^"]+)"')
    if (-not $m.Success) { throw 'the website did not hand out a sign-in.' }
    $s['token'] = $m.Groups[1].Value
    $s['name'] = $name
    Save-Settings $s
    $script:newSignIn = $true
    return $s['token']
}

# Undoes the escapes WoW writes in a saved string: \" \\ \n \r \ddd.
function ConvertFrom-LuaString([string]$raw) {
    $bytes = New-Object Collections.Generic.List[byte]
    $latin = $raw.ToCharArray()
    $i = 0
    while ($i -lt $latin.Length) {
        $ch = $latin[$i]
        if ($ch -eq '\' -and $i + 1 -lt $latin.Length) {
            $n = $latin[$i + 1]
            if ($n -match '\d') {
                $j = $i + 1; $num = ''
                while ($j -lt $latin.Length -and $num.Length -lt 3 -and $latin[$j] -match '\d') { $num += $latin[$j]; $j++ }
                $bytes.Add([byte]([int]$num -band 255)); $i = $j; continue
            }
            switch ($n) {
                'n' { $bytes.Add(10) } 'r' { $bytes.Add(13) } 't' { $bytes.Add(9) }
                default { $bytes.Add([byte][int]$n) }
            }
            $i += 2; continue
        }
        $bytes.Add([byte]([int]$ch -band 255)); $i++
    }
    return $utf8.GetString($bytes.ToArray())
}

# Each account's upload text, from Poogey Tools' saved file or Poogey
# Raid's, whichever was saved last with something to send (Poogey Raid
# stands down next to Poogey Tools, and WoW doesn't rewrite a disabled
# addon's file, so the older one is stale).
function Get-Uploads {
    $out = New-Object Collections.ArrayList
    $root = Join-Path $forever 'WTF\Account'
    if (-not (Test-Path -LiteralPath $root)) { return $out }
    $latin1 = [Text.Encoding]::GetEncoding(28591)
    foreach ($acct in Get-ChildItem -LiteralPath $root -Directory) {
        $sv = Join-Path $acct.FullName 'SavedVariables'
        $best = $null; $bestAt = [DateTime]::MinValue
        foreach ($file in @('PoogeyTools.lua', 'PoogeyRaid.lua')) {
            $path = Join-Path $sv $file
            if (-not (Test-Path -LiteralPath $path)) { continue }
            # Byte for byte, so letters in other languages survive the unescape.
            $text = [IO.File]::ReadAllText($path, $latin1)
            $m = [regex]::Match($text, '\["webOut"\]\s*=\s*"((?:[^"\\]|\\.)*)"')
            if (-not $m.Success) { continue }
            $at = (Get-Item -LiteralPath $path).LastWriteTimeUtc
            if ($at -gt $bestAt) { $best = $m.Groups[1].Value; $bestAt = $at }
        }
        if ($best) {
            $body = ConvertFrom-LuaString $best
            if ($body) { [void]$out.Add([pscustomobject]@{ Account = $acct.Name; Body = $body; Stamp = [string]$bestAt.Ticks }) }
        }
    }
    return ,$out
}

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

# Writes PoogeyWebData.lua through a temp file, so the game never reads half.
# -Auto: leaves the file alone when only the website's clock line changed
# (for up to 30 minutes, so the game's "synced ... ago" stays about right).
function Write-DataFile([string]$folder, [string]$text) {
    if (-not (Test-Path -LiteralPath $folder)) { return $false }
    $level = '=='
    while ($text.Contains(']' + $level + ']')) { $level += '=' }
    $lua = "-- Written by Raid Sync (RaidSync.ps1) from the raid planner website. Don't edit.`n" +
        "local _, ns = ...`nns.WebDataText = [" + $level + "[`n" + $text + "`n]" + $level + "]`n"
    $path = Join-Path $folder 'PoogeyWebData.lua'
    if ($Auto -and (Test-Path -LiteralPath $path) -and
        (Get-Item -LiteralPath $path).LastWriteTimeUtc -gt [DateTime]::UtcNow.AddMinutes(-30)) {
        $old = ''
        try { $old = [IO.File]::ReadAllText($path, $utf8) } catch { }
        $strip = { param($t) ($t -replace "(?m)^V\t[^\n]*\n", '') }
        if ((& $strip $old) -eq (& $strip $lua)) { return $true }
    }
    $tmp = $path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'   # two copies running never share one
    [IO.File]::WriteAllText($tmp, $lua, $utf8)
    try { Move-Item -LiteralPath $tmp -Destination $path -Force }
    finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue } }
    return $true
}

function Invoke-Sync {
    $s = Get-Settings
    if ($Auto -and -not $s['token']) { return }   # not signed in: nothing to do, say nothing
    $token = Get-Token $s
    $name = $s['name']
    $running = Test-GameRunning
    $sent = 0
    $before = @{}
    foreach ($k in $s.Keys) { $before[$k] = $s[$k] }
    foreach ($u in (Get-Uploads)) {
        # -Auto sends a saved file once: again only after the game saves it again.
        $stampKey = 'sent.' + $u.Account
        if ($Auto -and $s[$stampKey] -eq $u.Stamp) { continue }
        $now = [int64](([DateTime]::UtcNow - [DateTime]'1970-01-01').TotalSeconds)
        $lines = @("V`t1", ("U`t" + $name + "`t-`tRaidSync1`t" + $now))
        foreach ($line in ($u.Body -split '~')) {
            if ($line) { $lines += ($line -replace "[`t`r`n]", '' -replace '\^', "`t") }
        }
        if ($lines.Count -le 2) { continue }
        try {
            $reply = Invoke-Site 'POST' '/api/raids/sync/up' (($lines -join "`n") + "`n") 'text/plain; charset=utf-8' $token
        } catch {
            if ("$_" -match 'HTTP 401') { $s.Remove('token'); Save-Settings $s; throw 'the website sign-in ran out: run Raid Sync again and type the password.' }
            throw ('sending ' + $u.Account + ': ' + $_.Exception.Message)
        }
        $m = [regex]::Match($reply, '"applied"\s*:\s*(\d+)')
        if ($m.Success) { $sent += [int]$m.Groups[1].Value }
        $s[$stampKey] = $u.Stamp
    }
    $changed = $false
    foreach ($k in $s.Keys) { if ($before[$k] -ne $s[$k]) { $changed = $true } }
    if ($changed) { Save-Settings $s }
    try {
        $down = Invoke-Site 'GET' '/api/raids/sync/down' $null $null $token
    } catch {
        if ("$_" -match 'HTTP 401') { $s.Remove('token'); Save-Settings $s; throw 'the website sign-in ran out: run Raid Sync again and type the password.' }
        throw
    }
    if (-not $down.StartsWith("V`t")) { throw 'the website sent something unexpected; nothing was changed.' }
    $raids = @($down -split "`n" | Where-Object { $_.StartsWith("R`t") }).Count
    $wrote = 0
    $stamps = @()
    foreach ($folder in @((Join-Path $addons 'PoogeyTools'), (Join-Path $addons 'PoogeyRaid'))) {
        $f = Join-Path $folder 'PoogeyWebData.lua'
        $stamps += $(if (Test-Path -LiteralPath $f) { (Get-Item -LiteralPath $f).LastWriteTimeUtc.Ticks } else { 0 })
        if (Write-DataFile $folder $down.TrimEnd()) { $wrote++ }
    }
    if ($Auto) {
        # Only a line in the log when something actually moved.
        $news = $sent -gt 0
        $i = 0
        foreach ($folder in @((Join-Path $addons 'PoogeyTools'), (Join-Path $addons 'PoogeyRaid'))) {
            $f = Join-Path $folder 'PoogeyWebData.lua'
            if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).LastWriteTimeUtc.Ticks -ne $stamps[$i]) { $news = $true }
            $i++
        }
        if (-not $news) { return }
    }
    $msg = 'Raid Sync: sent ' + $sent + ' update' + $(if ($sent -eq 1) { '' } else { 's' }) +
        ', got ' + $raids + ' raid' + $(if ($raids -eq 1) { '' } else { 's' }) + '.'
    if ($wrote -eq 0) { $msg += ' (No PoogeyTools or PoogeyRaid folder found next to this one.)' }
    if ($running) { $msg += ' WoW is open: this sent what was saved at your last /reload. /reload in game to see the new raids.' }
    Write-Log $msg
}

function Install-Task {
    $action = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('//B //Nologo "' + $vbs + '"')
    $every = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 3)
    $logon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -MultipleInstances IgnoreNew
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger @($every, $logon) -Settings $settings `
        -Principal $principal -Description 'Raid Sync for Poogey Tools / Poogey Raid: trades raid plans with the raid planner website (RaidSync.ps1 in the addon folder).' -Force | Out-Null
    Write-Log 'Raid Sync now runs by itself every 3 minutes, hidden. /reload in game to send your changes and see the website''s. To stop it: RaidSync.bat -Uninstall'
}

function Remove-Task {
    $t = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    if ($t) { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false }
    Write-Log 'Raid Sync no longer runs by itself. Double-click RaidSync.bat to sync by hand.'
}

function Test-Task { return [bool](Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) }

try {
    if ($Uninstall) {
        Remove-Task
        if (-not $Quiet) { Start-Sleep -Seconds 4 }
        exit 0
    }
    if ($Install) {
        if (-not (Test-Path -LiteralPath $vbs)) { throw 'RaidSync.vbs is missing from the addon folder.' }
        $null = Get-Token (Get-Settings)   # signs in first if needed
        Install-Task
        Invoke-Sync
        if (-not $Quiet) { Start-Sleep -Seconds 5 }
        exit 0
    }
    if ($Reset) {
        $s = Get-Settings
        $s.Remove('token')
        Save-Settings $s
    }
    Invoke-Sync
    # First sign-in by hand: offer to keep it in sync by itself.
    if ($script:newSignIn -and -not $Quiet -and (Test-Path -LiteralPath $vbs) -and -not (Test-Task)) {
        $a = (Read-Host 'Keep it in sync by itself every few minutes, hidden? (Y/n)').Trim()
        if ($a -eq '' -or $a -match '^[yY]') { Install-Task }
        else { Write-Host 'OK. Double-click RaidSync.bat whenever you want to sync (RaidSync.bat -Install turns it on later).' }
    }
    if ($AfterGame) {
        # Wait (up to 20 minutes) for the game to start, then for it to close.
        $deadline = (Get-Date).AddMinutes(20)
        while (-not (Test-GameRunning) -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 15 }
        if (Test-GameRunning) {
            while (Test-GameRunning) { Start-Sleep -Seconds 30 }
            Start-Sleep -Seconds 5   # WoW writes the saved files as it closes
            Invoke-Sync
        }
    }
} catch {
    $msg = 'Raid Sync did not finish: ' + $_.Exception.Message
    # -Auto runs every 3 minutes: say a failure once, not every run.
    $last = ''
    if ($Auto -and (Test-Path $logFile)) { $last = [string](Get-Content $logFile -Tail 1) }
    if (-not ($Auto -and $last.EndsWith('  ' + $msg))) { Write-Log $msg }
    if (-not $Quiet) { Start-Sleep -Seconds 8 }
    exit 1
}
if (-not $Quiet) { Start-Sleep -Seconds 3 }
exit 0
