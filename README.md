# VIctory on NVIDIA

## This fork: RTX 3060 Ti 8 GB, branch `nvidia-3060ti`

A personal fork of [`trustno1-coder/VIctory-NVIDIA`](https://github.com/trustno1-coder/VIctory-NVIDIA)
(the NVIDIA line of the open-source VIctory compatibility layer), tuned for one machine and published
as a record of what was measured there.

| | |
|---|---|
| CPU | Intel Core i5-10600 (6 cores / 12 threads) |
| RAM | 32 GB |
| GPU | NVIDIA GeForce RTX 3060 Ti, **8 GB VRAM** |
| Driver | 621.47 (RTX 30 line; 621.40 was used through Round 34) |
| OS | Windows 11 |
| Profile | Xbox Series X, output 2560×1440; the scene goes through **DLSS quality** (Streamline SDK 2.14.16, `sl.dlss` from `VICTORY_STREAMLINE_DIR`, not committed), frame generation **off** |

An 8 GB card and a 6-core CPU behave differently from the 16–24 GB rigs most upstream reports use,
so everything below is about this one.

The base is upstream's release **`v2026.11.30.03` (`5fabb46e`)**, merged in Round 34/35 together with
all 22 releases and 801 merged pull requests in between. Its translator changed, so the shader cache was
translated once more (`victory shaders --jobs 12`, 25 693 shaders) and the pipeline library was rebuilt by
the runs. Per-round history — which commits came from where, what was tried and reverted — is in
[HANDOFF.md](HANDOFF.md), not here.

> The base repository, `trustno1-coder/VIctory-NVIDIA`, was taken down from GitHub by a DMCA notice on
> 2026-12-01. This fork keeps the merged history (branch `nvidia-3060ti`); a local bundle of every ref is
> kept outside the repository. No further base updates are possible from that source.

### What is tuned for an 8 GB card

- **Texture bundle** (environment only, no F1 row): `VICTORY_TEXTURE_CATCHUP=1`,
  `VICTORY_TEXTURE_STAGE_MS=64`, `VICTORY_EARLY_TEXTURES_MS=32`, and PR #1497's
  `VICTORY_DUE_INDEX=1` (the texture queue is indexed by the frame the data is due, not by arrival).
- **The base's own VRAM budget is left alone**: `line_for = budget − max(768 MiB, 5 %)`, render-target
  reserve 3 072 MiB, `room_percent` 90 %. The older "8 GB tuning" of the previous port (room 94 %,
  reserve `budget/4`) measured **2.2–2.5× worse frame time** on this base and was reverted.
- **6-core title affinity**: upstream's hook maps the title's console processor numbers onto the
  host's fastest cores, which is a no-op on an all-alike 6-core CPU — its masks put 8 workers on 4
  physical cores and are refused with `Err(87)`. `spread6` (this fork, `c044bf05`) spreads the
  console's 14 processors over the 6 cores (`0x00ff→0x055f`, `0x1f00→0x0aa2`, `0x2000→0x0008`,
  `0x3fff→0x0fff`); it is the default exactly where it fits (one efficiency class, ≤12 logical
  processors). `VICTORY_TITLE_AFFINITY=fast` opts back into the old order.
- **Ports kept on top of upstream**: #1014 (GPU-read-only UAV sub-ranges are not written), #1038
  (write-watch of large `XMem` blocks), #1118 (`XMem` commit retried after spare buffers are trimmed),
  the host-barrier flag mask (M12), #1497, and #2811 (AVX2 non-temporal upload stores, compiled in but
  dormant — the write-back path still measures ~9 % slower).
- **Switches for a 6-core / 32-lane host**: water light **off** (the 64-lane tiled water light costs
  ≈15 ms a frame on a 32-lane host), thin command lists **off**, early depth **on**, the
  decal/heat-haze leave-out list, the light FPS line **on**; `--no-framegen-ready` always (an RTX 30
  cannot do DLSS frame generation, and keeping 1.5–2 GB ready for it only hurts the 8 GB budget).
