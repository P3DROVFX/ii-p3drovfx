# Nix flake audit: ii-p3drovfx

Scope: `flake.nix`, `flake.lock`, and the Home Manager module the flake defines,
on branch `feat/nix-flake-rework` (commit `07fcb61ea`, worktree
`gifted-easley-171794`). Nothing pushed.

Status key: **PASS** (verified as stated), **FAIL (fixed)** (defect found, fixed
in a commit listed here), **NOT RUN** (reason given).

Results are filled in below each item once the item has been run. Commands and
their outcomes are quoted under each item.

## A. Maintainer blockers

- A1. Config named `ii`; `qs -c ii` and `$qsConfig` resolve. Grep every `qs -c`, `qs -p`, IPC call.
- A2. Sync copies (no links), runtime state survives a re-run, foreign directory refused.
- A3. Every runtime binary or Python import the config uses is in the runtime deps.
- A4. `rounded-polygon-qmljs` pin equals the submodule commit in git; `flake.lock` committed and current.
- A5. No `mainProgram` set and nothing depends on one.
- A6. Only the three `.active-*` links are removed; no other dangling link is hidden.

## B. Flake evaluation and lint

- B1. `nix flake check` on x86_64-linux.
- B2. Evaluate and build aarch64-linux (`nix build .#packages.aarch64-linux.default --dry-run`, real build if feasible).
- B3. `nix flake show --all-systems`.
- B4. alejandra check (formatter).
- B5. statix and deadnix, if available.
- B6. `nix flake metadata`; check for lock drift.
- B7. `nix build --rebuild` reproducibility of the package.
- B8. Closure size and content with `nix path-info -rsh`.

## C. Package contents

- C1. Output tree equals `dots/.config/quickshell/ii` minus the removed links.
- C2. No `.env`, state files, secrets or personal paths shipped.
- C3. No `/nix/store` references leak into relocatable scripts (grep output).
- C4. Shebangs correct for NixOS; `dontPatchShebangs` justified or fixed.
- C5. Shapes dir replaced; `ShapeCanvas.qml` exists.
- C6. Manifest lists exactly the shipped files.
- C7. Source fileset excludes unrelated repo files (check the store source tree).

## D. Sync script (throwaway HOME only)

- D1. Fresh install.
- D2. Second run idempotent (no changes, no errors).
- D3. Upgrade where a shipped file changed.
- D4. File removed upstream is deleted; runtime file kept.
- D5. User-modified shipped file: policy decided, documented and tested.
- D6. Dest that is a symlink into `/nix/store` is replaced.
- D7. Dest that is a plain file is refused.
- D8. Dest whose parent is missing is created.
- D9. Foreign directory refused without writing.
- D10. Dangling symlink at dest.
- D11. File names with spaces and unicode.
- D12. Copied files are writable.
- D13. Truncated or missing manifest.
- D14. Interrupted run (kill mid-copy, re-run).
- D15. `DRY_RUN_CMD` leaves the filesystem untouched.

## E. Home Manager module

- E1. Evaluate with `enable = false` and `enable = true`.
- E2. `package` and `quickshell` overrides.
- E3. `home.packages` contents.
- E4. Activation ordering (`entryAfter writeBoundary`) and `DRY_RUN_CMD`.
- E5. Re-activation idempotency.
- E6. `xdg.configHome` override.
- E7. `homeManagerConfiguration` check against the home-manager release matching nixpkgs.
- E8. Full activation in a VM or container, if feasible.
- E9. Whether a NixOS module is needed (gap or decision).

## F. Runtime dependencies and version

- F1. nixpkgs quickshell version vs the version `scripts/quickshell-build` expects.
- F2. Patches 0001–0019 missing in stock Quickshell; whether the config depends on them.
- F3. Every tool in the deps list installed by its nixpkgs name and runs `--version` or `--help`.
- F4. Python packages (pygobject3, dbus-python, pillow) import under the packaged python3.

## G. Runtime QML

- G1. `qmllint` on the QML tree; real errors recorded.
- G2. Headless Wayland compositor: shell loads with no QML errors; `qs -c ii ipc` calls.

## H. Repo tests and CI

- H1. Python tests under `dots/.config/quickshell/ii/scripts/tests` via `python3 -I -m unittest`.
- H2. Workflows in `.github/workflows` (especially `helpers.yml`) run locally where possible.
- H3. New files do not break them.

## I. Hygiene and privacy

- I1. Commit author is the configured identity; no personal details or emails in files or messages.
- I2. No AI attribution lines in commits.
- I3. `git status` clean.
- I4. Submodule state correct.
- I5. `.gitignore` does not hide files the module needs.

## J. Documentation

- J1. `flake.nix` comments and any README match actual behaviour.
- J2. Install, update and uninstall steps written down.
- J3. Known limitations stated (no in-shell updater via git; Hyprland and fonts not declared; aarch64 status; refusal of a setup-script install).

## K. Migration and rollback

- K1. An install made by `setup-ii-p3drovfx` is refused cleanly with a clear message.
- K2. Rollback to a previous flake generation works.

---

## Results

_Not yet run._
