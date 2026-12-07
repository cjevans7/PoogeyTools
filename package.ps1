# Builds PoogeyTools-<version>.zip containing only the files the game needs,
# inside a PoogeyTools\ folder so it unzips straight into Interface\AddOns.
#
# Usage:  .\package.ps1                 (zip goes to your Desktop)
#         .\package.ps1 -OutDir C:\out

param(
    [string]$OutDir = [Environment]::GetFolderPath('Desktop')
)

$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$toc = Join-Path $src 'PoogeyTools.toc'

$version = (Select-String -Path $toc -Pattern '^## Version:\s*(.+)$').Matches[0].Groups[1].Value.Trim()

# The .toc lists every Lua file the game loads; ship those plus the .toc,
# Bindings.xml (the game loads it by name, it isn't in the .toc), README and
# the one-time AltLedger migration script.
$luaFiles = Get-Content $toc | Where-Object { $_ -match '^\s*[^#\s].*\.lua\s*$' } | ForEach-Object { $_.Trim() }
$files = @('PoogeyTools.toc', 'Bindings.xml', 'README.md', 'migrate-from-altledger.ps1') + $luaFiles

$stage = Join-Path ([IO.Path]::GetTempPath()) ("PoogeyTools-pkg-" + [guid]::NewGuid())
$dest = Join-Path $stage 'PoogeyTools'
New-Item -ItemType Directory -Path $dest | Out-Null
try {
    foreach ($f in $files) {
        $path = Join-Path $src $f
        if (-not (Test-Path $path)) { throw "Missing file to package: $f" }
        Copy-Item $path $dest
    }
    $zip = Join-Path $OutDir "PoogeyTools-$version.zip"
    if (Test-Path $zip) { Remove-Item $zip }
    Compress-Archive -Path $dest -DestinationPath $zip
    Write-Output "Built $zip ($($files.Count) files)"
}
finally {
    Remove-Item -Recurse -Force $stage
}
