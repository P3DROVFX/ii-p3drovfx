# Notes — Standalone Shell App

Standalone Notes app ported from `modules/ii/notes` to the isolated `apps/` runtime. It preserves the exact Material 3 Expressive design, block editor (text, headings, lists, code, tables, LaTeX, images, media, files, link previews, ink/sketch drawings, wikilinks), paper styles, outline, templates, statistics heatmap, revision history, PIN lock, export/Takeout import, Google Drive backup toggle, and AI assistant integration, while running in its own `qs -p` process so closing the window returns **100% of its memory** to the OS.

The main shell (`qs -c ii`) keeps `services/NotesService.qml` active so desktop widgets (`NotesWidget`, `NotesWidget2x1`), `NotesDashboardWidget`, the game overlay (`overlay/notes/NotesContent`), `LauncherSearch`, `AiNotesIntegration`, `IiLinkService`, note reminder notifications, and CLI/script IPC (`notes capture`, `notes trash`, `notes list`) continue working even when the Notes app is closed.

## How it runs

```bash
# Start directly (or reuse via IPC)
qs -p ~/.config/quickshell/ii/apps/notes.qml
qs -p ~/.config/quickshell/ii/apps/notes.qml ipc call notes open ""
qs -p ~/.config/quickshell/ii/apps/notes.qml ipc call notes openNote <noteId>
qs -p ~/.config/quickshell/ii/apps/notes.qml ipc call notes quit

# Or via the running shell's IPC (respects Floating/Tiling setting and reuses an open window)
qs -c ii ipc call notes open
qs -c ii ipc call notes openNote <noteId>
qs -c ii ipc call notes toggle
qs -c ii ipc call notes quit

# Headless capture/list/trash in the shell (works with Notes app closed)
qs -c ii ipc call notes capture "Quick note from outside"
qs -c ii ipc call notes list
qs -c ii ipc call notes trash <noteId>
```

When launched from the shell (`GlobalStates.openNotes(noteId)`), it first attempts to focus/navigate an already-running `apps/notes.qml` instance via IPC. If none is running, it spawns a detached `qs -p` process:
- **Floating (default):** launched via `hyprctl dispatch 'hl.dsp.exec_cmd("[float; center] ...")'` (with classic `hyprctl dispatch exec` fallback) at the remembered design size (`width × height` scaled to the monitor, capped at `85%` of the screen).
- **Tiling:** launched directly as a normal tiled window.

## Architecture & isolation

| File | Role |
|---|---|
| `apps/notes.qml` | Entrypoint `ApplicationWindow`, `ScreenFitScale` wrapper, IPC handler (`notes`), `NotesService.activate()`, `Ai.refreshInfo()`, and flush-on-close (`NotesService.flush()` + `Persistent.flushNotesState()`). |
| `apps/notes/**` | Full Notes UI ported from `modules/ii/notes/` (`NotesAppContent`, `NotesDetail`, `NotesList`, `NotesNavigationRail`, `editor/*`, `sketch/*`, `shaders/*`, `NotesAiMenu`, `NotesAiCompareSheet`, `NotesAiPromptBar`, `NotesRevisionsSheet`, `NotesExportSheet`, `NotesSettingsPage`, `NotesStatsPage`, `NotesTemplatesPage`, `NotesOutline`, `NotesLock*`). |
| `apps/services/NotesService.qml` | Lazy standalone `NotesService`. Stays dormant for other apps (`Calendar`, `Clock`, `Email`, `Files`, `Gallery`) until `activate()` is called by `apps/notes.qml`. Mounts `NotesStore` on the same on-disk store (`Directories.notesDir`) watched by the shell for instant two-way sync, without duplicating the shell's reminder notification timer. |
| `apps/services/notes/*` | Symlinks to the pure-JS and store modules (`NotesDocument.js`, `NotesMarkdown.js`, `NotesSearchIndex.js`, `NotesShortcuts.js`, `NotesTemplates.js`, `NotesStore.qml`, `NotesDocumentFile.qml`, `NotesRevisions.qml`, `NotesLinkPreview.qml`) plus standalone `NotesSync.qml` forwarding Drive backup toggles via shell IPC. |
| `apps/services/Ai.qml` & `apps/services/ai/AiTextTask.qml` | Zero-overhead AI bridge. Queries active model metadata via `qs -c ii ipc call aiTask info` and executes `AiTextTask` requests inside the main shell (`qs -c ii ipc call aiTask start/cancel`), streaming progress back through a private `$XDG_RUNTIME_DIR` tmpfs file watched by `FileView`. Preserves streaming, `policies.ai`, local models, API keys, and `toolMode` without loading `Ai.qml` or keyring in the app process. |
| `apps/services/LatexRenderer.qml` & `apps/services/DictationService.qml` | Symlinked `LatexRenderer` (math rendering) and slim `DictationService` IPC bridge (`notes toggleDictation`). |
| `apps/modules/common/{Config,Persistent,Directories}.qml` | Slim read-only config/state watchers with `Config.setShellOption(...)` and `Persistent.setNotesState(...)` forwarding UI/settings mutations to the shell. |

## Shell integration (no `.desktop` file)

- **Search / Launcher:** registered in `modules/common/ShellActionRegistry.qml` (`id: "notes"`), plus full note search in `services/LauncherSearch.qml`.
- **GlobalStates & Hyprland:** `GlobalStates.openNotes(noteId)`, `closeNotesApp()`, `toggleNotesApp()`, `IpcHandler` (`target: "notes"` and `target: "aiTask"`), and `GlobalShortcut` (`quickshell:notesOpen`, `quickshell:notesToggle`, `quickshell:notesClose`). The old in-process `PanelUrlLoader` for `modules/ii/notes/NotesApp.qml` was removed from `panelFamilies/IllogicalImpulseFamily.qml`.
- **Settings → Apps & Overlays:** `AppCard` in `modules/settings/configs/OverlaysConfig.qml` with enable switch (`Config.options.notes.enable`), **Floating / Tiling** chip (`Config.options.notes.openFloating`), **Shortcut / Set shortcut** chip, and **Open** button.
- **Settings → Hyprland → Shortcuts:** 1-click toggle in `modules/settings/configs/hyprland/HyprShortcutsPage.qml` to bind/unbind `Super + Alt + N` (`quickshell:notesOpen`) in `custom/keybinds.lua`.
- **External surfaces:** `NotesWidget`, `NotesWidget2x1`, `NotesDashboardWidget`, `NotesToggle`, `overlay/notes/NotesContent`, and `AiNotesIntegration` continue reading/creating notes via the shell's `NotesService` and open the standalone app when launching a note.

## Verification & footprint

Measured on `qs -p apps/notes.qml` (full editor + note list + rail + LaTeX + ink + AI bridge):

| Metric | Value |
|---|---|
| QML logs | 0 warnings, 0 errors |
| PSS (while open) | ~172.6 MB (`176755 kB`) |
| Pss_Anon (while open) | ~110.0 MB (`112596 kB`) |
| Child processes | `0` |
| After closing (`ipc call notes quit`) | Process exits cleanly; `0` bytes retained in shell |
