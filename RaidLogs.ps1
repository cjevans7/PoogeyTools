# Poogey Tools raid logs: puts your boss kills into the addon. Double-click
# Get-Raid-Logs.bat after a raid, then /reload in game. It only runs when you
# start it, and nothing stays running.
#
#   1. Reads the combat logs WoW wrote on this PC (_forever_\Logs): every
#      raid boss pull, how long it took, everyone's damage, healing and deaths.
#   2. If you've set up a Warcraft Logs key, also asks Warcraft Logs for the
#      percentiles of the kills you uploaded (with the Archon app).
#   3. Writes RaidLogData.lua next to this file. The addon reads it at /reload.
#
# The key: you type it into this window. It's kept encrypted for your Windows
# user in %LOCALAPPDATA%\PoogeyTools, outside the addon folder, so it's never
# in the addon, its saved data, PC sync, GitHub or a release. It's never
# shown, and it's only ever sent to warcraftlogs.com.
#
# It never writes to WTF, SavedVariables or the logs, and uploads nothing.
#
# RaidLogs.ps1 -NoAsk        don't wait for a key press at the end
# RaidLogs.ps1 -State <dir>  keep its own files somewhere else (for testing)
# RaidLogs.ps1 -Out <file>   write the data file somewhere else (for testing)

param(
    [switch]$NoAsk,
    [string]$State = '',
    [string]$Out = ''
)

$ErrorActionPreference = 'Stop'
$addon = $PSScriptRoot
$forever = (Resolve-Path (Join-Path $addon '..\..\..')).ProviderPath
$logDir = Join-Path $forever 'Logs'
if (-not $Out) { $Out = Join-Path $addon 'RaidLogData.lua' }
if (-not $State) { $State = Join-Path $env:LOCALAPPDATA 'PoogeyTools' }
$cacheFile = Join-Path $State 'raid-logs.json'
$keyFile = Join-Path $State 'warcraftlogs.key'
$cacheVersion = 1

$clientsPage = 'https://www.warcraftlogs.com/api/clients/'
$profilePage = 'https://forever.warcraftlogs.com/profile'
$tokenUrl = 'https://www.warcraftlogs.com/oauth/token'
$apiUrl = 'https://forever.warcraftlogs.com/api/v2/client'
$reportDays = 35    # how far back to look for uploaded reports
$settleDays = 14    # after this a report's percentiles aren't asked for again

Add-Type -AssemblyName System.Web.Extensions
Add-Type -ReferencedAssemblies System -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Text;

public static class PoogeyRaidLogs
{
    class Tally { public double Damage, Heal; public int Deaths; }

    // The fields of a log line (quotes respected), at most `max` of them.
    static List<string> Split(string s, int from, int max)
    {
        var f = new List<string>(40);
        int start = from; bool quoted = false;
        for (int i = from; i < s.Length; i++)
        {
            char c = s[i];
            if (c == '"') quoted = !quoted;
            else if (c == ',' && !quoted)
            {
                f.Add(s.Substring(start, i - start));
                start = i + 1;
                if (f.Count >= max) return f;
            }
        }
        f.Add(s.Substring(start));
        return f;
    }

    static double Num(List<string> f, int i)
    {
        double v;
        return i < f.Count && double.TryParse(f[i], NumberStyles.Float, CultureInfo.InvariantCulture, out v) && v > 0 ? v : 0;
    }

    static int Int(List<string> f, int i) { return (int)Num(f, i); }

    static int Flags(string s)
    {
        int v;
        return s.StartsWith("0x") && int.TryParse(s.Substring(2), NumberStyles.HexNumber, CultureInfo.InvariantCulture, out v) ? v : 0;
    }

    static string Text(string s) { return s.Trim('"'); }

    // "12/23/2026 22:02:53.778-5" as milliseconds since 1970 (UTC).
    static double When(string s)
    {
        int z = s.LastIndexOfAny(new[] { '-', '+' });
        double hours = 0;
        string stamp = s;
        if (z > 10)
        {
            stamp = s.Substring(0, z);
            double.TryParse(s.Substring(z), NumberStyles.Float, CultureInfo.InvariantCulture, out hours);
        }
        DateTime t;
        if (!DateTime.TryParseExact(stamp, "M/d/yyyy H:mm:ss.FFFF", CultureInfo.InvariantCulture, DateTimeStyles.None, out t)) return 0;
        if (z <= 10) t = t.ToUniversalTime(); else t = t.AddHours(-hours);
        return (t - new DateTime(1970, 1, 1)).TotalMilliseconds;
    }

