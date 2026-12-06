# Preset Switch Performance Benchmark — Quickshell / II

**Date:** 2026-12-05
**Shell:** Hyprland + Quickshell (`qs -c ii`), two monitors (HDMI-A-1 + eDP-1), instrumented build
**Presets:** Bang, Cerrote Sete, Power2, Formula Uno
**Scope:** RAM, CPU, freezes and per-module load during preset swaps, in normal mode and with the shell's edit mode open.

---

## 1. Executive summary

- A preset swap takes **1.5–3.4 s** from the IPC call until the shell marks itself fully settled (`ii-preset-settled`). Mean: **2.43 s** (command) / **2.47 s** (edit mode).
- The two heavy presets are **Cerrote Sete (3.1–3.4 s)** and **Power2 (2.8–3.1 s)**. **Bang** and **Formula Uno** are cheap (~1.5–1.7 s) when they do not rebuild the bar/island/top-layer layout.
- The perceived lag is **not CPU saturation**. During the largest GUI freezes (0.7–1.5 s) the QML/main thread consumes **~0 CPU jiffies**: it is blocked in synchronous waits, most plausibly panel-window creation / first-frame and compositor round trips. Main-thread CPU over a whole 8 s observation window is only ~1.1 s; the longest *contiguous CPU-busy* stretch is 10–80 ms.
- Roughly **1.5–1.7 s of every swap is fixed staging overhead** (`PresetTransition`: bar slide-out ~400 ms, 2 quiet-tick settle wait, 460 ms widget cascade hold, 460 ms bar slide-in hold), even when the target preset changes almost nothing (Formula Uno: 1.62 s with **zero** panels rebuilt).
- The biggest variable-cost modules are the panels created during the swap: **TopLayer.qml (avg 233 ms/load)**, **WrappedFrame.qml (176 ms)**, **ControlCenter.qml (172 ms)**, **NotificationPopup.qml (148 ms)**, **DynamicIsland.qml (149 ms)**, **Bar.qml (135 ms)**, **PhoneCallPopup.qml (108 ms)**. Their creation lines up in time with the worst heartbeat gaps.
- Config application is the second cost centre: 84 top-level sections per swap, mean **313 ms**. **bar (~108 ms)**, **background (~83 ms)** and **dock (~82 ms)** are ~55 % of all config work.
- **The colour script is not a culprit.** All 16 swaps hit the palette cache: cached palette handoff **31–41 ms**, preset merge **105–120 ms**. The detached full theming pass runs *after* the transition is over (niced, outside the shell process tree): 0.96–1.6 s wall in situ, but only **0.16 s wall / 0.10 s CPU / 8 MB RSS** when measured in isolation. A cold `--colors-only` (matugen) pass measured **0.14 s wall / 0.11 s CPU / 7 MB RSS**.
- **Edit mode is not dramatically worse on average** (2.47 s vs 2.43 s settle) but it raises the ceiling: worst freeze **1542 ms** vs 1189 ms, and peak memory grows more (**+52 MB RSS / +38 MB PSS mean** vs +37 / +23 MB). It also changes shell behaviour: the shell dropped edit mode during some applies and had to be reopened on 3 of 8 switches.

---

## 2. Method

### 2.1 Setup
1. Quickshell was restarted cleanly (`killall -9 qs` → `qs -c ii`) before the benchmark.
2. Temporary, clearly marked instrumentation was added to the shell and preset script to emit `BENCH` records with `Date.now()` (QML) / nanosecond epoch (shell script):
   - `shell.qml`: 16 ms GUI-thread heartbeat; logs gaps > 40 ms.
   - `panelFamilies/PanelLoader.qml`: one record per panel creation slot (`BENCH panel <t> <file> <priority>`).
   - `modules/common/PanelSchedule.qml`: hold transitions and queue-empty mark.
   - `modules/common/Config.qml`: per-section assignment cost (84 top-level sections per apply).
   - `services/PresetTransition.qml`: `begin`, phase changes, `applied`, `finish`.
   - `GlobalStates.qml`: edit-mode open/close.
   - `scripts/presets.sh`: `load-start`, `merge-done`, `colors-start`, cache hit/miss, `colors-settled-wait-done`, `colors-full-done`.
   - Note: this build emits `console.log` to a non-captured stream; all probes use `console.info`.
