# VIctory on NVIDIA

## This fork: RTX 3060 Ti 8 GB, branch `nvidia-3060ti`

This repository is a personal fork of
[`trustno1-coder/VIctory-NVIDIA`](https://github.com/trustno1-coder/VIctory-NVIDIA) (the NVIDIA build
line of the open-source VIctory compatibility layer), tuned for one machine and published as a
record of what was measured there:

| | |
|---|---|
| CPU | Intel Core i5-10600 (6 cores / 12 threads) |
| RAM | 32 GB |
| GPU | NVIDIA GeForce RTX 3060 Ti, **8 GB VRAM** |
| Driver | 621.40 |
| OS | Windows 11 |
| Profile | Xbox Series X, output 2560×1440; the 3D scene runs **1706×960** through the title's FidelityFX path at the **DLSS quality** scale (the `VICTORY_RENDER_1080P` row is left out: `VICTORY_DLSS_MODE` sets the scene's size), frame generation **off** |

Everything below is about that rig only: an 8 GB card and a 6-core CPU behave differently from the
16–24 GB cards most reports in the upstream channels use.

The base is upstream's release **`v2026.11.29.01` (`829188e`)**, merged in Round 29: 1420 commits over
`d4b5d51`, including the 8 GiB texture-memory work (`739f8339`, `3666c16c`), the texture-pool block gate,
#1624/#1625/#1626/#1627, the #1609 log thread and `Blocks::all` guard fast path, `VICTORY_HOT_AB`, the
title watchdog, and the new F1 menu. Round 30 keeps that base and ports the first useful half of the
29.11 corpus over it (see the Round 30 rows below): the submission hot path (#2647/#2587/#2504), the
write-watch fault spin, the 6-core thread sizing (#2783/#2334), dead render-target reclaim and the
bounded idle sweep (#2361/#2549), and the pipeline retry on `E_OUTOFMEMORY` (#2616) that keeps a 32-GB
host from losing 1 462 pipelines on a cold warm. Round 31 then moves the base itself to upstream's
hotfix line **`v2026.11.29.04` (`f72cec77`)**: the 8 GiB XMem spare window and the 6.5 GB heap
give-back (the `0x80000003` start crash, `.04`), the 393 216 dynamic descriptor slots and next-fit
default, render-target aliasing off with depth twins made at once, the restored GPU-memory handling
(idle list trimming, scratch release at landing, fetch shrinking), wave64 folding off by default
(`VICTORY_WAVE_FOLDED=1` brings it back), the F1 "SAVE AND CLOSE GAME" rows, `host/membench.rs`, and
NVIDIA PR #2811 (AVX2 non-temporal upload stores). The translator changed, so the shader cache is
translated once with `victory shaders` after this update. Round 32 moves the base to upstream's
release **`v2026.11.29.05` (`41adb551`)**: the preload fix (#3156/#3217), the odd-monitor-shape start
crash fix (`0x80000003 +0x247af2d`), and ten community write-watch/preparing PRs — #2834 (a refused
range is not asked again for 64 frames), #2854, #2814 (bounded fast spin instead of a QPC loop in the
opening fault wait), #2604/#2530 (fewer locks per page), #2971 (neighbouring page parts in one run),
#2795, #2509 (small copies on threads), #2116 (SSE2 for copies under 1 KiB) and #2607 (descriptor
batches). The translator did **not** change in `.05`, so the shader cache survives this update
unchanged — no `victory shaders` re-run is needed.

### What is tuned for an 8 GB card

- **Texture bundle** (environment only, no F1 row): `VICTORY_TEXTURE_CATCHUP=1`,
  `VICTORY_TEXTURE_STAGE_MS=64`, `VICTORY_EARLY_TEXTURES_MS=32`, plus PR #1497's
  `VICTORY_DUE_INDEX=1` (the texture queue is indexed by the frame the data is due, not by arrival).
- **The base's own VRAM budget is left alone**: `line_for = budget − max(768 MiB, 5 %)`,
  render-target reserve 3 072 MiB, `room_percent` 90 %. The older "8 GB tuning" of the previous port
  (room 94 %, reserve `budget/4`) was measured at **2.2–2.5× worse frame time** on this base
  (HANDOFF §44.2) and was reverted; do not raise the room line.
- **6-core CPU title affinity (Round 31: on by default on this host)**: upstream's hook maps the
  title's console processor numbers onto the host's fastest cores, which is a no-op on an all-alike
  6-core CPU: its masks `0x00ff`/`0x1f00`/`0x3fff`/`0x2000` then put 8 workers on 4 physical cores and
  are refused with `Err(87)` for bits 8–13. `spread6` (this fork, `c044bf05`) spreads the console's
  14 processors over the 6 cores: `0x00ff→0x055f`, `0x1f00→0x0aa2`, `0x2000→0x0008`,
  `0x3fff→0x0fff`; a run logs `affinity: the title's thread mask, in mode Spread`. Since Round 31 it
  is the **default exactly where it fits** (one efficiency class, at most 12 logical processors —
  the i5-10600's 6C/12T), so the live session no longer shows the `Err(87)` masks;
  `VICTORY_TITLE_AFFINITY=fast` opts back into the old order. The three launchers name the switch so
  a run log records the mode.
- **Ports kept in this fork** on top of upstream: #1014 (GPU-read-only UAV sub-ranges are subtracted
  from the write tracking), #1038 (write-watch of large `XMem` blocks), #1118 (`XMem` commit retried
  after spare buffers are trimmed), the host-barrier flag mask (M12), and #1497.
- **Switches for a 6-core / 32-lane host** (F1 menu, see below): water light **off**
  (the 64-lane tiled water light costs ≈15 ms a frame on a 32-lane host), thin command lists **off**
  (the recording threads lose frames on 6 cores), early depth **on**, the decal/heat-haze leave-out
  list, the light FPS line **on**; `--no-framegen-ready` always (an RTX 30 cannot do DLSS frame
  generation, and keeping 1.5–2 GB ready for it only hurts the 8 GB budget).