    // Every finished raid boss pull in one combat log. The file may still be
    // open in the game; a pull without an end yet is left out.
    public static List<object> Read(string path)
    {
        var pulls = new List<object>();
        var zones = new Dictionary<string, string>();
        var owner = new Dictionary<string, string>();   // pet or totem -> who it belongs to
        var names = new Dictionary<string, string>();   // player id -> name
        Dictionary<string, Tally> tally = null;
        string own = null;
        List<string> pull = null;
        double began = 0;

        using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 20))
        using (var reader = new StreamReader(stream, Encoding.UTF8))
        {
            string line;
            while ((line = reader.ReadLine()) != null)
            {
                int at = line.IndexOf("  ", StringComparison.Ordinal);
                if (at < 0) continue;
                at += 2;
                int end = line.IndexOf(',', at);
                if (end < 0) continue;
                string ev = line.Substring(at, end - at);

                if (ev == "ZONE_CHANGE")
                {
                    var z = Split(line, at, 4);
                    // The first name is the raid's; later ones can be areas inside it.
                    if (z.Count > 2 && !zones.ContainsKey(z[1])) zones[z[1]] = Text(z[2]);
                    continue;
                }
                if (ev == "SPELL_SUMMON")
                {
                    var s = Split(line, at, 6);
                    if (s.Count > 5) owner[s[5]] = s[1];
                    continue;
                }
                if (ev == "ENCOUNTER_START")
                {
                    pull = Split(line, at, 6);
                    began = When(line.Substring(0, at - 2));
                    tally = new Dictionary<string, Tally>();
                    own = null;
                    continue;
                }
                if (pull == null) continue;
                if (ev == "ENCOUNTER_END")
                {
                    var e = Split(line, at, 7);
                    if (e.Count > 6 && pull.Count > 5 && e[1] == pull[1] && Int(pull, 4) > 5 && began > 0 && Num(e, 6) >= 1000)
                        pulls.Add(Finish(pull, e, began, zones, tally, owner, names, own));
                    pull = null;
                    continue;
                }
                if (ev == "UNIT_DIED")
                {
                    var d = Split(line, at, 10);
                    // The last field is 1 for someone who only plays dead.
                    if (d.Count > 9 && d[5].StartsWith("Player-") && (Flags(d[7]) & 7) != 0 && d[9] != "1")
                    {
                        names[d[5]] = Text(d[6]);
                        Of(tally, d[5]).Deaths++;
                    }
                    continue;
                }
                bool swing = ev == "SWING_DAMAGE";
                bool damage = swing || ev == "SPELL_DAMAGE" || ev == "SPELL_PERIODIC_DAMAGE" || ev == "RANGE_DAMAGE" || ev == "DAMAGE_SHIELD";
                bool heal = !damage && (ev == "SPELL_HEAL" || ev == "SPELL_PERIODIC_HEAL");
                bool absorb = !damage && !heal && ev == "SPELL_ABSORBED";
                bool cast = ev == "SPELL_CAST_SUCCESS";
                if (!damage && !heal && !absorb && !cast) continue;
                var f = Split(line, at, 40);
                if (f.Count < 14) continue;
                string src = f[1];

                // Who a pet belongs to: only lines about the pet itself say so.
                if (swing || cast)
                {
                    int info = swing ? 9 : 12;
                    if (!src.StartsWith("Player-") && f[info] == src && f[info + 1].StartsWith("Player-")) owner[src] = f[info + 1];
                    if (cast) continue;
                }
                if (absorb)
                {
                    // With or without the attacker's spell in front.
                    int by = f[9].StartsWith("Player-") ? 9 : 12;
                    if (f.Count > by + 7 && f[by].StartsWith("Player-") && (Flags(f[by + 2]) & 7) != 0)
                    {
                        names[f[by]] = Text(f[by + 1]);
                        Of(tally, f[by]).Heal += Num(f, by + 7);
                    }
                    continue;
                }
                int flags = Flags(f[3]);
                if ((flags & 7) == 0) continue;       // not you, your party or your raid
                if (src.StartsWith("Player-"))
                {
                    names[src] = Text(f[2]);
                    if ((flags & 0x401) == 0x401) own = src;
                }
                if (damage)
                {
                    if ((Flags(f[7]) & 0x10) != 0) continue;   // hitting a friend doesn't count
                    int n = swing ? 28 : 31;
                    Of(tally, src).Damage += Num(f, n) + Num(f, n + 6);   // what a shield took counts too
                }
                else Of(tally, src).Heal += Math.Max(0, Num(f, 31) - Num(f, 33));   // without overhealing
            }
        }
        return pulls;
    }

    static Tally Of(Dictionary<string, Tally> all, string id)
    {
        Tally t;
        if (!all.TryGetValue(id, out t)) all[id] = t = new Tally();
        return t;
    }

    static object Finish(List<string> start, List<string> end, double began, Dictionary<string, string> zones,
        Dictionary<string, Tally> tally, Dictionary<string, string> owner, Dictionary<string, string> names, string own)
    {
        var sum = new Dictionary<string, Tally>();
        foreach (var e in tally)
        {
            string id = e.Key, next;
            for (int i = 0; i < 4 && !id.StartsWith("Player-") && owner.TryGetValue(id, out next); i++) id = next;
            if (!id.StartsWith("Player-")) continue;
            var t = Of(sum, id);
            t.Damage += e.Value.Damage; t.Heal += e.Value.Heal; t.Deaths += e.Value.Deaths;
        }
        var players = new Dictionary<string, object>();
        foreach (var e in sum)
        {
            string name;
            if (!names.TryGetValue(e.Key, out name)) continue;
            players[name] = new Dictionary<string, object> {
                { "d", Math.Round(e.Value.Damage) }, { "h", Math.Round(e.Value.Heal) }, { "x", e.Value.Deaths } };
        }
        string zone, me = null;
        zones.TryGetValue(start[5], out zone);
        if (own != null) names.TryGetValue(own, out me);
        return new Dictionary<string, object> {
            { "at", Math.Round(began) }, { "id", Int(start, 1) }, { "diff", Int(start, 3) }, { "size", Int(start, 4) },
            { "name", Text(start[2]) }, { "raid", zone ?? "" }, { "map", start[5] }, { "kill", end[5] == "1" }, { "ms", Math.Round(Num(end, 6)) },
            { "own", me }, { "players", players } };
    }

    // One web request. Status 0 = couldn't connect.
    public static string Post(string url, string auth, string type, string body, out int status)
    {
        status = 0;
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        var q = (HttpWebRequest)WebRequest.Create(url);
        q.Method = "POST";
        q.ContentType = type;
        q.Accept = "application/json";
        q.UserAgent = "raid-log-reader/1.0";
        q.Timeout = q.ReadWriteTimeout = 30000;
        q.AllowAutoRedirect = false;
        q.Headers["Authorization"] = auth;
        var bytes = Encoding.UTF8.GetBytes(body);
        try
        {
            using (var s = q.GetRequestStream()) s.Write(bytes, 0, bytes.Length);
            using (var r = (HttpWebResponse)q.GetResponse()) return Body(r, out status);
        }
        catch (WebException e)
        {
            var r = e.Response as HttpWebResponse;
            if (r == null) return "";
            using (r) return Body(r, out status);
        }
        catch (IOException) { return ""; }
    }

    static string Body(HttpWebResponse r, out int status)
    {
        status = (int)r.StatusCode;
        using (var s = new StreamReader(r.GetResponseStream(), Encoding.UTF8)) return s.ReadToEnd();
    }
}
'@

