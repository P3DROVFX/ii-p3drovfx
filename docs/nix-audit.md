# Nix flake audit: ii-p3drovfx

Scope: `flake.nix`, `flake.lock`, and the Home Manager module the flake defines,
on branch `claude/gifted-easley-171794` (worktree `gifted-easley-171794`).
Audited at `07fcb61ea`; fixes in `be11be2fb` (flake), docs in `f9565065f`.
Nothing pushed; no PR touched.

Status key:

- **PASS**: verified as stated.
- **FAIL (fixed)**: defect found and fixed in a commit on this branch.
- **FAIL (open)**: defect found, not fixed (reason given).
- **NOT RUN**: not run (reason given).

Tools: nix 2.35.6, nixpkgs `23bf3288` (nixos-unstable, 2026-12-16),
home-manager `1292bd7a`, qmllint 6.12.0, python 3.14.10.

## Summary

| Result | Count |
|---|---|
| PASS | 49 |
| FAIL (fixed) | 11 |
| FAIL (open) | 2 |
| NOT RUN | 2 |
| **Total** | **64** |

Commits made in this audit:

- `09461800c` docs: add the Nix flake audit checklist (written before any item ran)
- `be11be2fb` fix(flake): make the package and module work on NixOS
- `f9565065f` docs: document the Nix install, sync policy and known limitations

The fix commit holds every flake change; the fixes share one commit because they
all touch `flake.nix`. Each is listed under its item below.

The first defect found by running the flake was the most serious: **the shell did
not load at all** (G2). Before the fixes it reported `Failed to load configuration`
(`module "Qt5Compat.GraphicalEffects" is not installed`).

## A. Maintainer blockers

**A1. Config named `ii`. PASS.** Every `qs -c` / `qs -p` call in the repo:

```
grep -rnoE 'qs (-c|-p) ...' .  →  all 'qs -c ii', 'qs -c $qsConfig' (= ii), or 'qs -p "$FM"' (a path)
hl.env("qsConfig", "ii")   # dots/.config/hypr/hyprland/variables.lua:5
```

Only `qs -c imi` appears, and only in `translations/*.json` strings (display text,
never executed). Observed, not changed: stale string. The installed path is
`~/.config/quickshell/ii` (`configDir` in the module); with it installed,
`qs -c ii ipc show` lists targets and `qs -c ii ipc call panelFamily list` returns
`ii tablet waffle` (G2).

**A2. Copy, not link; state kept; foreign directory refused. PASS.** Sync battery
D1–D15 (section D). The module passes the store path to the sync script, which copies.

**A3. Runtime binaries and Python imports in the deps. FAIL (fixed).** Before the fix
the deps omitted tools the QML/scripts call directly: `pkill`, `pgrep`, `pidof`, `ps`
(procps); `xdg-open` (xdg-utils); `gio`, `gsettings` (glib); `fc-list` (fontconfig);
`trans` (translate-shell); `ffprobe` (ffmpeg); `file`; `flock` (util-linux); and the
Python modules `materialyoucolor`, `numpy`, `cv2`, `psutil`, `loguru`, `mutagen`,
`google.auth`, `requests`, `ytmusicapi`, `setproctitle`, `click`, `tqdm`, `sass`,
`pywayland`, `cairo`. The colour generator runs `$venv/bin/python3` and skipped
silently without a venv (`switchwall.sh:417`). Added to `runtimeDeps` and
`pythonEnv`, with a venv link (`ii-p3drovfx-venv`).

Still not installed, on purpose, and listed in `docs/nix.md`: Hyprland (`hyprctl`,
`hyprmon`), systemd (`busctl`, `resolvectl`, `udevadm`, `systemctl`), polkit
(`pkexec`), pipewire (`pactl`), NetworkManager, `kde-material-you-colors` (not in
nixpkgs), and the optional tier (`docker`, `adb`, `khal`, `warp-cli`, ...).

**A4. rounded-polygon-qmljs pin and lock. PASS.**