3. A Python orchestrator sampled, at 10 ms: `/proc/<qs>/task/<qs>/stat` CPU jiffies and the mtimes of `config.json`, `colors.json`, `ii-preset-settled`; at ~15 ms: shell RSS, PSS (`smaps_rollup`), and transient children (RSS/CPU/cmdline).
4. Each switch: IPC `presetStore apply <name>` → wait for `ii-preset-settled` → **5 s idle** → next preset. Two full cycles per mode (8 switches), then the same with `editMode open` issued before every switch (8 switches). **16 switches total.**

### 2.2 Definitions
- **Settle time** — IPC call issued → `ii-preset-settled` touched by `PresetTransition._finish()` (full load, including the bar sliding back in).
- **Transition time** — QML `begin` → `finish` (same interval, measured inside the engine).
- **Module load time** — one panel's creation slot: gap to the next panel grant (or `panels-empty`) minus the 8 ms scheduler tick. This covers QML compilation + object tree construction + window setup for that panel. It is a proxy, not a first-frame-present timestamp.
- **Freeze (heartbeat gap)** — a QML timer tick arriving > 40 ms late; "excess" = Σ(gap − 16 ms) inside the window. Only gaps > 40 ms are logged, so this is a lower bound on lost ticks.
- **CPU stall check** — main-thread jiffies sampled during each large gap, using the same method as `scripts/diagnostics/tab_open_stall.py`.

### 2.3 Caveats
- Timestamps in QML logs have millisecond resolution; the shell script marks have nanosecond resolution.
- Colour results reflect a **warm palette cache** (all 16 cache hits). Cold paths were measured separately, in isolation, not during a switch.
- Only two cycles per preset; treat small differences (< ~10 %) as noise.
- All instrumentation was removed afterwards, Quickshell restarted clean, and `git status` is clean.

Raw data: `/tmp/opencode/ii-bench/` (`data/events-*.jsonl`, `data/switches.json`, `data/fast-*.json`, `data/slow-*.json`, `logs/qslog-final.qslog`, `logs/shell-final.log`).

---

## 3. All switches

| Mode | Preset | Cycle | Settle (ms) | Transition (ms) | Config (ms) | Panels (ms) | Max freeze (ms) | Freeze excess (ms) | ΔRSS (MB) | ΔPSS (MB) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| command | Bang | 0 | 2643 | 2611 | 327 | 694 | 733 | 1546 | +58 | +25 |
| command | Cerrote Sete | 0 | 2989 | 2957 | 373 | 561 | 886 | 1850 | +69 | +50 |
| command | Power2 | 0 | 3007 | 2974 | 548 | 580 | 957 | 1825 | +51 | +32 |
| command | Formula Uno | 0 | 1654 | 1624 | 137 | 0 | 237 | 362 | +9 | -6 |
| command | Bang | 1 | 1532 | 1502 | 119 | 0 | 215 | 284 | +22 | +17 |
| command | Cerrote Sete | 1 | 3105 | 3072 | 438 | 591 | 995 | 1964 | +100 | +89 |
| command | Power2 | 1 | 2845 | 2807 | 418 | 760 | 1189 | 1596 | +14 | -6 |
| command | Formula Uno | 1 | 1676 | 1637 | 138 | 0 | 259 | 317 | -27 | -16 |
| edit | Bang | 0 | 1711 | 1673 | 146 | 0 | 300 | 374 | +42 | +35 |
| edit | Cerrote Sete | 0 | 3440 | 3412 | 505 | 581 | 1542 | 2213 | +116 | +107 |
| edit | Power2 | 0 | 3086 | 3056 | 462 | 652 | 1198 | 1757 | +32 | +4 |
| edit | Formula Uno | 0 | 1685 | 1652 | 140 | 0 | 160 | 423 | +36 | +24 |
| edit | Bang | 1 | 1686 | 1657 | 144 | 0 | 254 | 341 | +15 | +5 |
| edit | Cerrote Sete | 1 | 3411 | 3376 | 520 | 619 | 1101 | 2164 | +123 | +113 |
| edit | Power2 | 1 | 3012 | 2980 | 460 | 885 | 920 | 1814 | +37 | -1 |
| edit | Formula Uno | 1 | 1712 | 1679 | 141 | 0 | 168 | 383 | +20 | +13 |