$json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$json.MaxJsonLength = [int]::MaxValue
$utf8 = New-Object System.Text.UTF8Encoding($false)
$inv = [Globalization.CultureInfo]::InvariantCulture
$epoch = New-Object DateTime(1970, 1, 1)

function Say([string]$text, [string]$color = 'Gray') { Write-Host $text -ForegroundColor $color }
function Get-NowMs { return ([DateTime]::UtcNow - $epoch).TotalMilliseconds }

# Writes a whole file in one step, so the game never reads half of one.
function Write-Atomic([string]$path, [string]$text) {
    $tmp = $path + '.' + $PID + '.tmp'
    try {
        [IO.File]::WriteAllText($tmp, $text, $utf8)
        for ($try = 1; ; $try++) {
            try {
                if (Test-Path -LiteralPath $path) { [IO.File]::Replace($tmp, $path, [NullString]::Value) }
                else { [IO.File]::Move($tmp, $path) }
                return
            } catch {
                if ($try -ge 5) { throw }
                Start-Sleep -Milliseconds 300
            }
        }
    } finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

# A key of a parsed answer, or $null when any part of the way isn't there.
# A list comes back as loose items: put @() around the call.
function Dig($value, [string[]]$path) {
    foreach ($k in $path) {
        if ($value -isnot [Collections.IDictionary] -or -not $value.ContainsKey($k)) { return $null }
        $value = $value[$k]
    }
    return $value
}

# "First-Last-PvP-US" as its parts.
function Split-Name([string]$logName) {
    $p = $logName -split '-'
    if ($p.Count -lt 4) { return @{ Name = $p[0]; Key = $null; Region = ''; Rules = '' } }
    return @{ Name = $p[0] + ' ' + $p[1]; Key = $p[1] + '-' + $p[0]     # the addon's own name for a character
        Rules = ($p[2..($p.Count - 2)] -join '-').ToLowerInvariant(); Region = $p[-1].ToLowerInvariant() }
}

# ---------------------------------------------------------------------------
# What earlier runs found: kept, so bests outlive the log files
# ---------------------------------------------------------------------------
function Read-Cache {
    $c = $null
    if (Test-Path -LiteralPath $cacheFile) {
        try { $c = $json.DeserializeObject([IO.File]::ReadAllText($cacheFile, $utf8)) } catch { }
        if ($c -isnot [Collections.IDictionary] -or $c['version'] -ne $cacheVersion) {
            # Never throw it away: it may hold pulls whose logs are gone.
            Copy-Item -LiteralPath $cacheFile -Destination ($cacheFile + (Get-Date -Format '.yyyyMMdd-HHmmss') + '.old') -Force
            Say 'The file with earlier results could not be read. A copy is kept; starting from your logs again.' 'Yellow'
            $c = $null
        }
    }
    if (-not $c) { $c = [Collections.Generic.Dictionary[string,object]]::new(); $c['version'] = $cacheVersion }
    foreach ($k in 'files', 'pulls', 'reports') {
        if ($c[$k] -isnot [Collections.IDictionary]) { $c[$k] = [Collections.Generic.Dictionary[string,object]]::new() }
    }
    return $c
}

# Everything in it must be made with ::new() or by .NET: the JSON writer
# can't take what New-Object returns.
function Save-Cache($cache) {
    try {
        if (-not (Test-Path -LiteralPath $State)) { [void](New-Item -ItemType Directory -Path $State -Force) }
        Write-Atomic $cacheFile ($json.Serialize($cache))
    } catch { Say ('Could not save the results for next time (the addon still gets them now): ' + $_.Exception.Message) 'Yellow' }
}

# ---------------------------------------------------------------------------
# 1. The combat logs on this PC
# ---------------------------------------------------------------------------
function Read-Logs($cache) {
    $files = @()
    if (Test-Path -LiteralPath $logDir) { $files = @(Get-ChildItem -LiteralPath $logDir -Filter 'WoWCombatLog*.txt' -File | Sort-Object LastWriteTime) }
    foreach ($f in $files) {
        $stamp = '{0}/{1}' -f $f.Length, $f.LastWriteTimeUtc.Ticks
        if ($cache.files[$f.Name] -eq $stamp) { continue }
        Say ('Reading {0} ({1} MB)...' -f $f.Name, [math]::Round($f.Length / 1MB))
        try { $found = [PoogeyRaidLogs]::Read($f.FullName) }
        catch { Say ('  Could not read it, skipping: ' + $_.Exception.InnerException.Message) 'Yellow'; continue }
        foreach ($p in $found) {
            $id = '{0}-{1}' -f $p['at'], $p['id']
            # Read before: keep the percentiles it already has.
            $old = $cache.pulls[$id]
            if ($old) {
                foreach ($n in @($p['players'].Keys)) {
                    $was = Dig $old @('players', $n)
                    if ($was) { foreach ($k in 'pd', 'ph') { if ($was.ContainsKey($k)) { $p['players'][$n][$k] = $was[$k] } } }
                }
            }
            $cache.pulls[$id] = $p
        }
        $cache.files[$f.Name] = $stamp
    }
    return $files.Count
}

# ---------------------------------------------------------------------------
# 2. Warcraft Logs
# ---------------------------------------------------------------------------
function Get-Plain([Security.SecureString]$s) {
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
}

# Keeps a key, encrypted for this Windows user. True when it looks like one.
function Save-Key([string]$id, [Security.SecureString]$secret) {
    if ($id -notmatch '^[A-Za-z0-9-]{16,100}$' -or $secret.Length -lt 16) {
        Say ("That doesn't look right: the ID has {0} characters and the secret {1}. Both are long. Nothing was saved." -f $id.Length, $secret.Length) 'Yellow'
        return $false
    }
    if (-not (Test-Path -LiteralPath $State)) { [void](New-Item -ItemType Directory -Path $State -Force) }
    $idSafe = ConvertFrom-SecureString (ConvertTo-SecureString $id -AsPlainText -Force)
    [IO.File]::WriteAllText($keyFile, $idSafe + "`n" + (ConvertFrom-SecureString $secret), $utf8)
    Say 'Saved, encrypted for your Windows user on this PC.' 'Green'
    return $true
}

# The site shows the ID and the secret in one sentence. Pasted whole, both
# are taken from it. $null when the text isn't that.
function Read-Sentence([string]$text) {
    if ($text -notmatch 'client ID is\s+([A-Za-z0-9-]{16,100}).*?client secret is\s+([A-Za-z0-9_-]{16,200})') { return $null }
    $both = @{ Id = $Matches[1]; Secret = (ConvertTo-SecureString $Matches[2] -AsPlainText -Force) }
    try { Clear-Host } catch { }     # it was typed in plain sight
    return $both
}

# Asks for the key and keeps it, encrypted for this Windows user. True when
# there's a new one.
function Set-Key {
    Say ''
    Say 'Your Warcraft Logs key' 'White'
    Say 'It adds the percentiles of kills you uploaded. It is free and yours alone.'
    Say "  1. On the page that opens ($clientsPage) sign in and choose Create Client."
    Say '     Any name will do. If it wants a redirect URL, type http://localhost'
    Say '     Leave "Public Client" off.'
    Say '  2. It gives you a client ID and a client secret. Copy each one into this'
    Say '     window (a right-click pastes), or paste the whole sentence at once.'
    Say "  3. On $profilePage opt in to the new API rate limits."
    Say '     Forever does not answer keys that have not.'
    Say 'Never paste the secret into a chat, also not to Claude.' 'Yellow'
    Say ''
    if (Test-Path -LiteralPath $keyFile) { Say 'You already have a key here. Type REMOVE as the client ID to delete it from this PC.' }
    try { Start-Process $clientsPage } catch { }
    $id = (Read-Host 'Client ID (just Enter to stop)').Trim()
    if (-not $id) { return $false }
    if ($id -eq 'REMOVE') {
        if (Test-Path -LiteralPath $keyFile) { Remove-Item -LiteralPath $keyFile -Force }
        Say 'The key is deleted from this PC. You can also delete the client on that page.' 'Green'
        return $false
    }
    $both = Read-Sentence $id
    if ($both) { return (Save-Key $both.Id $both.Secret) }
    $secret = Read-Host 'Client secret (stays hidden)' -AsSecureString
    $both = Read-Sentence (Get-Plain $secret)
    if ($both) { return (Save-Key $both.Id $both.Secret) }
    return (Save-Key $id $secret)
}

# "Basic ..." for the token request, or $null.
function Get-KeyHeader {
    try {
        $lines = @([IO.File]::ReadAllLines($keyFile))
        $id = Get-Plain (ConvertTo-SecureString $lines[0])
        $secret = Get-Plain (ConvertTo-SecureString $lines[1])
        return 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($id + ':' + $secret))
    } catch { return $null }
}

