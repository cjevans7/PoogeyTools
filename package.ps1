# Builds PoogeyTools-<version>.zip containing only the files the game needs,
# inside a PoogeyTools/ folder so it unzips straight into Interface\AddOns,
# plus release.json (tells WowUp which game version the zip is for).
#
# Usage:  .\package.ps1                 (zip goes to your Desktop)
#         .\package.ps1 -OutDir C:\out
#         .\package.ps1 -Publish        (build, then publish it as a GitHub
#                                        release; needs the GitHub CLI, gh)
#         .\package.ps1 -Publish -Notes "What changed"
#
# -Publish refuses to run if any shipped file has uncommitted changes or if a
# release for this version already exists: commit, bump ## Version: in the
# .toc, then publish.

param(
    [string]$OutDir = [Environment]::GetFolderPath('Desktop'),
    [switch]$Publish,
    [string]$Notes = ''
)

$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$toc = Join-Path $src 'PoogeyTools.toc'

$version = (Select-String -Path $toc -Pattern '^## Version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()
$interface = (Select-String -Path $toc -Pattern '^## Interface:\s*(\d+)').Matches[0].Groups[1].Value

# The .toc lists every Lua file the game loads; ship those plus the .toc,
# Bindings.xml (the game loads it by name, it isn't in the .toc), README and
# the one-time AltLedger migration script.
$luaFiles = Get-Content $toc | Where-Object { $_ -match '^\s*[^#\s].*\.lua\s*$' } | ForEach-Object { $_.Trim() }
$files = @('PoogeyTools.toc', 'Bindings.xml', 'README.md', 'migrate-from-altledger.ps1', 'RaidSync.ps1', 'RaidSync.bat', 'RaidSync.vbs') + $luaFiles

# PCSyncData.lua is made on each PC by PCSync.ps1 and holds that PC's other
# PCs' data: never ship it. The zip gets an empty one instead.
$stubName = 'PCSyncData.lua'
$stub = Join-Path ([IO.Path]::GetTempPath()) ("PoogeyTools-" + [guid]::NewGuid() + ".lua")
[IO.File]::WriteAllText($stub, "local _, ns = ...`nns.pcSyncInbox = {}`n")
# PoogeyWebData.lua is written on each PC by RaidSync.ps1 (the raid website's
# data): never ship it either. Both zips get an empty one.
$webStubName = 'PoogeyWebData.lua'
$webStub = Join-Path ([IO.Path]::GetTempPath()) ("PoogeyWeb-" + [guid]::NewGuid() + ".lua")
[IO.File]::WriteAllText($webStub, "local _, ns = ...`n")

foreach ($f in $files) {
    if ($f -eq $stubName -or $f -eq $webStubName) { continue }
    if (-not (Test-Path (Join-Path $src $f))) { throw "Missing file to package: $f" }
}
# Poogey Raid's files come from its own .toc: a file in PoogeyRaid\ if it's
# there, otherwise the same file from this folder (one source for both).
$raidTocPath = Join-Path $src 'PoogeyRaid\PoogeyRaid.toc'
$raidFiles = @(@('PoogeyRaid\PoogeyRaid.toc', 'PoogeyRaid/PoogeyRaid.toc'), @('PoogeyRaid\README.md', 'PoogeyRaid/README.md'))
foreach ($f in (Get-Content $raidTocPath | Where-Object { $_ -match '^\s*[^#\s].*\.lua\s*$' } | ForEach-Object { $_.Trim() })) {
    $own = 'PoogeyRaid\' + $f
    $from = if (Test-Path (Join-Path $src $own)) { $own } else { $f }
    $raidFiles += ,@($from, ("PoogeyRaid/" + $f))
}
# The Raid Sync helper ships in both zips.
$raidFiles += ,@('RaidSync.ps1', 'PoogeyRaid/RaidSync.ps1')
$raidFiles += ,@('RaidSync.bat', 'PoogeyRaid/RaidSync.bat')
$raidFiles += ,@('RaidSync.vbs', 'PoogeyRaid/RaidSync.vbs')
$tracked = @($files | Where-Object { $_ -ne $stubName -and $_ -ne $webStubName }) +
    @($raidFiles | Where-Object { $_[1] -ne 'PoogeyRaid/PoogeyWebData.lua' } | ForEach-Object { $_[0] })

# Runs git/gh with errors from their stderr not stopping the script; returns
# the exit code. (Windows PowerShell 5.1 treats native stderr as an error.)
function Invoke-Native {
    param([string]$Exe, [string[]]$Arguments, [switch]$Quiet)
    $ErrorActionPreference = 'Continue'
    if ($Quiet) { & $Exe @Arguments 2>&1 | Out-Null } else { & $Exe @Arguments 2>&1 | Out-Host }
    return $LASTEXITCODE
}

# Runs git/gh and returns its output as one trimmed string; stops the script
# with $Failure if it exits with an error.
function Get-NativeOutput {
    param([string]$Exe, [string[]]$Arguments, [string]$Failure)
    $ErrorActionPreference = 'Continue'
    $out = & $Exe @Arguments 2>$null
    if ($LASTEXITCODE -ne 0) { throw $Failure }
    return (($out | Out-String).Trim())
}

if ($Publish) {
    $gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
    if (-not $gh) { $gh = Join-Path $env:ProgramFiles 'GitHub CLI\gh.exe' }
    if (-not (Test-Path $gh)) { throw "GitHub CLI (gh) not found. Install it with: winget install --id GitHub.cli" }

    Push-Location $src
    try {
        $dirty = Get-NativeOutput 'git' (@('status', '--porcelain', '--') + $tracked) 'git status failed; is this folder a git repository?'
        if ($dirty) { throw "These shipped files have uncommitted changes; commit them first:`n$dirty" }
        $null = Get-NativeOutput 'git' (@('ls-files', '--error-unmatch', '--') + $tracked) 'A shipped file is not committed to git; add and commit it first.'
        if ((Invoke-Native $gh @('auth', 'status') -Quiet) -ne 0) { throw "Not logged in to GitHub. Run: gh auth login" }
        if ((Invoke-Native $gh @('release', 'view', "v$version", '--json', 'url') -Quiet) -eq 0) { throw "Release v$version already exists. Bump ## Version: in PoogeyTools.toc first." }
    }
    finally { Pop-Location }
}

if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir | Out-Null }
# .NET file calls below don't follow PowerShell's current folder; use a full path.
$OutDir = (Resolve-Path $OutDir).ProviderPath
$zip = Join-Path $OutDir "PoogeyTools-$version.zip"
$json = Join-Path $OutDir 'release.json'
if (Test-Path $zip) { Remove-Item $zip }