ΔRSS / ΔPSS are peak-minus-baseline for the **shell process**; child RSS is reported separately below.

---

## 4. Preset comparison (both modes pooled)

| Preset | Median settle | Median config | Median panel load | Median max freeze | What changes |
|---|---:|---:|---:|---:|---|
| Bang | 1.70 s | 145 ms | 0 ms (2 of 4 swaps) | 277 ms | Often same layout → cheap; one swap rebuilt TopLayer/WrappedFrame |
| Cerrote Sete | 3.26 s | 472 ms | 586 ms | 1048 ms | Bar + island + control center + both sidebars rebuilt |
| Power2 | 3.01 s | 461 ms | 706 ms | 1073 ms | TopLayer + wrapped frame + popups rebuilt |
| Formula Uno | 1.68 s | 139 ms | 0 ms | 202 ms | Layout already close to target → no panel rebuild |

The 1.5–1.6 s floor for "no panel work" is the staged transition itself (see §7).

---

## 5. Normal mode vs edit mode

| Metric (mean) | Command | Edit mode open |
|---|---:|---:|
| Settle time | 2431 ms | 2468 ms |
| QML begin → finish | 2398 ms | 2436 ms |
| Config work | 312 ms | 315 ms |
| Panel load | 398 ms | 342 ms |
| Max heartbeat gap | 684 ms | 705 ms |
| Worst heartbeat gap | 1189 ms | **1542 ms** |
| Total freeze excess | 1218 ms | 1184 ms |
| Peak ΔRSS | +37 MB | **+52 MB** |
| Peak ΔPSS | +23 MB | **+38 MB** |
| Transient child RSS peak | +152 MB | +155 MB |

**Reading:** edit mode does not make every swap slower, but it raises the worst case and the memory high-water mark. The editor's chrome, preview surfaces and drawer are already instantiated, so fewer panels need to be *created* in some swaps (lower panel-load mean), yet the largest single freeze grows by ~350 ms.

An `editMode open` IPC was issued before every edit-mode switch (round trip 26–50 ms). Only 3 of those 8 calls produced a new `editmode open` record — the shell itself cleared edit mode during some applies and it had to be reopened. That internal close is part of the observed real-world behaviour.

---

## 6. Per-module load times

Derived from consecutive panel-creation slots (8 ms scheduler tick removed). `n` = number of times that panel was rebuilt across the 16 swaps.

| Panel / module | n | Total (ms) | Avg per load (ms) | Worst (ms) |
|---|---:|---:|---:|---:|
| `TopLayer.qml` | 5 | 1164 | **232.8** | 268 |
| `WrappedFrame.qml` | 5 | 882 | **176.4** | 361 |
| `NotificationPopup.qml` | 5 | 738 | 147.6 | 300 |
| `ControlCenter.qml` | 4 | 687 | 171.8 | 204 |
| `DynamicIsland.qml` | 4 | 597 | 149.2 | **277** |
| `PhoneCallPopup.qml` | 5 | 541 | 108.2 | 155 |
| `Bar.qml` | 4 | 541 | 135.2 | 173 |
| `SidebarDashboard.qml` | 4 | 271 | 67.8 | 100 |
| `SidebarPolicies.qml` | 4 | 256 | 64.0 | 72 |
| `ModeFlashPopup.qml` | 5 | 239 | 47.8 | 158 |
| `BluetoothConnectionPopup.qml` | 5 | 7 | 1.4 | 5 |