# What the site said, made safe to print.
function Get-Reason([string]$body) {
    $a = $null
    try { $a = $json.DeserializeObject($body) } catch { }
    $m = Dig $a @('error')
    if ($m -isnot [string]) { foreach ($e in @(Dig $a @('errors'))) { $m = Dig $e @('message'); break } }
    if ($m -isnot [string]) { return '' }
    $m = $m -replace '[^\x20-\x7E]', ' '
    return $m.Substring(0, [math]::Min(160, $m.Length))
}

# Stops the Warcraft Logs part with a message; what was found so far is kept.
function Stop-Sync([string]$text) { throw (New-Object InvalidOperationException ('WCL:' + $text)) }

function Get-Token {
    $basic = Get-KeyHeader
    if (-not $basic) { Stop-Sync 'Your saved key could not be read. Type K below to enter it again.' }
    $code = 0
    $body = [PoogeyRaidLogs]::Post($tokenUrl, $basic, 'application/x-www-form-urlencoded', 'grant_type=client_credentials', [ref]$code)
    if ($code -eq 0) { Stop-Sync "Couldn't reach Warcraft Logs. Check your internet and run this again." }
    if ($code -eq 400 -or $code -eq 401) { Stop-Sync 'Warcraft Logs does not accept your key: the ID or the secret is wrong, or the client was deleted. Type K below to enter it again.' }
    $a = $null
    try { $a = $json.DeserializeObject($body) } catch { }
    $token = Dig $a @('access_token')
    if ($code -ne 200 -or $token -isnot [string]) { Stop-Sync "Warcraft Logs isn't answering properly right now (code $code). Try again later." }
    return $token
}