# Build the zip by hand: Compress-Archive in Windows PowerShell 5.1 writes
# backslashes into the paths inside the zip, which some unzippers (and addon
# managers) turn into odd file names instead of a folder.
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$stream = [IO.File]::Open($zip, [IO.FileMode]::CreateNew)
try {
    $archive = New-Object IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($f in $files) {
            $entry = 'PoogeyTools/' + ($f -replace '\\', '/')
            $from = if ($f -eq $stubName) { $stub } elseif ($f -eq $webStubName) { $webStub } else { Join-Path $src $f }
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $from, $entry)
        }
    }
    finally { $archive.Dispose() }
}
finally { $stream.Dispose() }

# WowUp reads this from a GitHub release to pick the right zip. WowUp calls
# the WoW Forever client "forever" (older WowUp builds saw it as retail,
# "mainline"); "classic" is for anyone who added the folder as Classic Era.
$meta = (@('forever', 'mainline', 'classic') | ForEach-Object { '{"flavor":"' + $_ + '","interface":' + $interface + '}' }) -join ','
$releaseJson = '{"releases":[{"name":"PoogeyTools","version":"' + $version + '","filename":"PoogeyTools-' + $version +
    '.zip","nolib":false,"metadata":[' + $meta + ']}]}'
[IO.File]::WriteAllText($json, $releaseJson)

Remove-Item -LiteralPath $stub -ErrorAction SilentlyContinue
Write-Output "Built $zip ($($files.Count) files) and release.json"

# Poogey Raid: the raid-only addon for friends. Its Crew.lua is the one in
# this folder (one source), its version is Poogey Tools'. Not in
# release.json, so WowUp keeps installing Poogey Tools.
$raidZip = Join-Path $OutDir "PoogeyRaid-$version.zip"
if (Test-Path $raidZip) { Remove-Item $raidZip }
$raidToc = Join-Path ([IO.Path]::GetTempPath()) ("PoogeyRaid-" + [guid]::NewGuid() + ".toc")
$tocText = [IO.File]::ReadAllText((Join-Path $src 'PoogeyRaid\PoogeyRaid.toc')) -replace '(?m)^## Version:.*$', "## Version: $version"
[IO.File]::WriteAllText($raidToc, $tocText)
$stream = [IO.File]::Open($raidZip, [IO.FileMode]::CreateNew)
try {
    $archive = New-Object IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($pair in $raidFiles) {
            $from = if ($pair[1] -eq 'PoogeyRaid/PoogeyRaid.toc') { $raidToc }
                elseif ($pair[1] -eq 'PoogeyRaid/PoogeyWebData.lua') { $webStub }
                else { Join-Path $src $pair[0] }
            if (-not (Test-Path $from)) { throw "Missing file to package: $($pair[0])" }
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $from, $pair[1])
        }
    }
    finally { $archive.Dispose() }
}
finally { $stream.Dispose() }
Remove-Item -LiteralPath $raidToc -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $webStub -ErrorAction SilentlyContinue
Write-Output "Built $raidZip"

if ($Publish) {
    Push-Location $src
    try {
        $repoUrl = Get-NativeOutput $gh @('repo', 'view', '--json', 'url', '--jq', '.url') 'Could not find the GitHub repo for this folder; nothing was published.'
        $commit = Get-NativeOutput 'git' @('rev-parse', 'HEAD') 'git rev-parse failed; nothing was published.'
        if ((Invoke-Native 'git' @('push')) -ne 0) { throw "git push failed; nothing was published." }
        if (-not $Notes) { $Notes = "Poogey Tools $version for the WoW Forever client." }
        $Notes += "`n`n**Install:** download PoogeyTools-$version.zip below and unzip it into ``_forever_\Interface\AddOns``. " +
            "Or, in WowUp, use **Get Addons > Install from URL** with $repoUrl" +
            "`n`n**Friends who only raid with you:** download PoogeyRaid-$version.zip instead and unzip it into the same folder (you get ``Interface\AddOns\PoogeyRaid``). ``/praid`` opens it."
        # Notes go through a file: Windows PowerShell 5.1 mangles double quotes
        # in arguments passed to programs.
        $notesFile = Join-Path ([IO.Path]::GetTempPath()) ("PoogeyTools-notes-" + [guid]::NewGuid() + ".md")
        [IO.File]::WriteAllText($notesFile, $Notes)
        try {
            $code = Invoke-Native $gh @('release', 'create', "v$version", $zip, $raidZip, $json,
                '--title', "Poogey Tools $version", '--notes-file', $notesFile, '--target', $commit)
        }
        finally { Remove-Item $notesFile -ErrorAction SilentlyContinue }
        if ($code -ne 0) { throw "gh release create failed (the code was pushed; run -Publish again to retry)." }
        Write-Output "Published $repoUrl/releases/tag/v$version"
    }
    finally { Pop-Location }
}