```
git ls-files -s .../widgets/shapes  →  160000 e31ec4cb4ebf6a46b267f5c42eabf6874916fa16
flake.nix:19  github:end-4/rounded-polygon-qmljs/e31ec4cb4ebf6a46b267f5c42eabf6874916fa16
flake.lock    "rev": "e31ec4cb4ebf6a46b267f5c42eabf6874916fa16"
git ls-files -s flake.lock  →  100644 (committed in 07fcb61ea)
```

**A5. No mainProgram. PASS.** `grep -rn mainProgram flake.nix docs/nix.md` returns nothing.

**A6. Only the three `.active-*` links removed. PASS.** The repo has 47 symlinks
under `dots/.config/quickshell/ii` (`git ls-files -s | awk '$1=="120000"'`). Only
`apps/settingsApp/.active-{branch,commit,fork}` dangle (`../../.active-*` do not
exist in git). The package removes those three. The build now also fails on any
other dangling link (`find "$shellDir" -xtype l` must be empty):

```
result: dangling=0   links in output=44 (47 − 3)
```

## B. Flake evaluation and lint

**B1. `nix flake check` x86_64-linux. PASS.** Before fixes: `all checks passed!`.
After fixes (`check3.log`): `CHECK_EXIT=0`, with only the dirty-tree notice
(now gone after commit).

**B2. aarch64-linux. NOT RUN (build); dry-run PASS.**
`nix build .#packages.aarch64-linux.default --dry-run` → one derivation to build,
45 paths to fetch; exit 0. A real build fails:

```
nix build .#packages.aarch64-linux.default --no-link
  Reason: platform mismatch  Required system: 'aarch64-linux'  Current system: 'x86_64-linux'
```

Not feasible here: no binfmt/qemu for aarch64 (`/proc/sys/fs/binfmt_misc` has no
entry) and no aarch64 builder. The package only copies files, so it should build
on aarch64; this is unverified.

**B3. `nix flake show --all-systems`. PASS.** Lists `checks`, `formatter`,
`homeModules` (as `unknown`: a function), `packages` for both systems.

**B4. alejandra. PASS.** `nix run nixpkgs#alejandra -- --check flake.nix` →
"Your code complies with the Alejandra style." (exit 0).

**B5. statix and deadnix. FAIL (fixed).** Before: statix `manual_inherit_from`
(`lib = nixpkgs.lib`) and `repeated_keys` (`home.username`/`home.homeDirectory`
written as separate assignments in the check); deadnix `finalAttrs` unused.
Fixed: `inherit (nixpkgs) lib`, one `home = {...}` attrset, plain attrset for the
derivation. After: `statix check flake.nix` → 0 warnings (exit 0);
`deadnix --fail flake.nix` → exit 0, no output.

**B6. `nix flake metadata`; lock drift. PASS.** `nix flake metadata` lists all three
locked inputs; `flake.lock` unchanged by any command (`git status --short flake.lock`
empty). The lock is current.

**B7. `nix build --rebuild`. PASS.** `nix build .#default --rebuild` → exit 0, no
non-determinism report. Output `/nix/store/c1pv3l2i…-ii-p3drovfx-f956506`.

**B8. Closure. PASS.** `nix path-info -rsh .#default` → `89.6 MiB`.

## C. Package contents

**C1. Output equals the tree minus removed links. PASS.** `diff -rq
dots/.config/quickshell/ii $out/share/ii` differs only by the intended changes: the
three links (missing), the shapes submodule (replaced by the pinned input), and the
shebang line rewrites in 9 scripts (C4). Count: 6003 tracked entries in
`dots/.config/quickshell/ii` (`git ls-files`, excluding the shapes gitlink), minus
the 3 removed links, plus 20 shapes files from the pinned input = 6020, which is
the output manifest's count.

**C2. No secrets, state or personal paths. PASS.** `find` for `.env`, `*.key`,
`*.pem`, `.active-*`, state files: none (only code named `*token*`). `grep -rIl
'/home/m_uvex\|nbraso1996\|hi@muvex'` over the output: no hits. A secret-pattern
scan (`ya29.`, `AIza…`, `ghp_…`, `sk-…`) hits only test fixtures and a prefix check
in three Python files (`google_config.py:89`, `test_presets_helper.py`, `test_google_config.py`).