function Invoke-Query([string]$token, [string]$query, $vars) {
    # Typed, because the JSON writer can't take PowerShell's own wrappers.
    $typed = [Collections.Generic.Dictionary[string,string]]::new()
    foreach ($k in $vars.Keys) { $typed[$k] = [string]$vars[$k] }
    $ask = [Collections.Generic.Dictionary[string,object]]::new()
    $ask['query'] = $query
    $ask['variables'] = $typed
    $code = 0
    $body = [PoogeyRaidLogs]::Post($apiUrl, "Bearer $token", 'application/json', $json.Serialize($ask), [ref]$code)
    $why = Get-Reason $body
    if ($code -eq 0) { Stop-Sync "Couldn't reach Warcraft Logs. Check your internet and run this again." }
    if ($code -eq 429) { Stop-Sync "Warcraft Logs' hourly limit is used up. Run this again in an hour." }
    if ($code -eq 401 -or $code -eq 403) { Stop-Sync "Your key works, but Forever won't answer it yet. Open $profilePage, opt in to the new API rate limits, and run this again.`n  It said: $why" }
    if ($code -ne 200) { Stop-Sync "Warcraft Logs isn't answering properly right now (code $code). Try again later. $why" }
    $a = $null
    try { $a = $json.DeserializeObject($body) } catch { }
    $data = Dig $a @('data')
    if ($why -match 'points|rate limit') { Stop-Sync "Warcraft Logs' hourly limit is used up. Run this again in an hour." }
    return @{ Data = $data; Why = $why }
}

