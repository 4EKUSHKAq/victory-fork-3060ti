# run-road.ps1 - Round 23: the measurement harness for the CLEAN base
# (branch nvidia-3060ti of this repository, built on
# trustno1-coder/VIctory-NVIDIA origin/main 63b902f, 57 commits after df2daaf,
# plus the ported PR #399 / #196 / #423 (Round 22) and #890 (Round 23)).
#
# This replaces the Round 11-20 harness of the old main-3060ti tree (its last
# version is audit\round21\run-road-main3060ti.ps1.bak): that one drove the old
# layer's own switches (VICTORY_LAND, VICTORY_FPS_COUNTER, ...), which do not
# exist in this base. Here the layer starts with play.rs's own SETTINGS - the
# same set the F1 menu and scripts\play-foxhound.ps1 use - and the measurement
# profile of AGENTS.md 13 (strict 1080p, no frame generation, 750 s, the
# gameplay window 570-750 s, from Round 23).
# Round 22 followed play.rs of 63b902f: the memory stack (VICTORY_SLOT_EVICT,
# VICTORY_ALLOCATOR_TRIM, VICTORY_BUDGET_PACK), the texture pass window
# (VICTORY_TEXSPK_PASS_MS=8, VICTORY_PASSES_HOT=1), the helper priority, the
# pool's first-block placement (VICTORY_POOL_FULLEST=0) and the light FPS line
# (VICTORY_FPS_LINE=1) are part of the profile; the texture catch-up and the
# 64 ms passes of PR #168 are the Round 22 texture bundle.
# Round 23 adds the user's 8 GB profile switches: WATER LIGHT off
# (VICTORY_WATER_LIGHT=0: the 64-lane tiled water light costs about 15 ms a
# frame on a 32-lane host) and THIN LISTS off (VICTORY_THIN=0: on a 6-core CPU
# the recording threads lose frames). Every run of this round also restores the
# SAME saves snapshot before the start (same-scene A/B, HANDOFF 45.5) and puts
# the player's own saves back after the run, with no prompt.
#
# Round 26: the build itself carries the eight ported stability/performance PRs
# (#1133, #1134, #448, #1033, #953, #1118, #1014; #1123 is compiled in but
# opt-in via VICTORY_SEND_PASS_AWAY, default off). No new env switch is needed
# and the profile below is unchanged. Same-session paired A/B of the R25
# baseline against this build: 90.2 -> 79.6 ms p50 at equal draws (-11.1 %),
# 0 frames over 150 ms in both new-exe runs (audit\round26\radar-r26.md,
# HANDOFF 50). The user's F1 settings file is never read or written here.
#
# QUIET (AGENTS.md 9): no HWND_TOPMOST, no SetForegroundWindow/AttachThreadInput,
# no sendkeys2.ps1 and no physical key press. The window stays a compact
# 1280x720 in the normal z-order (HWND_NOTOPMOST, SWP_NOACTIVATE); the title is
# driven only by the fork's own VICTORY_KEYS injection inside the HLE.
#
# NOTHING here prebuilds pipelines: the pipeline library is made by the run
# itself (AGENTS.md 12). Prepare the shader cache once with
#   victory.exe shaders --jobs 12
# and let the runs do the rest.
#
# It records:
#   captions.log - every 1 s: elapsed, window caption (fps / ms / draws)
#   vram.log     - every 2 s: nvidia-smi used,total,util,memutil,temp,clock,power
#   watch.log    - window rect, client size, milestones (world at 500+ draws,
#                  the start of the 570-750 s gameplay window), saves restore/return
#   shot-<t>.png - the title window every 15 s (CopyFromScreen of its rect)
#   out.log / err.log   - the run's own output (the per-second frame lines are
#                  in err.log: "N.N fps, N.N ms/frame (...) N draws/frame, dropped N")
#   env.txt / version.txt (git rev, exe version, driver) / started.txt / pid.txt / tag.txt
#   saves-before - the player's saves as they were before this run (put back after)
# At the end it asks the window to close (CloseMainWindow), then kills.
#
# Usage (PowerShell, Windows PowerShell 5.1):
#   powershell -NoProfile -ExecutionPolicy Bypass -File <repo>\scripts\3060ti\run-road.ps1 `
#       -Logs D:\measure\r23-a -Seconds 480 -WindowFrom 300 -Tag "r23-a base"
#   arms of the Round 23 isolation (all over the same profile and saves snapshot):
#       -NoPoolGate   obsolete after Round 27 (merged base has no POOL_GATE); parses only
#       -NoMemStack   VICTORY_SLOT_EVICT=0, VICTORY_ALLOCATOR_TRIM=0, VICTORY_BUDGET_PACK=0
#       -NoSchedule   VICTORY_TEXSPK_PASS_MS=0, VICTORY_PASSES_HOT=0, VICTORY_HELPER_PRIORITY=0
#       -NoCatchUp    VICTORY_TEXTURE_CATCHUP=0
#       -NoDueIndex   VICTORY_DUE_INDEX=0 (PR #1497 due-frame texture-queue index off)
#       -Thin / -WaterLightOn  put the old Round 22 values back for a control
#       -NoSaveSync   do NOT restore the saves snapshot (continue the game as it is)
param(
    [string]$Logs = '',
    # The title's dumped game folder, and optionally NVIDIA's Streamline folder (DLSS files).
    [string]$GameDir = 'C:\GTA6_Files',
    [string]$StreamlineDir = 'C:\GTA6_Port\streamline\bin\x64',
    [int]$Seconds = 750,
    [ValidateSet('off', 'quality', 'balanced', 'performance', 'dlaa')][string]$Dlss = 'quality',
    [ValidateSet('1080to1440', '1440')][string]$Res = '1080to1440',
    # The fork's own VICTORY_KEYS route: <seconds>:<key> holds that key 0.2 s.
    # Enter is the pad's A (cutscene advance / skip); Left/Right are the d-pad;
    # L is the right stick's left (the anti-AFK nudge, as in Round 20).
    [string]$Keys = '12:Enter,18:Enter,24:Enter,30:Enter,36:Enter,42:Enter,48:Enter,54:Enter,60:Enter,66:Enter,72:Enter,78:Enter,84:Enter,90:Enter,96:Enter,102:Enter,108:Enter,114:Enter,120:Enter,126:Enter,132:Enter,138:Enter,144:Enter,150:Enter,156:Enter,162:Enter,168:Enter,174:Enter,180:Enter,186:Enter,192:Enter,198:Enter,204:Enter,210:Enter,216:Enter,222:Enter,228:Enter,234:Enter,240:Enter,246:Enter,252:Enter,258:Enter,264:Enter,270:Enter,300:Right,360:Right,420:L,480:L,540:L,600:L,660:L,720:L,780:L,840:L',
    # Obsolete after Round 27's merge: upstream dropped PR #196's skip-largest-level switches,
    # so these are still accepted (old command lines keep working) but do nothing.
    [string]$SkipLevels = '',
    [string]$SkipMin = '',
    # Round 22 arms: -Plain takes the harness back to the base's own Round 21
    # texture settings (catch-up off, 16 ms passes, no level left out).
    [switch]$Plain,
    # Round 23 arms (each one change over the pinned profile).
    [switch]$NoPoolGate,
    [switch]$NoMemStack,
    [switch]$NoSchedule,
    [switch]$NoCatchUp,
    # PR #1497's due-frame texture-queue index, on by default in this harness; off for an A/B.
    [switch]$NoDueIndex,
    [switch]$Thin,
    [switch]$WaterLightOn,
    # Round 35: `VICTORY_TEXTURE_POOL=1` back for an A/B (the profile has it off on 8 GB, HANDOFF 61.18).
    [switch]$PoolOn,
    # VICTORY_BAKE_TEXTURES_MS: 1500 restores the old synchronous full-heap pass
    # before decoration bakes (PR #423 is on by default in the code: 0 when
    # VICTORY_BAKE_SOURCES is on, which it is).
    [string]$BakeTexturesMs = '',
    # Extra switches (VICTORY_X='1'), e.g. an 8 GB budget experiment.
    [hashtable]$More = @{},
    # Round 35: extra switches as a string, 'VICTORY_X=Y;VICTORY_Z=W' (the -More hashtable
    # cannot be passed through `powershell -File` from a parent shell: it arrives as a string).
    [string]$Set = '',
    # The budget arms of an A/B: '' keeps the base's own policy (resource.rs
    # line_for = budget - max(768 MiB, 5 %), a flat 3,072 MB kept for render
    # targets, room_percent 90). '92' with -TargetsRoomMb 0 is PR #168's arm
    # (their 16 GB/RTX 5080 measurement; HANDOFF 45 has what it does here).
    [string]$TextureRoomPercent = '',
    [string]$TargetsRoomMb = '',
    [string]$Tag = '',
    [int]$ClientW = 1280,
    [int]$ClientH = 720,
    # Seconds into the run at which the gameplay window starts (for the log and
    # the analysis; Round 23: 750 s run, window 570-750 s).
    [int]$WindowFrom = 570,
    # Same-scene A/B (HANDOFF 45.5): the saves snapshot put in place before the
    # start, and the player's own saves kept in $Logs\saves-before and put back
    # after the run. '' (with -SaveSnapshot '') turns it off.
    [string]$SaveSnapshot = '',
    [string]$SavesDir = '',
    [switch]$NoSaveSync,
    # Round 25 (the bisect of HANDOFF 47.4): run ANOTHER build, from another source tree
    # (a detached worktree at an upstream commit). Defaults: this branch's own release.
    [string]$Exe = '',
    [string]$RepoDir = ''
)
$ErrorActionPreference = 'Continue'
if ($Logs -eq '') { $Logs = Join-Path $env:LOCALAPPDATA 'victory\logs-measure' }
Add-Type -AssemblyName System.Drawing

