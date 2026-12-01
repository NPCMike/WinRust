# Packs a built tree into release assets for this fork: WinRust.exe + manifest.txt + manifest.sig.
#   npc/package.ps1 v0.7.1 [-Out dist]
# Run after scripts/build-all.ps1. Signs with the key in $env:WINRUST_SIGNING_KEY (a file path) or
# %USERPROFILE%\.winrust\update-signing.key; the public half must be the npc/update-key.pub built into the installer.
param([Parameter(Mandatory)][string]$Version, [string]$Out = 'dist')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root
if ($Version -notmatch '^v\d+\.\d+\.\d+$') { throw 'version must look like v0.7.1' }
$own = ([regex]::Match((Get-Content Cargo.toml -Raw), '(?m)^version = "([^"]*)"')).Groups[1].Value
if ("v$own" -ne $Version) { throw "Cargo.toml says v$own, not ${Version}: the updater would loop" }

cargo build --release -q -p winrust-sign; if ($LASTEXITCODE) { throw 'winrust-sign build failed' }
if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
$Out = (New-Item -ItemType Directory $Out).FullName
$exe = Join-Path $Out 'WinRust.exe'
Copy-Item target\release\plugin-launcher.exe $exe -Force
$sha = (Get-FileHash $exe -Algorithm SHA256).Hash.ToLower()
$manifest = Join-Path $Out 'manifest.txt'
[IO.File]::WriteAllText($manifest, "winrust-manifest 1`nversion $Version`n$sha WinRust.exe`n", (New-Object Text.UTF8Encoding $false))
& target\release\winrust-sign.exe sign $manifest (Join-Path $Out 'manifest.sig')
if ($LASTEXITCODE) { throw 'signing failed: no key?' }
Get-ChildItem $Out | ForEach-Object { "{0,-14} {1,12:N0} bytes" -f $_.Name, $_.Length }
