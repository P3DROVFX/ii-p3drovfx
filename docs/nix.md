# Nix flake and Home Manager module

The flake in the repository root packages the Quickshell config
(`dots/.config/quickshell/ii`) and provides a Home Manager module that installs
it, the runtime tools the shell calls, and a Quickshell build with the QML modules
the config imports.

- Package: `packages.<system>.default` (the shell tree). `packages.<system>.sync`
  is the sync script on its own, for testing: `nix run .#sync -- DEST SRC MANIFEST`.
- Module: `homeModules.default`, option `ii-p3drovfx.enable`.
- Checks: `nix flake check` (package, sync behaviour, Home Manager activation).

The shell is installed as `~/.config/quickshell/ii`. The name `ii` is fixed: every
IPC call in the config is `qs -c ii ...`, and `$qsConfig` is `ii`.

Tested on x86_64-linux. aarch64-linux evaluates and its package derivation
resolves, but it has not been built or run (see Limitations).

## Install

Add the flake to your Home Manager configuration and enable the module:

```nix
# flake.nix
{
  inputs.ii-p3drovfx.url = "github:P3DROVFX/ii-p3drovfx"; # or your fork
  # ...
}
```

```nix
# home.nix (inside your homeManagerConfiguration or home-manager NixOS module)
{
  imports = [inputs.ii-p3drovfx.homeModules.default];
  ii-p3drovfx.enable = true;
}
```

Then switch:

```bash
home-manager switch --flake .#<your-config>
```

Start the shell from your Hyprland session with `qs -c ii`, as the repository's
Hyprland config already does.

Options:

- `ii-p3drovfx.package`: the shell tree (default: this flake's package).
- `ii-p3drovfx.quickshell`: the Quickshell build. The default is the one the
  fork's own packages build: nixpkgs' Quickshell moved to the upstream commit in
  `scripts/quickshell-build/revision`, with every patch there (also
  `packages.<system>.quickshell-ii-git`). No binary cache has it, so the first
  switch compiles it, a few minutes. `pkgs.quickshell` runs the shell too,
  without the patches (slower startup, some fallbacks).

## What the module does

- Copies the shell into `$XDG_CONFIG_HOME/quickshell/ii` (not a store link: the
  shell writes into its own directory).
- Makes `$XDG_STATE_HOME/quickshell/.venv` a link to a Python environment with the
  packages the shell and its colour generator import (materialyoucolor, numpy,
  OpenCV, Pillow, pygobject, dbus-python, and others), and a `bin/activate` for
  the scripts that source one. The setup script's venv there is left alone.
- Adds to `home.packages`: the Quickshell build wrapped with the QML modules and
  Qt plugins it needs, and the runtime tools listed in `flake.nix` (`runtimeDeps`).

Not installed: Hyprland and its companions, the portal, audio and network stacks,
systemd, polkit, fonts, and the GTK/KDE theming stack. Install those through your
system configuration.

## Sync policy

The sync script (`ii-p3drovfx-sync`) runs on each switch. The package writes a
manifest of the files it ships; the script records the manifest it last installed
in `ii/.ii-p3drovfx-manifest`, and the package itself in `ii/.ii-p3drovfx-source`.
A switch that does not change the package writes nothing, since the running shell
reloads when a file in its directory changes.

| Situation | Result |
|---|---|
| Shipped file changed upstream | Overwritten, and named in the switch output |
| Shipped file edited locally | Restored to the package version at the next update, and named in the switch output. Local edits to shipped files are not kept: fork the repository to change shipped files |
| File shipped by the previous version, not by this one | Deleted, with directories it leaves empty |
| Runtime file (`.env`, settings state, build output, anything not shipped) | Kept |
| Destination is a link into `/nix/store` (older module) | Replaced by a copy |
| Destination is another link (a git checkout, a dangling link) | Refused: nothing is written through it and the switch fails |
| Destination is a non-empty directory or file the module did not install | Refused; the switch fails and nothing is written |
| Destination is missing or an empty directory | Created |
| Manifest missing or empty | Refused before anything is written |

The copy is owner-writable and keeps the executable bits the repository records.

## Update

Bump the flake input and switch:

```bash
nix flake update ii-p3drovfx --flake .
home-manager switch --flake .#<your-config>
```

To go back, roll back the Home Manager generation (`home-manager generations`,
then activate the previous generation's `activate` script). The sync script reads
the record of the previous install and removes what the newer version added.

## Uninstall

1. Set `ii-p3drovfx.enable = false;` and switch. The module stops managing the
   shell; it does not delete anything.
2. Remove what you no longer want:

```bash
rm -rf ~/.config/quickshell/ii
# only if it is a link, not a venv you made yourself:
[ -L ~/.local/state/quickshell/.venv ] && rm ~/.local/state/quickshell/.venv
```

Runtime state (`~/.config/illogical-impulse`, `~/.local/state/quickshell`) is
yours to keep or delete; the module never touches it.

## Migrating from the setup script

A directory installed by `setup-ii-p3drovfx` at `~/.config/quickshell/ii` has no
manifest, so the module refuses it and the switch fails with:

```
ii-p3drovfx: ~/.config/quickshell/ii already exists and was not installed by Nix.
```

Move it aside (`mv ~/.config/quickshell/ii ~/.config/quickshell/ii.bak`), then
switch. Settings you want to keep are in `~/.config/illogical-impulse`, which the
setup script and the module both leave alone.

## Known limitations

- **No in-shell updater.** The shell's update check expects a git checkout. A
  Nix install updates through the flake input instead.
- **Hyprland, fonts and the GTK/KDE stack are not declared.** Hyprland's config
  (`dots/.config/hypr`) is not installed by this module.
- **The patched Quickshell builds and runs on NixOS.** Compiled and
  smoke-tested on x86_64-linux (headless sway: the shell loads and IPC
  works), and its patches apply to the pinned source. Its input
  (`quickshell-src` in `flake.nix`) must move with
  `scripts/quickshell-build/revision`; evaluation fails while they differ.
- **`kde-material-you-colors` is not packaged** (not in nixpkgs). It is used only
  by the KDE theming step of the colour switch; that step is skipped here.
- **ii Music needs nix-ld on NixOS.** Its backend runs a Java runtime it
  downloads, a generic Linux build that NixOS runs only with
  `programs.nix-ld.enable = true;` in the system configuration, which a Home
  Manager module cannot set. Its worker and sign-in window install Python wheels
  through `uv`, and yt-dlp needs Node.js; both are on the shell's PATH. ii Music
  has not been run on NixOS.
- **Optional features** (calendar sync, phone integration, VPN clients, Docker, and
  the rest of the optional tier in `defaults/dependencies.json`) are not installed.
- **Native helpers** are installed by each switch, as the setup script's updates
  do: the C++ defaults and `sni_watcher` and `health_watch` when missing, and
  every installed helper whose sources changed. The C++ ones are compiled (the
  downloads are generic Linux builds), so the first switch takes about a minute
  longer. A helper that cannot be installed prints a warning and the switch goes
  on. `app_stats_net` (the Network tab of App usage) is not installed: its
  installer needs root.
- **Optional plugin.** The `SandTransition` wallpaper plugin is not built; the
  shell falls back without it.
- **aarch64-linux.** Evaluation and the package's dry run resolve; no aarch64
  build or run has been done.
- **File names with a newline** are not supported by the manifest.
- **Module scope.** This is a Home Manager module. There is no NixOS module: the
  shell needs nothing system-wide, so nothing is declared there.
