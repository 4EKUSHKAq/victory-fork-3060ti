# launch-game.ps1 - launches the built victory.exe for INTERACTIVE play (branch nvidia-3060ti
# of this repository, targets an RTX 3060 Ti 8 GB: 1080p render, 2K UI, DLSS quality).
#
# ROUND 24 (manual play session): the user plays the prologue himself, so this
# script only starts the game and records logs/telemetry next to it. It has NO
# time limit and NO auto-close of any kind: the game runs as long as the user
# wants, and the script exits only when the title's process ends (the user
# quits). Nothing is injected: no VICTORY_KEYS, no physical input, the user's
# own gamepad and keyboard go straight to the game.
#
#   - window: normal z-order, NEVER topmost; sized once to a compact 1280x720
#     and shown/activated ONCE at start (SW_SHOW + SetForegroundWindow; if the
#     shell refuses the foreground for a background launcher, the same request
#     goes through WScript.Shell AppActivate) so the user can just play; after
#     that the script never moves or resizes it again (the user may resize /
#     full-screen it himself). No AttachThreadInput, no input injected.
#   - logs, all in -Logs (default %LOCALAPPDATA%\victory\logs-launch, OUTSIDE the repository):
#       out.log / err.log  - the title's own stdout / stderr (per-second frame
#                            lines are in err.log)
#       captions.log       - every 1 s: elapsed, window caption (fps / ms / draws)
#       watch.log          - launcher milestones: start, window shown, activation,
#                            warm-up restart, a status line every 30 s, exit
#       vram.log           - every 2 s: nvidia-smi used,total,util,memutil,temp,clock,power
#       env.txt            - every VICTORY_* switch of this start (plus the --set profile)
#       version.txt        - git rev, exe version, driver
#       started.txt / pid.txt / settings-used.txt
#       shot-<t>.png       - the window every -ShotEverySec (default 60 s)
#       saves-before       - a COPY of the player's saves at start (never restored;
#                            the script does not touch the saves at all)
#       stdin-empty.txt    - the game's stdin (an EOF reads as the default answer), so no
#                            console question can ever block the start unnoticed
#   - the F1 settings file %LOCALAPPDATA%\victory\victory-settings.txt:
#     ROUND 26 RULE - the user's own F1 choices are INVIOLABLE. The file is
#     written from the pinned template ONLY when it does not exist yet (a fresh
#     install); an existing file is never rewritten, and the start no longer
#     `--set`s any F1-visible switch, so whatever the user chose in F1 wins.
#     -ForceResetSettings is the manual escape hatch (a .bak of the old file is
#     kept). `victory play` applies the file's VICTORY_MENU_* rows OVER
#     --dlss/--res and its other rows over the start profile (play.rs,
#     `settings`); a `--set` would be applied after the file, which is exactly
#     what must not happen to the user's choices.
#   - the switches that have NO F1 row are still --set: --res 1080to1440,
#     --dlss quality, --no-framegen-ready, the Round 22 texture bundle
#     (catch-up, 64 ms passes, level skip) and VICTORY_WATCH_STATS=1. The
#     F1-visible part of the R23 profile (FPS line, water light, thin, early
#     depth, leave-out, port constants, BVH builder) lives in the F1 TEMPLATE,
#     so a fresh install starts on the profile and an edited F1 file keeps the
#     user's choices.
#   - ROUND 26 build: eight stability/performance PRs are compiled in
#     (#1133/#1134/#448/#1033/#953/#1118/#1014; #1123 is opt-in, off by
#     default). They need no switch and the F1 template above is unchanged.
#     Paired same-session A/B of the R25 baseline against this build:
#     90.2 -> 79.6 ms p50 at equal draws (-11.1 %), 0 frames over 150 ms in
#     both new-exe runs (HANDOFF 50).
#   - the base's one-time "first start of this version" warm-up, when the game
#     restarts itself in a new process after ~20 s, is followed (new pid).
#
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File <repo>\scripts\3060ti\launch-game.ps1
#   ... -Logs D:\play-manual2 -Dlss off               (the title's own upscaling)
#   ... -SyncOnly                                     (ensure the F1 template exists, do not start)
#   ... -ForceResetSettings                            (MANUAL reset: rewrite the user's F1 file from the template)
#   ... -More @{VICTORY_WATER_LIGHT='1'}               (extra switches for this start)
# Note: `-More @{...}` does not pass through `-File`; use the -Dlss/-Res switches
# or set the environment before the start instead.
param(
    [int]$ClientW = 1280,
    [int]$ClientH = 720,
    [string]$Logs = '',
    [ValidateSet('off', 'quality', 'balanced', 'performance', 'dlaa')][string]$Dlss = 'quality',
    [ValidateSet('1080to1440', '1440')][string]$Res = '1080to1440',
    [string]$GameDir = 'C:\GTA6_Files',
    [string]$StreamlineDir = '',
    [int]$ShotEverySec = 60,
    [switch]$NoActivate,
    [switch]$SyncOnly,
    [switch]$ForceResetSettings,
    [string[]]$ExtraSet = @(),
    # Several experimental --set switches at once, ';'-separated (K=V;K=V): repeated
    # -ExtraSet arguments cannot be bound by powershell -File.
    [string]$Extra = '',
    [string]$Exe = '',
    [hashtable]$More = @{},
    # ROUND 28: an ISOLATED home for test runs (-TestHome C:\...\test-home): the cache directory
    # (shader cache, pipelines) and the data directory (saves) live under that folder instead of
    # %LOCALAPPDATA%\victory, and the F1 settings file is the one in that folder. The live
    # profile, its warm shader cache and the player's own F1 file and saves are then never
    # touched by a smoke test. Default '' = the real profile, exactly as before.
    [string]$TestHome = ''
)
$ErrorActionPreference = 'Continue'
if ($Logs -eq '') { $Logs = Join-Path $env:LOCALAPPDATA 'victory\logs-launch' }
Add-Type -AssemblyName System.Drawing

