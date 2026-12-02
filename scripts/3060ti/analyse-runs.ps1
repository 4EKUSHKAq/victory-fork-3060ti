# analyse-runs.ps1 - frame windows of the measurement runs (Round 35 and later).
#
# Reads a run's err.log and watch.log and prints, for a window of the run:
#   p50 / p90 / p99 / mean / worst frame time, the frames over 100 and over 150 ms, the average
#   draws, and the preparing stages (preparing, copies, copy-back), plus a paired delta against the
#   first arm. Frames are lines of the engine's own frame line; the window is chosen by the LOG
#   TIMESTAMP (one line a second while frames are fast, less often while a compile storm makes them
#   seconds long), not by line count.
#
# Default window: world+90 .. world+205 s of the run, where "world" is the first "world (500+
# draws) at N" line of watch.log, as AGENTS.md section 18 describes for the fast fixed-scene pairs.
#
# Usage:
#   powershell -NoProfile -File analyse-runs.ps1 -List arms.txt
#   powershell -NoProfile -File analyse-runs.ps1 -List arms.txt -From 150 -To 280
#
# arms.txt holds one NAME=PATH line per arm, where PATH is the run's log directory (the one given
# to run-road.ps1 -Logs); blank lines and # lines are skipped.
param(
    [string[]]$Dirs = @(),
    [int[]]$Window = @(90, 205),
    [int]$From = -1,
    [int]$To = -1,
    # `powershell -File` from a parent shell mangles a string array: give NAME=PATH lines here.
    [string]$List = ''
)
if ($List -ne '' -and (Test-Path $List)) {
    $Dirs = @(Get-Content $List | Where-Object { $_ -match '=' -and $_ -notmatch '^\s*#' } | ForEach-Object { $_.Trim() })
}

function Read-Arm([string]$path) {
    $w = New-Object System.Collections.ArrayList
    $p = New-Object System.Collections.ArrayList
    $log = Join-Path $path 'err.log'
    if (-not (Test-Path $log)) { return $null }
    $t0 = $null
    foreach ($ln in Get-Content $log) {
        if ($ln -match '^(?<ts>\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})') {
            $ts = [datetime]::ParseExact($matches['ts'], 'yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
            if ($null -eq $t0) { $t0 = $ts }
            $sec = ($ts - $t0).TotalSeconds
        } else { continue }
        if ($ln -match '([\d.]+) fps, ([\d.]+) ms/frame \(([\d.]+) preparing: copies ([\d.]+) ms .*?textures ([\d.]+) ms .*?; ([\d.]+) on the GPU; ([\d.]+) copying back.*?, (\d+) draws/frame') {
            [void]$w.Add([pscustomobject]@{ t = $sec; ms = [double]$matches[2]; prep = [double]$matches[3]; copies = [double]$matches[4]; tex = [double]$matches[5]; gpu = [double]$matches[6]; back = [double]$matches[7]; draws = [int]$matches[8] })
        }
        elseif ($ln -match 'preparing per frame, the submitting thread: ([\d.]+) ms in its submissions: ([\d.]+) asking the write watch.*?([\d.]+) in the lists'' steps \(refreshes ([\d.]+) in') {
            [void]$p.Add([pscustomobject]@{ total = [double]$matches[1]; watch = [double]$matches[2]; steps = [double]$matches[3]; refresh = [double]$matches[4] })
        }
    }
    $world = -1
    $watchLog = Join-Path $path 'watch.log'
    if (Test-Path $watchLog) {
        foreach ($ln in Get-Content $watchLog) {
            if ($ln -match 'world \(500\+ draws\) at (\d+)') { $world = [int]$matches[1] }
        }
    }
    [pscustomobject]@{ windows = $w; prep = $p; world = $world }
}

function Pct([double[]]$sorted, [double]$q) {
    if ($sorted.Count -eq 0) { return $null }
    return $sorted[[int][math]::Floor(($sorted.Count - 1) * $q)]
}

$rows = @()
foreach ($spec in $Dirs) {
    $name, $path = $spec -split '=', 2
    $d = Read-Arm $path
    if (-not $d -or $d.windows.Count -eq 0) { "SKIP $name (no err.log frames)"; continue }
    $w = $d.windows
    $lo, $hi = $From, $To
    if ($lo -lt 0 -or $hi -lt 0) {
        if ($d.world -ge 0) { $lo = $d.world + $Window[0]; $hi = $d.world + $Window[1] }
        else { $lo = $Window[0]; $hi = $Window[1] }
    }
    $sel = @($w | Where-Object { $_.t -ge $lo -and $_.t -le $hi })
    if ($sel.Count -eq 0) { "SKIP $name (window $lo..$hi s empty; the run has $([int]$w[-1].t) s of frames)"; continue }
    $msSorted = [double[]]($sel.ms | Sort-Object)
    $rows += [pscustomobject]@{
        arm    = $name
        window = "$([int]$lo)-$([int]$hi)"
        n      = $sel.Count
        p50    = [math]::Round((Pct $msSorted 0.50), 1)
        p90    = [math]::Round((Pct $msSorted 0.90), 1)
        p99    = [math]::Round((Pct $msSorted 0.99), 1)
        mean   = [math]::Round((($sel.ms | Measure-Object -Average).Average), 1)
        worst  = [math]::Round((($sel.ms | Measure-Object -Maximum).Maximum), 1)
        gt100  = ($sel | Where-Object ms -gt 100).Count
        gt150  = ($sel | Where-Object ms -gt 150).Count
        draws  = [math]::Round((($sel.draws | Measure-Object -Average).Average), 0)
        prep   = [math]::Round((($sel.prep | Measure-Object -Average).Average), 1)
        copies = [math]::Round((($sel.copies | Measure-Object -Average).Average), 1)
        back   = [math]::Round((($sel.back | Measure-Object -Average).Average), 1)
    }
}
$rows | Format-Table -AutoSize | Out-String

if ($rows.Count -ge 2) {
    $a = $rows[0]
    foreach ($r in $rows[1..($rows.Count - 1)]) {
        "pair {0} vs {1}: p50 {2} -> {3} ms ({4:+0.0;-0.0} %), p99 {5} -> {6}, frames >150 ms {7} -> {8}, draws {9} -> {10}" -f `
            $a.arm, $r.arm, $a.p50, $r.p50, ((($r.p50 - $a.p50) / $a.p50) * 100), $a.p99, $r.p99, $a.gt150, $r.gt150, $a.draws, $r.draws
    }
}