$repo = if ($RepoDir -ne '') { $RepoDir } else { (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path }
$exe = if ($Exe -ne '') { $Exe } else { Join-Path $repo 'target\release\victory.exe' }
if (-not (Test-Path $exe)) { Write-Host "No $exe"; exit 2 }
$running = Get-Process -Name victory -ErrorAction SilentlyContinue
if ($running) { Write-Host "victory.exe is already running (pid $($running.Id -join ', '))"; exit 5 }
# Round 35 (02.12): a run whose start took the system's commit charge to its limit froze the whole
# PC (services stopped answering, forced power-off; see HANDOFF 68). The title's process commits some
# 22-25 GB during a start. Refuse to start when the system has not room for that and a few GB more.
$os = Get-CimInstance Win32_OperatingSystem
$freeCommitGb = [math]::Round($os.FreeVirtualMemory / 1MB, 1)
$freePhysGb = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
$commitLimitGb = [math]::Round($os.TotalVirtualMemorySize / 1MB, 1)
if ($freeCommitGb -lt 18 -or $freePhysGb -lt 4) {
    Write-Host ("not starting: the system has too little room for the title (free commit {0} of {1} GB, free physical {2} GB; wanted 18 and 4). Close the browsers and other big programs and try again." -f $freeCommitGb, $commitLimitGb, $freePhysGb)
    exit 6
}
New-Item -ItemType Directory -Force $Logs | Out-Null

function Log([string]$m) { "$((Get-Date).ToString('HH:mm:ss'))`t$m" | Out-File "$Logs\watch.log" -Append -Encoding utf8 }
Log ("system room: free commit {0} of {1} GB, free physical {2} GB" -f $freeCommitGb, $commitLimitGb, $freePhysGb)

# ---- same-scene saves: the snapshot in place before the start, the player's saves put back after ----
function Robo-Mirror([string]$src, [string]$dst) {
    if (-not (Test-Path $src)) { return 1 }
    New-Item -ItemType Directory -Force $dst | Out-Null
    & robocopy $src $dst /MIR /NFL /NDL /NJH /NJS /NP /R:1 /W:1 | Out-Null
    return $LASTEXITCODE
}
$saves = if ($SavesDir -ne '') { $SavesDir } else { Join-Path $env:LOCALAPPDATA 'victory\data\7952987A\saves' }
$savesBackup = Join-Path $Logs 'saves-before'
$snapshotInPlace = $false
try {
    if (-not $NoSaveSync -and $SaveSnapshot -ne '') {
        $snapFiles = @(Get-ChildItem $SaveSnapshot -Recurse -File -ErrorAction SilentlyContinue)
        if ($snapFiles.Count -eq 0) { Write-Host "No saves in the snapshot $SaveSnapshot"; exit 3 }
        if (Test-Path $saves) {
            $code = Robo-Mirror $saves $savesBackup
            if ($code -ge 8) { Write-Host "Backing the current saves up failed (robocopy $code)"; exit 4 }
        }
        $code = Robo-Mirror $SaveSnapshot $saves
        if ($code -ge 8) { Write-Host "Restoring the snapshot failed (robocopy $code)"; exit 4 }
        $snapshotInPlace = $true
        Log "saves snapshot in place: $SaveSnapshot -> $saves ($($snapFiles.Count) files); the player's saves kept in $savesBackup"
    }

    # ---- environment: the base's profile (play.rs SETTINGS), no frame generation ----
    $keep = 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR'
    Get-ChildItem Env:VICTORY_* -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notin $keep } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
    $env:VICTORY_GAME_DIR = $GameDir
    $env:VICTORY_CACHE_DIR = "$env:LOCALAPPDATA\victory\cache"
    $env:VICTORY_DATA_DIR = "$env:LOCALAPPDATA\victory\data"

    # The base's play.rs SETTINGS of v2026.11.29.01 (829188e), verbatim: `victory run` does not
    # apply play.rs's own profile, so the measuring harness names every pair itself; our
    # Round 22-23 profile is applied over them below (catch-up 64/32 ms, DUE_INDEX, water off...).
    $settings = [ordered]@{
        VICTORY_THIN = '1'; VICTORY_JOIN_PARTS = '8'; VICTORY_RELAY = '2'
        VICTORY_RELAY_COPY = '1'; VICTORY_WIDE_BACK = '1'; VICTORY_CARD_REHASH_RUNS = '1'
        VICTORY_JOIN_COPIES = '1'; VICTORY_CARD_STEPS = '2'; VICTORY_CARD_BUFFERS_MIN_KB = '64'
        VICTORY_INDIRECT_WINDOW = '1'; VICTORY_INDIRECT_BATCH = '2'; VICTORY_UPLOAD_AHEAD = '1'
        VICTORY_SHOW_AFTER = '1'; VICTORY_MAP_THREADS = '1'; VICTORY_TEXSPK_PASS_MS = '8'
        VICTORY_PASSES_HOT = '1'; VICTORY_HELPER_PRIORITY = 'on'; VICTORY_WC_NO_BACK = '1'
        VICTORY_WC_NO_BACK_MIN_KB = '1024'; VICTORY_SOFT_VIEWS = 'copies'; VICTORY_TEXTURE_POOL = '1'
        VICTORY_RIPE_BLOCKS = '0'; VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_TEXTURE_CATCHUP = '1'
        VICTORY_TEXTURE_STAGE_MS = '24'; VICTORY_LEVELS_ON_DEMAND = '0'; VICTORY_PRELUDE_UPLOADS = '1'
        VICTORY_SHOW_NEW_LATER = '1'; VICTORY_POOL_SMALL = '0'; VICTORY_POOL_FULLEST = '0'
        VICTORY_TABLED_REREAD = '1'; VICTORY_QUEUE_HOST_TEXTURES = '0'; VICTORY_HEAP_SYNC_FIRST = '1'
        VICTORY_SYNC_IN_PLACE = '1'; VICTORY_SPANS_QUICK = '1'; VICTORY_SYNC_FINE = '1'
        VICTORY_HEAP_SYNC_AT_SUBMIT = '1'; VICTORY_AMBIENT = '0.8'; VICTORY_AMBIENT_AIR = '1'
        VICTORY_BVH_MISS = '1'; VICTORY_NAN_SCRUB = '1'; VICTORY_EARLY_DEPTH = '1'
        VICTORY_LEAVE_OUT = '02384a60fda6f2d0,731a39171b568298'; VICTORY_PIPELINE_BOOK = '1'; VICTORY_SLOT_EVICT = '1'
        VICTORY_SAMPLED_MARKS = '1'; VICTORY_SAMPLED_EVICT = '0'; VICTORY_ALLOCATOR_TRIM = '1'
        VICTORY_BUDGET_PACK = '1'
    }
    # Round 22-23 profile over the base: the catch-up passes 64/32 ms, the texture queue indexed by
    # due frame, THIN=0 for the 6-core CPU, the 64-lane tiled water light out. -Plain/-NoCatchUp/
    # -NoDueIndex/-Thin/-WaterLightOn undo them. Round 31: VICTORY_TITLE_AFFINITY=spread6 is the
    # layer's default on 6C/12T hosts now (the console masks 0x1f00/0x3fff/0x2000 no longer fail
    # with Err(87)); it is named here too so the run log records the mode.
    $settings.VICTORY_THIN = '0'; $settings.VICTORY_TEXTURE_STAGE_MS = '64'
    $settings.VICTORY_EARLY_TEXTURES_MS = '32'; $settings.VICTORY_DUE_INDEX = '1'
    $settings.VICTORY_WATER_LIGHT = '0'
    # Round 30, from #2783/#2334 ([Nvidia] corpus of 29.11): the pipeline workers stay off a
    # 6C/12T title's processors, the pools a frame shares are sized to the physical cores, and
    # the write-watch faults spin 40 us on the guards' lock instead of sleeping (RTX 3070 8 GB:
    # +0.6 fps, frames over 100 ms 15/12 -> 6/2). The release build no longer walks the address
    # space every 5 s (procmem diagnostics-only, #2783); the harness names it off for clarity.
    $settings.VICTORY_PIPELINE_WORKERS = '4'
    $settings.VICTORY_THIN_THREADS = '4'; $settings.VICTORY_UNDER_THREADS = '3'; $settings.VICTORY_LAND_THREADS = '2'
    $settings.VICTORY_FAULT_SPIN = '40'; $settings.VICTORY_PROCESS_MEMORY = '0'
    $settings.VICTORY_TITLE_AFFINITY = 'spread6'
    # Round 35 measured VICTORY_SEND_BAR=1 on the merged base: 143-189 ms a frame against 105-138
    # ms with it off, the card's memory pinned at 7 730-7 750 of 8 192 MB (HANDOFF 61.6). The base's
    # opt-in default (off) stays; -Set 'VICTORY_SEND_BAR=1' brings the old arm back for an A/B.
    # Round 35 (AGENTS 13, and play.rs's POOL_MEMORY on 8 GB cards): the texture pool off. A/B in
    # HANDOFF 61.18: p50 84,2 (pool on) against 84,7 ms (off) - the same within the noise - but the
    # peak on the card falls from 7 747-7 829 to 7 073 of 8 192 MiB, which is the headroom this
    # profile wants. -PoolOn brings 1 back for an A/B.
    $settings.VICTORY_TEXTURE_POOL = '0'
    if ($Res -eq '1080to1440') { $settings.VICTORY_RENDER_1080P = '1' } else { $settings.VICTORY_NATIVE_1440P = '1' }
    if ($Dlss -ne 'off') {
        $settings.VICTORY_DLSS = '1'
        $settings.VICTORY_DLSS_MODE = $Dlss

        if ($StreamlineDir -ne '') { $settings.VICTORY_STREAMLINE_DIR = $StreamlineDir }
    }
    foreach ($k in $More.Keys) { $settings[$k] = $More[$k] }
    if ($Set -ne '') {
        foreach ($kv in ($Set -split '[; ]+' | Where-Object { $_ -ne '' })) {
            $k, $v = $kv.Split('=', 2)
            $settings[$k.Trim()] = $v.Trim()
        }
    }
    if ($TextureRoomPercent -ne '') { $settings.VICTORY_TEXTURE_ROOM_PERCENT = $TextureRoomPercent }
    if ($TargetsRoomMb -ne '') { $settings.VICTORY_CARD_ROOM_FOR_TARGETS_MB = $TargetsRoomMb }
    if ($Plain) {
        # The base's own Round 21 texture set: no catch-up, 16 ms passes, 12 ms early.
        $settings.VICTORY_TEXTURE_CATCHUP = '0'; $settings.VICTORY_TEXTURE_STAGE_MS = '16'
        $settings.VICTORY_EARLY_TEXTURES_MS = '12'
    }
    if ($NoCatchUp) { $settings.VICTORY_TEXTURE_CATCHUP = '0' }
    if ($NoDueIndex) { $settings.VICTORY_DUE_INDEX = '0' }
    # Obsolete: the merged base has no VICTORY_POOL_GATE; the switch stays so old lines parse.
    if ($NoPoolGate) { $settings.VICTORY_POOL_GATE = '0' }
    if ($NoMemStack) {
        $settings.VICTORY_SLOT_EVICT = '0'; $settings.VICTORY_ALLOCATOR_TRIM = '0'; $settings.VICTORY_BUDGET_PACK = '0'
    }
    if ($NoSchedule) {
        $settings.VICTORY_TEXSPK_PASS_MS = '0'; $settings.VICTORY_PASSES_HOT = '0'; $settings.VICTORY_HELPER_PRIORITY = '0'
    }
    if ($Thin) { $settings.VICTORY_THIN = '1' }
    if ($WaterLightOn) { $settings.VICTORY_WATER_LIGHT = '1' }
    if ($PoolOn) { $settings.VICTORY_TEXTURE_POOL = '1' }
    if ($BakeTexturesMs -ne '') { $settings.VICTORY_BAKE_TEXTURES_MS = $BakeTexturesMs }
    if ($Keys -ne '') { $settings.VICTORY_KEYS = $Keys }
    foreach ($k in $settings.Keys) { Set-Item "Env:$k" $settings[$k] }

    # ---- win32 (quiet: no activation, no topmost) ----
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class WinR21 {
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECTR r);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECTR r);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct RECTR { public int Left, Top, Right, Bottom; }
}
'@
    $NOTOPMOST = [IntPtr](-2)
    $SWP_SHOWWINDOW = 0x0040
    $SWP_NOACTIVATE = 0x0010

    function Client-Size([IntPtr]$h) {
        $cr = New-Object WinR21+RECTR
        if ([WinR21]::GetClientRect($h, [ref]$cr)) { return "$($cr.Right - $cr.Left)x$($cr.Bottom - $cr.Top)" }
        return '?'
    }
    function Compact-Window([IntPtr]$h) {
        $wr = New-Object WinR21+RECTR
        $cr = New-Object WinR21+RECTR
        if (-not ([WinR21]::GetWindowRect($h, [ref]$wr) -and [WinR21]::GetClientRect($h, [ref]$cr))) { return }
        $cw = $cr.Right - $cr.Left; $ch = $cr.Bottom - $cr.Top
        if ($cw -eq $ClientW -and $ch -eq $ClientH) { return }
        $bw = ($wr.Right - $wr.Left) - $cw; $bh = ($wr.Bottom - $wr.Top) - $ch
        [void][WinR21]::SetWindowPos($h, $NOTOPMOST, 60, 60, $ClientW + $bw, $ClientH + $bh, [uint32]($SWP_SHOWWINDOW -bor $SWP_NOACTIVATE))
    }

    # ---- run ----
    $driver = (nvidia-smi --query-gpu=driver_version,name --format=csv,noheader 2>$null) -join '; '
    $envLines = Get-ChildItem Env: | Where-Object { $_.Name -like 'VICTORY_*' } | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }
    $envLines | Set-Content "$Logs\env.txt"
    # ROUND 26: the user's F1 settings file belongs to the user. `victory run` (this harness)
    # never reads it - every switch is passed as a VICTORY_* environment variable - and nothing
    # here writes it. Only a copy is kept in the run's log for the record.
    $userF1 = Join-Path $env:LOCALAPPDATA 'victory\victory-settings.txt'
    if (Test-Path $userF1) {
        Copy-Item $userF1 "$Logs\f1-settings-used.txt" -Force
        Log "user's F1 file copied to f1-settings-used.txt (read-only for this harness; victory run ignores it)"
    } else {
        Log "user's F1 file absent; victory run ignores it anyway (environment switches only)"
    }
    (& git -C $repo rev-parse HEAD) + " " + (& git -C $repo rev-parse --abbrev-ref HEAD) | Set-Content "$Logs\version.txt"
    (& $exe --version 2>&1 | Select-Object -First 1) | Add-Content "$Logs\version.txt"
    "driver: $driver" | Add-Content "$Logs\version.txt"
    if ($Tag -eq '') { $Tag = "r23 dlss=$Dlss res=$Res seconds=$Seconds window=$WindowFrom-$Seconds driver=$driver" }
    $Tag | Set-Content "$Logs\tag.txt"
    Log "driver: $driver"
    Log "profile: thin=$($settings.VICTORY_THIN) pool=$($settings.VICTORY_TEXTURE_POOL) water=$($settings.VICTORY_WATER_LIGHT) catchup=$($settings.VICTORY_TEXTURE_CATCHUP) stage_ms=$($settings.VICTORY_TEXTURE_STAGE_MS) due_index=$($settings.VICTORY_DUE_INDEX) memstack=$($settings.VICTORY_SLOT_EVICT)/$($settings.VICTORY_ALLOCATOR_TRIM)/$($settings.VICTORY_BUDGET_PACK) schedule=$($settings.VICTORY_TEXSPK_PASS_MS)/$($settings.VICTORY_PASSES_HOT)/$($settings.VICTORY_HELPER_PRIORITY)"

    $start = Get-Date
    $start.ToString('HH:mm:ss') | Set-Content "$Logs\started.txt"
    $gameExe = Join-Path $GameDir 'game_scarlett_master.exe'
