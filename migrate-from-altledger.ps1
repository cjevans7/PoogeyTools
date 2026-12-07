# One-time move from the old AltLedger addon to Poogey Tools.
#
# Copies each WoW account's saved AltLedger data to Poogey Tools (so you keep
# your characters, cooldowns and account link) and moves the old AltLedger
# addon folder to the Recycle Bin so the two don't both load.
#
# Run it with the game closed, from inside the PoogeyTools addon folder:
#   powershell -ExecutionPolicy Bypass -File .\migrate-from-altledger.ps1
# Safe to run more than once: it never overwrites existing Poogey Tools data.

$ErrorActionPreference = 'Stop'
$addons = Split-Path $PSScriptRoot -Parent            # ...\Interface\AddOns
$gameDir = Split-Path (Split-Path $addons -Parent) -Parent   # ...\_forever_
$accounts = Join-Path $gameDir 'WTF\Account'

if (Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^wow' -and $_.ProcessName -notmatch '^wowup' }) {
    throw 'WoW is running. Close the game first, or it will overwrite the copied data when you log out.'
}

$enc = New-Object System.Text.UTF8Encoding($false)
$copied = 0
if (Test-Path $accounts) {
    foreach ($old in Get-ChildItem $accounts -Recurse -File -Filter 'AltLedger.lua') {
        $new = Join-Path $old.DirectoryName 'PoogeyTools.lua'
        $account = $old.Directory.Parent.Name
        if (Test-Path $new) {
            Write-Output "$account : Poogey Tools data already exists, left alone."
            continue
        }
        $text = [IO.File]::ReadAllText($old.FullName)
        $text = [regex]::Replace($text, '^AltLedgerDB\b', 'PoogeyToolsDB', 'Multiline')
        [IO.File]::WriteAllText($new, $text, $enc)
        Write-Output "$account : copied saved data."
        $copied++
    }
}
if ($copied -eq 0) { Write-Output 'No old AltLedger data to copy.' }

$oldAddon = Join-Path $addons 'AltLedger'
if (Test-Path $oldAddon) {
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($oldAddon, 'OnlyErrorDialogs', 'SendToRecycleBin')
    Write-Output 'Moved the old AltLedger addon folder to the Recycle Bin.'
}
Write-Output 'Done. Start WoW and type /poogey.'