Only 12 distinct panels are rebuilt per swap at most (0 for Bang/Formula Uno in most cycles). Each rebuild is synchronous on the GUI thread; the long heartbeat gaps cluster exactly around these grants. Example — command/Bang cycle 0 (times relative to `begin`):

```
   0 ms  phase colors
 405 ms  PanelSchedule.hold = true
 735 ms  PanelSchedule.hold = false
 743 ms  config sections done (327 ms of work)
1016 ms  TopLayer.qml granted      → heartbeat gap 733 ms
1225 ms  WrappedFrame.qml granted  → heartbeat gap 505 ms
1562 ms  NotificationPopup.qml granted, applyFinished
1968 ms  phase widgets
2284 ms  phase bar
2611 ms  finish
```

### Config sections (84 sections applied per swap)

| Section | Total across 16 swaps (ms) | Avg per swap (ms) | Worst (ms) |
|---|---:|---:|---:|
| `bar` | 1735 | **108.4** | 221 |
| `background` | 1326 | 82.9 | 149 |
| `dock` | 1317 | 82.3 | 181 |
| `sidebar` | 265 | 16.6 | 35 |
| `appearance` | 219 | 13.7 | 21 |
| all others (79 sections) | ~500 | ~1–4 each | ≤11 |

`bar + background + dock` = ~55 % of all config-assignment time. The sections are already staged across frames (frame budget), so their cost is spread, but bar/dock/background are the ones worth auditing first.

---

## 7. Where the time actually goes

A representative heavy swap (Cerrote Sete, edit mode, cycle 0) is **3.44 s** end-to-end; the phase breakdown from QML is typical:

| Phase | Relative time | Meaning |
|---|---:|---|
| `colors` start | 0 ms | bar/dock slide off; config staged while held |
| config landed + panels built | ~0.4–2.0 s | hold, 84 config sections, 4–7 panel rebuilds; all big freezes here |
| `widgets` | ~2.7 s | background widget cascade (fixed ~460 ms hold + settling) |
| `bar` | ~3.0 s | bar/dock slide back in (fixed ~460 ms hold) |
| `finish` | ~3.41 s | `ii-preset-settled` touched |

For a light swap (Formula Uno) the same fixed phases take **1.62 s** with no config-heavy sections and no panels. Therefore:

1. **Fixed staging floor ≈ 1.5–1.7 s.** This dominates cheap presets and is ~50 % of heavy ones. It is intentional (the shell hides motion while the GUI thread is busy), so cutting it means accepting visible stalls elsewhere.
2. **Variable cost ≈ 1.4–1.7 s** for the heavy presets: ~0.3–0.5 s config + ~0.55–0.9 s panel creation + settle polling.

### Freeze character

- Heartbeat gaps: 160–1542 ms, mean ~0.7 s per swap; total lost ticks ~1.2 s per swap.
- Sampling `/proc/<pid>/task/<pid>/stat` during the largest gaps shows **0 jiffies consumed** — the GUI thread is asleep/blocked, not spinning.
- Longest contiguous CPU-busy stretch is only 10–80 ms (peak 50 ms-window ratio 0.6–1.2).
- **Interpretation:** the stutter is caused by synchronous blocking work during panel/window creation and first-frame presentation (layer-surface map/unmap, compositor round trips, synchronous file reads), not by the colour pipeline or by sustained CPU load.

### RAM / CPU

- Shell RSS baseline ~1.35–1.45 GB, PSS ~1.0–1.1 GB. Peak during heavy swaps: **+50–125 MB RSS**, **+50–113 MB PSS**; light swaps ~±10–40 MB. Memory drops back near baseline after the swap (GC is explicitly run in the hold).
- Transient child RSS peaks **+150–270 MB** per swap (mostly `magick` resizing the preset wallpaper to 3840 px at 40–107 MB, plus Python helpers: `presets_helper.py merge` ~20 MB, `preset_store.py links` ~30 MB). These processes are short-lived and niced/detached.
- Main-thread CPU over the 8 s window: 0.57–1.62 s (mean ~1.1 s), i.e. ~14 % of wall time averaged over the 5 s idle gap. During the ~3 s transition itself it is ~35–50 %.