**C3. No store paths leaking into scripts. PASS.** `grep -rIl /nix/store` over the output: none.

**C4. Shebangs. FAIL (fixed).** Before: 8 files with `#!/bin/bash` and one with
`#!/usr/bin/python3 -I`, neither of which exists on NixOS. Fixed in `installPhase`
(`fixShebangs`): `#!/usr/bin/env bash`, `#!/usr/bin/env -S python3 -I`. After: no line-1
absolute interpreter in the output; the remaining `#!/bin/bash` text is inside a
heredoc in `switchwall.sh` (lines 308, 324), not a shebang. `dontPatchShebangs = true`
stays: the `/usr/bin/env` shebangs are portable and the output keeps no store paths.

**C5. Shapes replaced; ShapeCanvas.qml present. PASS.** `test -f .../shapes/ShapeCanvas.qml` ok.

**C6. Manifest lists exactly the shipped files. PASS.**
`diff <(find . -mindepth 1 \( -type f -o -type l \) | sort) share/ii-manifest.txt` → no difference (6020 = 6020).

**C7. Source fileset excludes unrelated files. PASS.** `nix eval --raw
.#packages.x86_64-linux.default.src` → store source with `dots/.config/quickshell`
only: 5956 files; no hypr, CI or setup files.

## D. Sync script (scratch HOME, `dtest.sh`)

Each case runs in its own `mktemp -d` under the scratchpad; only that directory is
removed. Baseline run is the pre-fix script (`d-baseline.log`); final run is the
fixed script (`d-final.log`).

**D1. Fresh install. FAIL (fixed).** Matches the package tree, but executable bits
were lost (`D1b`): the package had 1413 executable files, the install 0. Cause:
`cp --no-preserve=mode` in the package and the sync. Fixed: `cp --preserve=mode`,
then `chmod -R u+w` on the copy. Final: `exec bits kept (1413 files)`, `copied files
and dirs are owner-writable`.

**D2. Second run idempotent. PASS.** No change in content and no output. Verified
in the HM activation too: names, sizes, modes, and contents unchanged on a second
activation.

**D3. Upgrade with a changed shipped file. PASS.**

**D4. Upstream-removed file deleted; runtime kept. PASS.**

**D5. Locally edited shipped file. PASS (policy decided and documented).** Policy:
shipped files are restored to the package version on every switch; local edits to
them are not kept (`docs/nix.md`). The baseline restored silently; the fixed script
also names each restored file in its output (`D5b`, an addition, not a fix).

**D6. Destination is a store link. PASS.** Replaced by a writable copy (baseline too).

**D7. Destination is a plain file. PASS.** Refused, rc=1, file kept.

**D8. Parent directories missing. PASS.**

**D9. Foreign directory. PASS.** Refused, rc=1, nothing written, and the message is
`… already exists and was not installed by Nix.` The fixed script also accepts an
empty directory (`D9c`): nothing to lose.

**D10. Dangling symlink at dest. FAIL (fixed).** Baseline refused but with a raw
`mkdir: File exists` error. Fixed: `ii-p3drovfx: … is a link to nothing. Remove it …`,
rc=1, link left alone.

**D11. Names with spaces and unicode. PASS.** Removed upstream, and deleted.

**D12. Copied files writable. PASS.**

**D13. Manifest. FAIL (fixed) for the empty-manifest case.** Missing manifest: refused
before any write (PASS). Empty manifest (`: > manifest`): baseline exited 0 and
deleted the previous install's shipped files (`dest changed=yes`), a data-loss
path. Fixed: refused before any write (rc=1). Truncated recorded state: runtime kept,
install completes (PASS). Missing recorded state with a populated dest: refused
(PASS).

**D14. Interrupted run. PASS.** Killed mid-copy (`kill -9` at 0.05 s), re-run converges
to the package with no leftover file.

**D15. `DRY_RUN_CMD`. PASS.** The sync itself, and the HM path with `DRY_RUN=1`
(section E4), leave the filesystem untouched.

