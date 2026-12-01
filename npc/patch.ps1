# NPCMike fork patch: applied on top of upstream Lemxy/WinRust before every build (local and CI).
#  1. rust-search hotkey Alt+Space -> Alt+Q (Raycast keeps Alt+Space)
#  2. auto-updater reads releases from this fork
#  3. rust-search install skips the taskbar search box (UCPD blocks that key)
#  4. topbar auto-hide delay 2 s -> 0.5 s
#  5. Tiling style follows the bar position setting
#  6. DeleteTab'd windows (Raycast, ChatGPT...) stay off the bar after a topbar restart
#  7. no Search / Task View buttons on the bar
#  8. IME mode (中 / 英) instead of CHT
#  9. auto-updater trusts this fork's signing key
# Machine settings (bar look, primary-only bar, no second taskbar) are not code: see npc/machine-setup.ps1.
# Each step must change the file exactly as expected, or the script fails: a half-patched build is never released.
param([string]$Owner = 'NPCMike')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

function Patch([string]$rel, [string]$from, [string]$to, [string]$Done) {
    # $Done: a string only the patched file contains, for patches whose result still contains $from
    $p = Join-Path $root $rel
    $t = [IO.File]::ReadAllText($p)
    # multi-line patches follow the file's line endings (git may check out CRLF or LF)
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    $from = $from.Replace("`r`n", "`n").Replace("`n", $nl); $to = $to.Replace("`r`n", "`n").Replace("`n", $nl)
    if ($Done) { $Done = $Done.Replace("`r`n", "`n").Replace("`n", $nl) }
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

# 7. no Search and Task View buttons on the bar (search is Alt+Q / Raycast): zero lead slots, nothing painted there,
#    and the hit test maps the first slot to the first button.
Patch 'plugins/topbar/src/main.rs' 'const LEAD: i32 = 2; // slots before Start: search, Task View' 'const LEAD: i32 = 0; // NPCMike fork: no search / Task View slots before Start'
Patch 'plugins/topbar/src/main.rs' 'else if i == 0 { SEARCH } else if i == 1 { TASKVIEW } else { i - LEAD + i32::from(sl) }' 'else { i - LEAD + i32::from(sl) }'
Patch 'plugins/topbar/src/main.rs' '    glow(dc, SEARCH, hot == SEARCH, sb, pal().bg, pal().hover, sc(8));
    text(dc, "\u{E721}", sb, if hot == SEARCH { pal().text } else { dim }, DT_CENTER);
    let tb = cell(l.x0 + l.bw + l.gap, l.bw);
    glow(dc, TASKVIEW, hot == TASKVIEW, tb, pal().bg, pal().hover, sc(8));
    text(dc, "\u{E7C4}", tb, if hot == TASKVIEW { pal().text } else { dim }, DT_CENTER);' '    if LEAD > 0 {
        glow(dc, SEARCH, hot == SEARCH, sb, pal().bg, pal().hover, sc(8));
        text(dc, "\u{E721}", sb, if hot == SEARCH { pal().text } else { dim }, DT_CENTER);
        let tb = cell(l.x0 + l.bw + l.gap, l.bw);
        glow(dc, TASKVIEW, hot == TASKVIEW, tb, pal().bg, pal().hover, sc(8));
        text(dc, "\u{E7C4}", tb, if hot == TASKVIEW { pal().text } else { dim }, DT_CENTER);
    }'
Patch 'plugins/topbar/src/main.rs' '    glow(dc, SEARCH, hot == SEARCH, sb, pal().bg, pal().hover, sc(8));
    SelectObject(dc, f_glyph);
    text(dc, "\u{E721}", sb, if hot == SEARCH { pal().text } else { mix(pal().dim, pal().text, 0.5) }, DT_CENTER);
    let tb = RECT { left: l.x0 + l.bw + l.gap, top, right: l.x0 + 2 * l.bw + l.gap, bottom: bot };
    glow(dc, TASKVIEW, hot == TASKVIEW, tb, pal().bg, pal().hover, sc(8));
    text(dc, "\u{E7C4}", tb, if hot == TASKVIEW { pal().text } else { mix(pal().dim, pal().text, 0.5) }, DT_CENTER);' '    SelectObject(dc, f_glyph);
    if LEAD > 0 {
        glow(dc, SEARCH, hot == SEARCH, sb, pal().bg, pal().hover, sc(8));
        text(dc, "\u{E721}", sb, if hot == SEARCH { pal().text } else { mix(pal().dim, pal().text, 0.5) }, DT_CENTER);
        let tb = RECT { left: l.x0 + l.bw + l.gap, top, right: l.x0 + 2 * l.bw + l.gap, bottom: bot };
        glow(dc, TASKVIEW, hot == TASKVIEW, tb, pal().bg, pal().hover, sc(8));
        text(dc, "\u{E7C4}", tb, if hot == TASKVIEW { pal().text } else { mix(pal().dim, pal().text, 0.5) }, DT_CENTER);
    }'

# 8. a Chinese IME shows its input mode like the stock taskbar (中 / 英) instead of the locale abbreviation (CHT)
$imeFn = @'
/// NPCMike fork: with a Chinese keyboard the label is the IME's mode, 中 (native input) or 英, as the stock taskbar shows it.
unsafe fn npc_ime_label(id: u32) -> Option<String> {
    if id & 0x3ff != 0x04 {
        return None; // not LANG_CHINESE
    }
    #[link(name = "imm32")]
    unsafe extern "system" {
        fn ImmGetDefaultIMEWnd(h: HWND) -> HWND;
    }
    let ime = ImmGetDefaultIMEWnd(app_window());
    if ime.is_null() {
        return Some("中".into());
    }
    let (mut open, mut mode) = (0usize, 0usize);
    SendMessageTimeoutW(ime, 0x283, 0x5, 0, SMTO_ABORTIFHUNG, 100, &mut open); // WM_IME_CONTROL, IMC_GETOPENSTATUS
    SendMessageTimeoutW(ime, 0x283, 0x1, 0, SMTO_ABORTIFHUNG, 100, &mut mode); // IMC_GETCONVERSIONMODE
    Some(if open != 0 && mode & 1 != 0 { "中" } else { "英" }.into()) // IME_CMODE_NATIVE
}

pub(crate) unsafe fn lang_name() -> String {
'@
Patch 'plugins/topbar/src/lang.rs' 'pub(crate) unsafe fn lang_name() -> String {' $imeFn -Done 'fn npc_ime_label('
Patch 'plugins/topbar/src/lang.rs' '    let id = GetKeyboardLayout(tid) as usize as u32 & 0xffff;' '    let id = GetKeyboardLayout(tid) as usize as u32 & 0xffff;
    if let Some(s) = npc_ime_label(id) {
        return s;
    }' -Done 'if let Some(s) = npc_ime_label(id)'

# 9. signing key
$pub = Join-Path $PSScriptRoot 'update-key.pub'
if (-not (Test-Path $pub)) { throw "missing $pub" }
Copy-Item $pub (Join-Path $root 'update-key.pub') -Force
Write-Host 'patched: update-key.pub'