- **Environment defaults for this rig**: `VICTORY_HELPER_PRIORITY=on`, `VICTORY_PIPELINE_WORKERS=4`
  (`min(8, max(4, lp − 8))`), `VICTORY_THIN_THREADS=4`, `VICTORY_UNDER_THREADS=3`,
  `VICTORY_LAND_THREADS=2`, the texture pool **off** on 8 GB cards (its holes ran the card out of
  memory), `VICTORY_FAULT_SPIN=40` (a 40 µs spin on the write-watch lock before sleeping),
  `VICTORY_PROCESS_MEMORY=0` (the every-5-s address-space walk is diagnostics-only: 1 514–1 607 ms a
  sweep and 222–272 ms p99 spikes), `VICTORY_SEND_WB` off.
- **`cache\images` is keyed by the layer build**: a prepared image from another build stopped the
  title at its own breakpoint (`0x80000003`) seconds after start; an update never reads older images.
- **Never build pipelines offline** (`victory translate --pipelines`, `victory preload`): on driver
  621.40 prebuilt PSOs draw wrong lighting passes. The pipeline library is made by the runs themselves;
  only the *shader* cache is prepared offline.
- **DLSS is really on in the measurements now**: until Round 35 the harness passed no
  `VICTORY_STREAMLINE_DIR`, the layer's default path did not exist, and every run silently fell back to
  the title's FidelityFX upscaling (`no sl.interposer.dll … DLSS stays off` in each log since Round 22).
  Both `run-road.ps1` and `launch-game.ps1` now default to `C:\GTA6_Port\streamline\bin\x64` (outside the
  repository); `-Dlss off` or `-StreamlineDir ''` gives the old way back. Numbers taken before this change
  are not comparable with the ones below.
- **Switches measured on the merged base and left off**: `VICTORY_SEND_BAR=1` (+41 % to the median frame,
  20 frames over 150 ms against 5), and upstream PR #4876's guard batch/beside (+73 %, 10 frames over
  150 ms against 0) — both reverted. `VICTORY_THIN=0` is now also the default in `play.rs` on CPUs of
  12 logical processors or fewer; the F1 menu and `--set` still win.
- **The texture pool is off on this card in the measurements too** (`VICTORY_TEXTURE_POOL=0`, a Round 35
  A/B: the same frame time, 674–756 MiB less on the card), matching `play.rs`'s `POOL_MEMORY` rule for
  8 GB cards.

### Measured on this rig (same-scene A/B; Round 35 on driver 621.47 with DLSS quality — older rows were taken on 621.40 without DLSS)