Final battery: `SUMMARY pass=24 fail=0` (`d-final.log`, against the final
package). The fixed script also adds the empty-directory rule and atomic state write.

## E. Home Manager module

Evaluated with `builtins.getFlake` and `homeManagerConfiguration`.

**E1. `enable = false` / `true`. PASS.** Off: 6 packages (HM's own), no ii
activations. On: 44 packages and both activations.

**E2. `package` and `quickshell` overrides. PASS.** Second generation with
`package = <pkg2>` installed the extra file; rolling back to generation 1 removed it
(K2). `quickshell = pkgs.hello` evaluates and the wrapper `quickshell-ii` is in
`home.packages`.

**E3. `home.packages`. FAIL (fixed).** Before: `quickshell` unwrapped (no Qt QML
modules on its import path) and no base utilities, procps, glib, xdg-utils,
translate-shell, ffmpeg or the Python packages. After: `quickshell-ii` (wrapper with
`QML2_IMPORT_PATH`) plus the full `runtimeDeps` (44 packages, checked by
`home-manager-path/bin`, F3).

**E4. Activation ordering and `DRY_RUN_CMD`. PASS.** Both entries are
`entryAfter ["writeBoundary"]` (verified on the evaluated config). `DRY_RUN=1`
activation (`e8dry`): output shows `…ii-p3drovfx-sync … /home/…/quickshell/ii` and
`…ii-p3drovfx-venv …`, and nothing under `.config/quickshell` is written. (A first
attempt set `DRY_RUN_CMD=echo` directly; the activation script overwrote it and
ran the sync: a test error, discarded, rerun with the documented `DRY_RUN=1`.)

**E5. Re-activation idempotent. PASS.** Second and third activations: names, sizes,
modes, and contents unchanged; exit 0.

**E6. `xdg.configHome` / `xdg.stateHome` override. PASS.** With
`xdg.configHome = "/home/test/cfg"` and `xdg.stateHome = "/home/test/st"`:
sync to `/home/test/cfg/quickshell/ii`, venv link to `/home/test/st/quickshell/.venv`.

**E7. Home Manager release vs nixpkgs. PASS.** HM pinned to `1292bd7a` with
`inputs.nixpkgs.follows = "nixpkgs"`; `hm.config.warnings` is `[]` (no release
mismatch warning).

**E8. Full activation. PASS (scope: scratch HOME, not a VM or container).** Built the
activation package and ran `activate` with `HOME` set to a mktemp directory (its path
baked in as `homeDirectory`). Output: `Activating iiP3drovfxInstall`,
`Activating iiP3drovfxVenv`, exit 0, 25 entries under `~/.config/quickshell/ii`,
the venv link. Second activation: unchanged (E5). The shell itself ran from that
install (G2). No NixOS VM test was run.

**E9. NixOS module needed? PASS (decision, documented).** Not needed: the shell has
no system-level service, so a NixOS module would only duplicate the Home Manager
one. Nothing is declared at system level; `docs/nix.md` says so. Gap noted: Hyprland
and the system stacks are not declared by either module.

## F. Runtime dependencies and version

**F1. nixpkgs Quickshell vs `scripts/quickshell-build`. PASS (mismatch documented).**
`scripts/quickshell-build/qs-build.sh` pins upstream commit
`9b0f339b19057f4731bf3b48293307d7ef241671` (git master, not a tag). nixpkgs carries
Quickshell `0.3.2`. The shell loads and runs on 0.3.2 (G2). The mismatch is stated
in `docs/nix.md` and the module's `quickshell` option.

**F2. Patches 0001–0019 missing in stock Quickshell. PASS (documented fallbacks).**
None of the 19 patches is in nixpkgs. The config reads several of them through
probes or fallbacks: `WlrExclusiveZone` falls back to strip windows
(`PanelSchedule.hasWlrCornerSurface`), and `Quickshell.holdProcesses` is ignored on
stock Quickshell (per `0014`'s own README note). The shell loaded without errors
on 0.3.2. I did not verify each patch's dependent code path one by one; the claim
rests on the loading and IPC run.

**F3. Each tool installed and runs. PASS.** Each runs `--version` or `--help` from
`/nix/store/…-home-manager-path/bin`: which, fd, git, zip, unzip, bluetoothctl,
python3, bc, cava, cliphist, brightnessctl, ddcutil, curl, wget, jq, playerctl,
xdg-user-dirs-update, wl-paste, wl-copy, matugen, identify, hyprpicker, qalc, upower,
trans, ffprobe, pkill, pgrep, ps, gio, gsettings, xdg-open, xdg-mime, fc-list, file,
flock, setsid, rfkill. `cliphist` and `xdg-user-dirs-update` print a usage error to
`--version` but run.

**F4. Python imports under the packaged python3. PASS.** `gi`, `dbus`, `PIL`,
`materialyoucolor`, `numpy`, `cv2`, `psutil`, `loguru`, `mutagen`, `google.auth`,
`requests`, `ytmusicapi`, `setproctitle`, `click`, `tqdm`, `sass`, `pywayland`,
`cairo`: ok with `python3` and with `python3 -I`.

## G. Runtime QML

**G1. qmllint. FAIL (open; pre-existing, not in this change).** `find . -name '*.qml'
| xargs qmllint -I .` over 3980 files. Real errors: 17 `syntax.duplicate-ids` in
`TopLayerPanel.qml`, `BatteryIndicator.qml` (bar and vertical bar), `Stopwatch.qml`,
`PresetsTab.qml`, `DesktopShortcutContextDialog.qml`, `PlayerVolumeIndicator.qml`,
`VolumeIndicator.qml`. They may be legal scoping (inline components) that qmllint
does not model; the runtime run (G2) loaded these files without error. Not fixed:
upstream code, outside the flake. The ~211k other diagnostics are "not found" from
missing import paths and are not real errors.

**G2. Headless compositor, shell loads, IPC. FAIL (fixed) before, PASS after.**
Setup: a throwaway HOME and `XDG_RUNTIME_DIR`; the sync installed the shell into the
HOME; `sway` (nixpkgs 1.12, unwrapped binary) with `WLR_BACKENDS=headless
WLR_RENDERER=pixman LIBSEAT_BACKEND=noop`. Hyprland was not used: this build has no
headless backend and would open the user's DRM nodes.

Before the fix, `qs -c ii` (the flake's Home Manager profile):

```
ERROR: Failed to load configuration
ERROR: caused by @services/LyricsService.qml[9:1]: module "Qt5Compat.GraphicalEffects" is not installed
```

After the fix (`mkQuickshell` adds the kdePackages QML modules to `QML2_IMPORT_PATH`):

```
INFO: Configuration Loaded
```

IPC (`qs -c ii ipc call …`): `panelFamily list` → `ii tablet waffle`;
`sidebarRight toggle`, `welcome open`, `sidebarRight close` → rc 0. (`ipc call
sidebarRight status` → "Function not found": no such function, my call.)

Remaining log lines are environmental, not QML errors: no Hyprland
(`HYPRLAND_INSTANCE_SIGNATURE` unset; `JSON.parse` in `HyprlandData` as `hyprctl`
output is empty), no pipewire, no D-Bus session bus, and `SandTransition` is an
optional plugin the probe checks for (`SandTransitionProbe.qml`'s own comment).

## H. Repo tests and CI

**H1. Python tests. FAIL (open; pre-existing, not in this change).**
`cd dots/.config/quickshell/ii/scripts/tests && python3 -I -m unittest discover -s . -p 'test_*.py'`:
`Ran 1807 tests … FAILED (failures=145, errors=34, skipped=23)`. The same numbers,
with the same failing test names, at the parent commit `7afb4e2bb` (archive of its
`dots`) and at `07fcb61ea`. The flake commits change no file under `dots/`, so they
cannot cause these; the failures are contract tests over QML and config text.
Not fixed: out of scope, and they fail on the parent too.

**H2. Workflows, `helpers.yml`. NOT RUN (partial).** The workflow calls
`rust-helpers.sh prebuilt`, `rust-helpers.sh tag|hash`, `cpp-helpers.sh list`,
`cpp-helpers.sh tag|hash`. Run locally: all four work (e.g. `osk-autoshow-f13215d62422fecf`,
`cpp-agent-b758d5075ed4f28a`), and both scripts pass `bash -n`. Not run: the Rust
and C++ builds (`cargo-zigbuild`, Arch container); not available here.

**H3. New files do not break CI. PASS.** No file under `dots/` changed. `helpers.yml`
triggers only on `dots/…` and its own file; the flake and `docs/` are not in any
workflow path.

## I. Hygiene and privacy

**I1. Author and personal details. PASS.** Every commit is `m_uvex <hi@muvex.dev>`
(the configured git identity; note this differs from the account email in the
session context, which the audit did not change). No personal details in the
changed files: the only `/home/…` strings are the `homeDirectory = "/home/test"`
placeholder in the check.

**I2. No AI attribution lines. PASS.** `git log -4 --format=%B | grep -i
'co-authored\|generated with'`: no hits.

**I3. `git status` clean. PASS.** After the final commit of this audit the only
change is the audit file itself, committed as the last commit; `git status --short`
is empty after that commit.

**I4. Submodule state. PASS.** `160000 e31ec4cb…` gitlink unchanged; the worktree's
submodule directory is empty (uninitialised), which the package handles by copying
the pinned flake input over it.

**I5. `.gitignore` does not hide needed files. PASS.** `git check-ignore` on
`.env.example` and `qs-guard.sh` → not ignored. The only ignored, untracked files
under `dots/` were `__pycache__` directories created by my own unittest run (18
directories, dated the same day); removed. The flake source is git-tracked files, so
an ignored file would not ship.

## J. Documentation

**J1. Comments match behaviour. FAIL (fixed).** One `flake.nix` comment referred to a
README that does not exist (`the README lists them`); it now points at `docs/nix.md`.
The installPhase comment claimed "the build checks there are no others" with no
check; the dangling-link assertion now enforces it.

**J2. Install, update and uninstall written down. FAIL (fixed).** There were no
install docs. Added `docs/nix.md`: install (flake input, `homeModules.default`,
`enable`), update (`nix flake update`, switch, rollback), uninstall (disable, then
remove the config and the venv link manually; the module never deletes), and the
migration from the setup script.

**J3. Known limitations stated. FAIL (fixed).** Added to `docs/nix.md`: no in-shell
updater; Hyprland, fonts and the GTK/KDE stack not declared; nixpkgs Quickshell 0.3.2
without the patches; `kde-material-you-colors` not packaged; `source …/bin/activate`
helpers need a real venv; optional tier not installed; native helpers not built;
`SandTransition` not built; aarch64 not built; file names with newlines unsupported;
refusal of a setup-script install.

## K. Migration and rollback

**K1. A setup-script install is refused cleanly. PASS.** A copy of the tree at
`HEAD` (`git archive HEAD dots/.config/quickshell/ii`), placed at
`~/.config/quickshell/ii` in a scratch HOME, run through the sync:

```
ii-p3drovfx: …/quickshell/ii already exists and was not installed by Nix.
ii-p3drovfx: Move it aside (or remove it), then switch again.
rc=1, no manifest written, 5956 files unchanged
```

**K2. Rollback to a previous generation. PASS.** Real HM generations in one scratch
HOME: generation 2 (package with `ExtraRollback.qml` added and the manifest updated)
activated, file present; activating generation 1 removed it and the shell files
returned to the generation 1 package.

## Could not verify, and why

- **aarch64-linux build** (B2): no binfmt/qemu or remote builder on this x86_64 host.
- **Rust and C++ helper builds** (H2): need `cargo-zigbuild` and an Arch container.
- **Full HM activation in a VM or container** (E8): run in a scratch HOME instead;
  no NixOS VM test.
- **Each patch's code path** (F2): verified by the shell loading on 0.3.2, not per patch.
- **H1 failures**: not investigated beyond proving they predate this work.
- **Hyprland-dependent and pipewire-dependent parts of the shell** (G2): no Hyprland
  headless backend in this build, no session bus.
- **Colour generation end to end**: the venv link and imports were checked; a real
  wallpaper colour run was not done.