$characterQuery = 'query($n:String!,$s:String!,$r:String!){characterData{character(name:$n,serverSlug:$s,serverRegion:$r){recentReports(limit:25){data{code startTime endTime}}}}}'
$reportQuery = 'query($c:String!){reportData{report(code:$c){startTime endTime fights(killType:Kills){id name startTime endTime} dps:rankings(playerMetric:dps) hps:rankings(playerMetric:hps)}}}'

# Puts one report's percentiles on the pulls they belong to. Returns how many
# of its kills were found in the logs, and how many of those have percentiles.
function Add-Report($cache, $report) {
    $kills = @{}
    foreach ($f in @(Dig $report @('fights'))) {
        if ($f -isnot [Collections.IDictionary]) { continue }
        $start = [double]$report['startTime'] + [double]$f['startTime']
        $took = [double]$f['endTime'] - [double]$f['startTime']
        $best = $null; $off = 60000     # clocks may differ a little when someone else uploaded it
        foreach ($p in $cache.pulls.Values) {
            if (-not $p['kill'] -or $p['name'] -ne $f['name'] -or [math]::Abs([double]$p['ms'] - $took) -gt 5000) { continue }
            $d = [math]::Abs([double]$p['at'] - $start)
            if ($d -lt $off) { $best = $p; $off = $d }
        }
        if ($best) { $kills[[string]$f['id']] = $best }
    }
    $ranked = @{}
    foreach ($m in @(@('dps', 'pd'), @('hps', 'ph'))) {
        foreach ($e in @(Dig $report @($m[0], 'data'))) {
            $p = $kills[[string](Dig $e @('fightID'))]
            $roles = Dig $e @('roles')
            if (-not $p -or $roles -isnot [Collections.IDictionary]) { continue }
            $byName = @{}
            foreach ($n in $p['players'].Keys) { $byName[(Split-Name $n).Name] = $p['players'][$n] }
            foreach ($role in $roles.Values) {
                foreach ($c in @(Dig $role @('characters'))) {
                    $pct = Dig $c @('rankPercent')
                    $who = Dig $c @('name')
                    if ($who -isnot [string] -or $null -eq $pct -or $pct -is [string]) { continue }
                    $to = $byName[$who]
                    if ($to) { $to[$m[1]] = [math]::Floor([double]$pct); $ranked[[string]$e['fightID']] = $true }
                }
            }
        }
    }
    return @{ Found = $kills.Count; Ranked = $ranked.Count }
}

function Sync-Site($cache) {
    $token = Get-Token
    $now = Get-NowMs
    # Your characters seen in the logs, and the reports they're in.
    $mine = @{}
    foreach ($p in $cache.pulls.Values) {
        if ($p['own'] -and ($now - [double]$p['at']) -lt $reportDays * 86400000) { $mine[[string]$p['own']] = $true }
    }
    $codes = @{}
    foreach ($logName in $mine.Keys) {
        $n = Split-Name $logName
        if (-not $n.Key) { continue }
        $a = Invoke-Query $token $characterQuery @{ n = $n.Name; s = $n.Rules; r = $n.Region }
        $list = Dig $a.Data @('characterData', 'character', 'recentReports')
        if ($null -eq $list) { Say ('Warcraft Logs has no page for {0} yet. {1}' -f $n.Name, $a.Why) 'Yellow'; continue }
        foreach ($r in @(Dig $list @('data'))) {
            $code = Dig $r @('code')
            if ($code -is [string] -and ($now - [double]$r['endTime']) -lt $reportDays * 86400000) { $codes[$code] = [double]$r['endTime'] }
        }
    }
    if ($codes.Count -eq 0 -and -not $NoAsk) {
        Say 'No uploads found for your characters. You can point me to one: open the report on'
        $link = Read-Host 'forever.warcraftlogs.com, copy its address and paste it here (or just Enter to skip)'
        if ($link -match '(?:reports/|^\s*)([A-Za-z0-9]{12,24})(?![A-Za-z0-9])') { $codes[$Matches[1]] = $now }
    }
    $found = 0; $ranked = 0; $asked = 0
    foreach ($code in $codes.Keys) {
        # Percentiles keep moving for a while, so a report is asked for again
        # until it's $settleDays old and nothing about it changed.
        $end = $codes[$code]
        $stamp = [string][math]::Round($end)
        if (($now - $end) -gt $settleDays * 86400000 -and $cache.reports[$code] -eq $stamp) { continue }
        $a = Invoke-Query $token $reportQuery @{ c = $code }
        $report = Dig $a.Data @('reportData', 'report')
        $asked++
        if ($report -isnot [Collections.IDictionary]) { Say ("Couldn't open report $code (private?). " + $a.Why) 'Yellow'; continue }
        $r = Add-Report $cache $report
        $found += $r.Found; $ranked += $r.Ranked
        if ($r.Found -gt 0 -and $r.Ranked -ge $r.Found -and -not $a.Why) { $cache.reports[$code] = $stamp }
        Save-Cache $cache
    }
    if ($codes.Count -eq 0) { Say 'No uploads to read. They have to be public, and uploaded with the Archon app.' 'Yellow' }
    elseif ($asked -eq 0) { Say 'Warcraft Logs: nothing new since last time.' 'Green' }
    else {
        Say ('Warcraft Logs: read {0} report(s): {1} of the kills in your logs, {2} with percentiles.' -f $asked, $found, $ranked) 'Green'
        if ($ranked -lt $found) { Say 'The others are not ranked yet. Run this again later.' }
    }
}

