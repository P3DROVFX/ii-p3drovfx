# Expressive File Manager — Architecture & Implementation Roadmap

> **Target App:** Standalone Shell App (`apps/filemanager.qml` + `apps/filemanager/`)
> **Design Source of Truth:** `/home/pedro/Projects/Expressive File Manager` (React/Tailwind prototype)
> **Design Language Reference:** `docs/design/material3-expressive.md` & `docs/design/settings-expressive.md`
> **Standalone Runtime Reference:** `apps/README.md`, `apps/files.qml`, `apps/email.qml`, `apps/gallery.qml`, `DOC.md`
> **Note:** This document is the **engineering roadmap and technical specification** for multi-session implementation. User/operator documentation belongs separately in `apps/filemanager/README.md` (created in Phase 10).

---

## ⚠️ MANDATORY PREAMBLE — READ BEFORE WRITING ANY CODE

Every agent working on any phase of this roadmap **MUST** follow these six non-negotiable laws:

1. **Pixel-Faithful Prototype Fidelity (Never Invent Alternative Designs):**
   - The visual design, layout proportions, surface ladder, corner radii, typography voices, shapes, animations, and micro-interactions **MUST** faithfully match `/home/pedro/Projects/Expressive File Manager`.
   - Before implementing any component or screen, read the corresponding prototype `.tsx` file in `/home/pedro/Projects/Expressive File Manager/src/` and match its structure, spacing, state transitions, and visual hierarchy.
   - **Never** invent different layouts, add borders (`border.width` is forbidden by M3E except the sanctioned dashed unselected chip/card), nest cards, or deviate from the prototype's visual language.
   - All colors, radii, fonts, and motion curves **MUST** bind live to `Appearance` (`colors.json` via matugen) and `FileManagerStyle.qml` — never hardcode hex values from `index.css`.

2. **Zero Hardcoding / Zero Fake Data:**
   - The web prototype uses hardcoded mock trees, fake user names (`lucas`), fake drives, simulated transfers, and seeded Git/GitHub data. **NONE of that may be copied as static data.**
   - Every directory entry, file size, timestamp, thumbnail, EXIF/media tag, mount point, drive health, transfer speed/ETA, Trash item, XDG recent file, Git commit/branch/diff, and GitHub PR/CI/contribution heatmap **MUST** come from real Linux, Hyprland, XDG, Git, and GitHub backends.
   - When an optional backend is unavailable (e.g., `gh` CLI not authenticated, no phone connected, no SMART permissions, no cloud mount), render a clean, honest empty/disconnected/setup state — never fake placeholder numbers.

3. **Strict Honesty & Evidence-Before-Assertions:**
   - **Never** claim a phase, module, or feature is finished if parts are stubbed, mocked, unverified, or left as TODOs.
   - Every completed phase must be verified by running `qs -p ~/.config/quickshell/ii/apps/filemanager.qml`, checking stdout/stderr for **0 QML warnings/errors**, testing IPC (`open`/`quit`), visually verifying against the prototype, and measuring RAM (`/proc/<pid>/smaps_rollup` `Pss` & `Pss_Anon`) and child processes (`pgrep -P <pid>`).
   - If you hit a platform or tool limitation, report it clearly and stop — do not fake completion.

4. **Widget-First Modularization (Shell Widgets First, App as Assembly Layer):**
   - `apps/filemanager.qml` and `apps/filemanager/` exist to **assemble reusable widgets and domain views**, not to duplicate generic UI primitives.
   - **Always** reuse existing widgets from `modules/common/widgets/` (imported as `qs.modules.common.widgets` via the `apps/` symlink).
   - Whenever a generic M3E component from the prototype does not exist in `modules/common/widgets/` (e.g., M3E split-track slider, wavy progress bar/ring, multi-group context menu, toast snackbar, collapsible grouped rail), **create it in `modules/common/widgets/`** so the entire shell and other standalone apps can reuse it.
   - Any widget created in `modules/common/widgets/` that is used by standalone apps **MUST NOT** import shell-only services (`qs.services.*` other than `Translation`) or shell-only singletons (`Persistent`, `LocalPreferences`, `HyprlandData`), otherwise it will fail or pull the shell into `apps/`.