| What | Result |
|---|---|
| **Round 35 canonical 750-s run** (gameplay window 570–750 s, save v65, DLSS quality, texture pool off) | **84.7 ms p50**, p90 87.7, p99 88.0, worst 89.2, **0 frames over 100 ms, 0 over 150 ms**, 7 000–7 300 draws (11.5–12 fps), **VRAM peak 6 949 of 8 192 MB**, 0 crashes |
| Round 35 `VICTORY_SEND_BAR=1` | **reverted**: 134.4 → 189.5 ms p50 (+41 %), frames over 150 ms 5 → 20; the card pinned at 7 729–7 750 MB |
| Round 35 upstream PR #4876 (guard batch/beside) | **reverted**: 86.5 → 149.5 ms p50 (+73 %), frames over 150 ms 0 → 10 |
| Round 35 `VICTORY_TEXTURE_POOL` 0 vs 1 | the same frame time (84.7 vs 84.2 ms p50), **VRAM peak 7 073 vs 7 747–7 829 MB** → pool off in the profile |
| **Round 32 pair**, previous build vs current, fixed-scene 200-s windows, pooled by `draws` bucket | **8 000-draws bucket: 12.03 vs 15.16 µs/draw (−20.6 %)**, 7 000: 12.25 vs 15.48 (−20.9 %); frame 98.1 vs 120.9 ms p50, 10.2 vs 8.3 fps, `preparing` 71.7 vs 72.1 ms, **copy-back 25.5 vs 21.3 ms (open item)**, frames over 100 ms 24 of 65 vs 85 of 87, VRAM median 6 686 vs 6 560 MB, 0 crashes |
| 750 s control run (gameplay window 570–750 s) | **80.1 ms p50, 12 fps p50**, 4 435 draws p50, **VRAM peak 7 626 MB**, 0 crashes |
| Manual session in the city (heavy safehouse scene) | 7 fps p50 / 136.7 ms p50 at 9 943 draws p50, VRAM peak 7 620 MB, 0 crashes |
| `#3602` (render-target reserve given back once the targets settle) on top of `.05` | **reverted**: the card's own use grows instead — VRAM median 7 133 vs 6 686 MB, and the same draw band is slower (13.19 vs 12.41 µs/draw). On 8 GB the freed reserve is not free |
| `VICTORY_TEXTURE_POOL=1` on the 8 GB card | **the run died** 60 s in (`0xc000001d`) — the pool's 64 MB blocks run the card out; the pool stays off |
| `VICTORY_DUE_INDEX=1` (PR #1497) on an RTX 3060 | queue-lock waits −18 %, fps +5.4–7.4 %, hitching frames −41 % |
| `#1038` / `#1014` | ≈6–10 % less frame time with no ≥150 ms stops / planning `card_steps` 10.4 → 4.4 ms |

The city at 10 000–13 000 `draws` is still the worst case: 7–13 fps. That is the honest state — the
port is not at 30 fps on an 8 GB card.

### Build, warm the shader cache, run, measure

```powershell
# 1. build (from the repository root)
cargo build --release -p victory

# 2. once per change that affects shaders: translate every shader into the cache (minutes).
#    Pipelines are NOT built here; the runs build them.
$env:VICTORY_HOST_WAVE = '32'
$env:VICTORY_VIEW_LIMIT = '999999'
.\target\release\victory.exe shaders 'C:\GTA6_Files\shaders.rpf' --jobs 12

# 3. play (interactive, F1 menu, no time limit, never overwrites your F1 settings file)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\3060ti\launch-game.ps1

# 4. measure quietly in the background (750 s, same-scene saves snapshot, no window tricks)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\3060ti\run-road.ps1 `
    -Logs D:\measure\r28-a -Seconds 750 -WindowFrom 570 -SaveSnapshot D:\saves\snapshot
```

The first run after a change that affects shaders is a **warm-up run**: pipelines are being built, it
stutters and can draw black; it is not a measurement run. The scripts keep the title window compact and
in the normal z-order (no always-on-top, no injected physical input); `run-road.ps1` drives the menus
only through the layer's own `VICTORY_KEYS` injection.

### Reading the numbers

- **Frame windows:** `scripts/3060ti/analyse-runs.ps1 -List arms.txt` sums the engine's own frame lines
  per run: `p50/p90/p99`, the worst frame, frames over 100 and over 150 ms, the average draws and the
  `preparing` stages, plus the paired delta against the first arm. The window is chosen by the log
  timestamp, default `world+90 … world+205 s` (AGENTS.md 18); `arms.txt` holds `NAME=<run log dir>` lines.
- **One run, both arms:** `VICTORY_HOT_AB=<file>` (`scripts/3060ti/flip-hot.ps1` writes it every 25 s)
  flips a switch that reads through `crate::hot::over` between segments of a single run, so the scene
  cannot drift between the arms; the layer logs each segment's median and p90 (`hot-ab: segment …`).
- **Beware:** numbers taken before Round 35 were measured **without DLSS** (the harness did not pass
  `VICTORY_STREAMLINE_DIR`, see above) and are not comparable with the tables here.

### Recommended F1 menu settings (the file is the user's; the launcher never overwrites it)

`CONSOLE = SERIES X` · `PICTURE = 1920X1080 TO 2560X1440` · `DLSS = QUALITY` ·
`FRAME GENERATION = OFF` · `WATER LIGHT = OFF` · `THIN LISTS = OFF` · `EARLY DEPTH = ON` ·
`LEAVE OUT = default list` · `PORT CONSTANTS = OFF` · `BVH BUILDER = OFF` · `FPS LINE = ON`.

The file is `%LOCALAPPDATA%\victory\victory-settings.txt`; its `VICTORY_MENU_*` rows are applied over
`--dlss`/`--res` at every start, so a launcher must not `--set` those keys.

### Known to be wrong here

- **No ray tracing.** The title's own is off (`VICTORY_BVH_BUILDER=1` turns it on: slow and with a
  broken picture on this base). An estimate stands in for indirect light and reflections.
- **Copy-back is the open item**: 25.5 ms against 21.3 in the previous build, on a frame that still
  gains overall.
- **The first run of every new build stutters** while the driver compiles pipelines.

## Frame generation: what your card supports

| Your card | Frame generation | Limits |
|---|---|---|
| GeForce RTX 40 and RTX 50 | **DLSS frame generation** | 2x on RTX 40; more than 2x (up to 6x) needs an RTX 50 |
| GeForce RTX 20 and RTX 30 | **AMD FSR 3 frame generation**, or DLSS multi frame generation through the third-party MFG Unlocker mod | FSR 3: **2x at most**. The MFG Unlocker is someone else's mod, not made or supported by NVIDIA or by this fork |
| Other cards (no DLSS) | **None** | FSR 3 needs DLSS upscaling on, on both consoles |

At every start the game says which one your card runs, and why not if it can't. **F1 > FRAME GEN TYPE**
selects AUTO, DLSS or FSR 3. FSR 3 needs AMD's FidelityFX DLLs (about 30 MB, AMD's, not part of this
program); on a card without DLSS frame generation the first start asks once whether to download them
from AMD's GitHub, `victory.exe get-fsr` does it later.

**This fork runs with frame generation off**: an RTX 30 cannot do DLSS-G, and FSR 3 FG on 8 GB is not
worth the memory — `--no-framegen-ready` is always passed.

## Quick start

**The easy way: one file, nothing to build**

1. Download `victory.exe` from the [latest release](https://github.com/trustno1-coder/VIctory-NVIDIA/releases/latest).
2. Put it into the folder of **your own dump** of the title's Xbox Series build v1.0.2.1, next to
   `game_scarlett_master.exe`.
3. Double-click it. Windows may say the publisher is unknown (the file is not signed): "More info",
   then "Run anyway".

Prompts follow the F1 settings only, nothing is detected. The first start asks once whether to
download NVIDIA's DLSS and frame generation files (about 70 MB, NVIDIA's own, not part of this
program); say no and the game still runs with its own upscaling. Settings, saves, caches, logs and
NVIDIA's and AMD's files live under `%LOCALAPPDATA%\victory`.

On **Windows 10** the system's Direct3D 12 stops at shader model 6.5, while the game's translated
shaders need 6.6 (otherwise: black screen, closes in seconds). The first start there offers
Microsoft's newer runtime (`D3D12Core.dll`, about 22 MB); `victory.exe get-d3d12` does the same by
hand. Windows 11 keeps using its own.

To use another drive: set `VICTORY_HOME` (`setx VICTORY_HOME "E:\VIctory Data"`), absolute path outside
the repository; `victory.exe config` shows the active cache and save directories.

**Building it yourself**

Install [Rust](https://rustup.rs) and the [Visual Studio Build Tools](https://visualstudio.microsoft.com/visual-cpp-build-tools/)
with "Desktop development with C++", then in PowerShell:

```powershell
git clone https://github.com/trustno1-coder/VIctory-NVIDIA
cd VIctory-NVIDIA
.\Get-NVIDIA-DLSS.cmd
powershell -ExecutionPolicy Bypass -File scripts\play-nvidia.ps1 -Exe 'D:\Games\MyDump\game_scarlett_master.exe'
```

The first start builds the layer, which takes a few minutes.

**Running it through Steam (controller support)**

Steam's *Add a Non-Steam Game* browser lists `.exe` files only, so build the launcher once with
`scripts\build-steam-launcher.cmd` and add `scripts\play-foxhound.exe`; put the path to **your**
`game_scarlett_master.exe` into the launch options (or into `scripts\play-args.txt`, one argument a
line). Then turn on **Steam Input for Xbox/PlayStation controllers** and **Generic Gamepad
Configuration Support** in Steam's controller settings — a Stadia pad is a generic HID pad, and Steam
Input is what turns it into the virtual Xbox pad the title reads. **F1's MOUSE AND KEYBOARD
(`VICTORY_MNK=1`) turns the pad reader off altogether**, so switch it off in F1 for a controller.

**In the game**

- **F1** — the settings menu (arrow keys pick and change, Enter does it): DLSS, frame generation,
  frame rate cap, console profile, picture size and the main speed switches, saved to
  `victory-settings.txt` and applied at the next start ("SAVE AND RESTART NOW" / "SAVE AND CLOSE GAME").
- **F3** — the stats panel: frame rate and frame time, draws, GPU and submitting-thread load, copies,
  RAM and VRAM.
- Pads: XInput (Xbox), PlayStation 4/5 and generic HID pads. `victory.exe pads` shows which button
  number each one sends if a pad comes out wrong. In mouse-and-keyboard mode the keyboard stands in
  for the pad (see `bindings.ini`).

## What this fork brings

A tree of other people's work with a little on top — each fix measured, one switch at a time, on the
same card:

- **Draws no longer skipped on NVIDIA** (NVIDIA caps the view heap below what the title asks for).
- **Menus, loading screens and subtitles on Series S**, and **faces that move** (fxceless PRs 1189/927).
- **Water without dark blocks**: two of the title's water light programs are left out on 32-lane cards
  (no blocks and 30 fps instead of 25 on the first boat ride, with water that is darker and bluer);
  `WATER LIGHT` in F1 runs them again.
- **Memory compares moved to the card**, the **F1 menu** and the **F3 panel**, **DLSS** in place of the
  title's upscaler, the **frame rate line**, and the **screen kept awake** while a pad is in hand.
- **A base chosen by measurement**: the same rooms went from 15–17 frames a second to 26–30 at a
  higher resolution. Since 2026-11-26 the base is [foxhound](https://github.com/readmet3xt-lab/foxhound)
  (`docs/README-foxhound.md`, `docs/findings.md`), and since Round 21 the NVIDIA line's own tree.

What is known to be wrong is listed under [Known to be wrong here](#known-to-be-wrong-here) and in
foxhound's README (heat-haze pass left out, hitches in cutscenes).

## How to run it: launcher options

`scripts\play-nvidia.ps1` (the same script as `play-foxhound.ps1`) takes:

| Option | What |
|---|---|
| *(none)* | Series X profile, 2560x1440, DLSS Quality, no frame rate cap, frame generation ready but off |
| `-FrameGen`, `-FrameGenX 4` | frame generation on from the start, 2 to 6 frames shown for each one rendered |
| `-Dlss off` / `dlaa` / `balanced` / `performance` | the title's own upscaling, or another DLSS mode |
| `-Fps 60` | a frame rate cap (30 is the title's own) |
| `-SeriesS` | the Series S profile: 1280x720 inside, faster, softer |
| `-Res 1080to1440` / `4k` | scene at 1080p upscaled by the title / the stock 3840x2160 output |
| `-FrameGenReady` | frame generation made ready but off, so F1 can switch it while playing (costs frame rate) |
| `-FgType auto` / `dlss` / `fsr` | which frame generation (FSR 3's DLLs from `VICTORY_FIDELITYFX_DIR`) |
| `-Preload` | every shader and the pipelines of earlier runs made before the game starts, with a progress window (Skip/Esc to start at once) |
| `-Build diag` | the diagnostics build (slower; captures, timelines) |
| `-More @{VICTORY_X='1'}`, `-More VICTORY_X=1` | add or override any switch (the second form for Steam launch options and `play-args.txt`) |

The script reads F1 settings from `victory-settings.txt` in `VICTORY_HOME` when set, or in the
repository folder by default; rename that file to restore the script defaults. `scripts\fullscreen.ps1`
switches to full screen in another window, Alt+Enter toggles borderless full screen.

`Play-MyRig.cmd` (`scripts\play-rig.ps1`) checks the PC first (commit room, a left-behind game process,
core layout, the card's memory) and picks settings for it; `-Summary` turns a run's log into frame
rate, stalls and memory numbers. See `docs/rig-launcher.md`.

If the menu works but loading a scene closes the game, see
[docs/windows-memory.md](docs/windows-memory.md).

## How it works, and the findings

- [docs/README-foxhound.md](docs/README-foxhound.md): foxhound's own README (set-up by hand, warming up, switches).
- [docs/troubleshooting.md](docs/troubleshooting.md): common errors and what to do about them.
- [docs/architecture.md](docs/architecture.md): the layer's parts.
- [docs/findings.md](docs/findings.md): measurements behind the choices.
- [docs/dlss.md](docs/dlss.md): DLSS and frame generation.
- [docs/linux-proton.md](docs/linux-proton.md): building on Linux and first runs under Proton (experimental).
- [docs/fork-ray-tracing.md](docs/fork-ray-tracing.md): the title's ray tracing and the light estimate.
- [docs/crash-addresses.md](docs/crash-addresses.md): the stops seen most often, by address in `crashes.log`.
- [docs/asset-policy.md](docs/asset-policy.md): what may and may not be in this repository.

> **Reporting a problem?** Attach both logs from the run that went wrong: the play log (the newest
> `victory-nvidia-*.log` in `%LOCALAPPDATA%\victory\logs`, its path is printed at start on the line
> `Log: ...`) and `crashes.log` from `%LOCALAPPDATA%\VIctory\data\7952987A\`, plus which GPU, Windows
> version and release you used. Many errors already have an answer in
> [docs/troubleshooting.md](docs/troubleshooting.md).

> **This repository contains no game files, code or assets.** You need your own legally obtained copy
> of the title. It is not affiliated with or endorsed by the title's developer or publisher, nor by
> NVIDIA. See [docs/asset-policy.md](docs/asset-policy.md).

## Credits

A tree of other people's work with a little on top; the history is kept.

- **[foxhound](https://github.com/readmet3xt-lab/foxhound)** by readmet3xt-lab: the base of this fork
  since 2026-11-26, and through it:
- **[VIctory](https://github.com/Marvisak/VIctory)** by Marvisak and its contributors: the loader, the
  runtime services, the Direct3D 12 back end and the shader recompiler.
- **[fxceless/victory-fork](https://github.com/fxceless/victory-fork)**,
  **[avatarmanz/VIctory-7900XTX](https://github.com/avatarmanz/VIctory-7900XTX)**,
  **[codec-d/cool_fox](https://github.com/codec-d/cool_fox)**,
  **[DexNom/VIctory](https://github.com/DexNom/VIctory)**,
  **[Belobug/VIctory-Belobug-AMD](https://github.com/Belobug/VIctory-Belobug-AMD)** and the others
  foxhound's README names.
- **[trustno1-coder/VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA)**: the NVIDIA
  line and, since Round 21, the base of this branch.
- Everyone who sent pull requests to this fork before the move; that work is in the history, on the
  branch that was `main` until then.
- Testing save sharing (F1 > EXPORT SAVE / IMPORT SAVE) with their own saves, in
  [discussion #520](https://github.com/trustno1-coder/VIctory-NVIDIA/discussions/520):
  [DueTonight](https://github.com/DueTonight) and [mikan123pro](https://github.com/mikan123pro).
- NVIDIA Streamline, DLSS and Reflex are NVIDIA's; they are loaded at run time from a folder you supply.
- Much of this fork's code was written with [Claude Code](https://claude.com/claude-code).

## License

GPL-3.0-or-later, as VIctory and foxhound. See [LICENSE](LICENSE); the one file that is not covered is
named in [docs/asset-policy.md](docs/asset-policy.md).