$homeDir = if ($TestHome -ne '') { $TestHome } else { Join-Path $env:LOCALAPPDATA 'victory' }
$isTestHome = ($TestHome -ne '')
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
# -Exe lets a run compare another build (e.g. the saved R25 baseline binary); default is the
# repo's own release build.
$exe = if ($Exe -ne '') { $Exe } else { "$repo\target\release\victory.exe" }
if (-not (Test-Path $exe)) { Write-Host "No $exe - build it first: cargo build --release -p victory"; exit 2 }
New-Item -ItemType Directory -Force $Logs | Out-Null
function Log([string]$m) { "$((Get-Date).ToString('HH:mm:ss'))`t$m" | Out-File "$Logs\watch.log" -Append -Encoding utf8 }
Log "==== launch-game.ps1 (Round 24 manual session) ===="
if ($isTestHome) { Log "ROUND 28 TEST HOME: cache=$env:VICTORY_CACHE_DIR data=$env:VICTORY_DATA_DIR (the live profile is not touched)" }

# No console question may block a start that nobody is watching the console of (Round 24: the
# first attempt stood at play.rs's one-time MFG Unlocker offer on this RTX 30 card for minutes:
# nobody could answer it, and the window never appeared). Two independent guards: stdin is an
# empty file, so an EOF reads as the default answer, and the offer itself is answered "no" the
# same way play.rs would after it: the RTX 30 runs DLSS, but NVIDIA's DLSS frame generation only
# on RTX 40+ and the profile never makes it ready. F1, MFG UNLOCKER still turns it on later.
$emptyIn = "$Logs\stdin-empty.txt"
[System.IO.File]::WriteAllText($emptyIn, '')
$mfgHome = Join-Path $homeDir 'mfg-unlocker'
[void](New-Item -ItemType Directory -Force $mfgHome)
$declined = Join-Path $mfgHome 'declined'
if (-not (Test-Path $declined)) {
    [System.IO.File]::WriteAllText($declined, "asked once; F1, MFG UNLOCKER turns it on`r`n")
    Log "MFG Unlocker offer answered 'no' once (the prompt cannot reach a console here): $declined"
}

