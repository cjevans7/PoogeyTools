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

param(
    [switch]$Quiet,
    [switch]$AfterGame,
    [switch]$Reset,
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
if ($AfterGame) { $Quiet = $true }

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
            if ($body) { [void]$out.Add([pscustomobject]@{ Account = $acct.Name; Body = $body }) }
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
function Write-DataFile([string]$folder, [string]$text) {
    if (-not (Test-Path -LiteralPath $folder)) { return $false }
    $level = '=='
    while ($text.Contains(']' + $level + ']')) { $level += '=' }
    $lua = "-- Written by Raid Sync (RaidSync.ps1) from the raid planner website. Don't edit.`n" +
        "local _, ns = ...`nns.WebDataText = [" + $level + "[`n" + $text + "`n]" + $level + "]`n"
    $path = Join-Path $folder 'PoogeyWebData.lua'
    $tmp = $path + '.tmp'
    [IO.File]::WriteAllText($tmp, $lua, $utf8)
    Move-Item -LiteralPath $tmp -Destination $path -Force
    return $true
}

function Invoke-Sync {
    $s = Get-Settings
    $token = Get-Token $s
    $name = $s['name']
    $running = Test-GameRunning
    $sent = 0
    foreach ($u in (Get-Uploads)) {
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
    }
    try {
        $down = Invoke-Site 'GET' '/api/raids/sync/down' $null $null $token
    } catch {
        if ("$_" -match 'HTTP 401') { $s.Remove('token'); Save-Settings $s; throw 'the website sign-in ran out: run Raid Sync again and type the password.' }
        throw
    }
    if (-not $down.StartsWith("V`t")) { throw 'the website sent something unexpected; nothing was changed.' }
    $raids = @($down -split "`n" | Where-Object { $_.StartsWith("R`t") }).Count
    $wrote = 0
    foreach ($folder in @((Join-Path $addons 'PoogeyTools'), (Join-Path $addons 'PoogeyRaid'))) {
        if (Write-DataFile $folder $down.TrimEnd()) { $wrote++ }
    }
    $msg = 'Raid Sync: sent ' + $sent + ' update' + $(if ($sent -eq 1) { '' } else { 's' }) +
        ', got ' + $raids + ' raid' + $(if ($raids -eq 1) { '' } else { 's' }) + '.'
    if ($wrote -eq 0) { $msg += ' (No PoogeyTools or PoogeyRaid folder found next to this one.)' }
    if ($running) { $msg += ' WoW is open: this sent what was saved at your last /reload. /reload in game to see the new raids.' }
    Write-Log $msg
}

try {
    if ($Reset) {
        $s = Get-Settings
        $s.Remove('token')
        Save-Settings $s
    }
    Invoke-Sync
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
    Write-Log ('Raid Sync did not finish: ' + $_.Exception.Message)
    if (-not $Quiet) { Start-Sleep -Seconds 8 }
    exit 1
}
if (-not $Quiet) { Start-Sleep -Seconds 3 }
exit 0
