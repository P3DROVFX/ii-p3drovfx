# Hyprimate Physics & 3D Workspace Transitions

**Settings → Windows → Hyprimate Physics** integrates [JustinBacher/hyprimate](https://github.com/JustinBacher/hyprimate) (GPU/WASM physics deformations for windows and 3D workspace transitions) directly into Quickshell `ii` without editing Lua files by hand.

## Safety & Opt-In Design

- **Disabled by default:** Both window physics (`appearance.hyprimate.enable`) and workspace transitions (`appearance.hyprimate.workspaceEnabled`) start `false`, matching upstream animations and adding zero overhead when unused.
- **No unintended compositor churn:** Until you opt in, `Appearance.qml` does not write `~/.local/share/hyprimate/config.lua` or evaluate plugin Lua, and `execs.lua` skips autoloading unless `~/.local/share/ii/hyprimate/enabled` exists.
- **Single locked startup load without extra reloads:** Only `execs.lua` invokes `--autoload` on login, serialized with `flock`, and applies `config.lua` directly via `hyprctl eval` once loaded instead of triggering a full `hyprctl reload`. On every compositor reload the shell re-applies the settings itself (`Appearance.onReloaded`), so `general.lua` needs no hook. With both toggles off it still turns the effects off, because the plugin's own default is on.
- **ABI mismatch protection:** Every build records the active `abiHash` in `~/.local/share/ii/hyprimate/meta.json`. After a Hyprland upgrade, `--autoload` detects the ABI change, warns via notification, and falls back to native Hyprland animations without loading an incompatible `.so`.
- **Automatic Hyprland compatibility:**
  - `decoration.wobble.enabled` is disabled only when Hyprimate is actually loaded (never just because the enabled marker exists), and `--load`/`--autoload` restores the prior setting if loading fails.
  - When Hyprimate Opening animations are active alongside Window Animations = `Slide` (`HyprlandSettings.qml`), `windowsIn` temporarily uses `popin` (`>= 20%`) inside the output so Hyprimate receives valid on-screen open geometry (explicit **Off** in Window Animations is respected).
  - Work-in-progress effects (**Burn**, **Planet Hop**, **Lava**) are hidden behind **Show experimental styles** (`appearance.hyprimate.showExperimental`, default `false`).

## Upstream Pin & Vendored Patches

`scripts/hyprimate/build-hyprimate-plugin.sh` pins upstream `JustinBacher/hyprimate` to verified commit `6830311243bb9f50ae8bd23c26694ca61424845a` and checks out that exact revision before applying `integrations/hyprimate/patches/*.patch`:

- `0001-fix-cloth-open-pacing-and-terminal-close.patch`: preserves pre-unmap snapshots for clients like `foot`, keeps close animations for maximized windows (`kitty`), and batches/paces v3 worker Open preparation. Submitted upstream in [JustinBacher/hyprimate#14](https://github.com/JustinBacher/hyprimate/pull/14).
- `0002-natural-asymmetric-burn.patch`: directional side-to-side asymmetric and randomized spread for **Burn**. Submitted upstream in [JustinBacher/hyprimate#15](https://github.com/JustinBacher/hyprimate/pull/15).

## Requirements

- **Hyprland `>= 0.57.0`** (Lua configuration backend)
- **Build tools & libraries** (checked automatically with an **Install dependencies** button in Settings):
  - `git`, `cmake` (`>= 3.25`), `ninja`, C++26 compiler (`gcc` 16+ / `clang` 19+)
  - `pkg-config`, Lua `5.5` headers (`lua55`), `egl`, OpenGL ES `3.0` (`glesv2`), and matching Hyprland headers (`hyprpm update` or distro `hyprland-devel`)
  - WASI SDK and Wasmtime are fetched automatically by Hyprimate's CMake build if not present.

<details>
<summary>Quick dependency install commands by distro</summary>

- **Arch / CachyOS / EndeavourOS:** `sudo pacman -S --needed git cmake ninja gcc pkgconf lua libglvnd hyprland` (plus `hyprpm update` if headers aren't present)
- **Fedora:** `sudo dnf install -y git cmake ninja-build gcc-c++ pkgconf-pkg-config lua-devel libglvnd-devel hyprland-devel`
- **Debian / Ubuntu (trixie/sid+):** `sudo apt install -y git cmake ninja-build g++ pkg-config liblua5.5-dev libegl-dev libgles-dev hyprland-dev`
- **openSUSE Tumbleweed:** `sudo zypper install -y git cmake ninja gcc-c++ pkg-config lua55-devel Mesa-libEGL-devel Mesa-libGLESv3-devel hyprland-devel`

</details>

## Setup & Lifecycle (`scripts/hyprimate/build-hyprimate-plugin.sh`)

You can manage the full build and activation flow from **Settings → Windows → Hyprimate Physics**:

1. If any build dependencies are missing, click **Install dependencies**.
2. Click **Build & activate** to clone/build Hyprimate locally and install into `~/.local/lib/hyprimate.so`, `~/.local/lib/wasmtime/`, and `~/.local/share/hyprimate/`.
3. Toggle **Enable Hyprimate window animations** and/or **Enable Hyprimate workspace transitions**, then customize styles and physics live.

If upstream `hyprpm` also has `hyprimate` enabled, Settings highlights the conflict and offers **Disable in hyprpm** so Hyprland never dual-loads the plugin.

### CLI Reference

| Command | Purpose |
| --- | --- |
| `scripts/hyprimate/build-hyprimate-plugin.sh` | Build and install to `~/.local` without loading |
| `scripts/hyprimate/build-hyprimate-plugin.sh --build-and-activate` | Build, install, safely unload previous `.so`, mark enabled, and load (`--rebuild` alias) |
| `scripts/hyprimate/build-hyprimate-plugin.sh --update` | Sync to pinned upstream commit, rebuild, and reload |
| `scripts/hyprimate/build-hyprimate-plugin.sh --load` | Enable autoload marker, disable wobble while loading, load `.so`, and apply `config.lua` |
| `scripts/hyprimate/build-hyprimate-plugin.sh --unload` | Remove autoload marker and unload plugin |
| `scripts/hyprimate/build-hyprimate-plugin.sh --autoload` | Startup loader (no-op unless enabled marker exists and ABI matches) |
| `scripts/hyprimate/build-hyprimate-plugin.sh --install-deps` | Run the distro install command for missing prerequisites |
| `scripts/hyprimate/build-hyprimate-plugin.sh --status` | Human-readable status summary |
| `scripts/hyprimate/build-hyprimate-plugin.sh --status-json` | Machine-readable JSON status consumed by `HyprimateSetup.qml` |
| `scripts/hyprimate/build-hyprimate-plugin.sh --disable-hyprpm` | Disable `hyprimate` in `hyprpm` to prevent duplicate loads |

## Styles & Tuning Controls

### Window Animations (7 stable, 1 experimental)

- **Liquid:** Viscous water stretching (`Strength`, `Viscosity`, `Elasticity`, `Momentum`)
- **Cloth:** Hanging fabric drape and wind ripple (`Open time`, `Close time`, `Strength`, `Flutter`, `Shading`, `Shine`, `Gravity`)
- **Paper:** Unfolds on open, crumples on close (`Move style`, `Crumple detail`, `Stiffness`, `Crumpliness`, `Fold density`, `Shading`)
- **Swarm:** Creatures (`Spider`, `Cat`, `Bird`) assemble and dismantle windows (`Open time`, `Close time`, `Creatures`, `Speed`, `Stagger`, `Cohesion`, `Separation`, `Agility`, `Settling`, `Wander`, `Variation`)
  - *Tip:* **Drag & move physics** (`window.movement`) is off by default alongside **React to workspace slides** so switching workspaces doesn't replay window physics. Some boids parameters like **Cohesion** primarily show during active drag/move physics, while **Wander** is most noticeable mid-flight with higher **Agility** or longer **Open time** and moderate **Stagger**.
- **Bubble:** Elastic soap film and foam burst (`Moving shape`, `Foam count`, `Wobble`, `Microbubbles`, `Film trail`, `Transparency`)
- **Smoke:** Dissolving wisps and turbulence (`Strength`, `Turbulence`, `Trail`, `Density`)
- **Construction:** Tiny crew (`Crew carry`, `Crane`, `Piece by piece`, `Worker size`)
- **Burn** *(Experimental / WIP)*: Asymmetric fire spread, curled char, embers, and wind (`Open time`, `Close time`, `Asymmetry`, `Closing style`, `Debris direction`, `Embers`, `Fragments`, `Wind`, `Gravity`)

### Workspace Transitions (2 stable, 2 experimental)

- **Rotation:** Rotating wheel workspace switcher (`Gap fill`, `Keep bars & overlays static`, `Duration`, `Gap blur`)
- **Cube:** 3D outside cube or inside room turn (`Cube mode`, `Duration`, `Zoom`, `Tilt`)
- **Planet Hop** *(Experimental / WIP)*: Flying camera across desktop planets (`Planet layout`, `Window mode`, `Shell overlays`, scene toggles, `Duration`, `Planet size`, `Spacing`)
- **Lava** *(Experimental / WIP)*: Molten crust desktop transitions (`Lava style`, `Window behavior`, `Viscosity`, `Cooling`, `Crust`, `Glow`)

*Tip:* Keep **Animate windows during workspace switch** off when using 3D workspace transitions so window effects do not overlap.

## Testing

```bash
node --test dots/.config/quickshell/ii/tests/hyprland_hyprimate.test.cjs dots/.config/quickshell/ii/tests/hyprland_blur.test.cjs
```

## Removing Hyprimate

Click **Unload plugin** in **Settings → Windows → Hyprimate Physics** (or run `--unload`), then optionally remove installed binaries and cached sources:

```bash
rm -rf ~/.local/lib/hyprimate.so ~/.local/lib/wasmtime \
       ~/.local/share/hyprimate ~/.local/share/ii/hyprimate \
       ~/.cache/quickshell-ii/hyprimate-build
```