# one game at a time: a second start would collide on the data dir
$already = Get-Process -Name victory -ErrorAction SilentlyContinue
if ($already) {
    $ids = ($already | ForEach-Object { $_.Id }) -join ', '
    Write-Host "victory is already running (pid $ids) - start nothing; play that window or close it first."
    Log "aborted: victory already running (pid $ids)"
    exit 3
}

# ---- the base's play subcommand (its play.rs SETTINGS), path settings kept ----
$keep = 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR', 'VICTORY_STREAMLINE_DIR'
Get-ChildItem Env:VICTORY_* -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -notin $keep } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
$env:VICTORY_GAME_DIR = $GameDir
$env:VICTORY_CACHE_DIR = "$homeDir\cache"
$env:VICTORY_DATA_DIR = "$homeDir\data"
if ($Dlss -ne 'off' -and $StreamlineDir -ne '') { $env:VICTORY_STREAMLINE_DIR = $StreamlineDir } else { Remove-Item Env:\VICTORY_STREAMLINE_DIR -ErrorAction SilentlyContinue }

# The layer switches that have NO F1 row are still --set (play.rs applies --set after the
# settings file): the Round 22 texture bundle (catch-up and 64 ms passes), and PR #1497's
# VICTORY_DUE_INDEX=1.
# Round 29: the base is upstream's release v2026.11.29.01 (829188e, 1420 commits over d4b5d51:
# the 8 GiB texture memory work of 739f8339 and 3666c16c, the pool block gate, #1624/#1625/
# #1626/#1627, the #1609 log thread and Blocks::all guard path, VICTORY_HOT_AB, the title
# watchdog and the F1 menu work). Its play.rs SETTINGS are the base profile; this launcher
# overrides only the Round 22-23 switches below, never an F1-visible key. Round 31: the 6C/12T
# title-affinity spread is the layer's default where it fits (a 6C/12T host, one kind of core),
# so the console masks 0x1f00/0x3fff/0x2000 stop failing with Err(87); it is named here for the
# run log, and -More @{VICTORY_TITLE_AFFINITY='fast'} opts back out.
$profile = @(
    'VICTORY_TEXTURE_CATCHUP=1', 'VICTORY_TEXTURE_STAGE_MS=64', 'VICTORY_EARLY_TEXTURES_MS=32',
    'VICTORY_DUE_INDEX=1',
    # Round 30, from the 29.11 corpus (#2783/#2334): 40-us spin on the write-watch lock before
    # sleeping (RTX 3070 8 GB: +0.6 fps, three times fewer frames over 100 ms); the release
    # build's 5-second address-space walk is diagnostics-only now and named off for clarity.
    'VICTORY_FAULT_SPIN=40', 'VICTORY_PROCESS_MEMORY=0', 'VICTORY_TITLE_AFFINITY=spread6',
    # Round 35: the base's v2026.11.30.03 made VICTORY_SEND_BAR opt-in; our measured profile has
    # the sending copies on the card's queue on this 8 GB rig, as the layer chose before.
    'VICTORY_SEND_BAR=1'
)
# ROUND 26: F1-visible switches (FPS line, water light, thin, early depth, leave-out, port
# constants, BVH builder) are NOT --set any more, although the R23 profile wants THIN=0,
# WATER_LIGHT=0, EARLY_DEPTH=1 and the leave-out list: those rows live in the F1 TEMPLATE, so
# a fresh install starts on the profile, while an existing file keeps the user's own choices.