---

## 8. Does the colour script weigh?

**No — not in the observed scenario, and by design it is kept off the critical path.**

- `presets.sh apply_colors` removes the settled flag, writes a token, computes a cache key and copies the cached `colors.json` into place: **31–41 ms** for all 16 swaps (cache hit = 1 every time). The shell sees the new palette immediately.
- Preset script work before that (`compat` + `merge` + backup + wallpaper bundling): **105–120 ms**, entirely in a child process.
- The expensive full pass (`switchwall.sh --noswitch`, KDE/GTK/Discord/browser theming) is deliberately started in a background subshell that **waits for `ii-preset-settled`** before running. It measured 0.96–1.60 s wall in situ — *after* the swap is already complete — and is niced (`nice -n 10 ionice -c3`) and reparented away from the shell.
- Isolated measurements of the two colour paths on this machine:

| Command | Wall | User CPU | Sys CPU | Max RSS |
|---|---:|---:|---:|---:|
| `switchwall.sh --colors-only --noswitch` (cold palette / matugen path) | 0.14 s | 0.11 s | 0.04 s | 7.2 MB |
| `switchwall.sh --noswitch` (full app theming) | 0.16 s | 0.10 s | 0.07 s | 7.9 MB |

**Caveat:** all live swaps hit the palette cache. A genuinely cold palette (cache miss) would add roughly the ~0.14 s isolated `--colors-only` pass while the transition is waiting, and would write a new cache entry. Even then it is an order of magnitude smaller than the panel/config cost.

---

## 9. Verdict — biggest culprits, ranked

1. **Fixed transition staging (≈1.5–1.7 s floor)** — `PresetTransition` bar-out (~400 ms), settle polling, 460 ms widget hold, 460 ms bar-in hold. This is what makes even a no-op preset feel slow. Trade-off is deliberate: removing it puts the real stalls back into the animation.
2. **Panel rebuilds on the GUI thread (~0.55–0.9 s per heavy swap, with 0.7–1.5 s blocking freezes)** — worst offenders `TopLayer.qml`, `WrappedFrame.qml`, `ControlCenter.qml`, `DynamicIsland.qml`, `NotificationPopup.qml`, `Bar.qml`. Because the thread consumes ~0 CPU during the worst gaps, the fix direction is fewer synchronous window maps / first frames (reuse, pre-warm, or defer creation), not micro-optimising QML expressions.
3. **Config sections (`bar`, `background`, `dock`)** — 313 ms average, 55 % in those three sections. Already staged per frame; reducing binding fan-out on those three is the next win.
4. **Edit mode** — modest average impact, but it raises the worst freeze (1542 ms) and memory (+52 MB RSS peak). Worth testing separately if the goal is worst-case guarantees.
5. **Colour script** — not a culprit. Cached palette handoff 31–41 ms; full pass runs after settle; isolated cost 0.14–0.16 s / ≤8 MB. Do not optimise this before items 1–3.

**Bottom line:** unless the goal is to remove the deliberate staging delay, the lag users feel on Cerrote Sete / Power2 is dominated by synchronous panel/window creation and the `bar`/`background`/`dock` config sections — not by the colour pipeline, and not by sustained CPU usage.

---

## 10. Reproduction notes

- Instrumentation, orchestrator and analyser were kept under `/tmp/opencode/ii-bench/` (`run_benchmark.py`, `analyze.py`, `restart.sh`). They are not part of the repository.
- To repeat: re-apply the probe edits from the backups in `/tmp/opencode/ii-bench/backups/`, clear `~/.cache/quickshell/qmlcache`, restart `qs -c ii`, run the orchestrator, then restore the backups. Restore was completed and verified (`git status` empty) for this run.