$runArgs = @('run', $gameExe, '--console', 'series-x', '--execute')
    $p = Start-Process -FilePath $exe -ArgumentList $runArgs -WorkingDirectory (Split-Path $exe) `
        -RedirectStandardOutput "$Logs\out.log" -RedirectStandardError "$Logs\err.log" -PassThru
    $p.Id | Set-Content "$Logs\pid.txt"
    Log "victory pid=$($p.Id) launched dlss=$Dlss res=$Res seconds=$Seconds tag='$Tag'"
    Log "keys='$Keys' more=$(($More.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ') set='$Set'"

    for ($i = 0; $i -lt 300; $i++) {
        Start-Sleep -Milliseconds 400
        if ($p.HasExited) { Log 'process exited before window'; break }
        if ($p.MainWindowHandle -ne [IntPtr]::Zero) { break }
    }
    Log "window after $([int]((Get-Date) - $start).TotalSeconds) s handle=$($p.MainWindowHandle)"
    if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
        Compact-Window $p.MainWindowHandle
        Log "client size after compacting: $(Client-Size $p.MainWindowHandle) (wanted $($ClientW)x$($ClientH))"
    }

    $nextShot = 15; $nextVram = 0; $lastTop = -99; $rect = ''
    $draws = 0; $worldAt = -1; $shotOk = 0; $windowLogged = $false
    while ($true) {
        $elapsed = [int]((Get-Date) - $start).TotalSeconds
        if ($elapsed -ge $Seconds) { break }
        if ($p.HasExited) { Log "process gone at $elapsed"; break }
        if (-not $windowLogged -and $elapsed -ge $WindowFrom) {
            Log "gameplay window starts at $elapsed (measured to $Seconds)"
            $windowLogged = $true
        }
        $h = $p.MainWindowHandle
        $cap = ''
        if ($h -ne [IntPtr]::Zero) {
            if ($elapsed -ge $lastTop + 2) { Compact-Window $h; $lastTop = $elapsed }
            $sb = New-Object System.Text.StringBuilder 512
            [void][WinR21]::GetWindowTextW($h, $sb, 512)
            $cap = $sb.ToString()
        }
        "$elapsed`t$cap" | Out-File "$Logs\captions.log" -Append -Encoding utf8
        if ($cap -match '(\d+) draws/frame') { $draws = [int]$Matches[1] }
        if ($worldAt -lt 0 -and $draws -ge 500) { $worldAt = $elapsed; Log "world (500+ draws) at $elapsed" }

        if ($elapsed -ge $nextShot -and $h -ne [IntPtr]::Zero) {
            $r = New-Object WinR21+RECTR
            if ([WinR21]::GetWindowRect($h, [ref]$r)) {
                $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
                $rect = "left=$($r.Left) top=$($r.Top) w=$w h=$hh"
                if ($w -gt 0 -and $hh -gt 0) {
                    $bmp = New-Object System.Drawing.Bitmap $w, $hh
                    $g = [System.Drawing.Graphics]::FromImage($bmp)
                    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size $w, $hh))
                    $bmp.Save("$Logs\shot-$elapsed.png", [System.Drawing.Imaging.ImageFormat]::Png)
                    $g.Dispose(); $bmp.Dispose()
                    $shotOk++
                }
            }
            Log "shot at $elapsed client=$(Client-Size $h) $rect caption='$cap'"
            $nextShot = $elapsed + 15
        }
        if ($elapsed -ge $nextVram) {
            $smi = (nvidia-smi --query-gpu=memory.used,memory.total,utilization.gpu,utilization.memory,temperature.gpu,clocks.sm,power.draw --format=csv,noheader,nounits 2>$null) -join ';'
            "$elapsed`t$smi" | Out-File "$Logs\vram.log" -Append -Encoding utf8
            $nextVram = $elapsed + 2
        }
        Start-Sleep -Milliseconds 900
    }

    if (-not $p.HasExited) {
        $ok = $p.CloseMainWindow(); Log "CloseMainWindow -> $ok"
        # Round 35: a run whose pipeline book was rebuilt takes a while to write it out (the
        # first run after a translator change compiles over a thousand pipelines); 15 s was
        # not enough and the kill lost the book, so every run after a cold one paid the
        # compile storm again. Wait up to two minutes for the clean exit that saves it.
        for ($i = 0; $i -lt 120; $i++) { Start-Sleep -Seconds 1; if ($p.HasExited) { break } }
        if (-not $p.HasExited) { Log 'still alive after CloseMainWindow; killing'; $p.Kill(); Start-Sleep -Seconds 3 }
        else { Log 'exited cleanly' }
    }
    Log "run done, elapsed=$([int]((Get-Date) - $start).TotalSeconds) s, worldAt=$worldAt, shots=$shotOk"
}
finally {
    if ($snapshotInPlace -and (Test-Path $savesBackup)) {
        $code = Robo-Mirror $savesBackup $saves
        Log "player's saves put back from $savesBackup (robocopy $code)"
        Write-Host "player's saves put back (robocopy $code)"
    }
}