# ROUND 26: the F1 file belongs to the user. It is created from the template ONLY when it does
# not exist (a fresh install) or on an explicit -ForceResetSettings (a manual reset, which keeps
# a .bak); an existing file is NEVER rewritten, and no --set of an F1-visible key is passed, so
# the user's F1 choices always win over the launcher defaults.
function Write-SettingsTemplate([string]$Path, $Want) {
    $out = New-Object System.Collections.Generic.List[string]
    [void]$out.Add('# Victory F1 menu settings (applied over the play settings at every start; an empty value means "unset").')
    foreach ($k in $Want.Keys) { [void]$out.Add("$k=$($Want[$k])") }
    if (Test-Path $Path) { Copy-Item $Path "$Path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')" -Force }
    [System.IO.File]::WriteAllText($Path, (($out -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
}
$settingsFile = Join-Path $homeDir 'victory-settings.txt'
$want = [ordered]@{
    'VICTORY_MENU_DLSS'      = $Dlss
    'VICTORY_MENU_FRAMEGEN'  = '0'
    'VICTORY_MENU_FG_TYPE'   = 'auto'
    'VICTORY_MENU_FPS'       = '1000'
    'VICTORY_MENU_CONSOLE'   = 'series-x'
    'VICTORY_MENU_RES'       = $Res
    'VICTORY_MENU_S_RES'     = '720'
    'VICTORY_MFG_UNLOCKER'   = ''
    'VICTORY_DLSS_PRESET'    = ''
    'VICTORY_FPS_LINE'       = '1'
    'VICTORY_WATER_LIGHT'    = '0'
    'VICTORY_THIN'           = ''
    'VICTORY_EARLY_DEPTH'    = '1'
    'VICTORY_LEAVE_OUT'      = '02384a60fda6f2d0,731a39171b568298'
    'VICTORY_PORT_CONSTANTS' = ''
    'VICTORY_BVH_BUILDER'    = ''
}
if (-not (Test-Path $settingsFile) -or $ForceResetSettings) {
    Write-SettingsTemplate $settingsFile $want
    $why = if ($ForceResetSettings) { '-ForceResetSettings (manual reset)' } else { 'the file did not exist (fresh install)' }
    Log "F1 settings template written because $why : $settingsFile"
    Write-Host "F1 settings template written ($why): $settingsFile"
} else {
    Log "F1 settings file exists: left untouched; the user's own F1 choices are not overwritten and are not --set over"
    Write-Host "F1 settings file exists: left untouched (user's F1 choices win; -ForceResetSettings resets manually)."
}
Copy-Item $settingsFile "$Logs\settings-used.txt" -Force
if ($SyncOnly) {
    Log "settings file ensured (-SyncOnly): nothing launched"
    Write-Host "F1 settings file ensured; -SyncOnly: nothing launched."
    exit 0
}

$gameExe = Join-Path $GameDir 'game_scarlett_master.exe'
$playArgs = @('play', $gameExe, '--res', $Res, '--dlss', $Dlss, '--no-framegen-ready')
foreach ($k in $profile) { $playArgs += @('--set', $k) }
# -ExtraSet K=V: experiment switches for a measurement run (e.g. VICTORY_GPU_RO_SKIP=0);
# not F1-visible keys, so --set cannot overwrite a user choice.
foreach ($k in $ExtraSet) { if ($k -ne '') { $playArgs += @('--set', $k) } }
foreach ($k in ($Extra -split ';')) { if ($k.Trim() -ne '') { $playArgs += @('--set', $k.Trim()) } }
foreach ($k in $More.Keys) { $playArgs += @('--set', "$k=$($More[$k])") }

# ---- win32 (normal z-order; one activation at start, no topmost, no thread tricks) ----
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class WinPlay {
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECTR r);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECTR r);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct RECTR { public int Left, Top, Right, Bottom; }
}
'@
$NOTOPMOST = [IntPtr](-2)
$SWP_SHOWWINDOW = 0x0040
$SWP_NOACTIVATE = 0x0010
$SW_SHOW = 5
$SW_RESTORE = 9

function Client-Size([IntPtr]$h) {
    $cr = New-Object WinPlay+RECTR
    if ([WinPlay]::GetClientRect($h, [ref]$cr)) { return "$($cr.Right - $cr.Left)x$($cr.Bottom - $cr.Top)" }
    return '?'
}
function Compact-Window([IntPtr]$h) {
    if ($h -eq [IntPtr]::Zero) { return }
    $wr = New-Object WinPlay+RECTR
    $cr = New-Object WinPlay+RECTR
    if (-not ([WinPlay]::GetWindowRect($h, [ref]$wr) -and [WinPlay]::GetClientRect($h, [ref]$cr))) { return }
    $cw = $cr.Right - $cr.Left; $ch = $cr.Bottom - $cr.Top
    if ($cw -eq $ClientW -and $ch -eq $ClientH) { return }
    $bw = ($wr.Right - $wr.Left) - $cw; $bh = ($wr.Bottom - $wr.Top) - $ch
    [void][WinPlay]::SetWindowPos($h, $NOTOPMOST, 60, 60, $ClientW + $bw, $ClientH + $bh, [uint32]($SWP_SHOWWINDOW -bor $SWP_NOACTIVATE))
}
# One activation at start: show the window, bring it above its siblings (still in the normal
# z-order, HWND_NOTOPMOST), then ask the shell for the foreground once. SetForegroundWindow from
# a hidden/background launcher is refused by Windows' foreground rule (measured here: False),
# so the same request is repeated through WScript.Shell's AppActivate, which a shell helper makes
# and which gets through (measured True on this machine). Still one activation, no topmost, no
# AttachThreadInput, no input injected.
function Activate-Once([IntPtr]$h, [int]$procId) {
    # The parameter must not be called $pid: $PID is a read-only automatic variable and
    # assigning it throws "Cannot overwrite variable pid" (seen 28.11.2026, R25).
    if ($h -eq [IntPtr]::Zero) { return 'none' }
    $cmd = if ([WinPlay]::IsIconic($h)) { $SW_RESTORE } else { $SW_SHOW }
    [void][WinPlay]::ShowWindow($h, $cmd)
    [void][WinPlay]::SetWindowPos($h, $NOTOPMOST, 0, 0, 0, 0, [uint32]($SWP_SHOWWINDOW -bor 0x0001 -bor 0x0002)) # NOSIZE|NOMOVE
    [void][WinPlay]::BringWindowToTop($h)
    if ([WinPlay]::SetForegroundWindow($h)) { return 'SetForegroundWindow' }
    try {
        $shell = New-Object -ComObject WScript.Shell
        if ($shell.AppActivate($procId)) { return 'AppActivate' }
    } catch { }
    return 'refused'
}

$driver = (nvidia-smi --query-gpu=driver_version,name --format=csv,noheader 2>$null) -join '; '
Get-ChildItem Env: | Where-Object { $_.Name -like 'VICTORY_*' } | Sort-Object Name |
    ForEach-Object { "$($_.Name)=$($_.Value)" } | Set-Content "$Logs\env.txt"
foreach ($k in $profile) { "set:$k" | Add-Content "$Logs\env.txt" }
foreach ($k in $ExtraSet) { if ($k -ne '') { "set:$k" | Add-Content "$Logs\env.txt" } }
foreach ($k in ($Extra -split ';')) { if ($k.Trim() -ne '') { "set:$($k.Trim())" | Add-Content "$Logs\env.txt" } }
foreach ($k in $More.Keys) { "set:$k=$($More[$k])" | Add-Content "$Logs\env.txt" }
"res=$Res dlss=$Dlss client=${ClientW}x${ClientH} exe=$exe" | Add-Content "$Logs\env.txt"
(& git -C $repo rev-parse HEAD) + " " + (& git -C $repo rev-parse --abbrev-ref HEAD) | Set-Content "$Logs\version.txt"
(& $exe --version 2>&1 | Select-Object -First 1) | Add-Content "$Logs\version.txt"
"driver: $driver" | Add-Content "$Logs\version.txt"

# A copy of the player's saves only; the script never writes to the saves and never restores.
$saves = "$homeDir\data\7952987A\saves"
try {
    robocopy $saves "$Logs\saves-before" /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    $n = (Get-ChildItem "$Logs\saves-before" -Recurse -File -ErrorAction SilentlyContinue | Measure-Object).Count
    Log "player's saves copied to $Logs\saves-before ($n files); saves are not touched or restored"
} catch { Log "saves copy failed: $($_.Exception.Message)" }

$start = Get-Date
$start.ToString('HH:mm:ss') | Set-Content "$Logs\started.txt"
Log "launching: $exe $($playArgs -join ' ')  (driver: $driver)"
$p = Start-Process -FilePath $exe -ArgumentList $playArgs -WorkingDirectory $repo `
    -RedirectStandardInput $emptyIn -RedirectStandardOutput "$Logs\out.log" -RedirectStandardError "$Logs\err.log" -PassThru
$p.Id | Set-Content "$Logs\pid.txt"
Log "victory-play pid=$($p.Id); no time limit, nothing will be closed by this script"

# ---- the play-time log loop: no keys, no killing, normal window; follows a warm-up restart ----
$nextVram = 0; $nextShot = $ShotEverySec; $nextStatus = 30; $shotOk = 0; $restarts = 0
$elapsed = 0
$activatedFor = @{}
$windowSeen = 0
while ($true) {
    if ($p.HasExited) {
        # The base's one-time warm-up: the game starts itself again in a new
        # console (host/menu.rs). Attach to the new victory process.
        $new = $null
        for ($i = 0; $i -lt 20; $i++) {
            Start-Sleep -Seconds 1
            $new = Get-Process -Name victory -ErrorAction SilentlyContinue |
                Where-Object { $_.StartTime -gt $start -and $_.Id -ne $p.Id } |
                Sort-Object StartTime -Descending | Select-Object -First 1
            if ($new) { break }
        }
        if (-not $new) {
            Log "game exited at $elapsed s (shots=$shotOk restarts=$restarts); nothing killed by this script"
            break
        }
        $p = $new; $restarts++
        Log "warm-up restart: attached to pid=$($p.Id) at $elapsed s"
        $p.Id | Set-Content "$Logs\pid.txt"
    }
    $elapsed = [int]((Get-Date) - $start).TotalSeconds
    $h = $p.MainWindowHandle
    if ($h -ne [IntPtr]::Zero) {
        if (-not $activatedFor.ContainsKey($p.Id)) {
            Compact-Window $h
            if ($NoActivate) { $shown = 'skipped'; $actNote = 'activation skipped' } else { $shown = Activate-Once $h $p.Id; $actNote = '' }
            $activatedFor[$p.Id] = $true
            $windowSeen++
            Log "window shown at $elapsed s: pid=$($p.Id) client=$(Client-Size $h) foreground=$shown $actNote"
            if ($shown -eq 'refused') { Log "note: the shell refused the one-time foreground request; the window is shown in the normal z-order - click it once" }
        }
        $cap = ''
        $sb = New-Object System.Text.StringBuilder 512
        [void][WinPlay]::GetWindowTextW($h, $sb, 512)
        $cap = $sb.ToString()
    }
    "$elapsed`t$cap" | Out-File -Append -Encoding utf8 "$Logs\captions.log"
    if ($elapsed -ge $nextVram) {
        $smi = (nvidia-smi --query-gpu=memory.used,memory.total,utilization.gpu,utilization.memory,temperature.gpu,clocks.sm,power.draw --format=csv,noheader,nounits 2>$null) -join ';'
        "$elapsed`t$smi" | Out-File -Append -Encoding utf8 "$Logs\vram.log"
        $nextVram = $elapsed + 2
    }
    if ($elapsed -ge $nextStatus) {
        Log "alive $elapsed s: caption='$cap' vram='$($smi)'"
        $nextStatus = $elapsed + 30
    }
    if ($elapsed -ge $nextShot -and $h -ne [IntPtr]::Zero) {
        $r = New-Object WinPlay+RECTR
        if ([WinPlay]::GetWindowRect($h, [ref]$r)) {
            $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
            if ($w -gt 0 -and $hh -gt 0) {
                try {
                    $bmp = New-Object System.Drawing.Bitmap $w, $hh
                    $g = [System.Drawing.Graphics]::FromImage($bmp)
                    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size $w, $hh))
                    $bmp.Save("$Logs\shot-$elapsed.png", [System.Drawing.Imaging.ImageFormat]::Png)
                    $g.Dispose(); $bmp.Dispose()
                    $shotOk++
                } catch { Log "screenshot at $elapsed s failed: $($_.Exception.Message)" }
            }
        }
        $nextShot = $elapsed + $ShotEverySec
    }
    Start-Sleep -Milliseconds 900
}
Log "game exited at $elapsed s (shots=$shotOk restarts=$restarts); nothing killed by this script"
Write-Output "game exited at $elapsed s; logs=$Logs shots=$shotOk restarts=$restarts"