# ---------------------------------------------------------------------------
# 3. The addon's data file
# ---------------------------------------------------------------------------
# Names come from the web and other players: only safe characters get out.
function Get-LuaText([string]$s) {
    $b = New-Object Text.StringBuilder
    foreach ($ch in $s.ToCharArray()) {
        if ($ch -eq '"' -or $ch -eq '\') { [void]$b.Append('\').Append($ch) }
        elseif ($ch -eq '|') { [void]$b.Append('||') }
        elseif ([int]$ch -lt 32 -or [int]$ch -eq 127) { [void]$b.Append(' ') }
        else { [void]$b.Append($ch) }
    }
    return '"' + $b.ToString() + '"'
}

function Get-LuaNumber($v) { return ([math]::Round([double]$v)).ToString('0', $inv) }

function Get-GroupDps($p) {
    $sum = 0.0
    foreach ($x in $p['players'].Values) { $sum += [double]$x['d'] }
    return $sum * 1000 / [double]$p['ms']
}

function Write-Data($cache) {
    $chars = @{}    # character -> boss -> its pulls
    foreach ($p in $cache.pulls.Values) {
        if (-not $p['own'] -or -not $p['players'].ContainsKey($p['own'])) { continue }
        $key = (Split-Name $p['own']).Key
        if (-not $key) { continue }
        $boss = '{0}-{1}' -f $p['id'], $p['diff']
        if (-not $chars[$key]) { $chars[$key] = @{} }
        if (-not $chars[$key][$boss]) { $chars[$key][$boss] = New-Object Collections.ArrayList }
        [void]$chars[$key][$boss].Add($p)
    }
    # A log started half way gives an area's name for the raid: the most used wins.
    $names = @{}
    foreach ($g in ($cache.pulls.Values | Group-Object { [string]$_['map'] })) {
        $names[$g.Name] = @($g.Group | Where-Object { $_['raid'] } | Group-Object { $_['raid'] } | Sort-Object Count -Descending)[0].Name
    }
    $o = New-Object Text.StringBuilder
    [void]$o.Append("-- Made by Get-Raid-Logs.bat (RaidLogs.ps1). Changes here are lost the next time it runs.`n")
    [void]$o.Append("local _, ns = ...`nns.raidLogs = { made = " + (Get-LuaNumber ((Get-NowMs) / 1000)) + ", chars = {`n")
    foreach ($key in ($chars.Keys | Sort-Object)) {
        [void]$o.Append('[' + (Get-LuaText $key) + "] = {`n")
        foreach ($boss in ($chars[$key].Keys | Sort-Object)) {
            $pulls = @($chars[$key][$boss] | Sort-Object { [double]$_['at'] })
            $kills = @($pulls | Where-Object { $_['kill'] })
            $last = if ($kills.Count) { $kills[-1] } else { $pulls[-1] }
            $t = '[{0}] = {{ name = {1}, raid = {2}, pulls = {3}, kills = {4}' -f (Get-LuaText $boss),
                (Get-LuaText $last['name']), (Get-LuaText ([string]$names[[string]$last['map']])), $pulls.Count, $kills.Count
            $top = $null; $own = @{ d = 0; h = 0; pd = -1; ph = -1 }
            foreach ($p in $kills) {
                $dps = Get-GroupDps $p
                if (-not $top -or $dps -gt $top.Dps) { $top = @{ Pull = $p; Dps = $dps } }
                $me = $p['players'][$p['own']]
                foreach ($k in 'd', 'h') { $v = [double]$me[$k] * 1000 / [double]$p['ms']; if ($v -gt $own[$k]) { $own[$k] = $v } }
                foreach ($k in 'pd', 'ph') { if ($me.ContainsKey($k) -and $me[$k] -gt $own[$k]) { $own[$k] = $me[$k] } }
            }
            if ($top) {
                $t += ', time = {0}, groupDps = {1}, at = {2}, dps = {3}, hps = {4}' -f (Get-LuaNumber ($top.Pull['ms'] / 1000)),
                    (Get-LuaNumber $top.Dps), (Get-LuaNumber ($top.Pull['at'] / 1000)), (Get-LuaNumber $own.d), (Get-LuaNumber $own.h)
                if ($own.pd -ge 0) { $t += ', parse = ' + (Get-LuaNumber $own.pd) }
                if ($own.ph -ge 0) { $t += ', parseHps = ' + (Get-LuaNumber $own.ph) }
            }
            $t += ",`n  last = {{ at = {0}, kill = {1}, time = {2}, groupDps = {3}, players = {{" -f (Get-LuaNumber ($last['at'] / 1000)),
                ([string][bool]$last['kill']).ToLowerInvariant(), (Get-LuaNumber ($last['ms'] / 1000)), (Get-LuaNumber (Get-GroupDps $last))
            foreach ($n in ($last['players'].Keys | Sort-Object { [math]::Max([double]$last['players'][$_]['d'], [double]$last['players'][$_]['h']) } -Descending)) {
                $x = $last['players'][$n]
                $t += "`n    {{ {0}, {1}, {2}, {3}" -f (Get-LuaText (Split-Name $n).Name), (Get-LuaNumber ([double]$x['d'] * 1000 / $last['ms'])),
                    (Get-LuaNumber ([double]$x['h'] * 1000 / $last['ms'])), (Get-LuaNumber $x['x'])
                if ($x.ContainsKey('pd')) { $t += ', parse = ' + (Get-LuaNumber $x['pd']) }
                if ($x.ContainsKey('ph')) { $t += ', parseHps = ' + (Get-LuaNumber $x['ph']) }
                if ($n -eq $last['own']) { $t += ', me = true' }
                $t += ' },'
            }
            [void]$o.Append($t + " } } },`n")
        }
        [void]$o.Append("},`n")
    }
    [void]$o.Append("} }`n")
    Write-Atomic $Out $o.ToString()
    return $chars
}

# ---------------------------------------------------------------------------
# One run
# ---------------------------------------------------------------------------
function Invoke-Run {
    $cache = Read-Cache
    $files = Read-Logs $cache
    Save-Cache $cache
    if ($cache.pulls.Count -eq 0) {
        if ($files -eq 0) { Say 'No combat logs found. Type /combatlog in game before the raid (Archon can also turn it on), then run this after it.' 'Yellow' }
        else { Say 'Your combat logs have no raid boss pulls in them.' 'Yellow' }
        return
    }
    if (Test-Path -LiteralPath $keyFile) {
        try { Sync-Site $cache }
        catch {
            $m = $_.Exception.Message
            if ($m.StartsWith('WCL:')) { Say $m.Substring(4) 'Yellow' }
            else { Say ('Something in the Warcraft Logs answer was not as expected, so no new percentiles this time. (' + $_.Exception.GetType().Name + ', line ' + $_.InvocationInfo.ScriptLineNumber + ')') 'Yellow' }
        }
        Save-Cache $cache
    } else { Say 'No Warcraft Logs key yet, so no percentiles. Everything else works without one.' }

    $isNew = -not (Test-Path -LiteralPath $Out)
    $chars = Write-Data $cache
    Say ''
    if ($chars.Count -eq 0) { Say 'None of the pulls were by your own characters, so there is nothing to show.' 'Yellow'; return }
    foreach ($key in ($chars.Keys | Sort-Object)) {
        $all = @($chars[$key].Values | ForEach-Object { $_ })
        $first, $rest = ($key -split '-')[1], ($key -split '-')[0]
        Say ('{0} {1}: {2} bosses, {3} kills in {4} pulls.' -f $first, $rest, $chars[$key].Count, @($all | Where-Object { $_['kill'] }).Count, $all.Count) 'White'
    }
    Say 'The newest pull can be missing if you are still in the raid: the game writes its log with a delay.'
    if ($isNew) { Say 'Done. Close the game and start it again this once; after that a /reload is enough.' 'Green' }
    else { Say 'Done. Type /reload in game, then open Poogey Tools > Consumables > Raid logs.' 'Green' }
}

Say 'Poogey Tools raid logs' 'White'
Say ''
$run = $true
while ($true) {
    try { if ($run) { Invoke-Run } }
    catch { Say ('It stopped: ' + $_.Exception.Message + ' (line ' + $_.InvocationInfo.ScriptLineNumber + '). Nothing in the game was changed.') 'Red' }
    if ($NoAsk) { break }
    Say ''
    $has = Test-Path -LiteralPath $keyFile
    $answer = Read-Host ('Press Enter to close, or type K and Enter to ' + $(if ($has) { 'change or remove' } else { 'add' }) + ' your Warcraft Logs key')
    $both = Read-Sentence $answer
    if (-not $both -and $answer.Trim() -ne 'K') { break }
    $run = $false
    try { $run = if ($both) { Save-Key $both.Id $both.Secret } else { Set-Key } } catch { Say ('The key could not be saved: ' + $_.Exception.GetType().Name) 'Yellow' }
    Say ''
}
