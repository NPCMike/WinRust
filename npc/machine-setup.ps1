# NPCMike's machine settings for this WinRust fork: run once as administrator after installing WinRust.exe from this
# fork's releases (a fresh install, a reinstall, or a new PC). The installer and the auto-updater never touch these files,
# so an update keeps them; only a new machine or a wipe needs this again.
#   powershell -ExecutionPolicy Bypass -File npc\machine-setup.ps1
# Before installing on a new machine:
#   - Everything: its "new window" hotkey (Everything.ini new_window_key=593) holds Alt+Q, so rust-search's launcher
#     cannot register Alt+Q and keeps exiting. Remove Everything or clear that hotkey.
#   - WizTree: WinRust Disk lives in "Program Files\wiztree" (paths ignore case), the real WizTree's folder: WinRust then
#     counts WizTree as its own, its updater overwrites WizTree.exe and "Remove WinRust" deletes the folder.
#   - Raycast keeps Alt+Space (the fork moved WinRust search to Alt+Q).
$ErrorActionPreference = 'Stop'
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw 'run as administrator: %ProgramData%\WinRust is admin-only' }

# Bar look and behaviour, as chosen in the gear menu (%ProgramData%\WinRust, read by every WinRust program each second)
$bar = [ordered]@{
    'style.txt'          = 'tiling'      # Theme
    'side.txt'           = 'bottom'      # bar edge (the fork lets Tiling sit at the bottom)
    'autohide.txt'       = '1'           # hide while the pointer is away (the fork: 0.5 s)
    'align-left.txt'     = '1'           # buttons at the left end
    'start-left.txt'     = '1'           # Start in the far left corner
    'bar-size.txt'       = '2'
    'bar-opacity.txt'    = '100'
    'icon-size.txt'      = '100'
    'colors.txt'         = "bg=707070`nline=767676"
    'alttab-monitor.txt' = '1'
    'lang.txt'           = 'en'
}
$dir = Join-Path $env:ProgramData 'WinRust'
New-Item -ItemType Directory $dir -Force | Out-Null
foreach ($k in $bar.Keys) { [IO.File]::WriteAllText((Join-Path $dir $k), $bar[$k]); "set $k" }

# Bar on the primary monitor only: with "Bar on every monitor" the stock taskbar and the bar fight at ~5 Hz on this
# machine (laptop primary + a 2560x1440 monitor at y=77). %APPDATA% of the signed-in user, not the elevated one.
$user = (Get-CimInstance Win32_ComputerSystem).UserName.Split('\')[-1]
$appdata = Join-Path (Join-Path $env:SystemDrive 'Users') "$user\AppData\Roaming"
[IO.File]::WriteAllText((Join-Path $appdata 'topbar-primary-only.txt'), '1'); 'set topbar-primary-only.txt'

# No stock taskbar on the other monitor (it would not auto-hide and covers the bottom of the screen)
$sid = (New-Object Security.Principal.NTAccount((Get-CimInstance Win32_ComputerSystem).UserName)).Translate([Security.Principal.SecurityIdentifier]).Value
New-ItemProperty "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name MMTaskbarEnabled -Value 0 -PropertyType DWord -Force | Out-Null
'set MMTaskbarEnabled=0 (sign out and in, or restart Explorer, if the second taskbar is still there)'