- **Round 30 defaults for this rig** (all environment/launcher, no F1 row):
  `VICTORY_HELPER_PRIORITY=on` (the helpers a frame waits for are raised; the list translators stay at
  normal, #2334), `VICTORY_PIPELINE_WORKERS=4` on a 6C/12T host (#2783: `min(8, max(4, lp − 8))`),
  `VICTORY_THIN_THREADS=4`, `VICTORY_UNDER_THREADS=3`, `VICTORY_LAND_THREADS=2`, the texture pool
  **off** on 8 GB cards (its holes ran the card out of memory, #2334/#597/#196),
  `VICTORY_FAULT_SPIN=40` (a 40 µs spin on the write-watch lock before sleeping; on an RTX 3070 8 GB:
  +0.6 fps and three times fewer frames over 100 ms, 13hourstilliland in the 29.11 corpus), and
  `VICTORY_PROCESS_MEMORY=0` (the every-5-s address-space walk is diagnostics-only now: it was
  1 514–1 607 ms a sweep and drove 222–272 ms p99 spikes, #2783), and, since Round 31, the title
  affinity `spread6` on this 6C/12T host (see above). `VICTORY_SEND_WB` stays **off**: with the
  ported AVX2 non-temporal copies (#2811) the write-back submission path still measured ~9 %
  slower than the default write-combined one.
- **`cache\images` is keyed by the layer build** (`build-<hash of victory.exe>`): a prepared image from
  another build stopped the title at its own breakpoint (`0x80000003`) a few seconds after start
  (`25aeb781`); an update now never reads older images. This was also what killed the R29 cross-build
  smoke run from `audit\round29\exe`.
- **Never** build pipelines offline (`victory translate --pipelines`, `victory preload`): on driver
  621.40 prebuilt PSOs draw wrong lighting passes. The pipeline library is made by the runs themselves;
  only the *shader* cache is prepared offline (`victory shaders`).

### Measured on this rig (driver 621.40, same-scene A/B)

| What | Result |
|---|---|
| Paired same-session A/B, previous build vs the current one, equal `draws`, 480 s runs | **90.2 → 79.6 ms p50 (−11.1 %)**, 0 frames over 150 ms in both new runs |
| 750 s control run (gameplay window 570–750 s) | **80.1 ms p50, 12 fps p50**, 4 435 draws p50, **VRAM peak 7 626 MB**, 0 crashes |
| 466 s manual session in the city (heavy scene at the safehouse) | 7 fps p50 / 136.7 ms p50 at 9 943 draws p50, VRAM peak 7 620 MB, 0 crashes |
| `VICTORY_DUE_INDEX=1` (PR #1497) on an RTX 3060 | queue-lock waits −18 %, fps +5.4–7.4 %, hitching frames −41 % |
| `#1038` (write-watch of large `XMem` blocks) on this 8 GB profile | ≈6–10 % less frame time and no ≥150 ms stops |
| `#1014` (GPU-read-only UAV ranges) | planning `card_steps` 10.4 → 4.4 ms, fills/frame 3 906 → 2 586 |
| **Round 29**: upstream release `829188e` vs R26 `5F6BC108`, standing scene, same `v54` snapshot and keys, same hour | **18.09 vs 17.75 µs/draw p50** (2 %, inside the scene scatter) - the 2.4x per-draw regression of the first merge is gone; 0 crashes in 5 runs. Honest minuses: VRAM 7 914 vs 7 126 MB (at the 8 GB ceiling, "no room" in every line) and copy-back 25.1 vs 14.1 ms/frame |
| **Round 29**: 6-core title affinity `VICTORY_TITLE_AFFINITY=spread6` (opt-in) | the title's `Err(87)` masks become `0x1f00 - 0x0aa2`, `0x3fff - 0x0fff`, `0x2000 - 0x0008`, `0x00ff - 0x055f`; eight workers spread over all six physical cores (was four), the five recorders and the time-critical thread get their own processors |
| **Round 30**: this build (`C104F4E8`) vs the R29 build (`F411CB64`), **clean fixed-scene pair** (same `v54` snapshot, same keys, no input after world entry, window `world + 90…205 s`, one session) | **11.09 vs 14.45 µs/draw p50 (−23.2 %)**, **108.0 vs 129.7 ms/frame p50 (−16.8 %)** at 9 730 vs 8 978 draws — the new build is faster with about 8 % more draws; `preparing` 73.9 vs 78.9 ms, copies 34.9 vs 34.1 ms, **copy-back 24.7 vs 21.5 ms (+3.2, still the open item)**, VRAM **median 6 743 vs 7 743 MB (−1.0 GB)**, peak 7 325 vs 7 822 MB; 0 frames over 200 ms in both; 0 crashes in 4 new-build runs |
| **Round 30**: the first series with the old `…,150:Enter` key (that Enter lands at a different point of the opening in each arm, so the two arms diverge in `draws`) | not a like-for-like pair: `preparing` still fell 96–102 → 70–75 ms and VRAM 7 917 → 6 614–6 821 MB, but the wall-clock was parity/slightly worse; the key was dropped for the clean pair above, and the divergence is written down as an artifact of the harness, not of the build |
| **Round 31**: this build (`7B77D020`, upstream `v2026.11.29.04` + `spread6` default) vs the R30 build (`C104F4E8`), **warm clean fixed-scene pair** (same `v54` snapshot, same keys, both arms warmed, window `world + 90…205 s`, one session, 22:52–23:00 UTC) | **10.63 vs 12.71 µs/draw p50 (−16.4 %)**, **86.8 vs 101.7 ms/frame p50 (−14.7 %)**, 11.6 vs 9.9 fps p50 at 8 166 vs 8 000 draws; `preparing` 65.5 ms in both, copies 30.9 vs 29.8 ms (83.3 vs 77.1 MB), copy-back 21.2 vs 20.6 ms; **0 frames over 100 ms out of 22 vs 15 of 22**; VRAM median 6 725 vs 6 465 MB (+0.26 GB, peak 6 800 vs 6 706), 0 crashes in 8 runs. The earlier non-warm runs of the same series (cold PSO library after the `.02` library-format change, scene drifting) are recorded in HANDOFF §55.5 and are not used |
| **Round 31**: `VICTORY_SEND_WB=1` with the ported AVX2 non-temporal upload stores (#2811) vs the default write-combined path, same build and session | **still slower**: 17.21 vs 15.71 µs/draw (+9.5 %) at the 8 000-draws bucket, 18.23 vs 16.68 (+9.3 %) at 7 000 — write-back submission memory stays off; #2811 is compiled in and dormant (NVIDIA PR #2811 ← foxhound `6c67166d`, GPL-3.0-or-later) |
| **Round 31**: Series S control (`--series-s`, DLSS quality) on the same 8 GB card, 200-s window | 8.9 fps p50 / 111.8 ms p50 at 3 263 draws (34.26 µs/draw — per draw costlier at 3× fewer draws), preparing 60.6 ms, copy-back 13.0 ms, VRAM median 6 489 / peak 7 362 MB, 12/21 frames over 100 ms, 0 over 200 ms, 0 crashes |
| **Round 32**: this build (`2AA933BE`, upstream `v2026.11.29.05` merged, `#3602` reverted) vs the R31 build (`7B77D020`), **fixed-scene 200-s windows, one session, pooled by `draws` bucket** (the scene drifted this session: `draws` per window 1 860–11 102, so arms are compared only inside the same draw band) | **8 000-draws bucket: 12.03 vs 15.16 µs/draw p50 (−20.6 %)**, **7 000-draws bucket: 12.25 vs 15.48 (−20.9 %)** (per-run medians 11.90 / 12.61 / 12.10 for the new build against 13.84 / 15.34 / 15.89 / 15.92 for R31); frame 98.1 vs 120.9 ms p50 (−18.9 %), fps 10.2 vs 8.3, `preparing` 71.7 vs 72.1 ms, **copy-back 25.5 vs 21.3 ms (still the open item: +4.2)**, frames over 100 ms 24 of 65 vs 85 of 87, VRAM median 6 686 vs 6 560 MB (+0.13 GB), 0 crashes in the 3 clean new-build runs |
| **Round 32**: `#3602` (the render-target reserve is given back once the targets settle) on top of the `.05` merge, `VICTORY_CARD_ROOM_FOR_TARGETS_SETTLE_MS=0` as the old-reserve arm, same session | **reverted**: the reserve does go from 639–693 MB to 0 (measured in the room log lines), but the card's own use grows instead — VRAM median 7 133 vs 6 686 MB (**+0.45 GB**), peak 7 550 vs 6 723 MB — and the same draw band is slower (13.19 vs 12.41 µs/draw at 8 000 draws); on an 8 GB card the freed reserve is not free. The code and its test are in `f794d66e`, reverted by `d232275b`; re-open only with a fresh 8 GB pair |
| **Round 32**: `VICTORY_TEXTURE_POOL=1` on the 8 GB card (the pool is off by default there), same session | **the run died**: the title crashed 60 s in (`0xc000001d` in its own image, crash dump written) — another confirmation of the R29 finding, the pool's 64 MB blocks run the 8 GB card out. The pool stays off |
| **Round 32**: `VICTORY_FAULT_SPIN=40` vs `0` and `VICTORY_TITLE_AFFINITY=fast` vs `spread6` | **not proven this session**: the scene drift left one run of each arm in a different `draws` band (spin: 9 682 vs 7 462 draws; affinity: 5 941 draws in the `fast` run), so the pair is not like-for-like. Both keep the current defaults (`FAULT_SPIN=40` in the launchers, `spread6` as the build default); a clean pair is an R33 item |

The city at 10 000–13 000 `draws` is still the worst case: 7–13 fps, and this is the honest state of
the fork — the port is not at 30 fps on an 8 GB card.

### Build, warm the shader cache, run, measure

```powershell
# 1. build (from the repository root)
cargo build --release -p victory

# 2. once per change that affects shaders: translate every shader into the cache (minutes).
#    Pipelines are NOT built here; the runs build them (see above).
$env:VICTORY_HOST_WAVE = '32'
$env:VICTORY_VIEW_LIMIT = '999999'
.\target\release\victory.exe shaders 'C:\GTA6_Files\shaders.rpf' --jobs 12

# 3. play (interactive, F1 menu, no time limit, never overwrites your F1 settings file)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\3060ti\launch-game.ps1

# 4. measure quietly in the background (750 s, same-scene saves snapshot, no window tricks)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\3060ti\run-road.ps1 `
    -Logs D:\measure\r28-a -Seconds 750 -WindowFrom 570 -SaveSnapshot D:\saves\snapshot
```

The first run after a change that affects shaders is a **warm-up run**: pipelines are being built,
it stutters and can draw black; it is not a measurement run. The scripts above keep the title window
compact and in the normal z-order (no always-on-top, no injected physical input); `run-road.ps1`
drives the menus only through the layer's own `VICTORY_KEYS` injection.

### Recommended F1 menu settings (the file is the user's; the launcher never overwrites it)

`CONSOLE = SERIES X` · `PICTURE = 1920X1080 TO 2560X1440` · `DLSS = QUALITY` ·
`FRAME GENERATION = OFF` · `WATER LIGHT = OFF` · `THIN LISTS = OFF` · `EARLY DEPTH = ON` ·
`LEAVE OUT = default list` · `PORT CONSTANTS = OFF` · `BVH BUILDER = OFF` · `FPS LINE = ON`.

The settings file is `%LOCALAPPDATA%\victory\victory-settings.txt`; its `VICTORY_MENU_*` rows are
applied over `--dlss`/`--res` at every start, so a launcher must not `--set` those keys.

### Status of the upstream merge (honest)

The merge of `nvidia/main` **77df871** (265 commits; it already carries the neutral `0x80` texture
stand-in and the black-tile fixes of #1179/#1264/#05a269d) plus #1497 is in this branch, but **on this
rig that build ends in a title-side access violation in game** (a null write in the patched image,
reproduced 6/6 including a run of the *pure* upstream build in a detached worktree, so it is an
upstream regression, not a merge artefact). The build that is played here is the previous, proven
one; the merge stays in the branch as experimental work until the culprit commit is found. See
`HANDOFF.md` §51 and §52 for the evidence.

> **Reporting a problem?** Please attach **both** logs from the run that went
> wrong. Without them we can only guess. Paste `%LOCALAPPDATA%` into the address
> bar of File Explorer for the default paths below. With `VICTORY_HOME` set,
> look for `logs` there. `victory.exe config` shows the active `data_dir` for crash logs.
>
> 1. **The play log**, in `%LOCALAPPDATA%\victory\logs\`: the newest
>    `victory-nvidia-play-<date>-<time>-<number>.log` (from `victory.exe`) or
>    `victory-nvidia-<date>-<time>.log` (from the script launcher). The window
>    shows its path at the start, on the line `Log: ...`.
> 2. **The crash log**: `%LOCALAPPDATA%\VIctory\data\7952987A\crashes.log`, and,
>    if there is one from that run, the newest `victory-<date>-<time>-<number>.crash.log`
>    in `%LOCALAPPDATA%\VIctory\data\7952987A\temp\`.
>
> Also say which GPU, Windows version (10 or 11) and release you used.
>
> Many errors already have an answer in
> [docs/troubleshooting.md](docs/troubleshooting.md): look there first.

## Frame generation: what your card supports

| Your card | Frame generation | Limits |
| --- | --- | --- |
| GeForce RTX 40 and RTX 50 | **DLSS frame generation** | 2x on RTX 40; more than 2x (up to 6x) needs an RTX 50 |
| GeForce RTX 20 and RTX 30 | **AMD FSR 3 frame generation**, or **DLSS multi frame generation (MFG) through the [MFG Unlocker](https://github.com/dashdogy/MFG-Unlocker) mod** (F1, MFG UNLOCKER; see [below](#mfg-unlocker)) | FSR 3: **2x at most**. MFG Unlocker: a third-party mod, not made or supported by NVIDIA or by this fork; NVIDIA itself offers DLSS frame generation only on RTX 40 and later. DLSS upscaling works on these cards either way, so the Series X profile is fine |
| Other cards (no DLSS) | **None** | FSR 3 frame generation needs DLSS upscaling on, on both consoles |

- **At every start the game tells you** which one your card runs, and why
  not if it can't, at the top of the picture for the first 30 seconds (and
  in the console window).
- **F1 menu, FRAME GEN TYPE**: AUTO (DLSS where the card has it, else FSR 3),
  DLSS, or FSR 3 (also on an RTX 40/50, if you prefer it). FRAME GENERATION
  switches it off or on.
- FSR 3 needs DLSS upscaling on, on both consoles (so does a Series S picture
  other than 1280x720; with DLSS off the start says what was turned off).
- FSR 3 needs AMD's FidelityFX DLLs (`amd_fidelityfx_loader_dx12.dll` and
  `amd_fidelityfx_framegeneration_dx12.dll`, about 30 MB). They are AMD's and
  not part of this program. On a card without DLSS frame generation (or with
  FSR 3 chosen in F1) the first start of `victory.exe` asks once whether to
  download them from AMD's own GitHub (the FidelityFX SDK);
  `victory.exe get-fsr` does it later, and `Get-AMD-FSR.cmd` does it for the
  script launcher. Each file is checked against the copy this fork was tested
  with, and only loaded with AMD's valid signature. A `fidelityfx` folder next
  to `victory.exe`, or `VICTORY_FIDELITYFX_DIR`, works too.

## Quick start: how to run it

**The easy way: one file, nothing to build**

1. Download `victory.exe` from the
   [latest release](https://github.com/trustno1-coder/VIctory-NVIDIA/releases/latest).
2. Put it into the folder of **your own dump** of the title's Xbox Series
   build v1.0.2.1, next to `game_scarlett_master.exe`.
3. Double-click it. Windows may say the publisher is unknown (the file is not
   signed): "More info", then "Run anyway".

Prompts follow the F1 settings only, nothing is detected: Xbox button prompts
by default, keyboard keys when CONTROLS is KEYBOARD or MOUSE AND KEYBOARD is on.
Animated hold prompts keep their original icons. A custom mouse-and-keyboard
bindings file keeps the gamepad pictures.

- The first start asks once whether to download NVIDIA's DLSS and frame
  generation files (about 70 MB) from NVIDIA's own GitHub. They are NVIDIA's
  and are not part of this program; say no and the game still runs, with its
  own upscaling and no frame generation.
- Settings, saves, caches, logs and NVIDIA's and AMD's files are kept under
  `%LOCALAPPDATA%\victory`. The one exception is on Windows 10. Its own Direct3D 12
  stops at shader model 6.5, and the game's translated shaders need 6.6. Without
  6.6 the game shows a black screen and closes within seconds. So the first start
  there offers to fetch Microsoft's newer Direct3D 12 runtime (the D3D12 Agility
  SDK, `D3D12Core.dll`, about 22 MB from nuget.org). It goes into a `D3D12`
  folder beside `victory.exe`. `victory.exe get-d3d12` does the same by hand,
  `Get-D3D12.cmd` does it for a build of your own (into `target\release\D3D12`),
  and `scripts\play-foxhound.ps1` (with `play-nvidia.ps1` and `PLAY_FRAMEGEN.cmd`)
  runs it when that folder is missing and no device runs shader model 6.6.
  The file is checked against Microsoft's signature and the tested SHA-256.
  Windows 11 keeps using its own runtime. A `D3D12` folder that is already
  there, for example from a repack or another guide (1.618, 1.620), is used
  at the version of its `D3D12Core.dll`. Before v2026.11.27.6 that version
  had to be 1.614, or Windows refused Direct3D 12 with `0x887E0003` (the
  fix in .4 and .5 did not take effect).
- To use another drive, set `$env:VICTORY_HOME = 'E:\VIctory Data'` in
  PowerShell, then run `.\victory.exe config` in that window to check the cache
  and save directories. For future launches, run `setx VICTORY_HOME "E:\VIctory Data"`
  and open a fresh terminal from Start. Use an absolute path outside the repository.
  VIctory creates missing directories. Existing files stay in their original location.
  To keep using existing saves, copy the `data` folder with the game closed or
  point `VICTORY_DATA_DIR` at the existing folder.
- `VICTORY_CACHE_DIR` and `VICTORY_DATA_DIR` each override the corresponding
  `[paths]` entry in `victory.toml`. Those entries take precedence over the
  `cache` and `data` defaults under `VICTORY_HOME`. The Pareto launcher uses
  `cache-pareto` unless `VICTORY_CACHE_DIR` is set. GPU drivers and third-party
  SDKs manage their own internal caches separately.
- You need Windows 10 or 11, 32 GB of RAM or more, an SSD and an NVIDIA
  GeForce RTX card with a recent driver. This repository and its releases
  contain no game files.
- **The first start of each new version makes every shader first.** A new
  `victory.exe`, with DLSS frame generation on, runs at about 14 fps on its first
  start and normally from then on. So the first start translates and builds
  every shader before the game's first frame, says so on the console, and then
  plays at the usual frame rate. It takes a while, and it doesn't happen again
  for that version (a mark is kept in `%LOCALAPPDATA%\victory\warmed`). The
  older behaviour, play ten seconds and start the game again, is still there:
  `--set VICTORY_WARMUP_RESTART=10`.
- <a id="mfg-unlocker"></a>**RTX 20 and 30 cards: DLSS multi frame generation
  (MFG) works through the [MFG Unlocker](https://github.com/dashdogy/MFG-Unlocker)
  mod.** The fork supports loading it, but the mod is someone else's: it is not
  made or supported by NVIDIA (whose DLSS frame generation is for RTX 40 and
  later) or by this fork, and we have not tested it on an RTX 20 or 30
  ourselves. It is an option, off by default: **F1, MFG UNLOCKER, ON**, then
  restart. On, the next start
  downloads it by itself from the mod's own GitHub release (v1.7.2, about 5 MB,
  checked against the SHA-256 its author published) into
  `%LOCALAPPDATA%\victory\mfg-unlocker`, and every start loads it. Nothing is
  renamed or copied. The script launcher loads it too
  (`scripts\play-foxhound.ps1`, and Steam through it): before, only
  `victory play` did, so a start from the script carried the switch and no mod.
  What it unlocks is DLSS frame generation, so **DLSS has to be on and FRAME
  GENERATION at 2X or more**; with frame generation off, or FSR 3 picked, the
  mod is left out rather than loaded for nothing, and the start says so.
  Generated frames appear only in the game itself, with its window focused —
  not on the title screen or while loading. The start's notice then reads
  `FRAME GEN: DLSS, UNLOCKED BY A MOD`. On an RTX 20 or 30 the first start also asks once (No unless
  you type y). `victory.exe get-mfg` downloads it by hand. The mod writes its own
  `RTXMFG-...` logs and settings beside `victory.exe`, and Backspace opens its
  menu. The start's notice says "UNLOCKED BY A MOD" and the log says it was
  loaded. If the game crashes or frame generation fails, turn it off in F1 (or
  add `VICTORY_MFG_UNLOCKER=` to `%LOCALAPPDATA%\victory\victory-settings.txt`).
  FSR 3 frame generation (2x) is the fully supported way on those cards. A
  `winmm.dll` copy of the mod beside `victory.exe` still works too.
- RTX 20 and 30 cards can also run
  [DLSS Enabler](https://www.nexusmods.com/site/mods/757) (not ours either;
  tried on an RTX 2080 with the script launcher): frame generation from 2x to
  6x by Streamline's count. It takes four steps of set-up and has known faults,
  in [docs/dlss.md](docs/dlss.md#rtx-20-and-30-cards-dlss-enabler-a-mod-not-ours).

**Choosing a GPU on a PC with more than one**

If VIctory picks a different GPU than you intended, open PowerShell in the
folder containing `victory.exe`. Set `VICTORY_ADAPTER` and launch from the same
window.

```powershell
$env:VICTORY_ADAPTER = 'RTX 5070 Ti'
.\victory.exe
```

Replace `RTX 5070 Ti` with a distinctive part of your GPU's name. VIctory
uses the first hardware adapter whose name contains that text, ignoring case.
If no name matches, it uses its default selection. Check the `adapter` field
on the `host device on the card` line in the play log to see which GPU it chose.

**In the game**

In F1, **CONTROLS** selects Auto, Keyboard, Gamepad, or DualSense (Native). Save and restart to apply it. Auto keeps the mixed input behavior. Keyboard uses keyboard gamepad emulation. Mouse capture remains a separate setting for Auto and Keyboard. Gamepad accepts XInput and uses native Sony HID when XInput is unavailable. DualSense (Native) reads the original DualSense and DualSense Edge over USB or Bluetooth, even if a virtual XInput pad is present.

- **F1** brings up the settings menu (arrow keys pick and change, Enter does
  it): DLSS, frame generation, frame rate cap, `VEHICLE AUTO-CENTER`, and more.
- For controller navigation in F1, set `VICTORY_MENU_PAD=menu` before
  launch. Open F1 with the keyboard or a spare controller button mapped
  to F1 in your input software. On the physical pad in slot 0, D-pad
  up/down picks a row, left/right changes its value, A (Cross) activates it
  and B (Circle) goes back. Select **STATS PANEL (F3)** to toggle F3.
- To also open or close F1 with L3+R3, use `VICTORY_MENU_PAD=1`. Press the
  two sticks within 250 ms of each other while they overlap. Release both
  to rearm. When the game uses that pad, both clicks reach it on their original samples,
  so this shortcut can also trigger a game binding. Use `menu` with a
  dedicated F1 binding if the game uses that combination.
- Controller navigation is off by default. It takes only fresh navigation
  presses while F1 is open, focused and has no controller toggle pending.
  A consumed press stays held back until release or focus loss. In the
  background the full pad passes through. Other controller slots, analog
  sticks and triggers pass through.
- In mouse and keyboard mode, the menu can still read the slot-zero XInput
  pad while the game keeps its keyboard and mouse input. In **Key Bindings**,
  select a row with A, then press the keyboard key or mouse button to assign.
  B cancels a pending assignment or returns to Settings.
- **F3** shows the stats panel (frame rate, frame generation, draws, GPU and
  memory numbers).
- **Pads**: Xbox (XInput) pads, PlayStation 4 and 5 pads, and generic HID
  pads (DirectInput pads), such as the no-name USB pads sold as "PC
  Controller" or "USB Gamepad" (tested with a DragonRise "PC Controller",
  0079:0126). An Xbox pad, while one is connected, is read instead of them.
  Generic pads do not rumble. Their buttons follow the PlayStation
  look-alike layout (Logitech and Nintendo pads get those makers' usual
  numbering, not tested here). A flight stick or a wheel is read as a pad
  too; if one moves the camera by itself, turn generic pads off (below). If
  yours comes out wrong, run `victory.exe pads` in a command prompt and
  press each button: it shows the number each one sends. Then add a line
  `VICTORY_PAD_BUTTONS=` to `%LOCALAPPDATA%\victory\victory-settings.txt`,
  with the numbers for A,B,X,Y,LB,RB,LT,RT,View,Menu,LS,RS (A is the bottom
  button). The default is `VICTORY_PAD_BUTTONS=3,2,4,1,5,6,7,8,9,10,11,12`.
  `VICTORY_GENERIC_PADS=0` turns generic pads off (`VICTORY_DUALSENSE=0`
  turns off only the PlayStation pads).
- **F8** toggles vehicle camera auto-center bypass live (bypassed by default;
  `VICTORY_VEHICLE_AUTO_CENTER=1` or **F1 > VEHICLE AUTO-CENTER** re-enables it).
- **F9** manually toggles mouse cursor capture; **`[`** / **`]`** step mouse
  sensitivity down/up by 15%.
- **Native 1:1 mouse aiming & keyboard controls** (`VICTORY_NATIVE_MOUSE=1` by
  default; `=0` falls back to `VICTORY_MOUSE_CAPTURE`):
  - **Camera & menus**: raw mouse deltas drive 1:1 camera radians with native
    ADS/zoom scaling, and automatically release/restore the cursor on the Pause
    menu, Map, Shop/Modal UI, and the **F1** overlay (click back in to re-lock
    without firing).
  - **On foot / aircraft**: `WASD` move/pitch, `LMB` = RT (fire), `RMB` = LT
    (aim), `MMB` / `H` / `Ctrl` = R3, `Shift` / `F` = L3, `Space` / `Enter` = A,
    `R` / `Backspace` = B, `X` / `Y`, `Q` = LB, `E` = RB, `Esc` = Menu,
    `Tab` = View, Arrow keys = D-pad (when no controller is attached, `IJKL` and
    `Z`/`C` also drive the stand-in right stick and triggers).
  - **Radial wheel (`Q`)**: moving the mouse selects sectors; scrolling the
    mouse wheel cycles sub-slot items via `RT` / `LT` (`VICTORY_WHEEL_SCROLL_INVERT=1`
    inverts wheel direction).
  - **Driving (non-aircraft vehicles)**: `W` = RT (throttle), `S` = LT
    (brake/reverse), `A`/`D` steer, `LShift`/`LCtrl` pitch forward/back
    (bikes/boats), `Space` = A, `E` = RB (handbrake), `F` = L3 (horn), `MMB` = R3
    (look behind), and when the radial wheel is closed `RMB` = LB / `LMB` = RB.
  - **Tuning env vars**: `VICTORY_MOUSE_SENS` (default `0.0015`),
    `VICTORY_MOUSE_INVERT_Y=1`, `VICTORY_WHEEL_SENS` (default `0.008`),
    `VICTORY_WHEEL_SCROLL_INVERT=1`, `VICTORY_VEHICLE_AUTO_CENTER=1`,
    `VICTORY_NATIVE_MOUSE=0`. With native aiming disabled, the existing
    **F1 > MOUSE AND KEYBOARD** mode uses the custom keys and sensitivity in
    `bindings.ini`.

**Building it yourself instead**

Install [Rust](https://rustup.rs) and the
[Visual Studio Build Tools](https://visualstudio.microsoft.com/visual-cpp-build-tools/)
with "Desktop development with C++", then in PowerShell:

```powershell
git clone https://github.com/trustno1-coder/VIctory-NVIDIA
cd VIctory-NVIDIA
.\Get-NVIDIA-DLSS.cmd
powershell -ExecutionPolicy Bypass -File scripts\play-nvidia.ps1 -Exe 'D:\Games\MyDump\game_scarlett_master.exe'
```

Put the path to **your** `game_scarlett_master.exe` in the last line. The
first start builds the layer, which takes a few minutes.

**Starting it through Steam (controller support)**

Steam's *Add a Non-Steam Game* browser lists `.exe` files only, so
`play-foxhound.ps1` cannot be picked there — and a game started outside Steam
gets neither Steam's overlay nor Steam Input, which is what a Stadia controller
needs (over Bluetooth it is a generic HID pad, not XInput, and Steam Input is
what turns it into the virtual Xbox pad the title reads).

`scripts\play-foxhound.exe` is that script as a program Steam takes: it starts
Windows PowerShell with `play-foxhound.ps1` beside it and hands every argument
on, so the launch options are the script's own.

1. Build it once (Rust is needed for this repository anyway):

   ```powershell
   scripts\build-steam-launcher.cmd
   ```

2. Steam, **Games → Add a Non-Steam Game → Browse** → the
   `scripts\play-foxhound.exe` that step 1 built, then **Add Selected
   Programs**. Rename it if you like (right-click, Properties).

3. Right-click it, **Properties → Launch Options**, and put the path of **your
   own** `game_scarlett_master.exe` there — nothing else:

   ```
   "D:\Games\MyDump\game_scarlett_master.exe"
   ```

   A first argument that is not a switch is taken as the title and gets `-Exe`
   in front of it; the script's options work as well, e.g.
   `"D:\Games\MyDump\game_scarlett_master.exe" -FrameGen -Dlss balanced`.
   Or write the same lines into `scripts\play-args.txt` (one argument a line,
   `#` for comments) and leave the launch options empty.

   Switches the script takes through `-More` work here too, as `NAME=VALUE`
   (a hashtable cannot be written on a command line): several of them
   comma-separated, in one argument —
   `-More VICTORY_GAMEPAD_LOG=1,VICTORY_AMBIENT=0.8`. `NAME=` unsets a switch.

4. Controllers: Steam, **Settings → Controller** — turn on **Steam Input for
   Xbox/PlayStation controllers** and **Generic Gamepad Configuration Support**
   (a Stadia controller is a generic pad, so that second one is what makes
   Steam Input answer for it). Start the game from Steam and, in its controller
   settings, pick a gamepad template.

   The game has to be started from Steam for this: Steam Input only reaches a
   game Steam itself started. Pair the controller first (Stadia: hold
   **Stadia** + **Y** until the light flashes; Windows, Settings, Bluetooth),
   and check under Settings → Controller that Steam lists it.

   If nothing answers in the game, start it once with
   `... -More VICTORY_GAMEPAD_LOG=1`: the log
   (`%LOCALAPPDATA%\victory\logs`, the file the console names on its `Log:`
   line) then says, per pad slot, which XInput path answered and what the pad
   sent, or that no pad answered it at all.

   **F1's MOUSE AND KEYBOARD (`VICTORY_MNK=1`) turns the pad reader off
   altogether** — the mouse and the keyboard stand in for the pad instead, and
   then neither the Stadia controller nor Steam Input's virtual pad is read.
   For a controller, switch MOUSE AND KEYBOARD off in F1 (the console line
   `mouse/keyboard on: ...` at the start says when it is on).

- The whole chain is what Steam started (its PowerShell, the script,
  `victory.exe`, the title), so Steam counts the game as running and keeps its
  overlay and Steam Input on it until the game window closes.
- The F1 menu's saved settings stay where the script keeps them
  (`victory-settings.txt` in this folder), because this runs the same script.
- **Release download instead:** if `victory.exe` sits in your dump's folder, add
  *that* to Steam with no launch options — started with no arguments it plays
  the title beside it. Its switches are the built-in launcher's own, though,
  and its F1 menu saves to `%LOCALAPPDATA%\victory\victory-settings.txt`.

Options, requirements in full and the details are under
[How to run it](#how-to-run-it).

A fork of [VIctory](https://github.com/Marvisak/VIctory), a compatibility layer
that runs an Xbox Series title natively on Windows from files **you** supply,
tuned for **NVIDIA RTX** cards.

> **This repository contains no game files, code or assets.** You need your
> own legally obtained copy of the title. It is not affiliated with or endorsed
> by the title's developer or publisher, nor by NVIDIA. See
> [docs/asset-policy.md](docs/asset-policy.md).

## Built from many projects, and from running every one of them

This repository did not come from one place, and the base it stands on today
is the end of a long comparison, not the start of the work.
We built, ran and measured many projects on the same NVIDIA PC: Leonida,
[Marvisak's VIctory](https://github.com/Marvisak/VIctory),
[fxceless's fork](https://github.com/fxceless/victory-fork),
[the 7900 XTX fork](https://github.com/avatarmanz/VIctory-7900XTX),
[Belobug's](https://github.com/Belobug/VIctory-Belobug-AMD),
[DexNom's](https://github.com/DexNom/VIctory),
[CGBJ's cool_fox](https://github.com/codec-d/cool_fox), Kelvaroq's, Neptune,
xcl (another layer for the same title) and then
[foxhound](https://github.com/readmet3xt-lab/foxhound). On each we found what
stopped it on an RTX card, fixed or worked around it, measured the result, and
carried what we learned to the next. Every pull request sent here was built
and run on the same card before it was merged. No single project got here
alone, and choosing the base that runs best was only one result of that work.

### What this fork brings

Not one fix but a long line of them: days of work, much of it around the clock,
across every one of those codebases, more than 300 measured runs on the same
RTX PC, and each fault chased towards its cause before the next build. In rendering, in
speed, in the picture and in simply being able to play it:

**Rendering fixes**

- **Draws no longer skipped on NVIDIA.** NVIDIA caps the view heap below what
  the title asks for; thousands of draws a frame were dropped, the screen
  rarely updated and the character jumped from place to place. The pool of
  descriptor slots was reworked until almost none were.
- **Menus, loading screens and subtitles on Series S**, black until then (the
  interface plane laid over the game), and **faces that move** (their network
  carried through as integers): ported from fxceless's pull requests 1189 and
  927 and made to work on this card.
- **The intro video without flicker**: its frames came out of order.
- **Black blobs gone**: a single bad number from a shader, spread by blur and
  the upscaler into patches on faces and in the air, is caught where it is
  written.
- **White, hazy rooms explained and tamed**: the title's ray tracing was
  running with its structure builder off, so every ray missed. Which passes
  can be left out without filling the picture with rainbow glitter was worked
  out pass by pass.
- **The ray-tracing structure builder running on NVIDIA**, on CGBJ's renderer:
  the draws dropped for it went from thousands a frame to one.
- **White-outs with black holes further into the game** followed up in frames
  captured in play: thousands of draws a frame were being dropped there for
  that same missing structure.

**Speed**

- **Memory compares moved to the card**: 11 to about 22 frames a second on the
  base of the time.
- **Settings measured, not guessed**: one switch at a time, on the same scene,
  run after run.
- **The base itself chosen by measurement**: the same rooms went from 15-17
  frames a second to 26-30, at a higher resolution.
- **The 30 frames a second were the title's own frame interval**, not the
  layer's limit: found, and lifted.

**Picture and frames**

- **DLSS in place of the title's upscaler**, with its model and mode to choose.
- **DLSS frame generation with up to six frames shown for each one rendered**,
  switched and changed while playing, without a restart, once it was on at the
  start or made ready with `-FrameGenReady` (foxhound's is 2x, set at the start). By Streamline's own count it shows exactly 2, 4 and 6.
- **Why frame generation showed nothing on a full 12 GB card**, found and
  fixed: the card's memory is now shared out so that it has room.
- **The frame rate at the top left of the picture**: frames rendered a second
  and, with frame generation, frames shown (`FPS: 28.4  FG: 170.4`).

**Playing it**

- **The F1 settings menu**, in every build: DLSS, frame generation, frame rate
  cap, console profile, picture size, the light estimates and the main speed
  switches, saved to `victory-settings.txt` and applied at the next start
  ("SAVE AND RESTART NOW" does that for you, "SAVE AND CLOSE GAME" saves and
  closes the game; lines marked LIVE change at once).
- **The F3 stats panel**, in every build: frame rate and frame time, frames
  shown with frame generation, draws, how busy the GPU and the submitting
  thread are, copies, RAM and VRAM. The menu switches it too.
- **Open water without dark blocks.** Two of the title's water light programs
  run on 32-lane cards only in a form that left whole tiles of the sea dark
  (around boats, along shores, under bridges) and cost about 15 ms of the
  card a frame. They are left out there: no blocks and 30 fps instead of 25
  on the first boat ride (RTX 5070), with water that is darker and bluer.
  WATER LIGHT in the menu (`VICTORY_WATER_LIGHT=1`) runs them again.
  `--set VICTORY_WATER_VOLUME_PORTALS=1` separately enables an experimental
  lowering for the volume-portals compute shader on 32-lane hosts. An explicit
  `VICTORY_WAVE_WIDE` setting takes precedence.
- **The screen stays on with a pad in hand.** The title's pad input arrives
  through GameInput's synthetic pad, which the system's activity timer never
  counts, so Windows turned the picture off mid-session on its display
  timeout. A display and sleep request is now held for the whole run
  (`VICTORY_KEEP_AWAKE=0` leaves the power plan alone).
- **One command to play**: the launcher builds the layer the first time and
  applies what the menu saved.
- **`Get-NVIDIA-DLSS.cmd`**: the eight NVIDIA files that are loaded, about
  70 MB, taken out of NVIDIA's 263 MB release without downloading the rest.
  NVIDIA's licence does not let a repository carry them, so they come from
  NVIDIA.

**Tested, not assumed**

- Every pull request sent here was read line by line and, where it touched the
  game, built and run on this card before it was merged: ten so far.

Where each of these is today: this fork's own code in this tree is the F1
menu, the stats panel in every build, the water light switch, frame
generation from 2x to 6x with its live switching and memory handling, the
lifted frame rate cap, the frame rate line, the launcher and the NVIDIA file
fetcher. The foxhound line carries the descriptor slots, the
compares on the card, the interface plane and the face network in its own
form. The black-blob scrub, the graphics card picker and the ray-tracing
builder path are in this repository's history, and come over as this base
turns out to need them.

### The base since 2026-11-26: foxhound

On 2026-11-26 this fork moved onto
[readmet3xt-lab/foxhound](https://github.com/readmet3xt-lab/foxhound)
(`02fc18a`, GPL-3.0-or-later). On the same PC it ran the same rooms at close to
twice the frame rate of what this fork had, at a higher resolution, so its
tree is now this one's, with its history kept, and this fork's own additions
are on top. What foxhound is and how it got there is in its own README, kept as
[docs/README-foxhound.md](docs/README-foxhound.md); its measurements are in
[docs/findings.md](docs/findings.md).

What foxhound brings:

- the Series X profile at a native 2560x1440;
- DLSS Super Resolution and DLSS Frame Generation through NVIDIA Streamline,
  loaded when the game runs (nothing of NVIDIA's is needed to build);
- an estimate of indirect light and of reflections in place of the title's ray
  tracing, and fewer stalls at scene cuts.

What this fork has on top of it is under
[What this fork brings](#what-this-fork-brings) above.

## Where it stands

Tested on one PC: Windows 11, Ryzen 7 9800X3D, 64 GB RAM, **GeForce RTX 5070
12 GB**; the title's Xbox Series build v1.0.2.1, Series X profile, 2560x1440
output, DLSS Quality. Frame rates are the layer's own count, in the opening
rooms.

| | |
|---|---|
| Opening rooms | mostly 26-30 frames a second rendered (33-38 ms a frame) |
| Frame generation | 2x to 6x on top of that: by Streamline's own count, exactly 2, 4 and 6 frames shown for each one rendered |
| Device losses, crashes | none in the measured runs |
| Before this base (Series S, 720p to 1080p by DLSS) | 15-17 frames a second in the same rooms |

foxhound's own measurements, on an RTX 4070 SUPER, are in its README.

What is known to be wrong:

- **No ray tracing.** The title's own is off (`VICTORY_BVH_BUILDER=1`, or the
  menu's RAY TRACING, turns it on: slow and with a broken picture on this
  base). An estimate stands in for indirect light and reflections.
- **Frame generation needs room in the card's memory.** The layer fills the
  card with textures up to its budget; with frame generation on from the start
  the launcher holds a fifth of the budget back (a little less while it is only
  ready), so a few more textures can come late. Switched on from the menu on a
  full 12 GB card it can still say that memory is past the budget; it then
  runs, perhaps unevenly.
- **Frames are only generated while the game's window has the focus**, and
  about a second passes after a change before they come.
- **The first run of every new build stutters** while the driver compiles
  pipelines (foxhound's README, *Warming up*, says how to make them ahead).
- "SAVE AND RESTART NOW" can leave the old game's process behind without a
  window; it goes when the PC restarts.
- What foxhound lists as wrong (the heat-haze pass left out, hitches in
  cutscenes) applies here too.

## How to run it

You need Windows 10 or 11 (x64), a CPU with AVX2, 32 GB of RAM or more, an
SSD, an NVIDIA GeForce RTX card with a recent driver (RTX 40 or later for frame
generation, with hardware-accelerated GPU scheduling on; more than 2x needs an
RTX 50), [Rust](https://rustup.rs) (the toolchain is pinned), the Visual Studio
Build Tools with "Desktop development with C++", and **your own dump** of the
title's Xbox Series build v1.0.2.1 (the folder with
`game_scarlett_master.exe`).

The translated shaders need a D3D12 runtime and GPU driver that support Shader
Model 6.6 with directly indexed descriptor heaps. Parts of the world drawn with
mesh shaders also require GPU support (`D3D12_OPTIONS7`). GeForce RTX 20 series
and later have this feature. GeForce GTX 10 series cards lack it even with the
Agility SDK installed.

```powershell
git clone https://github.com/trustno1-coder/VIctory-NVIDIA
cd VIctory-NVIDIA
copy victory.example.toml victory.toml      # then set game_dir to your dump's folder, outside this one
.\Get-NVIDIA-DLSS.cmd                        # once: NVIDIA's DLSS and frame generation files, about 70 MB
.\Get-D3D12.cmd                              # once, Windows 10 only: Microsoft's newer Direct3D 12 runtime, about 22 MB
scripts\play-nvidia.ps1 -Exe 'D:\Games\MyDump\game_scarlett_master.exe'
```

The first start builds the layer (a few minutes). `Get-NVIDIA-DLSS.cmd` gets
NVIDIA's files from
[NVIDIA-RTX/Streamline](https://github.com/NVIDIA-RTX/Streamline) into
`nvidia-sdk\` (git-ignored). They are NVIDIA's, under NVIDIA's licences, which
are saved beside them; this repository does not carry them and may not. Nothing
is downloaded unless you run that file; `VICTORY_STREAMLINE_DIR` names another
folder if you have the Streamline SDK already.

`scripts\play-nvidia.ps1` is `scripts\play-foxhound.ps1` under the name this
fork has always had; its options:

| Option | What |
|---|---|
| *(none)* | Series X profile, 2560x1440, DLSS Quality, no frame rate cap, frame generation ready but off |
| `-FrameGen`, `-FrameGenX 4` | frame generation on from the start, 2 to 6 frames shown for each one rendered |
| `-Dlss off` / `dlaa` / `balanced` / `performance` | the title's own upscaling, or another DLSS mode |
| `-Fps 60` | a frame rate cap (30 is the title's own) |
| `-SeriesS` | the Series S profile: 1280x720 inside, faster, softer |
| `-Res 1080to1440` / `4k` | scene at 1080p upscaled by the title / the stock 3840x2160 output |
| `-FrameGenReady` | frame generation made ready but off, so the F1 menu can switch it while playing (costs frame rate: ready, frames go through Streamline's swap chain; without it, a change in F1 takes effect at the next start) |
| `-FgType auto` / `dlss` / `fsr` | which frame generation (see the top of this page); FSR 3's DLLs from `VICTORY_FIDELITYFX_DIR`, else `amd-sdk\FidelityFX\bin` here |
| `-Preload` | every shader and the pipelines of earlier runs made before the game starts (once per build or driver; what is done is kept), with a progress window over the title's own splash screen: the step, how far it is, about how long is left, and Skip (or Esc) to start the game at once |
| `-Splash <file or URL>` / `-NoPreloadWindow` | another picture behind the preload's window (a URL is fetched once into `%LOCALAPPDATA%\victory\splash`) / the preload's progress in the console only |
| `-Build diag` | the diagnostics build (slower; captures, timelines, recording time in the F3 panel) |
| `-More @{VICTORY_X='1'}`, `-More VICTORY_X=1` | add or override any switch (the second form where a hashtable cannot be written: Steam's launch options, `play-args.txt`) |

The script reads F1 settings from `victory-settings.txt` in `VICTORY_HOME`
when set, or in the repository folder by default. Rename that file to restore
the script defaults. To switch to full screen, start the game and run
`.\scripts\fullscreen.ps1` in another window. Alt+Enter toggles borderless
full screen; exclusive full screen isn't used. The launcher prints its
log path at startup. Run `victory.exe config` to see the active save directory.

`Play-MyRig.cmd` (`scripts\play-rig.ps1`) is a wrapper around `victory.exe play`
that checks the PC first (commit room, a game process left behind, fast and slow
cores, the card's memory) and picks the settings for it. Its `-Summary` turns a
run's log into frame rate, stalls and memory numbers, so settings can be compared.
See [docs/rig-launcher.md](docs/rig-launcher.md).

If the menu works but loading a scene closes the game, see the
[Windows memory troubleshooting guide](docs/windows-memory.md). It shows how
to check memory on systems with 32 GB of RAM or GPUs with 8 GB of VRAM.

## How it works, and the findings

- [docs/README-foxhound.md](docs/README-foxhound.md): foxhound's own README
  (set-up by hand, warming up, its switches).
- [docs/troubleshooting.md](docs/troubleshooting.md): common errors and what
  to do about them.
- [docs/architecture.md](docs/architecture.md): the layer's parts.
- [docs/findings.md](docs/findings.md): measurements behind the choices.
- [docs/dlss.md](docs/dlss.md): DLSS and Frame Generation.
- [docs/linux-proton.md](docs/linux-proton.md): building on Linux and first
  runs under Proton (experimental).
- [docs/fork-ray-tracing.md](docs/fork-ray-tracing.md): the title's ray tracing
  and the light estimate.
- [docs/asset-policy.md](docs/asset-policy.md): what may and may not be in this
  repository.
- [docs/crash-addresses.md](docs/crash-addresses.md): the stops seen most often,
  by their address in `crashes.log`, with what is known of each.

## Credits

A tree of other people's work with a little on top; the history is kept.

- **[foxhound](https://github.com/readmet3xt-lab/foxhound)** by
  readmet3xt-lab: the base of this fork since 2026-11-26, and through it:
- **[VIctory](https://github.com/Marvisak/VIctory)** by Marvisak and its
  contributors: the loader, the runtime services, the Direct3D 12 back end and
  the shader recompiler.
- **[fxceless/victory-fork](https://github.com/fxceless/victory-fork)**,
  **[avatarmanz/VIctory-7900XTX](https://github.com/avatarmanz/VIctory-7900XTX)**,
  **[codec-d/cool_fox](https://github.com/codec-d/cool_fox)**,
  **[DexNom/VIctory](https://github.com/DexNom/VIctory)**,
  **[Belobug/VIctory-Belobug-AMD](https://github.com/Belobug/VIctory-Belobug-AMD)**
  and the others foxhound's README names.
- Everyone who sent pull requests to this fork before the move; that work is
  in the history, on the branch that was `main` until then.
- Testing save sharing (F1 > EXPORT SAVE / IMPORT SAVE) with their own saves, in
  [discussion #520](https://github.com/trustno1-coder/VIctory-NVIDIA/discussions/520):
  [DueTonight](https://github.com/DueTonight) and
  [mikan123pro](https://github.com/mikan123pro).
- NVIDIA Streamline, DLSS and Reflex are NVIDIA's; they are loaded at run time
  from a folder you supply.
- Much of this fork's code was written with
  [Claude Code](https://claude.com/claude-code).

## License

GPL-3.0-or-later, as VIctory and foxhound. See [LICENSE](LICENSE); the one file
that is not covered is named in [docs/asset-policy.md](docs/asset-policy.md).