5. **Hard RAM Ceiling: 400–500 MB PSS Maximum (Never Exceed):**
   - Baseline Quickshell/Qt6 + fonts + GPU drivers + `MaterialShape` canvases consume an unavoidable floor (~80–110 MB PSS). Our strict engineering target is **95–220 MB PSS in typical use** and **strictly under 400–500 MB PSS worst-case** (large image folders, split-pane, Git repos, active transfers).
   - Closing the window **MUST** call `Qt.quit()` so **100% of RAM is returned to the OS** (`0` bytes retained in the main shell).
   - Follow every memory-control rule in [Section 1: Memory & Performance Architecture](#1-memory--performance-architecture).

6. **Repository Safety (`DOC.md`):**
   - `~/.config/quickshell/ii` is a symlink to the live git working tree.
   - **NEVER** run destructive git commands (`git restore`, `git checkout --`, `git reset --hard`, `git clean`).
   - App-owned preferences and state **MUST** be stored in `${Directories.appsState}/filemanager.json` — never in the shell's `config.json`.
   - QV4 does **not** support logical assignment operators (`??=`, `||=`, `&&=`); always use explicit `if` statements.

---

## 1. Memory & Performance Architecture (400–500 MB Hard Cap)

### 1.1 RAM Budget Breakdown

| Workload State | Target PSS | Hard Cap PSS | Max Child Procs (Idle) |
|---|---:|---:|---:|
| Idle on `Home` | 110–150 MB | 220 MB | 0 |
| Browsing `/usr/bin` (3,000+ entries) | 120–160 MB | 240 MB | 0 |
| Browsing `Pictures` (500+ images, Grid View) | 160–260 MB | 380 MB | 0 |
| Split-Pane + Details Panel + Active Transfers | 200–320 MB | 450 MB | 1 (transfer worker) |
| Git Repositories (Commits graph + Diffs) | 150–240 MB | 360 MB | 0 |
| **Absolute Worst-Case Peak** | **< 350 MB** | **500 MB** | **≤ 2 transient** |
| **After Window Close (`Qt.quit()`)** | **0 MB** | **0 MB** | **0** |

### 1.2 Mandatory Engineering Rules to Control RAM

1. **Process Isolation (`apps/` Runtime):**
   - Run exclusively via `qs -p ~/.config/quickshell/ii/apps/filemanager.qml`.
   - **Never** symlink the shell's `services/` directory into `apps/`. Write slim, self-contained app services in `apps/services/`.
   - Keep `apps/modules/common/Config.qml` `sections` minimal (only add paths actually read by reused widgets).
   - Keep `apps/modules/common/Appearance.qml` synced via `python3 scripts/apps/sync_app_appearance.py`.

2. **Strict Virtualization for All Lists & Grids:**
   - **Always** use `GridView` / `ListView` for directory entries, search results, Trash, Recent, Starred, Git commits, Branches, Changes, and PRs.
   - **Never** use `Repeater` inside a `Flickable` for unbounded or folder-sized collections.
   - Tune `cacheBuffer` conservatively (`~320–480 px`, roughly 2–3 rows above/below viewport) and set `reuseItems: true` where delegates have uniform structure.

3. **Aggressive Lazy Loading & Unloading Previous Pages:**
   - **Active-Page-Only Mounting:** `Home`, `ReposView`, and `FolderView` live behind `Loader`s. Switching from `Home` → `FolderView` or `FolderView` → `ReposView` **destroys** the previous page's QML subtree (or unloads via `RetainedLoader` with a short `retentionMs: 10000` only if under memory pressure; default to immediate unload for heavy views like `Home` with 17 cards and `ReposView`).
   - **Background Tabs Unload Their Views:** Multi-tab state (`history`, `idx`, `scrollY`, `sel`, `view`, `tile`, `sort`, `dir`, `filter`, `query`) is stored as lightweight plain JS objects in `FileManagerStore`. Only the **active tab** instantiates `Panes` + `FolderView`/`Home`/`ReposView`. Switching tabs tears down the previous tab's delegates and restores the target tab's scroll position.
   - **Secondary Surfaces On-Demand:**
     - `DetailsPanel` content (`ItemDetails`, `MultiDetails`, `DiskDetails`, `FolderDetails`, `RepoDetails`, etc.) is hosted in a `Loader` with `active: root.detailsVisible` (unloaded immediately after its close slide animation finishes).
     - `RegisterSheet` ("Track a project") is loaded only while `sheetOpen` is true and destroyed after closing.
     - Inline video preview (`QtMultimedia` / `MediaPlayer`) is **never** loaded on startup — load it via `Loader` **only** when the user explicitly clicks Play on a video in `DetailsPanel`, and destroy it on pause/deselect/close.
     - Context menus (`M3EGroupedMenu`) are instantiated on open and destroyed on close.
   - **Prompt Garbage Collection:** Mirror `apps/gallery.qml` with a debounced `gcTimer` (280 ms) triggered after tab switches, page changes, closing `DetailsPanel`, closing `RegisterSheet`, and finishing heavy folder transitions to promptly reclaim destroyed QML subtrees and image textures.

4. **Thumbnail & GPU Texture Discipline (Biggest RAM Risk):**
   - **Never** bind `Image { source: fullPath }` without `sourceSize`! Full-res photos (12–48 MP) consume 50–200 MB of uncompressed RGBA texture RAM **each**.
   - **Quantized `sourceSize` Buckets:** Because `TileSlider` smoothly resizes tiles from `88 px` to `240 px`, binding `sourceSize` directly to `pane.tile` would re-decode every visible image on every pixel of slider drag. Instead, quantize `sourceSize` to discrete buckets:
     - `tile <= 128` → `128×128`
     - `tile <= 192` → `256×256`
     - `tile > 192` → `320×320`
     - `DetailsPanel` preview → `512×512` (normal) / `960×960` (enlarged `wide` mode).
   - Always set `asynchronous: true` and `cache: false` on large previews (and `mipmap: false` unless needed).
   - Prefer **freedesktop.org disk thumbnails** (`~/.cache/thumbnails/{normal,large}/<md5>.png`) generated out-of-process by a bounded helper worker (using `ffmpegthumbnailer` for video, `PIL`/`gdk-pixbuf`/`vipsthumbnail` for images, `pdftoppm` for PDFs if enabled) with a concurrency cap of 2–3 workers and cancellation when navigating away.

5. **Zero Per-Delegate FBOs / Shaders / Canvases:**
   - **NEVER** put `layer.enabled: true`, `layer.samples`, `OpacityMask` (Qt5Compat leaks window refs!), or `MultiEffect` blur inside `GridView`/`ListView` delegates.
   - For rounded thumbnails in delegates, use lightweight `MultiEffect` **only** if a single shared mask is proven cheap, OR prefer a lightweight rounded-corner shader / `ClippingRectangle` (`Quickshell.Widgets.ClippingRectangle`) which clips without multi-pass FBO bloat. Verify PSS delta with 500 visible images.
   - **Canvas (`MaterialShape`) Budget:** Each `Canvas` allocates a backing store. Never put a `MaterialShape` `Canvas` inside every `GridView`/`ListView` delegate. Reserve `MaterialShape` / `CachedShapeCanvas` for bounded UI chrome (Sidebar brand, Details panel `InfoRows`, Empty states, `TransferDeck`, `RepoCard` icons, `FAB`, and **only the currently selected/hovered** tile's checkmark badge via `Loader` or `Shape` vector `QtQuick.Shapes`).

6. **Subprocess, Polling & Animation Hygiene:**
   - **Zero idle polling:** Never run `setInterval`/QML `Timer` loops when idle or hidden. Gate all animations and periodic refreshes on `root.visible && root.active`.
   - **Explicit timeouts & bounded output:** Every Python/`git`/`gh`/`gio` subprocess must enforce a timeout (10–30 s) and cap output (e.g., `git log -n 100` paginated, depth-1 `du` with timeout).
   - **Zero orphans:** Kill any active child process in `Component.onDestruction` / `onClosing` before `Qt.quit()`.

### 1.3 Verification Measurement Protocol (Run After Every Phase)

```bash
# 1. Launch app and log all warnings/errors
qs -p ~/.config/quickshell/ii/apps/filemanager.qml 2>&1 | tee /tmp/fm-run.log &
FM_PID=$!

# 2. Measure PSS, Pss_Anon, and child processes
awk '/^(Pss|Pss_Anon|Rss):/' /proc/$FM_PID/smaps_rollup
echo "Children: $(pgrep -P $FM_PID | wc -l)"

# 3. Test IPC reuse and clean exit
qs -p ~/.config/quickshell/ii/apps/filemanager.qml ipc call filemanager open ~/Pictures
qs -p ~/.config/quickshell/ii/apps/filemanager.qml ipc call filemanager quit
```

---

## 2. Widget Reuse Matrix (`modules/common/widgets/`)

The File Manager is built by composing shared shell widgets. Before creating any new file, check this matrix:

### 2.1 Existing Shell Widgets to Reuse Directly

| Prototype Element | Existing Widget (`modules/common/widgets/`) | Notes |
|---|---|---|
| `Icon` | `MaterialSymbol.qml` | Supports `fill`, `iconSize`, `color`, variable font axes |
| `Shape` | `MaterialShape.qml` / `CachedShapeCanvas.qml` | Prefer `CachedShapeCanvas` / `QtQuick.Shapes` for static shapes |
| `ShapeIcon` | `MaterialShapeWrappedMaterialSymbol.qml` | Verify no shell-only imports; wrap cleanly |
| `Button` / `IconButton` | `RippleButton.qml`, `RippleButtonWithIcon.qml`, `RippleButtonWithShape.qml` | Standard M3E press/hover/ripple behavior |
| `Switch` | `StyledSwitch.qml` | Supports custom track/thumb colors for card harmony |
| `FAB` | `FloatingActionButton.qml` | Hover-expanding M3E FAB (Clock/Cheatsheet pattern) |
| `SplitButton` | `SplitButton.qml` | Check if it matches prototype's `primary`/`tonal` split with rotating chevron; extend if needed |
| `Toolbar` / `Breadcrumb` | `Toolbar.qml`, `AddressBreadcrumb.qml`, `AddressBar.qml` | Inspect and reuse/extend for `ShapeIcon` root + inline edit mode |
| `Text` / `Input` | `StyledText.qml`, `StyledTextInput.qml`, `ToolbarTextField.qml` | Supports variable axes (`font.variableAxes`) |
| `Scroll` / `Touchpad` | `StyledFlickable.qml`, `StyledListView.qml`, `StyledScrollBar.qml`, `TouchpadScrollHandler.qml` | Kinetic scrolling & touchpad momentum |
| `Scale` / `Responsive` | `ScreenFitScale.qml` | Auto-scales on small screens (`1366×768`, 1.25x fractional scaling) |
| `Loaders` / `Motion` | `RetainedLoader.qml`, `FadeLoader.qml`, `StaggeredEntrance.qml` | Lazy mount + one-shot staggered entrances |
| `Clip` / `Shadows` | `CornerCutouts.qml`, `MaskMultiEffect.qml`, `StyledDropShadow.qml`, `StyledRectangularShadow.qml`, `DashedBorder.qml` | Never use Qt5Compat `OpacityMask` |
| `Thumbnails` | `ThumbnailImage.qml` | Inspect for `sourceSize` and async loading compatibility |

### 2.2 New Reusable Widgets to Create in `modules/common/widgets/`

Create these in `modules/common/widgets/` (with **zero** shell-service dependencies) so other apps (`email`, `calendar`, `gallery`, `clock`, `settings`) can share them:

| New Widget | Purpose & Prototype Reference |
|---|---|
| `M3ECollapsibleRail.qml` + `M3ERailGroup.qml` + `M3ERailItem.qml` | Generalizes `ClockRail`/`ClockRailItem` into a reusable collapsible sidebar with expandable sections, dynamic notch radii (`BIG=23`, `SMALL=6`), usage bars, badges, trailing actions, and drag-over drop targets (`Sidebar.tsx`). |
| `M3EGroupedMenu.qml` | Multi-group stacked rounded context/dropdown menu (`22px` outer / `8px` inner radii, `3px` group gap, `menu-in` reveal, icons, checkmarks, shortcut hints, danger hover, `Esc`/click-outside/wheel dismiss) (`menu.tsx`). |
| `M3EWavyProgressBar.qml` | M3E linear wavy progress bar: continuous sine wave whose amplitude animates to `0` when paused, split remaining track + end dot, animated phase only while `running: true` (`ui.tsx:WavyBar`). |
| `M3EWavyProgressRing.qml` | M3E circular wavy progress ring with rounded caps, track gap, and configurable waves/amplitude (`ui.tsx:WavyRing`; can harmonize with `ClockProgressRing.qml`). |
| `M3ESplitTrackSlider.qml` | M3E expressive slider with thick split tracks (`primary` left / `secondaryContainer` right), tall vertical pill handle that narrows on drag, wheel support, and floating value badge (`FolderView.tsx:TileSlider`). |
| `M3EChip.qml` | Dashed-outline unselected pill (`rounded-full`) that morphs into a filled `secondaryContainer` rounded-rect (`10px`) when selected, supporting leading icon/checkmark/color dot + trailing count (`ui.tsx:Chip`). |
| `M3ESnackbar.qml` | Floating bottom toast (`inverseSurface`/`inverseOnSurface`) with icon, truncated text, optional Undo pill button, close button, and 4.2 s auto-dismiss (`Snackbar.tsx`). |
| `M3ESideSheetSlot.qml` | Push-layout animated side sheet host (animates slot width while inner sheet stays fixed-width pinned right, unloading content via `Loader` after closing; generalizes `ClockSidePanel.qml`). |
| `M3EEmptyState.qml` | Expressive `MaterialShape` + icon + display title + subtitle + optional primary CTA button (`FolderView.tsx:Empty`, `Repos.tsx:ChangesTab`). |
| `M3EFabMenu.qml` | *(Implemented)* M3E speed-dial FAB menu with staggered `fab-item` reveal and morphing `18px ↔ 28px` corner radius (`Actions.tsx:FabMenu`). |
| `M3EConditionChip.qml` + `M3EConditionList.qml` | Connected segmented condition pill (`Field ▾ \| Op ▾ \| Value \| ×`) + dashed `+ Condition` button shared by Automation Rules and Smart Folders (`Conditions.tsx`). |
| `M3ESunburstChart.qml` | Lightweight `QtQuick.Shapes` 3-ring radial sunburst chart with `arc-draw` entrance, hover lineage highlight, and drill-down click (`SpaceLens.tsx`). |

---

## 3. Prototype-to-Shell Architecture Map

```
apps/
├── filemanager.qml                       # Entrypoint: ApplicationWindow, IpcHandler("filemanager"), layout frame, gcTimer, env-var boot path
├── filemanager-picker.qml                # Lightweight XDG FileChooser picker entrypoint (Phase 14C: OpenFile / SaveFile / SaveFiles)
├── services/
│   ├── FileManagerService.qml            # Slim FS, mounts, trash, thumbnails, file ops, media/insights/contrib bridge
│   ├── TransferService.qml               # Async copy/move queue with pause/resume/cancel/ETA
│   └── GitService.qml                    # Slim local git + gh CLI bridge (lazy, only active when Git/Repos used)
└── filemanager/
    ├── README.md                         # Operator & user docs (Phase 10 / Final Hardening)
    ├── FileManagerStyle.qml              # Singleton: Appearance tokens + harmonized hues (blue/amber/rose/violet) + typography axes
    ├── FileManagerFormat.js              # Formatting, 26 file kinds, ROM platforms, folder icon presets, quantized thumb buckets
    ├── FileManagerLangs.js               # Simple-icons SVG path catalog + brand/language hex & contrast pairs (Phase 12A)
    ├── FileManagerStore.qml              # App state: tabs, panes, history, selection, clipboard, details, home blocks, sidebar layout, hubs, persistence
    ├── chrome/
    │   ├── FileManagerSidebar.qml        # Brand header, Edit Sidebar mode, collapsible/custom rail groups, TransferDeck, pinned Trash
    │   ├── ConnectServerSheet.qml        # Lazy SMB/SFTP server connection side sheet
    │   ├── TransferDeck.qml              # Stacked transfer progress card + collapsed WavyRing
    │   ├── FileManagerTabBar.qml         # Inverted-corner tabs, + button, Split toggle, morphing Close button
    │   └── FileManagerToolbar.qml        # NavGroup, Breadcrumb, SearchBox, Actions, inline More pill, SplitButtons, Details toggle
    ├── views/
    │   ├── PanesHost.qml                 # Single / Dual-pane layout, swap button, per-pane split header, lazy page router
    │   ├── FolderView.qml                # Header + TileSlider + FilterChips + Virtualized GridView/ListView + Marquee + Contextual SelectionBar + FabMenu
    │   ├── FileTileDelegate.qml          # Grid tile + FolderArt + FileThumb + Corner pills + Git/Phone/Tag Badges + Inline Rename
    │   ├── FileListDelegate.qml          # List row + Sticky sortable header + Date group headers + lang/brand SVG badges
    │   ├── FileThumb.qml                 # Quantized media thumbs + all 12 SpecialThumb procedural art renderers + lang/brand badges
    │   ├── FolderArt.qml                 # Layered folder icon with peeking thumbnails & 3D drop-open tilt
    │   ├── SettingsView.qml              # Dedicated M3E Settings page (appearance, shortcuts, cache, C++ helper, system/portal integration)
    │   └── QuickPreviewOverlay.qml       # Spacebar QuickLook lightweight previewer (Phase 15)
    ├── details/
    │   ├── DetailsPanel.qml              # Push side sheet host + header (wide toggle, pin/auto/off, close)
    │   ├── DetailsCommon.qml             # InfoRows, SectionTitle, Composition bar, Ranked bars, GitBanner
    │   ├── ItemDetails.qml               # Single file/folder preview, custom icon picker, permissions, checksum, metadata, tags
    │   ├── MultiDetails.qml              # Fanned 3-card stack, count digits, composition, bulk actions
    │   ├── DiskDetails.qml               # WavyRing gauge, Used/Free cards, Ranked folders, Hardware/SMART InfoRows
    │   ├── FolderCollectionDetails.qml   # FolderDetails, CollectionDetails (Recent/Starred/Smart), TrashDetails
    │   ├── HomeDetails.qml               # Total storage bar, live Activity timeline, Customize Home button
    │   ├── RepoDetails.qml               # Global Git overview & Selected Repo details (langs, contributors, CI, about)
    │   └── HubDetails.qml                # Contextual Details views for Games, Rules, and Workspaces (Phase 13)
    ├── home/
    │   ├── HomeView.qml                  # 12-col dense bento grid, Edit Mode bar, drag-to-reorder, S/M/L resize, hide/restore
    │   ├── HomeHeroBlock.qml             # Welcome hero, ornaments, global search, quick nav pills
    │   ├── HomeMediaBlocks.qml           # Phone frame, Multi-browse Gallery carousel, Memories card
    │   ├── HomeStorageBlocks.qml         # Drives wavy rings, Recent timeline, Favorites tiles, Types waffle chart, Activity bars
    │   ├── HomeUtilityBlocks.qml         # Continue, Cleanup, Quick actions, Cloud, Tags, Clipboard ticket, Trash card
    │   └── HomeContribBlock.qml          # GitHub 53-week contribution heatmap + streaks + tooltip
    ├── repos/
    │   ├── ReposView.qml                 # Host for Overview vs RepoPage + RegisterSheet side sheet
    │   ├── ReposOverview.qml             # Header, Needs attention list, RepoCard grid, Latest commits feed
    │   ├── RepoPage.qml                  # Repo header, branch dropdown, Fetch/Pull/Push bar, WavyBar op, 5 stats cards, Tab bar
    │   ├── CommitsTab.qml                # Virtualized commit list with multi-lane branch/merge graph
    │   ├── BranchesTab.qml               # Create branch form + diverging Behind/Ahead bars + Checkout/PR
    │   ├── ChangesTab.qml                # Staged/Unstaged groups + sticky Commit Composer + clean tree empty state
    │   ├── PRsTab.qml                    # Pull requests list with state tones, diff stats, comments, CI dot
    │   └── RegisterSheet.qml             # Track-a-project side sheet (folder picker, git init / gh repo create)
    └── hubs/                             # New Prototype v2 Sidebar Pages (Phase 13, all lazy-loaded via Loader)
        ├── SmartView.qml                 # Live dynamic Smart Folders bar + FolderView host
        ├── SpaceLensView.qml             # Interactive 3-ring sunburst storage analyzer + Duplicates/Huge/Forgotten
        ├── WorkspacesView.qml            # Cross-folder project contexts, drag-and-drop Kanban board, linked files & Notes
        ├── RulesView.qml                 # Visual When → If → Then automation rules builder & runner
        └── GamesView.qml                 # Real Steam / Executable / Emulator game hub + AddGameSheet

scripts/filemanager/
├── fs_helper.cpp / fs_helper             # Native C++17 accelerator (26 file kinds, lsblk/mounts, trash, search, du, meta, inotify watch)
├── fs_helper.py                          # Python 3 stdlib parity fallback
├── build_helper.sh                       # Portable C++ helper builder (Arch/Fedora/derivatives)
├── thumb_helper.py                       # Bounded async freedesktop thumbnail generator (images, video, pdf)
├── transfer_worker.py                    # Chunked async copy/move worker with JSON progress, conflict modes, pause/resume/cancel
├── git_helper.py                         # Real local git + gh CLI JSON wrapper
├── contrib_helper.py                     # Real GitHub GraphQL / local git 53-week contribution calendar
├── home_media_helper.py                  # Real XDG Pictures, KDE Connect, iiLink, GVFS MTP media bridge
├── home_insights_helper.py               # Real home category breakdown, activity, duplicates, cleanup & utility stats
├── net_mount_helper.py                   # Real gio mount PTY credential helper for SMB/SFTP
├── spacelens_helper.py                   # Real depth-3 disk tree, verified duplicates, huge & forgotten files scanner (Phase 13C)
├── rules_engine.py                       # Real automation rules evaluator & executor (Phase 13E)
├── games_helper.py                       # Real Steam VDF/ACF parser, emulator/ROM detector & session launcher (Phase 13F)
├── launch.sh                             # Shell-independent smart launcher (reuses IPC or starts qs -p directly) (Phase 14A)
├── install_system_integration.sh         # Installs/uninstalls .desktop, xdg-mime, FileManager1 D-Bus, and XDG portal (Phase 14B/C)
├── filemanager1_dbus.py                  # org.freedesktop.FileManager1 D-Bus service (ShowFolders/ShowItems/ShowItemProperties) (Phase 14B)
└── xdg_portal_filechooser.py             # org.freedesktop.impl.portal.FileChooser D-Bus backend launching filemanager-picker.qml (Phase 14C)
```

---

## 4. Phased Implementation Roadmap (From Absolute Zero)

> **Execution Strategy:** Implement **one phase (or sub-phase) per session**. Do not skip ahead. At the end of each phase, run the [Verification Measurement Protocol](#13-verification-measurement-protocol-run-after-every-phase), verify visual parity against the prototype, and confirm PSS is within budget before moving on.

---

### Phase 0 — Standalone App Skeleton, Design Tokens & Shell Integration — ✅ DONE (2026-11-28)

**Goal:** Boot a clean, empty, live-themed File Manager window in its own `qs -p` process, fully wired into the shell's launcher, IPC, Settings, and Hyprland shortcuts, with minimal PSS and 0 warnings.

#### Status & Verified Results (2026-11-28)
- **Implemented files:**
  - `apps/filemanager.qml` — `ApplicationWindow` (`"File Manager"`, `ScreenFitScale`, `onClosing: Qt.quit()`, debounced 280 ms `gcTimer`, `IpcHandler` target `"filemanager"` with `open(path)`, `openTab(path)`, `quit()`, live M3E frame skeleton with collapsible sidebar slot and lazy-loaded details slot).
  - `apps/filemanager/qmldir` — Registers `FileManagerStyle` singleton and `FileManagerStore`.
  - `apps/filemanager/FileManagerStyle.qml` — Live `Appearance`/`colors.json` surface ladder, M3 accents, light/dark-safe harmonized semantic hues (`blue`, `amber`, `rose`, `violet` via `ColorUtils.colorWithHueOf`), fixed small set of variable-font axis presets (to prevent FreeType mmap bloat), radii helpers, and motion tokens.
  - `apps/filemanager/FileManagerStore.qml` — Tab/pane/history/selection/clipboard/details/home-blocks state model with atomic JSON persistence to `${Directories.appsState}/filemanager.json` (`FileView` with `printErrors: false`).
  - Shell integrations (no `.desktop`): `modules/common/Config.qml` (`fileManagerApp`), `modules/common/ShellActionRegistry.qml` (`id: "filemanager"`, `icon: "folder_open"`, `appIds`, search keywords), `GlobalStates.qml` (`openFileManagerApp`, IPC `filemanager`, `GlobalShortcut` `quickshell:fileManagerOpen`), `modules/settings/configs/OverlaysConfig.qml` (`AppCard` with Floating/Tiling & Set shortcut chips), `modules/settings/configs/hyprland/HyprShortcutsPage.qml` (1-click `Super + Alt + F` toggle).
- **Verification & Metrics:**
  - Logs: **0 warnings, 0 errors** (`qs -p apps/filemanager.qml`).
  - Floating launch via shell IPC (`qs -c ii ipc call filemanager open`): verified in Hyprland as `floating: true`, `size: [1440, 860]`, `class: org.quickshell`.
  - IPC reuse & exit: `open ~/Pictures`, `openTab ~/Downloads`, `quit` all succeeded with **0 remaining processes**.
  - RAM (`/proc/<pid>/smaps_rollup`): **PSS 150.7 MB** | **Pss_Anon 63.1 MB** | **Rss 245.1 MB** | **Children: 0** | **Shell retention after close: 0 MB** (well below the 400–500 MB hard cap; note that GPU/Wayland/Qt6/font shared mappings account for ~87 MB of PSS while anonymous heap is only ~63 MB, matching `apps/files.qml`).
  - `scripts/apps/sync_app_appearance.py --check`: **up to date**.
- **Next Phase:** **Phase 1 — Core Filesystem, Mounts, Trash & Metadata Backend**.

#### Deliverables
1. **Entrypoint (`apps/filemanager.qml`):**
   - Header pragmas matching `apps/files.qml` / `apps/email.qml` (`UseQApplication`, `QS_NO_RELOAD_POPUP=1`, `QT_QUICK_CONTROLS_STYLE=Basic`, `QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000`).
   - `ApplicationWindow` with title `"File Manager"`, screen-relative default footprint (`Math.min(1600, Math.round((Screen.width || 1920) * 0.88))` × `Math.min(900, Math.round((Screen.height || 1080) * 0.84))`), `minimumWidth: 880`, `minimumHeight: 560`, `onClosing: Qt.quit()`.
   - `IpcHandler { target: "filemanager" }` exposing:
     - `open(path: string)` — focuses/raises window and navigates to `path` (or `"home"` if empty).
     - `openTab(path: string)` — opens a new tab at `path`.
     - `quit()` — calls `Qt.quit()`.
   - Debounced `gcTimer` (280 ms) wired to view/tab transitions.
   - Wrap content in `ScreenFitScale` when viewport is smaller than design dimensions.
2. **Design Tokens Singleton (`apps/filemanager/FileManagerStyle.qml`):**
   - Maps all surface ladder tokens from `Appearance`:
     - `colSurface` (`m3background` / `colLayer0`), `colSurfaceLow` (`colLayer1`), `colSurfaceContainer` (`m3surfaceContainer`), `colSurfaceHigh` (`m3surfaceContainerHigh`), `colSurfaceHighest` (`m3surfaceContainerHighest`), `colLayer2` (+ Hover/Active).
   - Harmonized semantic hue palette (`primary`, `secondary`, `tertiary`, `blue`, `amber`, `rose`, `violet`) providing `{ container, onContainer, accent }` pairs that **dynamically adapt to light/dark mode** and `Appearance.m3colors` (never static hex strings that break in light mode).
   - Typography variable-axis presets matching `index.css` & `material3-expressive.md`:
     - `axesRound` (`ROND: 100`), `axesDigits` (`wght: 760, wdth: 30, ROND: 100`), `axesDisplay` (`ROND: 100, wdth: 112`), `axesCondensed` (`wdth: 62`), `axesWide` (`wdth: 125`), `axesSlant` (`slnt: -10`), `axesCaption` (`wdth: 110, wght: 700`).
   - Motion helpers bound to `Appearance.animation.*` and `Appearance.reducedMotion`.
3. **App State & Persistence (`apps/filemanager/FileManagerStore.qml`):**
   - Loads/saves JSON preferences atomically in `${Directories.appsState}/filemanager.json`: `railCollapsed`, `detailsMode` (`"pinned"|"auto"|"off"`), `showHidden`, `defaultView` (`"grid"|"list"`), `defaultTileSize` (`146`), `homeBlocks` (order/size/hidden), `trackedRepos` (paths), `starredPaths`, `fileTags`.
   - Tab & Pane state model (`tabs[]`, `activeTabId`, `panes[]`, `activePaneIndex`, `history[]`, `idx`, `sel[]`, `anchor`, `sort`, `dir`, `filter`, `query`, `renamingId`, `clip`).
4. **First-Class Shell Integration (No `.desktop` File):**
   - `modules/common/Config.qml`: Add `fileManagerApp: JsonObject { property bool enable: true; property bool openFloating: true }`.
   - `modules/common/ShellActionRegistry.qml`: Register `{ id: "filemanager", name: "File Manager", icon: "folder_open", category: "shell", searchable: true, enabled: () => Config.options.fileManagerApp?.enable ?? true }` + add `"filemanager"` to `appIds` + keywords (`files`, `file manager`, `explorer`, `folders`, `directories`).
   - `GlobalStates.qml`: Add `openFileManagerApp(path = "")` (reuses running instance via `qs -p apps/filemanager.qml ipc call filemanager open <path>`; otherwise launches floating `[float; center]` via `hyprctl dispatch 'hl.dsp.exec_cmd(...)'` or tiling), IPC target `filemanager`, and `GlobalShortcut { name: "fileManagerOpen" }`.
   - `modules/settings/configs/OverlaysConfig.qml`: Add `AppCard` with enable switch, **Floating / Tiling** chip, live shortcut display, **Set shortcut** link, and **Open** button.
   - `modules/settings/configs/hyprland/HyprShortcutsPage.qml`: Add 1-click toggle to bind/unbind `Super + Alt + F` → `quickshell:fileManagerOpen` in `~/.config/hypr/custom/keybinds.lua`.

**Exit Criteria:** App launches from Launcher, Settings `AppCard`, IPC, and `Super + Alt + F` in Floating & Tiling; reacts live to `colors.json` theme change; `0` warnings; PSS ≤ 115 MB; `0` children; `0` RAM retained after close.

---

### Phase 1 — Core Filesystem, Mounts, Trash & Metadata Backend — ✅ DONE (2026-11-28)

**Goal:** Build the real Linux backend layer with a native C++17 accelerator (portable across Fedora, Arch, and derivatives) + automatic Python 3 fallback so no UI phase ever needs mock data.

#### Status & Verified Results (2026-11-28)
- **Implemented files:**
  - `scripts/filemanager/fs_helper.cpp` + compiled `scripts/filemanager/fs_helper` — Pure C++17 + POSIX native helper (zero external library dependencies; compiles with only `g++` or `clang++` on Arch, Fedora, and derivatives). Implements all 18 subcommands: `ping`, `list` (with `statvfs` + folder `childCount` + up to 2 image previews for `FolderArt`), `search` (bounded depth/limit/4.5s timeout), `roots` (`/proc/mounts` + `/run/user/$UID/gvfs` for disks, external USB, MTP phones, SMB/SFTP, rclone/cloud), `trash-list`, `trash`, `trash-restore`, `trash-delete`, `trash-empty`, `recent` (`recently-used.xbel`), `mkdir`, `touch`, `rename`, `meta` (native PNG/JPEG/GIF/BMP/WebP header dimensions + `ffprobe`/`pdfinfo`), `du` (depth-1 with 5s timeout), `eject`, `compress`, `extract`.
  - `scripts/filemanager/build_helper.sh` — Portable `check` / `build` / `rebuild` script auto-detecting `g++`/`clang++` and distro (`fedora`, `arch`, derivatives) with atomic temp+mv build and `./fs_helper ping` self-check.
  - `scripts/filemanager/fs_helper.py` — Complete Python 3 stdlib fallback implementing the exact same 18 subcommands and JSON schema.
  - `apps/services/FileManagerService.qml` — Slim `Singleton` in `apps/services/` (zero shell-service imports, 0 idle child processes) preferring the C++ binary with automatic transparent fallback to `fs_helper.py` on missing/incompatible binary or error. Exposes `helperReady`, `helperCanBuild`, `helperBuilding`, `helperBuildError`, `helperCompiler`, `helperDistro`, `activeBackend`, `checkHelper()`, and `rebuildHelper(cb)` for future in-app UI rebuild button.
- **Verification & Benchmarks:**
  - Parity tests (`ping`, `roots`, `list ~`, `trash-list`, `recent`, `mkdir`, `touch`, `rename`, `search`, `meta`, `du`): **100% PASS** on both C++ and Python backends.
  - Warm benchmark on `/usr/bin` (4,046 entries, 3-run median): **C++ `fs_helper` = 10.9 ms** vs **Python fallback = 65.8 ms** (**6× faster**).
  - QML app with `FileManagerService.loadRoots()` active: **0 warnings, 0 errors**, **PSS 150.6 MB**, **Pss_Anon 63.4 MB**, **0 idle children**.
- **Deferred UI Item (marked for later phase):**
  - [ ] **In-app Rebuild Native Helper UI button** (wire to `FileManagerService.rebuildHelper()`, showing active backend `C++` / `Python fallback`, compiler/distro, build spinner, and error feedback — add in **Phase 3/10** inside the app's settings/more menu or `HomeDetails`).
- **Next Phase:** **Phase 2 — Responsive Collapsible Sidebar (Clock-Style Rail) & Shared Rail Widgets**.

---

### Phase 2 — Responsive Collapsible Sidebar (Clock-Style Rail) & Shared Rail Widgets — ✅ DONE (2026-11-28)

**Goal:** Build the exact prototype sidebar (`Sidebar.tsx`) using the responsive, collapsible, animated `ClockRail` architecture.

#### Status & Verified Results (2026-11-28)
- **New Reusable Shell Widgets (`modules/common/widgets/`, zero shell-service dependencies):**
  - `M3ERailItem.qml` — Dynamic notch corner radii (`23px` outer/active/pressed/dragOver/adjacent, `6px` inner joins), leading `32×32` circular icon badge, optional thin usage progress bar, count badge (`plain`/`tertiary`), trailing value/clickable eject icon, collapsed icon-only mode with `StyledToolTip` + corner badge dot, and hover/press scale feedback.
  - `M3ERailGroup.qml` — Vertical `3px`-spaced group coordinating adjacent-notch rounding across active, pressed, and drag-over rows.
  - `M3ECollapsibleSection.qml` — Expandable section header with rotating `expand_more` chevron and spatial height reveal; flattens cleanly in collapsed rail mode.
- **App Sidebar (`apps/filemanager/chrome/FileManagerSidebar.qml`):**
  - Width animates `276px ↔ 76px`; auto-collapses when `window.width < 1100px`.
  - Brand header with morphing `Cookie9Sided` ↔ `Sunny` shape on hover, `"Files"` title, real `<user>@<host> · <N> locations` subtitle (reads `$USER` + `/etc/hostname` + real roots/places count), and collapse/expand button.
  - Real sections: Top group (`Home`, `Recent`, `Starred`), `GitHub` (`Repositories` + tracked repos), `Places` (real XDG user dirs), `Drives` (real internal disks with usage bars & `%`), `Devices` (real removable USB/phones with live `Eject`), `Network & cloud` (real SMB/SFTP/cloud mounts), `TransferDeck` slot (ready for Phase 6), and pinned `Trash` row with real `FileManagerService.loadTrash()` item count.
- **Verification & Metrics:**
  - Logs: **0 warnings, 0 errors** across boot + `open ~/Pictures`, `open trash`, `open home`, and `quit`.
  - RAM (`/proc/<pid>/smaps_rollup`): **PSS 168.2 MB** idle → **171.4 MB** post-nav (**Pss_Anon 85.4 → 87.9 MB**), **Children: 0**.
- **Note:** Drag-and-drop drop-target handlers on sidebar rows will be wired alongside the drag-and-drop engine in **Phase 5**.
- **Next Phase:** **Phase 4 — FolderView: Virtualized Grid & List, Tile Size Preview System & File/Folder Art**.

---

### Phase 3 — Top Chrome: Tab Bar, Expressive Toolbar, Breadcrumb, Menus & Snackbar — ✅ DONE (2026-11-28)

**Goal:** Build the top navigation chrome (`TopBar.tsx`), reusable grouped context menu (`menu.tsx`), and undo snackbar (`Snackbar.tsx`).

#### Status & Verified Results (2026-11-28)
- **New Reusable Shell Widgets (`modules/common/widgets/`, zero shell-service dependencies):**
  - `M3EGroupedMenu.qml` — Multi-group stacked popup (`22px` outer / `8px` inner radii, `3px` gap, `StyledRectangularShadow`, `menu-in` animation, checkmarks, shortcut hints, danger error-container hover, `Esc`/click-outside/wheel dismiss, internal `Loader` = 0 RAM when closed).
  - `M3ESnackbar.qml` — Bottom-centered M3 inverse-surface toast with leading icon, truncated message, optional Undo button, close button, and internal `Loader` = 0 RAM when hidden.
- **App Top Chrome (`apps/filemanager/chrome/`):**
  - `FileManagerTabBar.qml` — Active tab with inverted bottom concave corners (`RoundCorner`) joining the Toolbar seamlessly, floating pill inactive tabs with hover close button and middle-click close, split-pane dual-location indicator, `+` New Tab (`Ctrl+T`), `Split` / `Dual pane` morphing pill (`20px` ↔ `14px`), and morphing `Circle` ↔ `Cookie7Sided` window Close button.
  - `FileManagerToolbar.qml` — Connected `NavGroup` (Back/Forward/Up with press width expansion `46px → 58px`), interactive `Breadcrumb` (`Cookie12Sided` virtual badge, real mount-aware path segments, `...` overflow dropdown for >4 segments, click-to-edit path `TextInput`, hover `wl-copy` path button, FS badge), expanding `SearchBox` (`Ctrl+F`, `44px ↔ 230px`), Cut/Copy/Paste/Rename/Trash actions, inline-expanding `"More"` pill (Share, Compress, Open in terminal, Select all, Invert selection, Hidden files, Properties), `SplitButton`s for **New** (wired to real `FileManagerService.createFolder`/`createFile`) and **View/Sort**, and Details toggle button.
  - `apps/filemanager.qml` — Wired `FileManagerTabBar`, `FileManagerToolbar`, global keyboard shortcuts (`Ctrl+T/W/F/L`, `Alt+Left/Right/Up`), `M3EGroupedMenu`, and `M3ESnackbar`.
- **Verification & Metrics:**
  - Logs: **0 warnings, 0 errors** across boot, `open ~/Pictures`, and `openTab` on deep nested path (>4 segments).
  - RAM (`/proc/<pid>/smaps_rollup`): **PSS 168.1 MB** idle → **171.7 MB** multi-tab deep path (**Pss_Anon 75.8 → 78.7 MB**), **Children: 0**, clean exit on IPC `quit`.
- **Next Phase:** **Phase 4 — FolderView: Virtualized Grid & List, Tile Size Preview System & File/Folder Art**.

---

### Phase 4 — FolderView: Virtualized Grid & List, Tile Size Preview System & File/Folder Art — ✅ DONE (2026-11-29)

**Goal:** Implement the complete file browsing experience (`FolderView.tsx` + `FileTile.tsx`) with strict virtualization and quantized thumbnail sizing.

#### Status & Verified Results (2026-11-29)
- **New Reusable Shell Widgets (`modules/common/widgets/`, zero shell-service dependencies):**
  - `M3ESplitTrackSlider.qml` — Expressive split-track slider (`88..240` px, `colPrimary` / `colSecondaryContainer` tracks, vertical handle narrowing `4px → 2px` on drag, mouse wheel step ±8, floating value pill while dragging).
  - `M3EChip.qml` — Dashed-outline unselected pill (`DashedBorder`) morphing into filled `colSecondaryContainer` (`10px` radius) when selected, supporting `symbol`, `dotColor`, `label`, and `trailingCount`.
  - `M3EEmptyState.qml` — Expressive `MaterialShapeWrappedMaterialSymbol` + display title + subtitle + optional primary CTA pill.
- **File & Folder Art + Virtualized Views (`apps/filemanager/views/` + `FileManagerFormat.js`):**
  - `FileManagerFormat.js` — Formatting (`fmtSize`, `fmtAgo`), kind/icon/hue classification, hash, and quantized thumbnail resolution buckets (`128` / `256` / `320` px) so dragging `TileSlider` never churns GPU textures.
  - `FolderArt.qml` — Pure Rectangle + `ClippingRectangle` layered folder art (zero `Canvas` per delegate), up to 2 peeking `96×96` async photo previews or paper sheets lifting on hover/drag-over, and 3D X-axis perspective tilt on the front flap during `dropOver`.
  - `FileThumb.qml` — `ClippingRectangle` quantized async thumbnails (`cache: false`, zero `layer.enabled` / `OpacityMask`) for images + procedural M3E art for video, audio waveform, archive zipper, iridescent ISO disc, app/design badges, and paper previews (spreadsheet grid, slides, syntax-colored code, generic doc/PDF) with kind-gated `Repeater` models.
  - `FileTileDelegate.qml` & `FileListDelegate.qml` — Virtualized Grid & List delegates with morphing selection radii, compact mode (`< 110px`), corner pills, star badge, lazy-loaded selection checkmark `Loader` (0 idle `Canvas`), and inline `RenameInput` auto-selecting filename stem before extension.
  - `FolderView.qml` — Virtualized `GridView` and `ListView` (with sticky 4-column sortable header), real `FileManagerService` data (`listDir`, `searchDir`, `loadTrash`, `loadRecent`, `starredPaths`), dynamic `M3EChip` type filters, click / `Shift` range / `Ctrl` toggle selection, context menus (`M3EGroupedMenu`), full keyboard shortcuts, bottom-left status pill, bottom-center Floating Selection Toolbar, hover-expanding FAB, and `M3EEmptyState`.
  - `apps/filemanager.qml` — Wired `FolderView` inside a `Loader` (`active: isFolderPage`) so navigating to `Home` or `Repos` unloads it cleanly and triggers `gcTimer`.
- **Verification & Stress-Test Metrics (`qs -p apps/filemanager.qml`):**
  - Logs: **0 warnings, 0 errors** across `$HOME`, `~/Pictures`, `/usr/bin` (4,046 entries), `trash`, `home`, and `quit`.
  - RAM (`/proc/<pid>/smaps_rollup`):
    - Idle (`home`): **171.4 MB PSS** (`86.8 MB` anon)
    - Home folder (`~`): **191.8 MB PSS** (`104.6 MB` anon)
    - Pictures (real thumbnails): **196.4 MB PSS** (`109.2 MB` anon)
    - `/usr/bin` (4,046 entries): **207.2 MB PSS** (`119.8 MB` anon)
    - Trash: **207.0 MB PSS** (`119.4 MB` anon)
    - Back to Home (unloaded): **205.6 MB PSS** (`118.0 MB` anon)
    - **Children:** `0` across all states.
- **Follow-up Enhancements (for Phase 5/6/7):**
  - Rubber-band marquee drag selection (pairs with Phase 5 drag-and-drop).
  - Paste wiring to `TransferService` (Phase 6).
  - **Custom Folder Icon & Hue Picker** (Phase 7 `ItemDetails` / folder context menu — uses the complete `FOLDER_ICON_PRESETS` catalog already ported into `FileManagerFormat.js` and persists per-folder overrides in `${Directories.appsState}/filemanager.json`).
- **Next Phase:** **Phase 5 — Split-Pane View & Drag-and-Drop Engine**.

---

### Phase 5 — Split-Pane View & Drag-and-Drop Engine — ✅ DONE (2026-11-29)

**Goal:** Enable dual side-by-side panes (`Panes.tsx`), rubber-band marquee multi-selection, and complete intra-pane, cross-pane, and sidebar drag-and-drop.

#### Status & Verified Results (2026-11-29)
- **Implemented files:**
  - `apps/filemanager/views/PanesHost.qml` — Dual side-by-side pane host (`28px` radius, `surface-low`, `12px` gap) using an integer `Repeater` model (`1` or `2`) so selection/navigation updates never destroy active `FolderView` instances; `48px` split header with morphing active-location pill (`12px` active / `16px` inactive), truncated full path, `FOCUSED` caption, close pane button, click-to-focus on inactive pane, and centered floating `swap_horiz` button rotating `+180°` with spatial curve on each swap.
  - `apps/filemanager/views/FolderView.qml` — Added **rubber-band marquee multi-selection** (click-and-drag on empty space in GridView, ListView, or side margins; sets `interactive: !marqueePressed` + `preventStealing: true` to block scroll while dragging; exact prototype `.marquee` styling with `12% primary` fill, `14px` radius, and `2px` dashed `primary` `DashedBorder`; supports `Ctrl`-additive marquee), **cross-pane dashed `tertiary-container` drop overlay** (`Drop into "<folder>"` / `Copy into "<folder>"`), folder drop-target hit-testing (triggers 3D X-axis `FolderArt` tilt), `"Open in other pane"` context action, `"Copy to other pane"` (`arrow_split`) selection bar button, and live `FileManagerService.directoryMutated` auto-sync across split panes.
  - `apps/filemanager/views/FileTileDelegate.qml` & `apps/filemanager/views/FileListDelegate.qml` — Added `preventStealing` pointer drag initiation (`>6px` threshold) supporting single or multi-selection drag and `Ctrl`-copy mode.
  - `apps/filemanager/FileManagerStore.qml` & `apps/filemanager.qml` — Added centralized in-window drag state, floating **M3E Drag Ghost Pill** (item count badge + filename / live target label + Copy/Move color cue), and real drop execution (same-mount move, cross-mount or `Ctrl`-held copy, and Trash drop).
  - `modules/common/widgets/M3ERailGroup.qml` & `apps/filemanager/chrome/FileManagerSidebar.qml` — Wired `hitTestRow()` / `hitTestDrop()` across Places, Drives, Devices, Network, and Trash rows (highlighting hovered row with `tertiaryContainer` + `download` icon + dynamic notch radii).
  - `scripts/filemanager/fs_helper.cpp` (rebuilt), `scripts/filemanager/fs_helper.py`, `apps/services/FileManagerService.qml` — Added collision-safe, cross-fs-safe `move` and `copy` subcommands + `directoryMutated(dirPath)` signal and `rootMountOf(path)` helper.
- **Verification & Metrics:**
  - `move` / `copy` parity test (C++ + Python, including collision auto-renaming): **100% PASS**.
  - Logs (`qs -p apps/filemanager.qml`): **0 warnings, 0 errors**.
  - RAM (`/proc/<pid>/smaps_rollup`): Idle (`home`) **168.3 MB PSS** (`86.2 MB` anon) → `~` **225.4 MB PSS** → `~/Pictures` **232.4 MB PSS** (`145.9 MB` anon) | **Children: 0**.
- **Next Phase:** **Phase 6 — Transfer Deck & Real Async Copy/Move Queue**.

#### Deliverables
1. **`PanesHost.qml`:**
   - Renders 1 or 2 `PaneView` containers (`28px` radius, `surface-low`, `12px` gap).
   - In split mode: each pane gets a `48px` header with morphing active-location pill (`12px` active / `16px` inactive), truncated full path, `FOCUSED` caption on active pane, and close pane button.
   - Centered floating `swap_horiz` button (`tertiary-container`, rotates +180° with spatial curve on each swap).
   - Clicking anywhere inside an inactive pane focuses it (`focusPane`).
2. **Drag-and-Drop Engine:**
   - Drag single item or current multi-selection with clean drag ghost pill (item count + name).
   - Drop onto folder tile/row: same-pane same-drive → immediate move; cross-drive or `Ctrl` held → queued copy/move transfer.
   - Drop onto inactive split pane: shows dashed `tertiary-container` overlay (`Drop into "<folder>"`).
   - Drop onto Sidebar rows (Places, Drives, Devices, Trash): highlights row and executes move/copy/trash.

**Exit Criteria:** Dragging files between split panes, into subfolders, and onto Sidebar Trash/Places works reliably with visual drop states matching the prototype.

---

### Phase 6 — Transfer Deck & Real Async Copy/Move Queue — ✅ DONE (2026-11-29)

**Goal:** Replace simulated transfers with a real background file transfer worker and the stacked M3E `TransferDeck` (`Sidebar.tsx:TransferDeck`).

#### Status & Verified Results (2026-11-29)
- **New Reusable Shell Widgets (`modules/common/widgets/`, zero shell-service dependencies):**
  - `M3EWavyProgressBar.qml` — Scene-graph `QtQuick.Shapes` wavy progress bar (0 Canvas bitmap RAM); amplitude smoothly flattens to `0` when paused/done and wave sliding animates only while `running && visible && !reducedMotion`.
  - `M3EWavyProgressRing.qml` — Scene-graph `QtQuick.Shapes` wavy circular progress ring (also wired into `DiskDetails.qml` for the prototype wavy storage ring).
- **Backend & Service:**
  - `scripts/filemanager/transfer_worker.py` — Pure Python 3 stdlib chunked (`256 KB`) copy/move worker with instant same-fs atomic `os.rename()` for moves, recursive folder copy, symlink & timestamp preservation, collision-safe unique naming, smoothed EMA speed & ETA JSON streaming, real `pause`/`resume`/`cancel` over `stdin`, partial destination cleanup on cancel, and clean exit on `stdin` EOF/`SIGTERM` (0 orphan processes).
  - `apps/services/TransferService.qml` — Slim `Singleton` FIFO queue spawning `transfer_worker.py` only while a transfer is active (`0` idle children), emitting `FileManagerService.directoryMutated` + `transferFinished` / `transferFailed`, auto-clearing finished jobs after 6s, and calling `shutdown()` on `onClosing`/`quit()`.
- **UI & Wiring:**
  - `apps/filemanager/chrome/TransferDeck.qml` — Mounted in `FileManagerSidebar.qml`; renders collapsed `60×60` `M3EWavyProgressRing` or expanded stacked deck (2 peeking layers when queued items exist, `26px` main card transitioning `surfaceHigh` → `tertiaryContainer` on done, source→dest `ShapeIcon`s, `48px` `t-digits` %, speed + ETA, `M3EWavyProgressBar`, morphing `18px↔12px` Pause/Resume pill + Cancel button, expandable remaining queue list with `36×36` mini wavy rings).
  - Wired `Paste` (`Ctrl+V`, Toolbar Paste button, FolderView bg & folder `"Paste inside"` context menus, FAB when clipboard active), `"Copy to other pane"`, and cross-pane/cross-drive/Ctrl-copy DnD drops to `TransferService.enqueue()`.
- **Verification & Metrics:**
  - `transfer_worker.py` automated tests (8 MB chunked copy + pause/resume + cancel cleanup): **100% PASS**.
  - Logs (`qs -p apps/filemanager.qml`): **0 QML warnings, 0 errors**.
  - RAM (`/proc/<pid>/smaps_rollup`): Idle (`home`) **150.4 MB PSS** → `/` (`DiskDetails` with `M3EWavyProgressRing`) **171.7 MB PSS** → `~/Downloads` **183.8 MB PSS** | **Children: 0**.
- **Next Phase:** **Phase 8 — Customizable Home Dashboard (17 Bento Blocks + Edit Mode)**.

#### Deliverables
1. **New Shared Widgets in `modules/common/widgets/`:**
   - `M3EWavyProgressBar.qml` (amplitude smoothly animates to `0` on pause; phase animates only while `running: true` and window visible).
   - `M3EWavyProgressRing.qml`.
2. **Transfer Worker (`scripts/filemanager/transfer_worker.py`) & `apps/services/TransferService.qml`:**
   - Real chunked copy/move (handles files and recursive folders, auto-renames collisions `name (copy).ext` or prompts, preserves permissions/timestamps).
   - Streams JSON progress lines (bytes done, total bytes, smoothed speed B/s, ETA seconds, current file, status: `running` / `paused` / `done` / `error`).
   - Supports real **Pause / Resume** (worker suspends chunk loop cleanly without corrupting state) and **Cancel** (cleans up partial destination files).
   - Auto-terminates cleanly if app exits.
3. **`TransferDeck.qml`:**
   - **Collapsed Rail:** `60×60` `M3EWavyProgressRing` with centered `t-digits` percentage (or checkmark when done) and tooltip.
   - **Expanded Rail:**
     - Stacked deck effect (2 peeking rounded layers below main card when `rest.length > 0 && !open`).
     - Main card (`26px` radius, `surface-high` running/paused → `tertiary-container` when done): source→dest drive `ShapeIcon`s, `+N` expand pill, title (`Copying/Moving/Finished <label>`), subtitle (`N items · From → To`), `52px` `t-digits` percentage, speed + ETA, `M3EWavyProgressBar`, morphing Pause/Resume pill (`18px` ↔ `12px` radius) + Cancel button.
     - Expandable queue list showing remaining transfers with `36px` mini `M3EWavyProgressRing` + individual pause/resume toggle.
     - Auto-clears finished transfers after 6 seconds and posts a completion `M3ESnackbar`.

**Exit Criteria:** Copying a multi-GB file/folder shows real speed/ETA, pauses/resumes cleanly, cancels without leaving corrupt files, and leaves 0 orphan worker processes on exit.

---

### Phase 7 — Contextual Details Side Sheet (`DetailsPanel`) — ✅ DONE (2026-11-29)

**Goal:** Implement the push-layout `DetailsPanel` (`Details.tsx`) with all 8 contextual modes, unloaded when closed, plus the Custom Folder Icon & Hue Picker.

#### Status & Verified Results (2026-11-29)
- **New Reusable Shell Widget (`modules/common/widgets/`, zero shell-service dependencies):**
  - `M3ESideSheetSlot.qml` — Animated push-layout right side sheet container with negative-margin gap compensation and `shouldMount` for lazy unloading (0 RAM when hidden).
- **Implemented App Details Components (`apps/filemanager/details/`):**
  - `DetailsPanel.qml` — Push-layout right side sheet (`352px` default, `520px` when `wide` media preview is active) with `64px` header (`DETAILS` caption + dynamic context title, Enlarge/Shrink toggle, Pin/Auto `push_pin` toggle, Close button) and lazy `Loader` (`active: shouldMount`).
  - Shared building blocks: `DetailsSectionTitle.qml`, `DetailsInfoRows.qml` (grouped `surfaceHighest` rows with `18px` outer / `6px` inner radii & cycling `MaterialShape` icons), `DetailsComposition.qml` (`36px` segmented bar + 2-col legend), `DetailsRanked.qml` (numbered `t-digits` progress rows).
  - `ItemDetails.qml` + `LazyVideoPreview.qml` — `FolderArt` / zoomable `Image` / fast-thumb + lazy `QtMultimedia` `VideoOutput` (loaded ONLY on Play click) / `FileThumb` preview, Title + Type pill + Size, **Custom Folder Icon & Hue Picker** (all 28 `FOLDER_ICON_PRESETS` + 7 harmonized hues, persisted in `${Directories.appsState}/filemanager.json` and live-applied to `FolderArt` & `FileListDelegate`), 4-button Quick Actions grid (incl. Trash Restore/Delete), `DetailsInfoRows` with real async `FileManagerService.loadMeta()`, folder `DetailsComposition`, and interactive persisted `Tags` chips.
  - `MultiDetails.qml` — Fanned 3-card stack, `84px` count digits, total size, `DetailsComposition`, and real `Compress to .zip` via `FileManagerService.compressItems()`.
  - `DiskDetails.qml` — Scene-graph `Shape` storage ring (0 Canvas RAM) with centered `ShapeIcon` & `%`, split Used/Free cards, real async depth-1 `du` `DetailsRanked`, Hardware `DetailsInfoRows`, and Eject action.
  - `FolderCollectionDetails.qml` — `FolderDetails` (tinted hero card, `Composition`, `Largest items`, `Recently changed`), `CollectionDetails` (`Recent`/`Starred`), and `TrashDetails` (`SoftBurst` hero, origin breakdown, real `Restore all` & `Empty trash`).
  - `HomeDetails.qml` — Real `Total storage` multi-drive card across `FileManagerService.roots`, real recent activity timeline, and `Customize home` button.
  - `RepoDetails.qml` — Clean Phase 7 skeleton ready for `GitService` in Phase 9.
- **Verification & Metrics:**
  - Logs across all modes (`home`, `~`, `/`, `trash`, `recent`, `repos`, `~/Pictures`): **0 QML warnings, 0 errors**.
  - RAM (`/proc/<pid>/smaps_rollup`): Idle (`home`) **160.8 MB PSS** → `~` **188.7 MB PSS** → `/` **195.9 MB PSS** → `~/Pictures` **211.3 MB PSS** → back to `home` **204.9 MB PSS** | **Children: 0**.
- **Note:** Phase 6 (Transfer Deck & Async Copy/Move Queue) was skipped per user request and remains available to implement anytime; next up is **Phase 8 — Customizable Home Dashboard**.

#### Deliverables
1. **New Shared Widget:** `M3ESideSheetSlot.qml` in `modules/common/widgets/`.
2. **`DetailsPanel.qml`:**
   - Push-layout right side sheet (`352px` default, `520px` when `wide` preview toggle is active; collapses to `0px` with `-12px` margin slide).
   - Header: `"DETAILS"` caption + dynamic context title, Enlarge/Shrink preview toggle (shown for images/videos), Pin/Auto toggle (`push_pin`: `pinned` ↔ `auto`), Close (`off`).
   - Content hosted in a `Loader` (`active: detailsVisible || closeAnimRunning`) so hidden details consume 0 RAM.
3. **Shared Details Subcomponents (`DetailsCommon.qml`):**
   - `InfoRows`: Grouped `surface-highest` rows (`18px` outer / `6px` inner radii) with cycling `MaterialShape` icons (`cookie4`, `clover4`, `sunny`, `pentagon`, `cookie6`, `flower`, `softburst`, `cookie9`, `triangle`, `clover8`).
   - `Composition`: Segmented horizontal bar (`36px` tall, `grow-x` entrance) + 2-column legend by file kind.
   - `Ranked`: Numbered (`t-digits`) progress-bar rows for top space consumers.
   - `GitBanner`: Shown on folders that are tracked Git repos (branch, unpushed/uncommitted summary, clicks straight to `RepoPage`).
4. **All 8 Contextual Views:**
   - `ItemDetails`: `FolderArt` / zoomable image preview / video preview with lazy `QtMultimedia` playback bar / large `Thumb`; type pill + size; `GitBanner`; Phone Quick Share banner; 4-button Quick Actions grid (Open, Send, Star, Trash — or Restore/Copy/Origin/Delete in Trash); `InfoRows` with real EXIF/media metadata; folder `Composition`; interactive `Tags` chips (add/remove real tags).
   - `MultiDetails`: Fanned 3-card preview stack, `88px` count digits, total size, `Composition`, Compress to `.zip` & Send to phone buttons.
   - `DiskDetails`: `236px` `M3EWavyProgressRing`, split Used/Free cards, `Ranked` top folders (real async depth-1 `du`), Hardware/Device `InfoRows` (Model, FS, Mount, SMART health 10-bar meter, Temp, R/W speed, Battery, Link), Free up space & Eject buttons.
   - `FolderDetails`: `GitBanner`, tinted hero size card (`64px` digits + folder/file/total counts), `Composition`, `Ranked` largest items, `Recently changed` list.
   - `CollectionDetails`: `96px` count digits for `Recent` / `Starred`, total size across N drives, `Composition`.
   - `TrashDetails`: `burst` shape hero, total size, count by origin folder, `Restore all` & `Empty trash`.
   - `HomeDetails`: Total storage bar across all real mounts, live today's activity timeline (real file events/transfers/mounts), `Customize home` toggle.
   - `RepoDetails`: (Implemented in Phase 7 skeleton, fully populated with real `GitService` data in Phase 9).

**Exit Criteria:** All 8 modes render accurately; toggling Details off unloads the subtree and triggers `gc()`; video preview never loads `QtMultimedia` until Play is clicked.

---

### Phase 8 — Customizable Home Dashboard (17 Bento Blocks + Edit Mode)

**Goal:** Build the customizable 12-column dense bento `HomeView` (`Home.tsx`) in modular sub-batches, backed 100% by real system data.

#### Phase 8A — Bento Grid Engine, Edit Mode & Core Blocks — ✅ DONE (2026-11-29)
- **Implemented files:**
  - `apps/filemanager/home/HomeView.qml` — 12-column responsive dense bento grid (`150px` row unit, `12px` gap, collapsing gracefully to 6 cols in narrow split panes) with smooth spatial `x`/`y`/`width`/`height` reflow animations, Edit Mode sticky banner (`Editing home`, `Reset`, `Done`), per-block drag handle with drag-to-reorder, dashed edit outlines, top-right floating control pill (`S`/`M`/`L` size pills, `‹`/`›` nudge, Hide eye), and bottom Hidden Cards Recovery Bar (`M3EChip`s). Hosted inside a lazy `Loader` in `PanesHost.qml` so navigating away from Home unloads 100% of its tree.
  - `apps/filemanager/FileManagerStore.qml` — Added persisted `setEditHome`, `sizeBlock`, `hideBlock`, `moveBlock`, `nudgeBlock`, and `resetHomeBlocks` mutations saved atomically to `${Directories.appsState}/filemanager.json`.
  - `apps/filemanager/home/HomeHeroBlock.qml` — `Cookie12Sided` + `Clover8Leaf` ornaments, live date, time-of-day greeting with real OS `$USER`, real free disk space + starred + active transfers summary, working global search form, quick nav pills (`Downloads`/`Pictures`/`Projects`), and `Customize home` button.
  - `apps/filemanager/home/HomeDisksBlock.qml` — Real connected drives/devices grid with `82×82` `M3EWavyProgressRing`s (`amber` >65%, `primary` otherwise) and free space.
  - `apps/filemanager/home/HomeRecentBlock.qml` — Real recently used files vertical timeline with `20px` Google Sans Flex clock digits, hue timeline dots, and `FileThumb`s.
  - `apps/filemanager/home/HomeFavoritesBlock.qml` — Negative-space colored tiles (`22px` → `34px` hover radius morph) for real `starredPaths` with clean empty state.
- **Verification & Metrics:**
  - Logs (`qs -p apps/filemanager.qml`): **0 QML warnings, 0 errors**.
  - RAM (`/proc/<pid>/smaps_rollup`): `Home(Bento)` **154.7 MB PSS** → `~/Downloads` (Home unloaded) **182.3 MB PSS** → `BackToHome` **187.6 MB PSS** | **Children: 0**.

#### Phase 8B — Media & Phone Blocks (`HomeMediaBlocks.qml`) — ✅ DONE (2026-11-29)
  5. `Gallery`: M3E multi-browse hover-expanding photo carousel (4–6 recent real images from `Pictures`, smooth `x`/`width` spatial redistribution on hover, bottom gradient caption on focused photo, quantized `320×320` thumbnails).
  6. `Phone`: Device bezel frame showing real paired/connected phone status & received files (via `org.kde.kdeconnect` DBus, `iiLink` `peers.json`/`incoming`, `Downloads/Received`, `Pictures/Phone`, or GVFS MTP) + live Wi-Fi/battery badge + `Open folder` & `Browse device` (on-demand KDE Connect SFTP mount) buttons (honest offline/disconnected state when unreachable or unpaired).
  7. `Memory`: Full-bleed photo card with `Cookie9Sided`-clipped secondary photo (`MaskMultiEffect`) from real past-year or album photos in `Pictures` (with honest empty state when `Pictures` has no images).
- **Implemented files:**
  - `scripts/filemanager/home_media_helper.py` — One-shot Python helper querying real `XDG_PICTURES_DIR`, KDE Connect DBus, `iiLink` peers/incoming, GVFS MTP mounts, and on-demand SFTP mounting (`0` idle children).
  - `apps/services/FileManagerService.qml` — Added `loadHomeMedia(cb)` and `mountPhoneSftp(deviceId, cb)` with one-shot `Process` lifecycle (`_homeMediaActive` / `_sftpMountActive` guards).
  - `apps/filemanager/home/HomeMediaBlocks.qml` — `Gallery`, `Phone`, and `Memory` blocks (lazily mounted per blockId via `Loader`).
  - `apps/filemanager/home/HomeView.qml` — Enabled `gallery`, `phone`, and `memory` in `implementedIds` and shared a single `loadHomeMedia()` fetch across the three blocks.
- **Verification & Metrics:**
  - Logs (`qs -p apps/filemanager.qml`): **0 QML warnings, 0 errors**.
  - RAM (`/proc/<pid>/smaps_rollup`): `Home(8A+8B)` **199.1 MB PSS** (`Pss_Anon` **134.8 MB**) → `~/Downloads` **203.0 MB PSS** → `BackToHome` **216.7 MB PSS** | **Children: 0**.

#### Phase 8C — Storage & System Insights (`HomeStorageBlocks.qml`) — ✅ DONE (2026-11-29)
  8. `Types`: 60-cell (4×15) waffle chart showing real cached storage breakdown by category (Videos, Images, Documents, Audio, Archives, Code/Apps, Other) with staggered fade-in.
  9. `Activity`: 7-day (`M T W T F S S`) vertical pill bar chart of real file activity counts this week (today highlighted in `primary`).
  10. `Continue`: Real recently opened documents/media (from XDG `recently-used.xbel` / media progress where available) with progress bars.
  11. `Cleanup`: `secondary-container` card with real scannable targets (App cache `~/.cache`, Trash size, optional Duplicates scan) + harmony-colored `StyledSwitch`es + real `Clean now` action with confirmation/toast.

- **Implemented files:**
  - `scripts/filemanager/home_insights_helper.py` — One-shot stdlib backend with `overview` and `clean` actions: bounded home walk (20k files / 7 s, cross-device + dot-dir skip) for real category totals, per-day modified-file counts, verified duplicate groups, real XDG cache/Trash sizes, real `recently-used.xbel` + mpv `watch_later`/`ffprobe` playback positions; 30-min disk cache; duplicate cleanup moves verified copies to XDG Trash (reversible), cache cleanup removes real `~/.cache` entries, trash cleanup empties real XDG Trash.
  - `apps/services/FileManagerService.qml` — Added `loadHomeInsights(cb, force)` / `cleanHomeInsights(targets, cb)`, cached `homeInsights`, and two one-shot `Process`es (0 idle children).
  - `apps/filemanager/home/HomeStorageBlocks.qml` — The four blocks, mapped 1:1 to `Home.tsx` (28px radii, 20px padding, 46/52/48px `t-digits`, 4×15 3px-gap waffle with 8ms stagger and content-sized `shrink-0` left column / width-driven `aspect-square` cells / `flex-wrap` legend exactly as `Types()` (responsive in S/M/L), 7 pill bars with 50ms `grow-y`, 40px `FileThumb` rows with 12→20px radius morph, secondary-container switch family, 40px Clean now pill with two-step confirm). No `Repeater` on unbounded data, zero per-delegate `Canvas`/FBO/`OpacityMask`, quantized thumbs.
  - `apps/filemanager/home/HomeView.qml` — Enabled `types`/`activity`/`continue`/`cleanup` in `implementedIds`, shared one-shot `loadHomeInsights()` fetch, four `Loader`-hosted block components; unloads 100% when leaving Home.
- **Verification & Metrics:**
  - Helper isolated-HOME test: real category bytes, 4 files counted on today's weekday, 2 MiB duplicate group detected; `clean ["duplicates"]` freed 2 MiB, moved one verified copy to Trash, kept one, invalidated cache: **100% PASS**.
  - Logs (`qs -p apps/filemanager.qml` + IPC `open ~/Pictures`, `open home`, `quit`): **0 QML warnings, 0 errors**.
  - RAM (`/proc/<pid>/smaps_rollup`): Idle Home **213.8 MB PSS** (**144.7 MB** anon) → `~/Pictures` **228.8 MB PSS** (**158.7 MB** anon) → back Home **230.2 MB PSS** → shell IPC floating launch **212.3 MB PSS** | **Children: 0** in every state, **0 processes after `quit`**.
  - Floating (`qs -c ii ipc call filemanager open`): `floating: 1`, `size: 1440,860` — verified; Tiling (direct `qs -p`): `floating: 0` — verified (Phase 0 behavior unchanged).
  - **Limitation:** per the operator's request, no screenshots were taken during this session, so pixel-level visual parity of the four blocks was verified by 1:1 code mapping against `Home.tsx` rather than by image diff. The `cache` and `trash` clean branches were implemented but **not executed** against the real home (only the reversible `duplicates` branch was exercised in an isolated HOME); they require an explicit user click to run.
- **Next Phase (completed below):** **Phase 8D — Utility Blocks (`HomeUtilityBlocks.qml`: Quick, Cloud, Tags, Clipboard, TrashCard)**.

#### Phase 8D — Utility Blocks (`HomeUtilityBlocks.qml`) — ✅ DONE (2026-11-29)
  12. `Quick`: 6 expressive tiles (`24px` → `40px` hover radius, circular icon → `14px` rounded square) wired to real actions (Scan/Phone, Connect server dialog, Downloads/Extract, Send to phone, Open Terminal, Back up).
  13. `Cloud`: `blue-container` card showing the **shell's Google Drive Backup service last state** (rclone via `scripts/gdrive`), read through `googleDriveBackup` IPC `status()` plus the read-only `Config.options.googleDrive` snapshot; every control opens Settings directly at `widgets/GoogleDriveBackupConfig.qml`.
  14. `Tags`: Dashed chips with real per-tag file counts; clicking filters/navigates to tagged files + `New` tag action.
  15. `Clipboard`: Notched ticket card (`amber-container` with semicircular side notches + dashed divider) reflecting real internal/system file clipboard + Clear button.
  16. `TrashCard`: Real trash count (`56px` digits), total size, and direct `Empty` button (`error-container`).

- **Implemented files:**
  - `scripts/filemanager/home_insights_helper.py` — Added `utility` (real XDG Trash size, real rclone sync PIDs with `T`-state pause detection, real `fuse.rclone`/GVFS cloud mounts, real binary capabilities, verified per-tag counts from a real path map) and `cloud-toggle` (real `SIGSTOP`/`SIGCONT` on detected rclone sync PIDs, honest error when none).
  - `apps/services/FileManagerService.qml` — Added `loadUtilityInfo`, `loadGoogleDriveStatus` (one-shot `qs -c ii ipc call googleDriveBackup status`) and `openGoogleDriveSettings` (`settings openSubPage tasksAccounts widgets/GoogleDriveBackupConfig.qml`), plus `launchScanner`, `openServerDialog`, `openTerminalWithCommand`; all one-shot (0 idle children).
  - `apps/filemanager/home/HomeUtilityBlocks.qml` — Five blocks mounted one at a time, mapped 1:1 to `Home.tsx` with responsive behavior: Quick shows **6 tiles at ≥672px** (prototype `@2xl` container query) and **4 below**; Cloud display type **24px → 30px at ≥384px** (`@sm`); Tags chips wrap via `Flow`; Clipboard notches + dashed divider; TrashCard 56px digits. All hues/labels bound to `FileManagerStyle`/`Translation.tr`.
  - `apps/filemanager/home/HomeView.qml` — Enabled `quick`/`cloud`/`tags`/`clipboard`/`trash`, shared `loadUtilityInfo()` and `loadGoogleDriveStatus()` fetches, five lazy `Loader` components.
  - `apps/modules/common/Config.qml` — Added read-only `googleDrive` section (last sync time/status, usage/quota, enabled) to the app snapshot; no writes from the app.
  - `apps/filemanager.qml` + `GlobalStates.qml` — Window **width only** widened to `min(1920, 0.96·screenW)`; height stays at the Phase 0 `min(900, 0.84·screenH)`. Shell floating launch rule now `[float; center; size 1800 860]` so the always-open sidebar leaves room for the 12-column bento grid.
  - **Layout fixes:** TrashCard shrinks its 56px digits to 40px and turns `Empty` into a 40px icon-only pill below 440px card width, with `Layout.minimumWidth: 0` + elided labels — no overlap beside the open sidebar in S. The Cloud and TrashCard page-opening buttons have **transparent hover backgrounds**; their hover feedback is scale-only (`visualScale` 1.02, gated on `reducedMotion`).
  - `apps/filemanager/FileManagerStore.qml` + `apps/filemanager/views/FolderView.qml` — Real `tag:<name>` virtual location: `isVirtual`, `locationLabel`, and a virtualized list of real tagged paths; New tag writes real tags to `fileTags` via `addTag()`.
  - `apps/filemanager/FileManagerStyle.qml` — Added harmonized `colOnBlue` pair for the blue-family sync switch.
- **Verification & Metrics:**
  - Helper isolated tests: real tag counts from existing paths (stale paths ignored), real trash bytes, real capabilities, honest `cloud-toggle` error with no rclone process: **100% PASS**.
  - Logs (`qs -p apps/filemanager.qml` + IPC `open tag:Work`, `open ~/Pictures`, `quit`): **0 QML warnings, 0 errors**.
  - RAM: idle Home **219.7 MB PSS** (**160.5 MB** anon) → `~/Pictures` **213.8 MB PSS** (**154.6 MB** anon) | **Children: 0**, clean exit.
  - Cloud backend verified against the live shell service (`googleDriveBackup status` reported `configured: true, syncing: true, progress: 1`), and `settings openSubPage tasksAccounts widgets/GoogleDriveBackupConfig.qml` opened the real Settings window.
  - **Limitation:** no screenshots were taken (per operator request), so pixel parity was verified by 1:1 CSS mapping rather than image diff.
- **Next Phase (completed below):** **Phase 8E — GitHub Contributions Home Block (`HomeContribBlock.qml`)**.

#### Phase 8E — GitHub Contributions Home Block (`HomeContribBlock.qml`) — ✅ DONE (2026-11-30)
  17. `Contributions`: 53-week GitHub-style heatmap (`GH` 5-level intensity scale, responsive week count trimmed to card width, month labels, `Mon/Wed/Fri` row labels, today's cell highlighted + live-incremented on local commits, floating hover tooltip with date & count, `Current streak` / `Longest streak` / `Repositories` stat pills, Less→More legend). Data fetched from real `gh api graphql` contribution calendar (cached on disk for 30 min) with local git commit fallback when offline.

- **Implemented files:**
  - `scripts/filemanager/contrib_helper.py` — One-shot backend: real `gh api graphql` calendar flattened to 371 days ending today, 30-min `~/.cache/ii-filemanager/gh-contrib-cache.json`, real `git log` fallback across tracked repos (bounded author/date), today's real local commits incrementing cached data, computed total/current/longest streaks, honest empty result when both sources fail.
  - `apps/services/FileManagerService.qml` — `loadContributions(repos, cb)` + one-shot `Process`, cached `contributions`.
  - `apps/filemanager/home/HomeContribBlock.qml` — 1:1 `Home.tsx:Contributions`: `LABEL_W=30`, `STEP=clamp(12..19,(w-30)/53)`, `CELL=STEP-(>15?4:3)`, `weeks=clamp(10..53,(w-30)/STEP)`, month labels, Mon/Wed/Fri column, 371-cell grid with 9ms/stagger fade, today's inset ring (soft backing fill, no `border.width`), floating tooltip, `@xl` (576px) stat pills with 16/5 asymmetric radii, Less→More legend, repo navigation from header/footer buttons.
  - `apps/filemanager/FileManagerStyle.qml` — `ghColors` uses the **exact GitHub data-viz greens** from `Home.tsx:GH[]` (`#0e4429`, `#006d32`, `#26a641`, `#39d353`) for levels 1–4, with level 0 bound to the live theme surface; `ghLevel(count, maxCount)` maps the **real observed maximum** into four equal intensity bands instead of the prototype's fixed 4/7/10 mock thresholds. The helper emits `maxCount` (real 80 on this account: ≤20 → level 1, ≤40 → 2, ≤60 → 3, >60 → 4; measured distribution 113 empty / 214 / 36 / 4 / 4 days).
  - `apps/filemanager/home/HomeView.qml` — Enabled the 17th/last block, shared `loadContributions()` fetch on Home mount, lazy `Loader` component; Home unloads completely when leaving.
- **Verification & Metrics:**
  - Helper live GitHub test: `source=github`, `login=P3DROVFX`, 371 days, total 2942, longest streak 67 — real data.
  - Runtime fixes: (1) the block originally read `root.contribData` while its own id is `card`, so `root` resolved to the enclosing `HomeView` and every derived property stayed at zero — after switching to `card.contribData`, the mounted block reports `available=true`, `total=2942`, `days=371`; (2) the heatmap container had `bottom`/`topMargin` but **no `anchors.top`**, so it collapsed to the card bottom and the grid was clipped — adding `anchors.top: parent.top` places the grid right under the header (measured: card 312px, heat area y=96, grid y=112); (3) the QML `Grid` used `flow: Grid.LeftToRight`, which fills row-major while the prototype's `grid-flow-col` is column-major — switching to `Grid.TopToBottom` makes delegates fill each 7-day column top-to-bottom (verified positions: indexes 0–6 at x=0,y=0…72, index 7 at x=12,y=0). All verified through a temporary IPC probe, removed afterwards.
  - Offline/cache tests: `gh` stub failure with empty cache → `source=git-local`, 371 days, total 2200 across 1 real repo; with cache → `source=cache`, total 2942 — **100% PASS**.
  - Logs (`qs -p apps/filemanager.qml` + IPC `open repos`, `quit`): **0 QML warnings, 0 errors**.
  - RAM: idle Home **244.7 MB PSS** (**176.4 MB** anon) → `repos` **236.2 MB PSS** (**167.8 MB** anon) | **Children: 0**, clean exit.
  - **Limitation:** no screenshots were taken (per operator request), so pixel parity was verified by 1:1 CSS mapping rather than image diff.
- **Phase 8 complete:** all 17 bento blocks render real data, reorder/resize/hide smoothly, persist, and unload completely when navigating away from `Home`.
- **Next Phase:** **Phase 9 — Git & GitHub Integration**.

**Exit Criteria:** All 17 blocks render with real data, reorder/resize/hide smoothly, persist across restarts, and **unload completely** when navigating away from `Home`.

---

### Phase 9 — Git & GitHub Integration (Modular Sub-Phases) — ✅ DONE (2026-11-30)

**Goal:** Implement the complete Git/GitHub experience (`Repos.tsx` + `Details.tsx:RepoDetails`) broken into 4 clean sub-phases.

#### Status & Implemented Files (commit `16b8fe9ff`, 2026-11-30)
- **Phase 9A (Backend & Service):** `scripts/filemanager/git_helper.py` + `apps/services/GitService.qml` — real local `git` engine (status, diff numstat, paginated log with merge parents, branches, checkout/create, stage/unstage/discard, commit, fetch/pull/push, init) + `gh` CLI integration (repo metadata, PRs, CI checks) with disk caching and lazy startup (0 idle processes until Repos/Git is accessed).
- **Phase 9B (Repos Overview):** `apps/filemanager/repos/ReposView.qml`, `ReposOverview.qml`, `RepoAvatar.qml`, `RepoCiChip.qml` — user header, `Needs attention` grouped list, `RepoCard` grid with 12-week sparkline & language bar, and cross-repo `Latest commits` feed.
- **Phase 9C (Repo Detail Page & 4 Subpages):** `RepoPage.qml`, `CommitsTab.qml` (multi-lane branch/merge graph), `BranchesTab.qml` (diverging behind/ahead bars), `ChangesTab.qml` (Staged/Changes + sticky Commit Composer), `PRsTab.qml`, and completed `apps/filemanager/details/RepoDetails.qml` (both global Git overview and selected repo details).
- **Phase 9D ("Track a Project" Side Sheet):** `apps/filemanager/repos/RegisterSheet.qml` — candidate folder scan, `.git` detection, branch/`.gitignore` chips, toggles, and real `git init` / link / `gh repo create`.

**Exit Criteria:** Real local repos and GitHub data load cleanly; offline mode degrades gracefully without errors; staging/committing/branching/pushing work on a real test repo; PSS remains < 300 MB.

---

### Phase 11 — Power-User Enhancements, Network Protocols & UX Polish — 🟡 IN PROGRESS

**Goal:** Elevate the File Manager beyond the prototype with real remote filesystems, Gallery-grade smooth scrolling, richer animations, full session/settings persistence, custom Sidebar ordering, upgraded search, and an in-app Settings page.

#### Status Summary
- [x] **11.1 Samba (`smb://`) & SFTP (`sftp://`) + Disk Subsystem Fixes** — ✅ DONE (2026-11-30, commit `53a444b44`)
- [ ] **11.2 Animation Polish** — folded into & expanded in **Phase 12B** (Prototype v2 animations & micro-details)
- [x] **11.3 Gallery-Grade Smooth Scrolling** — ✅ DONE (2026-11-30, commit `53a444b44`)
- [x] **11.4 Remember Toggles, Window Size, Sliders & UI State** — ✅ DONE (commits `5787f39c2` & `9c3833d7c`: `windowWidth`/`windowHeight`, `sidebarSections`, `savedServers`, `captureOpenTabs()`, view/tile/sort/hidden state persisted in `${Directories.appsState}/filemanager.json`)
- [x] **11.5 In-App Settings Page + M3E FAB Menu & Mouse/Keyboard Keybinds** — ✅ DONE (commits `5787f39c2` & `9c3833d7c`: `apps/filemanager/views/SettingsView.qml` with thumbnail cache stats/clear, C++ helper rebuild button, keybinds, appearance/defaults + `modules/common/widgets/M3EFabMenu.qml`)
- [ ] **11.6 Enhanced Search** — pending: instant match highlighting, scoped search chips (`Current folder` / `Subfolders` / `Home` / `All drives`), kind/date/size quick filters, recent search history, optional `fd`/`rg` fast backend acceleration, keyboard navigation (`Up`/`Down`/`Enter`) from search bar, and `"Save as smart folder"` bridge (Phase 13B)
- [~] **11.7 Reorder & Pin Custom Folders in Sidebar** — partial: pin/unpin folders implemented; full drag-to-reorder groups/rows, custom groups, rename/hide/reset upgraded to **Phase 13A (Edit Sidebar Mode)**
- [~] **11.8 Upgraded Context Menus** — partial: `Duplicate`, `Create symlink`, `Extract here`, `Compress`, `Pin to sidebar`, `Change folder icon`, and `Open in terminal` implemented; remaining: real `"Open with..."` submenu (XDG `.desktop` mime-type app list via `gio mime`), `"Copy path"` / `"Copy name"` everywhere

#### Phase 11.3 — Gallery-Grade Smooth Scrolling — ✅ DONE (2026-11-30)
- **Implemented files:**
  - `modules/common/widgets/TouchpadScrollHandler.qml` — added opt-in properties with defaults that preserve all existing shell behaviour: `forceEnabled` (ignore the two scrolling settings and `flickable.interactive`), `scrollAllowed` (owner gate, e.g. while a marquee drag is running) and `bounce` (Settings-style recoil at either end). The engine is the same `ScrollWheel` step classification, `NumberAnimation` wheel steps and `TouchpadKinetic` glide used by `apps/gallery`; the recoil reuses `StyledFlickable`'s exact parameters — 0.45 resistance with a 0.1 floor, 30–60 px (12% of viewport) overshoot cap, 90 ms rebound timer and `expressiveDefaultSpatial` over `350 × animMultiplier` ms — and is disabled by "Reduce settings animations" (`settingsPerformanceMode`), like Settings.
  - `apps/filemanager/views/FolderView.qml` — replaced both raw `WheelHandler` + direct `contentY` writes (GridView and ListView) with `TouchpadScrollHandler` (`forceEnabled: true`, `bounce: true`), kept `interactive: false` so left-drag stays a marquee, gated the handler with `scrollAllowed: !root.marqueePressed && visible`, and call `stop()` on marquee start and on scroll restoration so no glide or recoil moves content under the rubber band or a reload.
- **Verification & Metrics:**
  - Synthetic wheel probes on `/usr/bin` (4,046 entries): mouse notch animated `contentY` `0 → 117.09 px` at +70 ms → `120 px` settled (both Grid and List); six touchpad events plus `ScrollEnd` glided `398 → 501 px` at +80 ms → `719 px` at +380 ms. Recoil: a notch up at the top compressed to `-54 px` (target), measured `-41 px` at +70 ms while rebounding, settled at `0`; at the bottom it compressed to `max + 54 px`, measured `+35 px` at +70 ms while rebounding, settled at `max`. Probes removed afterwards.
  - Logs (`qs -p apps/filemanager.qml`): **0 QML warnings, 0 errors**. IPC `open ~/Pictures`, `openTab /usr/bin`, `quit` all succeeded; window tiling via direct `qs -p` (`floating: 0`), floating via shell IPC (`floating: 1`, `1800×860`), **0 processes after quit**.
  - RAM (`/proc/<pid>/smaps_rollup`): tiling idle **231.8 MB PSS / 165.5 MB Pss_Anon** → Pictures **227.6 / 160.3 MB** → `/usr/bin` tab **228.6 / 161.1 MB**; shell floating launch **240.9 MB / 177.7 MB** | **Children: 0** in every state.

#### Phase 11.1 — Samba (`smb://`) & SFTP (`sftp://`) + Disk Subsystem Fixes — ✅ DONE (2026-11-30)
- **Disk subsystem fixes:**
  - Decoupled `loadDu` onto its own dedicated `duProc` in `apps/services/FileManagerService.qml` so slow `du` scans on large disks never stall `listDir` in `workerProc` (eliminated ~3s click delay).
  - Upgraded `cmd_roots()` in `scripts/filemanager/fs_helper.cpp` to combine `lsblk -P` + `/proc/mounts` + `/run/user/$UID/gvfs`: exposes unmounted partitions, removable/USB drives (`RM`/`HOTPLUG`/`TRAN`), real filesystem labels (e.g. `SSD EXTERNO`), and `mount-device` (`udisksctl mount -b`).
  - Added a 120ms-debounced M3E `M3EWavyProgressBar` loading state in `apps/filemanager/views/FolderView.qml` and 1-click mount-and-open for unmounted drives in `FileManagerSidebar.qml` and `HomeDisksBlock.qml`.
- **Samba & SFTP (`smb://` / `sftp://`):**
  - Created `scripts/filemanager/net_mount_helper.py` (one-shot `gio mount` PTY credential helper + GVFS path resolver, 0 idle children) and wired `mountNetwork` / `unmountNetwork` in `FileManagerService.qml`.
  - Created lazy-loaded M3E side sheet `apps/filemanager/chrome/ConnectServerSheet.qml` (SMB/SFTP toggle, URI/credentials/anonymous/remember, saved servers persisted in `filemanager.json`) and integrated `"Connect to server"` + live Unmount actions in `FileManagerSidebar.qml`'s `Network & cloud` section.

**Exit Criteria:** Remaining items (11.6 Enhanced Search + 11.8 `"Open with..."`) complete cleanly; PSS stays strictly below **400–500 MB** with `0` warnings.

---

### Phase 12 — Prototype v2 Visual Parity: Specialized File Icons, Contextual SelectionBar, Animations & Minor Details — ✅ DONE (2026-12-01)

**Goal:** Port all new visual art, 26 specialized file types & language/brand SVG icons, the type-aware contextual `SelectionBar`, and every animation and micro-interaction introduced in the updated React prototype (`FileTile.tsx`, `langs.ts`, `Actions.tsx`, `index.css`, `FolderView.tsx`).

#### Status & Verified Results (2026-12-01)
- **Implemented & updated files:**
  - `scripts/filemanager/fs_helper.cpp` (rebuilt `scripts/filemanager/fs_helper`), `scripts/filemanager/fs_helper.py`, `apps/filemanager/FileManagerFormat.js` — Expanded classification to all **26 file kinds** (`markdown`, `rom`, `vector`, `font`, `model`, `ebook`, `calendar`, `contact`, `database`, `log`, `key`, `subtitle` + all 14 existing kinds + `ROM_PLATFORM` & `baseName`), verified 100% C++/Python parity.
  - `apps/filemanager/FileManagerLangs.js` + `apps/filemanager/views/LangSvgIcon.qml` — Ported all 57 `simple-icons` 24×24 SVG paths, brand hex colors, and WCAG luminance contrast pairs from `langs.ts`; rendered via zero-Canvas `QtQuick.Shapes` (`Shape.CurveRenderer`) centered explicitly at `(12, 12)` so every language/brand icon has balanced margins and uniform aspect ratio.
  - `apps/filemanager/views/FileThumb.qml` & `apps/filemanager/views/FileListDelegate.qml` — Implemented all **12 `SpecialThumb`s** (`markdown`, `rom`, `font`, `model`, `ebook`, `calendar`, `contact`, `database`, `log`, `key`, `subtitle`, `vector`) behind a kind-gated `Loader`, language-tinted `code` paper thumbs with circular SVG badges, `design` brand SVG tiles (`Figma`/`Blender`), prototype concentric `iso` disc, and `FileListDelegate` language/brand icons + phone/tag indicators.
  - `apps/filemanager/views/FolderArt.qml` — Replaced overlapping back rectangles with the exact prototype `QtQuick.Shapes` SVG silhouette (eliminating the bottom-left tab corner pinch) and added the sequential `40ms`-staggered hover/drop-open lift animation on the 2nd peeking sheet.
  - `apps/filemanager/details/MultiDetails.qml` — Moved `StyledRectangularShadow` outside the clipped card surface so each of the 3 fanned cards renders a crisp shadow underneath, added staggered spatial entrance/fan animations, and centered the `88px` count digits and summary text.
  - `apps/filemanager/details/DetailsPanel.qml` & `apps/filemanager/views/PanesHost.qml` — Added zero-FBO `CornerCutouts` matching `FileManagerStyle.radiusPane` so scrolled sidebar/details/pane content never pokes past rounded corners.
  - `apps/filemanager/views/SelectionBar.qml` & `apps/filemanager/views/FolderView.qml` — Replaced the generic floating bar with the lazy-loaded type-aware contextual `SelectionBar` (21 file families wired to real Linux commands: wallpaper, rotate/WebP, ffmpeg extract/normalize, archive extract/test, editor/run-in-terminal/diff, ISO mount/SHA-256, font install, Blender, sqlitebrowser/sqlite3, tail/grep, ssh-add/wl-copy, Inkscape/PNG export, pin/tab/git/terminal), added `weight-in` folder title animation (`wght 250 → 740`), one-shot `rise` tile entrance (capped to first 24 items), and Git branch pill / `smartphone` origin / colored tag dot badges on `FileTileDelegate.qml`.
  - `apps/filemanager/details/DetailsComposition.qml` & `DetailsRanked.qml` — Added one-shot `grow-x` entrance animations on composition and ranked space bars.
- **Verification & Metrics:**
  - C++/Python 26-kind parity test: **100% PASS** (25 file kinds + `folder`).
  - Logs (`qs -p ~/.config/quickshell/ii/apps/filemanager.qml` across `home`, 26-kind test folder, `showProperties`, `~/Pictures`, `games`, `home`, `quit`): **0 QML warnings, 0 errors**, exit code `0`, **0 residual processes**.
  - RAM (`/proc/<pid>/smaps_rollup`): Idle Home **287.4 MB PSS** (`200.7 MB` anon) → 26-kind folder **330.0 MB PSS** → selected + `DetailsPanel` + `SelectionBar` **330.5 MB PSS** → `~/Pictures` **340.0 MB PSS** → `games` **360.0 MB PSS** → back Home **357.9 MB PSS** (strictly within the 400–500 MB hard cap).

#### Phase 12A — 26 File Kinds, Language/Brand SVG Logos & 12 `SpecialThumb`s
1. **Expand File Kind Classification (`scripts/filemanager/fs_helper.cpp`, `fs_helper.py`, `apps/filemanager/FileManagerFormat.js`):**
   - Add all **12 new prototype `Kind`s** alongside the existing 14 (26 total):
     - `markdown` (`.md`, `.mdx`), `font` (`.ttf`, `.otf`, `.woff`, `.woff2`), `model` (`.obj`, `.glb`, `.gltf`, `.fbx`, `.stl`, `.dae`, `.3ds`), `ebook` (`.epub`, `.mobi`, `.azw3`, `.cbz`, `.cbr`), `calendar` (`.ics`), `contact` (`.vcf`), `database` (`.db`, `.sqlite`, `.sqlite3`, `.sqlitedb`, `.mdb`), `log` (`.log`), `key` (`.pem`, `.key`, `.pub`, `.crt`, `.cer`, `.p12`, `.gpg`, `.asc`), `subtitle` (`.srt`, `.vtt`, `.ass`, `.ssa`, `.sub`), `vector` (`.svg`, `.eps`, `.ai`), `rom` (`.nsp`, `.xci`, `.rvz`, `.gcm`, `.chd`, `.cso`, `.gba`, `.gb`, `.gbc`, `.sfc`, `.smc`, `.z64`, `.nds`).
   - Add `ROM_PLATFORM` mapping in `FileManagerFormat.js` (`nsp`/`xci` → `Switch`, `rvz`/`gcm` → `GameCube`, `chd` → `PS2`, `cso` → `PSP`, `gba` → `GBA`, `gb`/`gbc` → `Game Boy`, `sfc`/`smc` → `SNES`, `z64` → `N64`, `nds` → `DS`).
   - Rebuild `scripts/filemanager/fs_helper` and verify parity with `fs_helper.py`.
2. **Port `src/lib/langs.ts` → `apps/filemanager/FileManagerLangs.js`:**
   - Port all 60+ `simple-icons` SVG paths, brand hex colors, and WCAG-safe `fg` / `on` luminance contrast colors for code extensions (`py`, `ipynb`, `c`, `h`, `cpp`, `rs`, `go`, `js`, `ts`, `tsx`, `jsx`, `kt`, `java`, `swift`, `rb`, `php`, `cs`, `lua`, `dart`, `sh`, `bash`, `zsh`, `html`, `css`, `scss`, `json`, `yaml`, `toml`, `sql`, `r`, `zig`, `hs`, `ex`, `erl`, `scala`, `vue`, `svelte`, `qml`, `astro`, `jl`, `pl`, `f90`, `nim`, `ml`, `clj`, `sol`, `wasm`, `graphql`, `tf`, `tex`, `md`), exact filenames (`Dockerfile`, `docker-compose.yml`, `Makefile`, `CMakeLists.txt`, `package.json`, `build.gradle.kts`, `.gitignore`, `nginx.conf`, `tailwind.config.js`), and design brands (`fig` → Figma, `blend` → Blender).
   - Render SVG paths in delegates using lightweight `QtQuick.Shapes` (`ShapePath { PathSvg { path: ... } }`) or cached data-URI `Image` — **zero per-delegate `Canvas` or FBOs**.
3. **Port All 12 `SpecialThumb`s (`apps/filemanager/views/FileThumb.qml` + `FileListDelegate.qml`):**
   - `markdown`: dark surface `#1b1f19` (or theme-mapped dark container), bold `#` in `tertiary`, heading/body lines, checked & unchecked task boxes, and bottom-right Markdown SVG logo.
   - `rom`: retro game cartridge silhouette in deterministic hue with notch, cover art label showing base title, and condensed platform badge (`GBA`, `Switch`, `PS2`, etc.).
   - `font`: warm paper specimen (`Aa` in bold display face + font family name + `Rg Bd It`).
   - `model`: isometric 3-face 3D cube over a perspective grid on `blue-container` (`QtQuick.Shapes`).
   - `ebook`: book cover with darker left spine, display title, rule bar, and `EPUB · <size>` caption.
   - `calendar`: mini tear-off calendar card with `rose` month header, big `t-digits` day number, and weekday (from real file mtime / parsed `DTSTART` when available).
   - `contact`: initials avatar circle, base name, and 3 circular action dots (`call`, `mail`, `chat`).
   - `database`: 3-tier stacked cylinder (`QtQuick.Shapes`) + real table count (when available) or clean label.
   - `log`: dark monospace terminal preview (`#0d100c`) with colored `INFO`/`WARN`/`ERR`/`DBG` lines.
   - `key`: concentric radial pattern, centered `key`/`encrypted` circle badge, and `SHA256:` fingerprint caption.
   - `subtitle`: cinematic letterbox black bars top/bottom, styled caption lines, and `closed_caption` icon.
   - `vector`: light checkerboard transparency background + Bezier curve with control handles and anchor squares (`QtQuick.Shapes`).
   - Update `code` paper-thumb to tint background with `lang.hex`, color code lines with `lang.hex`, and show the circular language SVG badge; update `design` to show `brandOf` (`Figma`/`Blender`) square-shape badge; update `FileListDelegate.qml` leading `36×36` icon to render `langOf` / `brandOf` SVG logos.

#### Phase 12B — Contextual `SelectionBar`, Animations & Minor Prototype Details
1. **Type-Aware Contextual `SelectionBar` (`Actions.tsx:SelectionBar` in `FolderView.qml`):**
   - Upgrade the floating bottom selection bar to classify the current selection into its file family (`image`, `video`, `audio`, `doc`, `ebook`, `archive`, `code`, `iso`, `app`, `folder`, `font`, `model`, `calendar`, `contact`, `database`, `log`, `key`, `subtitle`, `vector`, `design`, `mixed`).
   - Display family icon badge, `30px` `t-digits` count, family/language label + total size, **1 contextual primary pill action + up to 3 extra icon actions** (1 extra in compact split-pane) wired to **real Linux commands**:
     - `image`: *Set as wallpaper* (real `switchwall.sh` / hyprpaper / swww fallback) or *Slideshow* (multi); *Rotate* (`magick`/`jpegtran`), *Open in editor*, *Convert to WebP*.
     - `video`: *Play* (`xdg-open`), *Extract audio* (`ffmpeg` → `.mp3`/`.opus`), *Trim* (open in shell VideoEditor or default editor).
     - `audio`: *Play*, *Normalize volume* (`ffmpeg`).
     - `archive`: *Extract here* (`fs_helper extract`), *Browse contents*, *Test integrity* (`unzip -t` / `tar -tf` / `7z t`).
     - `code`: *Open in editor* (`$EDITOR`/VS Code/Zed), *Run with `<Lang>`* in terminal (for runnable scripts: Python/Bash/JS/TS/Go/Ruby/Lua), *Open terminal here*, *Compare* (when 2 files selected).
     - `iso`: *Mount* (`udisksctl loop-setup -f`), *Verify SHA-256 checksum*.
     - `font`: *Install font* (copy to `~/.local/share/fonts/` + `fc-cache -f`).
     - `folder`: *Open in new tab* (single) / *Compress* (multi), *Pin to sidebar*, *Open repository* / *Track with git*, *Open in terminal*.
     - `key`: *Add to ssh-agent* (`ssh-add`), *Copy public key* (`wl-copy`).
     - `log`: *Follow (`tail -f`)* in terminal.
     - `database`: *Browse tables* (`sqlitebrowser` / `xdg-open`), *Open SQL shell* (`sqlite3` in terminal).
     - `vector`: *Edit in Inkscape*, *Export @2x PNG* (`inkscape`/`rsvg-convert`).
     - `mixed` / fallback: *Compress* to `.zip`.
   - Keep the grouped generic actions pill (`Copy`, `Cut`, `Star`, `Copy to other pane`, `Move to trash`, or `Restore` / `Delete permanently` in Trash) and rounded-square `Close` button.
2. **Animations & Micro-Details (`index.css`, `FileTile.tsx`, `FolderView.tsx`, `TopBar.tsx`):**
   - **`weight-in` page title animation:** Animate `font.variableAxes` `wght` (`250 → 740`, `emphasizedDecel`, gated on `!reducedMotion`) on `h1` folder/hub/search title transitions.
   - **One-shot entrance transitions:** Subtle `rise` (translateY `16→0` + opacity, capped to first 24 visible items, one-shot on folder load so scrolling stays 60/120fps) and `fade-in` on view/selection bar switches.
   - **Folder & Tile micro-details:**
     - Git repository branch pill badge (`commit` icon + branch name) on folder tiles that are tracked repos (`FileTile.tsx:274-279`).
     - `smartphone` origin badge on items/folders received from phone (`FileTile.tsx:280-284`).
     - Up to 3 colored tag dots with contrast halo on tagged tiles (`FileTile.tsx:285-291`).
     - `FolderArt` peeking paper/photo stagger (`40ms` delay on 2nd sheet) and smooth `-9%` hover / `-14%` drop-open lift.
     - `grow-x` / `grow-y` entrance animations on composition/storage/stat bars and `arc-draw` on Space Lens arcs.

**Exit Criteria:** All 26 file kinds classify cleanly in C++ & Python; all 12 `SpecialThumb`s and language/brand SVGs render crisply in both light and dark themes with zero per-delegate `Canvas` allocations; contextual `SelectionBar` executes real actions; `0` QML warnings; PSS < 300 MB.

---

### Phase 13 — Prototype v2 Sidebar Customization & New Sidebar Pages (Hubs)

**Goal:** Implement the complete Sidebar Edit Mode and all 5 new Sidebar hub pages from the updated prototype (`Sidebar.tsx`, `Smart.tsx`, `Conditions.tsx`, `SpaceLens.tsx`, `Workspaces.tsx`, `Rules.tsx`, `Games.tsx`, and `Details.tsx:HubDetails`), backed 100% by real Linux data and lazy-loaded via `Loader` so inactive hubs consume **0 MB RAM**.

#### Phase 13A — Full Sidebar Customization (`Edit Sidebar` Mode) — ✅ DONE (2026-12-01)
- **Implemented files:**
  - `apps/filemanager/FileManagerStore.qml` — Added persisted `sidebarGroups`, `smartFolders`, `workspaces`, live `sideEdit` / `wsSel` / `lensRoot`, expanded `virtualLocations` (`games`, `rules`, `spacelens`, `workspaces`), and full sidebar customization mutations (`setSideEdit`, `patchSideGroup`, `moveSideGroup`, `nudgeSideGroup`, `addSideGroup`, `removeSideGroup`, `toggleSideRow`, `nudgeSideRow`, `pinFolderToGroup`, `unpinFolderFromGroup`, `resetSidebar`).
  - `modules/common/widgets/M3ERailItem.qml` & `M3ERailGroup.qml` — Added zero-shell-dependency Edit Mode support (`editing`, `hiddenRow` strike-through/dimmed, up/down reorder, unpin/hide controls) and right-click `contextMenuRequested` signal.
  - `apps/filemanager/chrome/FileManagerSidebar.qml` — Upgraded brand header (`Flower` + `edit` shape morph, `tune` ↔ filled `check` button), dynamic `sidebarGroups` rendering with new **Hubs** (`Games`, `Rules`, `Space Lens`), **Workspaces**, and **Smart folders** sections, inline editable dashed group headers, `+ New smart folder` / `+ New workspace` / `+ Add folder` / `+ New group` / `Reset` controls, and right-click row context menus.
- **Verification & Metrics:** Verified in 1600×900 offscreen sandbox (`13a-sidebar-normal.png`, `13a-sidebar-edit.png`): **0 QML warnings, 0 errors**, **PSS 260.5 MB** (`Pss_Anon 198.3 MB`).

#### Phase 13B — Smart Folders & Shared Condition Builder (`SmartView.qml` + `M3EConditionChip`/`List`) — ✅ DONE (2026-12-01)
- **Implemented files:**
  - `modules/common/widgets/M3EConditionChip.qml` & `M3EConditionList.qml` — Reusable zero-shell-dependency connected 4-segment condition pills (`Field ▾ | Op ▾ | Value | ×`) + `AND` flow + dashed `+ Condition` button (`Conditions.tsx`).
  - `scripts/filemanager/smart_helper.py` & `apps/services/FileManagerService.qml` (`querySmartFolder`) — One-shot bounded real filesystem query engine evaluating `name`, `type`, `size` (MB), `age` (days), `tag` (persisted `fileTags`), and `origin` (`Phone`) across XDG user dirs or any selected folder.
  - `apps/filemanager/hubs/SmartView.qml`, `apps/filemanager/views/FolderView.qml`, `apps/filemanager/views/PanesHost.qml` — Live `SmartView` rule bar (`Pentagon` `ShapeIcon`, scope picker, `M3EConditionList`, `t-digits` match count, delete) above virtualized `FolderView` + tonal `"Save as smart folder"` button in search header.
- **Verification & Metrics:** Verified `smart_helper.py` CLI + 1600×900 offscreen sandbox (`13b-smart-folder.png`, 400 real images matched): **0 QML warnings, 0 errors**, **PSS 242.7 MB** (`Pss_Anon 210.9 MB`).

#### Phase 13C — Space Lens Storage Analyzer (`SpaceLensView.qml`) — ✅ DONE (2026-12-01)
- **Implemented files:**
  - `scripts/filemanager/spacelens_helper.py` & `apps/services/FileManagerService.qml` (`scanSpaceLens`) — Real cross-device-safe, 10-min disk-cached depth-3 tree scanner + SHA-256 verified duplicate detector + `>= 1 GB` huge files + `> 1 year` forgotten files scanner.
  - `modules/common/widgets/M3ESunburstChart.qml` — Pure `QtQuick.Shapes` 3-ring radial sunburst chart (zero `Canvas` bitmap RAM) with `arc-draw` entrance, polar hover lineage highlight, drill-down click, and clickable center readout.
  - `apps/filemanager/hubs/SpaceLensView.qml`, `apps/filemanager/views/PanesHost.qml`, `apps/filemanager/details/DetailsPanel.qml` — Full Space Lens page (drive chips + rescan, drill-down breadcrumb, sunburst + 2-col top-8 legend, 3 connected KPI cards, actionable Duplicates `Keep newest` / Huge / Forgotten sections) synced to `DiskDetails` in `DetailsPanel` and lazily unloaded when leaving.
- **Verification & Metrics:** Verified `spacelens_helper.py` CLI + 1600×900 offscreen sandbox (`13c-spacelens.png`): **0 QML warnings, 0 errors**, **PSS 193.3 MB** (`Pss_Anon 161.9 MB`, drops to **187.8 MB** on unload).

#### Phase 13D — Workspaces: Cross-Folder Contexts, Kanban Board & Notes (`WorkspacesView.qml`) — ✅ DONE (2026-12-01)
- **Implemented files:**
  - `apps/filemanager/FileManagerStore.qml` — Added full persisted workspace state & mutations (`openWs`, `addWs`, `patchWs`, `deleteWs`, `addToWs`, `removeFromWs`, `addWsCard`, `patchWsCard`, `moveWsCard`, `deleteWsCard`) in `${Directories.appsState}/filemanager.json`.
  - `apps/filemanager/hubs/WorkspacesView.qml` — Overview grid + Workspace detail page (inline editable title/description, horizontal Kanban board with card completion/movement/inline `+ Add card`, linked files list without moving files, and auto-saved Notes pad).
  - `apps/filemanager/details/HubDetails.qml` & `DetailsPanel.qml` — Contextual Workspace overview/progress card + real `.zip` export (`FileManagerService.compressItems`).
- **Verification:** Verified in 1600×900 offscreen sandbox (`13d-workspaces-v2.png`): **0 QML warnings, 0 errors**.

#### Phase 13E — Automation Rules Engine (`RulesView.qml` + Modes & Routines Integration) — ✅ DONE (2026-12-01)
- **Implemented files:**
  - `scripts/filemanager/rules_engine.py` — Real standalone CLI engine (`preview` via stdin JSON & `run <rule_id>`) reading/updating `${Directories.appsState}/filemanager.json` so rules execute even when File Manager is closed. Supports real `move`, `copy`, `tag`, `rename`, `notify`, `compress`, `trash` actions and live match previews.
  - `apps/filemanager/FileManagerStore.qml` — Added `selectRule`, `addRule`, `patchRule`, `deleteRule`, `syncRuleToModes`, `removeRuleFromModes`, automatically syncing every File Manager rule as a `[Files] <name>` routine in the shell's **Modes & Routines** engine (`qs -c ii ipc call modes upsertRoutine` / `removeRoutine`) so rules can be controlled from both Modes & Routines and File Manager.
  - `apps/filemanager/hubs/RulesView.qml` & `details/HubDetails.qml` — Rule list + `Synced with Modes & Routines` pill (opens Modes & Routines) + visual `When → If → Then` flow editor reusing `M3EConditionList` + real `Run now` and History timeline.
- **Verification:** Verified `rules_engine.py preview` + 1600×900 offscreen sandbox (`13e-rules.png`): **0 QML warnings, 0 errors**.

#### Phase 13F — Games Hub (`GamesView.qml`) — ✅ DONE (2026-12-01)
- **Implemented files:**
  - `scripts/filemanager/games_helper.py` — Real Steam discovery (`libraryfolders.vdf`, `appmanifest_*.acf`, `loginusers.vdf`) + local ROM & installed emulator discovery (`citron`, `ryujinx`, `dolphin-emu`, `pcsx2-qt`, `retroarch`, etc.) + real game launching (`steam://rungameid/`, emulator CLI, native executables).
  - `apps/filemanager/FileManagerStore.qml` — Added `selectGame`, `addGame`, `mergeImportedGames`, `patchGame`, `removeGame`.
  - `apps/filemanager/hubs/GamesView.qml`, `views/PanesHost.qml`, `details/HubDetails.qml` — M3E typographic `GameCoverCard` with 5 variable-axis voices, `Continue playing` hero, `Recently played`, source/platform filter chips, cover grid, and `HubDetails` library overview / selected game actions (`Favorite`, `Files`).
- **Verification & Metrics:** Verified `games_helper.py discover` (6 real games: Steam user `p3drovfx` + Switch ROMs) + 1600×900 offscreen sandbox (`13f-games.png`, `13f-games-v2.png`): **0 QML warnings, 0 errors**, **PSS 183.8–184.8 MB**.

**Exit Criteria:** Every hub page loads lazily via `Loader` and unloads completely on navigation (`gc()`), uses 100% real system data (with honest empty/setup states when Steam/emulators/rules are empty), has `0` QML warnings, and keeps worst-case PSS strictly under **400–500 MB**.

---

### Phase 14 — Deep Linux Desktop Integration: Shell-Independent Mode, `.desktop`, Hyprland `Super + E`, D-Bus `FileManager1` & XDG Portal (`FileChooser`) — ✅ DONE (2026-12-01)

**Goal:** Make the Expressive File Manager a **first-class, standalone Linux desktop file manager** that launches and works reliably even when the `ii` Quickshell shell is NOT running, opens with `Super + E` in Hyprland, registers as the system's default `.desktop` / `inode/directory` / `FileManager1` handler, and serves as the native **XDG Desktop Portal FileChooser** for all apps (browsers, GTK, Qt, Electron, Flatpak) — with every system-level change strictly **opt-in via toggles and 100% reversible**.

#### Status & Verified Results (2026-12-01)
- **Implemented files:**
  - `scripts/filemanager/launch.sh` — Shell-independent smart launcher resolving canonical `~/.config/quickshell/ii/apps/filemanager.qml`, decoding POSIX paths & percent-encoded `file://` URIs, supporting `--new-tab`, `--select`, `--properties`, `--floating`, `--tiling`, single-instance IPC reuse (`open`, `openTab`, `revealItem`, `showProperties`), and direct `qs -p` cold start with `II_FM_INITIAL_PATH` / `II_FM_SELECT_PATH` / `II_FM_OPEN_DETAILS` (zero dependency on `qs -c ii`).
  - `apps/filemanager.qml`, `apps/filemanager/FileManagerStore.qml`, `apps/filemanager/views/FolderView.qml` — Added startup env-var path/reveal/details handling (no `Home` flash on cold open), IPC `openPath` / `revealItem` / `showProperties`, and automatic item selection + scroll-into-view (`applyPendingReveal`).
  - `apps/services/FileManagerService.qml`, `apps/filemanager/home/HomeUtilityBlocks.qml`, `apps/filemanager/hubs/RulesView.qml` — Hardened every `qs -c ii` IPC call for shell-offline standalone mode (`iiShellRunning` tracking, silent `callShellIpc`, read-only `Config.options.googleDrive` fallback, honest standalone labels/toasts) + one-shot `loadSystemIntegrationStatus` / `runSystemIntegration` bridge.
  - `assets/icons/ii-filemanager.svg` — Expressive scalable M3E app icon installed on demand by the `.desktop` toggle.
  - `scripts/filemanager/system_integration.py` + `scripts/filemanager/install_system_integration.sh` — Opt-in, 100% reversible CLI manager (`status`, `install-desktop`/`uninstall-desktop`, `enable-default-fm`/`disable-default-fm`, `enable-hypr-keybind`/`disable-hypr-keybind`, `enable-portal`/`disable-portal`, `set-portal-fallback`) storing backups in `${XDG_STATE_HOME}/quickshell/user/apps/filemanager-integration.json`, using delimited managed blocks (`-- >>> ii-filemanager:begin` / `end`) in `~/.config/hypr/custom/{variables,rules}.lua`, and a rootless `XDG_DESKTOP_PORTAL_DIR` systemd user drop-in for `xdg-desktop-portal 1.22.1`.
  - `scripts/filemanager/filemanager1_dbus.py` — On-demand D-Bus activatable `org.freedesktop.FileManager1` micro-service (`ShowFolders`, `ShowItems`, `ShowItemProperties`) with 30s idle auto-exit (0 MB idle RAM).
  - `apps/filemanager/views/SettingsView.qml` — Added M3E **System Integration** segmented section with live status and 1-click reversible toggles for `.desktop`, default file manager (`inode/directory` + `FileManager1`), Hyprland `Super + E`, XDG `FileChooser` portal, and detected portal fallback chips (`gnome`/`gtk`/`kde`).
  - `scripts/filemanager/xdg_portal_filechooser.py` + `apps/filemanager-picker.qml` — Full `org.freedesktop.impl.portal.FileChooser` v4 D-Bus backend (`OpenFile`, `SaveFile`, `SaveFiles`, async `Request.Close`, 45s idle exit) + lightweight standalone M3E picker window (Places/Drives rail, breadcrumb + `Ctrl+L`, filter search + `Ctrl+F`, inline new folder + `Ctrl+Shift+N`, hidden files + `Ctrl+H`, virtualized grid/list with quantized `128px` thumbs, real MIME/glob filter dropdown, portal `choices` chips/menus, overwrite warning banner, atomic JSON response + immediate `Qt.quit()`).
- **Verification & Metrics:**
  - `filemanager1_dbus.py --self-test` & `xdg_portal_filechooser.py --self-test`: **100% PASS**.
  - Isolated temp-`$HOME` toggle-on + revert test across all 4 integrations: **100% PASS** (byte-for-byte restoration of `variables.lua`, `rules.lua`, `hyprland-portals.conf`, and `mimeapps.list`; live user system kept untouched/off by default until user toggles them on).
  - `qs -p ~/.config/quickshell/ii/apps/filemanager.qml` + `launch.sh` (`settings`, `--select`, `--properties`, `--new-tab file:///tmp`, cold `--tiling --select`, IPC `quit`): **0 QML warnings, 0 errors**; **PSS 287.9–319.9 MB** (`Pss_Anon 204.2–204.5 MB`); **0 residual processes** after `quit`.
  - `qs -p ~/.config/quickshell/ii/apps/filemanager-picker.qml` (SaveFile + filters + choices): **0 QML warnings, 0 errors**; **PSS 204.9 MB** (`Pss_Anon 100.4 MB`); **0 residual processes** after exit.
  - `scripts/apps/sync_app_appearance.py --check`: **up to date**.
- **Next Phase:** **Phase 15 — Essential Real-World File Manager Features (Daily-Driver Completeness)** (or **Phase 12** Prototype v2 Visual Parity if desired).

#### Phase 14A — Shell-Independent Runtime & Smart Launcher (`scripts/filemanager/launch.sh`)
1. **Standalone Launcher Script (`scripts/filemanager/launch.sh`, symlinked to `~/.local/bin/ii-filemanager`):**
   - Accepts POSIX arguments & `%U` URIs: local paths, `file://` URIs (percent-decoded), `--new-tab`, `--select <path>`, `--properties <path>`, `--floating`, `--tiling`.
   - Checks if an instance of `apps/filemanager.qml` is already running and sends the appropriate IPC call (`openPath`, `openTab`, `revealItem`, `showProperties`).
   - If not running, launches `qs -p ~/.config/quickshell/ii/apps/filemanager.qml` directly with environment variables (`II_FM_INITIAL_PATH`, `II_FM_SELECT_PATH`, `II_FM_OPEN_DETAILS`) — **zero dependency on `qs -c ii` being alive**.
   - Supports optional Hyprland window rules (`[float; center]` when `--floating` or `openFloating` is set, normal tiling otherwise).
2. **Startup Path & Reveal Support in `apps/filemanager.qml`:**
   - Read `II_FM_INITIAL_PATH` / `II_FM_SELECT_PATH` / `II_FM_OPEN_DETAILS` on `Component.onCompleted` so cold launches open directly at the requested folder/file (never flashing `Home` first).
   - Add `revealItem(path: string)` and `showProperties(path: string)` to `IpcHandler { target: "filemanager" }`: navigates to parent directory, highlights/scrolls to the target item, raises the window, and optionally pins `DetailsPanel`.
3. **Graceful Degradation Without Active Shell:**
   - Audit every `qs -c ii ipc call ...` in `apps/services/FileManagerService.qml` and `apps/filemanager/` (e.g., `googleDriveBackup`, `settings openSubPage`, `iiLink`, `switchwall.sh`).
   - Guard each call with a lightweight check or fallback: when the `ii` shell is not running, the app must boot cleanly with **0 errors**, keep reading live `colors.json` and `config.json` from disk, and show honest standalone states (e.g., Google Drive card falls back to direct `rclone` / cached state instead of failing silently).

#### Phase 14B — `.desktop` Entry, Default `inode/directory`, D-Bus `FileManager1` & Hyprland `Super + E`
1. **Desktop Entry (`~/.local/share/applications/ii-filemanager.desktop`):**
   - Generated & managed by `scripts/filemanager/install_system_integration.sh`:
     - `Name=Files` / `GenericName=File Manager`
     - `Exec=/home/<user>/.local/bin/ii-filemanager %U`
     - `TryExec=/home/<user>/.local/bin/ii-filemanager`
     - `Icon=system-file-manager` (or bundled expressive app icon SVG in `~/.local/share/icons/hicolor/scalable/apps/ii-filemanager.svg`)
     - `MimeType=inode/directory;`
     - `Categories=System;FileTools;FileManager;Utility;`
     - `StartupNotify=true`
     - Desktop actions: `New Tab`, `Home`, `Downloads`, `Space Lens`.
   - Register as default directory handler via `xdg-mime default ii-filemanager.desktop inode/directory` + `update-desktop-database ~/.local/share/applications` (with clean uninstall/restore to previous handler).
2. **D-Bus `org.freedesktop.FileManager1` (`~/.local/share/dbus-1/services/org.freedesktop.FileManager1.service` + `scripts/filemanager/filemanager1_dbus.py`):**
   - On-demand D-Bus activatable micro-service implementing the FreeDesktop `org.freedesktop.FileManager1` interface:
     - `ShowFolders(uris, startup_id)` → opens each folder in tab(s) via `launch.sh`.
     - `ShowItems(uris, startup_id)` → opens parent folder and selects the exact file (`--select`) — enables **"Show in folder"** in Chrome, Firefox, Discord, VS Code, Steam, etc.
     - `ShowItemProperties(uris, startup_id)` → opens parent folder, selects item, and opens `DetailsPanel` (`--properties`).
   - Auto-exits after short idle timeout (~30s) so it consumes **0 MB RAM** when unused.
3. **Hyprland `Super + E` Keybind & Window Rules:**
   - Update `dots/.config/hypr/hyprland/variables.lua` (and user's `~/.config/hypr/custom/variables.lua`) so `fileManager` invokes `~/.local/bin/ii-filemanager` / `scripts/filemanager/launch.sh` first, falling back to `nautilus`/`nemo`/`thunar`/`yazi` via `launch_first_available.sh`.
   - Because `~/.config/hypr/hyprland/keybinds.lua` already binds `SUPER + E` → `hl.dsp.exec_cmd(fileManager)`, `Super + E` immediately launches Expressive File Manager **even when Quickshell `ii` is stopped**.
   - Update `modules/settings/configs/hyprland/HyprShortcutsPage.qml` and `OverlaysConfig.qml` to reflect `Super + E` and the standalone launcher.
   - Add clean window rules in `dots/.config/hypr/hyprland/rules.lua` for `"File Manager"` and floating centered modal rules for `"File Chooser — Files"` (Phase 14C).
4. **In-App Controls (`apps/filemanager/views/SettingsView.qml`):**
   - Add a **"System Integration"** section in `SettingsView.qml` showing live status and 1-click toggles for:
     - Install / Remove `.desktop` entry
     - Set as default file manager (`inode/directory` + `FileManager1`)
     - Enable / Disable XDG Desktop Portal (`FileChooser`) with safe fallback selection (`gnome` / `kde` / `gtk`).

#### Phase 14C — XDG Desktop Portal (`org.freedesktop.impl.portal.FileChooser`)
1. **Dedicated Lightweight Picker Window (`apps/filemanager-picker.qml`):**
   - Reuses `FileManagerStyle`, `FileManagerSidebar`, `FileManagerToolbar`, `FolderView`, `FileThumb`, `FolderArt`, and `FileManagerService` **without** mounting Home/Repos/Hubs (target PSS ~120–160 MB; calls `Qt.quit()` immediately on accept/cancel so 0 RAM remains).
   - Supports the full `org.freedesktop.impl.portal.FileChooser` specification (v4):
     - `OpenFile`: single file, `multiple: true`, and `directory: true` (folder picker).
     - `SaveFile`: bottom filename input (`current_name`), automatic extension handling, overwrite confirmation banner if destination exists.
     - `SaveFiles`: target directory + list of filenames to save.
     - `filters` & `current_filter`: real MIME-type and glob (`*.png`, `*.pdf`, `*`) filter dropdown in the footer bar.
     - `current_folder`, `title`, `accept_label` (e.g., `"Upload"`, `"Export"`, `"Select Folder"`), `choices` (optional extra portal checkboxes/combos).
     - Keyboard shortcuts: `Enter` (confirm selection / open folder), `Esc` (cancel), `Ctrl+L` (path bar), `Ctrl+F` (search), `Ctrl+H` (hidden files), `Ctrl+Shift+N` (new folder).
   - Writes structured JSON result (`{ response: 0|1, uris: ["file://..."], current_filter: ..., choices: ... }`) to a temporary IPC/result file or stdout and exits cleanly.
2. **Portal D-Bus Backend (`scripts/filemanager/xdg_portal_filechooser.py`):**
   - Implements `org.freedesktop.impl.portal.FileChooser` (`OpenFile`, `SaveFile`, `SaveFiles`) and `org.freedesktop.impl.portal.Request` (`Close` → terminates active picker cleanly) on bus name `org.freedesktop.impl.portal.desktop.ii-filemanager` at `/org/freedesktop/portal/desktop`.
   - Installs:
     - `~/.local/share/dbus-1/services/org.freedesktop.impl.portal.desktop.ii-filemanager.service`
     - Portal descriptor `ii-filemanager.portal` (`DBusName=org.freedesktop.impl.portal.desktop.ii-filemanager`, `Interfaces=org.freedesktop.impl.portal.FileChooser;`, `UseIn=Hyprland;`) in `~/.local/share/xdg-desktop-portal/portals/` (note: verify whether the installed `xdg-desktop-portal` version reads user-local `XDG_DATA_HOME/xdg-desktop-portal/portals/` or requires a one-time `/usr/share/xdg-desktop-portal/portals/ii-filemanager.portal` install via `install_system_integration.sh`; document honestly and handle both).
     - Updates `~/.config/xdg-desktop-portal/hyprland-portals.conf` (`org.freedesktop.impl.portal.FileChooser = ii-filemanager`) with automatic backup and 1-click revert (`systemctl --user restart xdg-desktop-portal`).

**Exit Criteria:**
- Stopping the `ii` shell (`qs kill`) and pressing `Super + E` launches Expressive File Manager cleanly with `0` errors and live theme colors from `colors.json`.
- `xdg-open ~` and browser "Show in folder" (`org.freedesktop.FileManager1.ShowItems`) open and highlight the target file in Expressive File Manager.
- File upload/save dialogs in Firefox/Chromium/GTK/Qt/Electron open `filemanager-picker.qml` via `xdg-desktop-portal`, return valid `file://` URIs, and leave **0** residual processes after closing.

---

### Phase 15 — Essential Real-World File Manager Features (Daily-Driver Completeness) — ✅ DONE (2026-12-01)

**Goal:** Close every remaining functional gap required for Expressive File Manager to serve as a 100% reliable daily-driver replacement for Nautilus/Dolphin on Linux.

#### Deliverables
1. **Live Filesystem Watching (`inotify`):**
   - Add a lightweight directory watcher in `fs_helper` (one active `inotify` watch per visible pane directory, debounced 250ms, automatically unwatched on navigation/close — **0 idle watches** on closed folders).
   - External file changes (browser downloads, terminal commands, git checkouts) appear/disappear live in `FolderView` without manual refresh.
2. **File Conflict Resolution (Copy / Move / Extract):**
   - Replace silent auto-rename-only behavior in `transfer_worker.py` / `TransferService.qml` with an interactive M3E conflict side sheet / banner showing Source vs Destination metadata (size, mtime, thumbnail) and actions: **Replace**, **Skip**, **Keep both (auto-rename)**, plus **Apply to all** checkbox.
3. **Real Permissions, Ownership, Executable Toggle & Symlink Inspector (`ItemDetails.qml`):**
   - Expose real POSIX mode (`rwxr-xr-x` / octal), owner/group, and symlink target path in `fs_helper meta`.
   - Add one-click `"Allow executing file as program"` (`chmod +x` / `-x`) toggle, basic Read/Write/Execute permission chips, and `"Reveal target"` button for symlinks.
4. **Batch Rename (Multi-Selection `F2`):**
   - Pressing `F2` with 2+ items selected opens a lazy-loaded M3E side sheet supporting **Find & Replace** (plain or regex), **Prefix / Suffix**, **Sequential Numbering** (`{n:03}`), and **Case Transform**, with live before → after preview table, collision warning, and full `Ctrl+Z` Undo.
5. **Multi-Format Archive Support & Non-Destructive Browsing:**
   - Extend `fs_helper` / `transfer_worker.py` to handle `.zip`, `.tar.gz`, `.tar.xz`, `.tar.zst`, `.7z`, and `.rar` (auto-detecting `bsdtar`/`7z`/`unrar`/`zip`), with progress in `TransferDeck`, compress format/name sheet, and read-only archive content listing without extracting.
6. **Quick Preview Overlay (`Space` / QuickLook):**
   - Lazy-loaded `QuickPreviewOverlay.qml` triggered by `Space` on any selected item: full-res zoom/pan image viewer, video/audio playback, syntax-friendly text/code/log/markdown reader, PDF page preview, and font specimen — dismissed immediately on `Space`/`Esc` with `Loader` unload + `gc()`.
7. **System Clipboard (`text/uri-list`) & External Drag-and-Drop Interop:**
   - Synchronize `Ctrl+C`/`Ctrl+X`/`Ctrl+V` with the Wayland clipboard (`wl-copy -t text/uri-list` / `x-special/gnome-copied-files` and `wl-paste`) so files copied in Expressive File Manager paste directly into Discord, Telegram, browsers, VS Code, or Nautilus — and files/images copied externally paste into the current folder.
   - Support dropping external `file://` URIs from browsers or other Linux apps onto `FolderView`.
8. **Checksums & Integrity Verification (`ItemDetails.qml`):**
   - On-demand async `SHA-256` / `MD5` computation button in `ItemDetails` with copy-to-clipboard and paste-to-compare match badge.
9. **Graceful `EACCES` / Root Operations & Safe Media Handling:**
   - Honest error UI for permission-denied (`EACCES`) paths with optional Polkit (`pkexec`) elevated action confirmation where safe; friendly busy-device diagnostics when ejecting/unmounting drives; native `.iso` loop mount/unmount (`udisksctl loop-setup`).
10. **Type-Ahead Jump & Address Bar Path Autocomplete:**
    - Typing characters directly in `FolderView` jumps selection to the first matching filename (with floating mini type-ahead pill that clears after 1.2s).
    - `Ctrl+L` path input supports real filesystem `Tab` completion and dropdown suggestions.

**Exit Criteria:** Live folder updates work on external downloads; copy/move conflict prompts work cleanly; `Space` preview unloads RAM completely on close; cross-app clipboard paste works in both directions; `0` QML warnings; PSS remains strictly below **400–500 MB**.

---

### Phase 10 (Final Hardening) — Documentation, Translations, Live-Theme Audit & Final Verification

**Goal:** Production-harden the completed app (Phases 0–15), document it, and verify every shell/desktop integration and memory invariant.

#### Deliverables
1. **`apps/filemanager/README.md`:** Document standalone & shell launch commands, `launch.sh` CLI flags, IPC API, XDG `.desktop` / `FileManager1` / `FileChooser` portal setup, architecture, backend dependencies (`gio`, `git`, `gh`, `ffmpegthumbnailer`, `udisksctl`, `bsdtar`, `wl-clipboard`), measured PSS/Pss_Anon table, and known limitations.
2. **Translations:** Wrap all user-facing strings across Phases 0–15 in `Translation.tr(...)` and complete `translations/en_US.json` and `translations/pt_BR.json`.
3. **Update `DOC.md`:** Add a concise architecture entry following `DOC.md`'s section format.
4. **Full Verification Checklist:**
   - [ ] Visual side-by-side comparison of every screen against `/home/pedro/Projects/Expressive File Manager` (Sidebar + Edit Mode, TabBar, Toolbar, FolderView Grid & List + 26 file icons + Contextual SelectionBar + FabMenu, TileSlider, Split-Pane, TransferDeck, DetailsPanel all modes, Home 17 blocks + Edit Mode, Repos Overview + RepoPage 4 tabs + RegisterSheet, Smart Folders, Space Lens, Workspaces, Rules, Games, Context Menus, Snackbar).
   - [ ] Live `colors.json` theme switch (dark ↔ light, wallpaper change) updates every surface, specialized icon, and harmonized hue with zero contrast violations.
   - [ ] Works both with the `ii` shell active and with the shell completely stopped (`Super + E`, `.desktop`, `xdg-open`, `FileManager1`, and XDG `FileChooser` portal).
   - [ ] `0` QML warnings/errors in console logs across all screens.
   - [ ] Full RAM audit (`/proc/<pid>/smaps_rollup`) across all workloads confirms PSS strictly below **400–500 MB** cap, `0` orphan children, and `0` bytes retained in the shell after `Qt.quit()`.
