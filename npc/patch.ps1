# NPCMike fork patch: applied on top of upstream Lemxy/WinRust before every build (local and CI).
#  1. rust-search hotkey Alt+Space -> Alt+Q (Raycast keeps Alt+Space)
#  2. auto-updater reads releases from this fork
#  3. auto-updater trusts this fork's signing key
# Each step must change the file exactly as expected, or the script fails: a half-patched build is never released.
param([string]$Owner = 'NPCMike')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

function Patch([string]$rel, [string]$from, [string]$to, [string]$Done) {
    # $Done: a string only the patched file contains, for patches whose result still contains $from
    $p = Join-Path $root $rel
    $t = [IO.File]::ReadAllText($p)
    if (($Done -and $t.Contains($Done)) -or (-not $Done -and $t.Contains($to) -and -not $t.Contains($from))) { Write-Host "already patched: $rel"; return }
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

# 6. windows an app took off the taskbar (ITaskbarList::DeleteTab, SKIP) stay off after a bar restart. Upstream keeps the
#    list in memory only and relies on Tauri apps sending it again; Raycast (WPF) sends it once at start, so every bar
#    restart put Raycast's hidden 1x1 window on the bar. Saved as "hwnd pid" lines; a line counts only while that window
#    still exists and belongs to the same process.
$skipFns = @'
thread_local! { static NPC_SKIP_LOADED: Cell<bool> = const { Cell::new(false) }; }

fn npc_skip_file() -> PathBuf {
    appdata_file("topbar-skip.txt")
}

/// NPCMike fork: writes SKIP down so a restarted bar still knows which windows their apps took off the taskbar.
pub(crate) unsafe fn npc_skip_save(s: &[HWND]) {
    let t: String = s.iter().map(|&h| {
        let mut pid = 0u32;
        GetWindowThreadProcessId(h, &mut pid);
        format!("{} {pid}\n", h as usize)
    }).collect();
    let _ = std::fs::write(npc_skip_file(), t);
}

/// NPCMike fork: reads the saved SKIP once per bar process.
unsafe fn npc_skip_load() {
    if NPC_SKIP_LOADED.replace(true) {
        return;
    }
    let Ok(t) = std::fs::read_to_string(npc_skip_file()) else { return };
    SKIP.with_borrow_mut(|s| {
        for l in t.lines() {
            let mut it = l.split_whitespace();
            if let (Some(Ok(h)), Some(Ok(p))) = (it.next().map(str::parse::<usize>), it.next().map(str::parse::<u32>)) {
                let h = h as HWND;
                let mut pid = 0u32;
                if IsWindow(h) != 0 {
                    GetWindowThreadProcessId(h, &mut pid);
                    if pid == p && !s.contains(&h) {
                        s.push(h);
                    }
                }
            }
        }
    });
}

unsafe extern "system" fn collect(h: HWND, lp: LPARAM) -> i32 {
'@
Patch 'plugins/topbar/src/main.rs' 'unsafe extern "system" fn collect(h: HWND, lp: LPARAM) -> i32 {' $skipFns.Replace("`r`n", "`n") -Done 'fn npc_skip_file()'
Patch 'plugins/topbar/src/main.rs' 'let skipped = SKIP.with_borrow(|s| s.contains(&h));' 'npc_skip_load();
    let skipped = SKIP.with_borrow(|s| s.contains(&h));' -Done 'npc_skip_load();
    let skipped'
Patch 'plugins/topbar/src/tray.rs' 'if SKIP.with_borrow_mut(|s| taskband(s, wp, lp as HWND, |x| IsWindow(x) != 0)) {' 'if SKIP.with_borrow_mut(|s| {
            let changed = taskband(s, wp, lp as HWND, |x| IsWindow(x) != 0);
            if changed {
                crate::npc_skip_save(s);
            }
            changed
        }) {' -Done 'crate::npc_skip_save(s)'

# 7. signing key
$pub = Join-Path $PSScriptRoot 'update-key.pub'
if (-not (Test-Path $pub)) { throw "missing $pub" }
Copy-Item $pub (Join-Path $root 'update-key.pub') -Force
Write-Host 'patched: update-key.pub'
