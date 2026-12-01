# NPCMike fork patch: applied on top of upstream Lemxy/WinRust before every build (local and CI).
#  1. rust-search hotkey Alt+Space -> Alt+Q (Raycast keeps Alt+Space)
#  2. auto-updater reads releases from this fork
#  3. auto-updater trusts this fork's signing key
# Each step must change the file exactly as expected, or the script fails: a half-patched build is never released.
param([string]$Owner = 'NPCMike')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

function Patch([string]$rel, [string]$from, [string]$to) {
    $p = Join-Path $root $rel
    $t = [IO.File]::ReadAllText($p)
    if ($t.Contains($to) -and -not $t.Contains($from)) { Write-Host "already patched: $rel"; return }
    $n = ([regex]::Matches($t, [regex]::Escape($from))).Count
    if ($n -lt 1) { throw "patch failed: '$from' not found in $rel (upstream changed, update npc/patch.ps1)" }
    [IO.File]::WriteAllText($p, $t.Replace($from, $to), (New-Object Text.UTF8Encoding $false))
    Write-Host "patched ($n): $rel"
}

# 1. hotkey (0x51 = 'Q'); the on-screen texts of the launcher follow
Patch 'plugins/rust-search/src/bin/rs-launcher.rs' 'RegisterHotKey(main, 1, MOD_ALT | MOD_NOREPEAT, VK_SPACE as u32)' 'RegisterHotKey(main, 1, MOD_ALT | MOD_NOREPEAT, 0x51)'
Patch 'plugins/rust-search/src/bin/rs-launcher.rs' 'Alt+Space' 'Alt+Q'
Patch 'plugins/rust-search/src/script.rs' 'open the search card (Alt+Space)' 'open the search card (Alt+Q)'

# 2. update source
Patch 'src/update/mod.rs' '"https://github.com/Lemxy/WinRust/releases"' "`"https://github.com/$Owner/WinRust/releases`""

# 3. rust-search no longer hides the taskbar search box. Windows' UCPD driver (User Choice Protection, UCPD.sys)
#    blocks every write to HKCU\...\CurrentVersion\Search, so upstream's install fails on this last step, its rollback
#    fails on the same key, and the journal entry makes every later uninstall fail. topbar hides the whole taskbar anyway.
Patch 'src/install/search.rs' 'j.set_reg(SB_KEY, "SearchboxTaskbarMode", "REG_DWORD", "0")' 'Ok(())'

# 4. topbar auto-hide: the bar leaves 0.5 s after the pointer does (upstream 2 s), like the stock taskbar.
Patch 'plugins/topbar/src/main.rs' 'now.saturating_sub(DESK_T.get()) >= 2000;' 'now.saturating_sub(DESK_T.get()) >= 500;'

# 5. the Tiling style follows the bar position setting instead of always sitting at the top
Patch 'plugins/topbar/src/main.rs' '(i18n::style::side() == i18n::style::Side::Top || style() == Style::Tiling)' '(i18n::style::side() == i18n::style::Side::Top)'

# 6. signing key
$pub = Join-Path $PSScriptRoot 'update-key.pub'
if (-not (Test-Path $pub)) { throw "missing $pub" }
Copy-Item $pub (Join-Path $root 'update-key.pub') -Force
Write-Host 'patched: update-key.pub'
