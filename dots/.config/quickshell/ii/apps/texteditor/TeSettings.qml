pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * App-owned persistent settings stored in `${Directories.appsState}/texteditor.json` (§11).
 * Never writes to shell config.json. Uses atomicWrites with 500 ms debounce.
 */
Item {
    id: root

    property bool ready: false
    property bool writing: false
    property bool _dirty: false

    // ── Editor (§11) ────────────────────────────────────────────────────
    property string fontFamily: "main"         // "main" | "monospace" | "reading"
    property int fontSize: 17                  // 12..28
    property real lineHeight: 1.6              // 1.2..2.0
    property string columnWidth: "wide"        // "narrow" (60) | "comfortable" (72) | "wide" (Full)
    property bool lineNumbers: true
    property bool highlightCurrentLine: true
    property bool typewriter: false
    property bool spellcheck: false            // Phase 9 plugin only

    // ── Appearance ──────────────────────────────────────────────────────
    property string toolbarLabels: "iconsAndLabels" // "iconsAndLabels" | "iconsOnly"
    property string statusBar: "always"             // "always" | "idle" | "hidden"

    // ── Markdown ────────────────────────────────────────────────────────
    property bool liveRender: true
    property bool autoPair: true
    property bool continueLists: true
    property bool math: false
    property string pasteImagesTo: "./assets"

    // ── Files ───────────────────────────────────────────────────────────
    property string autosave: "idle2s"         // "off" | "idle2s" | "focusLost"
    property bool restoreTabs: true
    property string defaultFolder: String(Directories.documents || "").replace(/^file:\/\//, "") || (String(Quickshell.env("HOME") ?? "") + "/Documents")
    property string newFileLineEndings: "lf"   // "lf" | "crlf"

    // ── View ────────────────────────────────────────────────────────────
    property string defaultMode: "write"       // "write" | "split" | "read"

    readonly property int columnWidthCh: columnWidth === "narrow" ? 60 : (columnWidth === "wide" ? 96 : 72)

    readonly property string settingsPath: `${Directories.appsState}/texteditor.json`

    function _validEnum(val, allowed, fallback): string {
        const s = String(val ?? "");
        return allowed.indexOf(s) >= 0 ? s : fallback;
    }

    function _clampInt(val, lo, hi, fallback): int {
        const n = Math.round(Number(val));
        if (isNaN(n))
            return fallback;
        return Math.max(lo, Math.min(hi, n));
    }

    function _clampReal(val, lo, hi, fallback): real {
        const n = Number(val);
        if (isNaN(n))
            return fallback;
        return Math.max(lo, Math.min(hi, Math.round(n * 10) / 10));
    }

    function _applyObject(obj): void {
        if (!obj || typeof obj !== "object")
            return;
        const ed = obj.editor ?? {};
        const ap = obj.appearance ?? {};
        const md = obj.markdown ?? {};
        const fi = obj.files ?? {};
        const vw = obj.view ?? {};

        root.fontFamily = _validEnum(ed.fontFamily, ["main", "monospace", "reading"], "main");
        root.fontSize = _clampInt(ed.fontSize, 12, 28, 17);
        root.lineHeight = _clampReal(ed.lineHeight, 1.2, 2.0, 1.6);
        root.columnWidth = _validEnum(ed.columnWidth, ["narrow", "comfortable", "wide"], "wide");
        root.lineNumbers = ed.lineNumbers !== undefined ? Boolean(ed.lineNumbers) : true;
        root.highlightCurrentLine = ed.highlightCurrentLine !== undefined ? Boolean(ed.highlightCurrentLine) : true;
        root.typewriter = ed.typewriter !== undefined ? Boolean(ed.typewriter) : false;
        root.spellcheck = ed.spellcheck !== undefined ? Boolean(ed.spellcheck) : false;

        root.toolbarLabels = _validEnum(ap.toolbarLabels, ["iconsAndLabels", "iconsOnly"], "iconsAndLabels");
        root.statusBar = _validEnum(ap.statusBar, ["always", "idle", "hidden"], "always");

        root.liveRender = md.liveRender !== undefined ? Boolean(md.liveRender) : true;
        root.autoPair = md.autoPair !== undefined ? Boolean(md.autoPair) : true;
        root.continueLists = md.continueLists !== undefined ? Boolean(md.continueLists) : true;
        root.math = md.math !== undefined ? Boolean(md.math) : false;
        root.pasteImagesTo = typeof md.pasteImagesTo === "string" && md.pasteImagesTo.trim().length > 0 ? md.pasteImagesTo.trim() : "./assets";

        root.autosave = _validEnum(fi.autosave, ["off", "idle2s", "focusLost"], "idle2s");
        root.restoreTabs = fi.restoreTabs !== undefined ? Boolean(fi.restoreTabs) : true;
        if (typeof fi.defaultFolder === "string" && fi.defaultFolder.trim().length > 0)
            root.defaultFolder = fi.defaultFolder.trim();
        root.newFileLineEndings = _validEnum(fi.newFileLineEndings, ["lf", "crlf"], "lf");

        root.defaultMode = _validEnum(vw.defaultMode, ["write", "split", "read"], "write");
    }

    function toJsonString(): string {
        return JSON.stringify({
            editor: {
                fontFamily: root.fontFamily,
                fontSize: root.fontSize,
                lineHeight: root.lineHeight,
                columnWidth: root.columnWidth,
                lineNumbers: root.lineNumbers,
                highlightCurrentLine: root.highlightCurrentLine,
                typewriter: root.typewriter,
                spellcheck: root.spellcheck
            },
            appearance: {
                toolbarLabels: root.toolbarLabels,
                statusBar: root.statusBar
            },
            markdown: {
                liveRender: root.liveRender,
                autoPair: root.autoPair,
                continueLists: root.continueLists,
                math: root.math,
                pasteImagesTo: root.pasteImagesTo
            },
            files: {
                autosave: root.autosave,
                restoreTabs: root.restoreTabs,
                defaultFolder: root.defaultFolder,
                newFileLineEndings: root.newFileLineEndings
            },
            view: {
                defaultMode: root.defaultMode
            }
        }, null, 2) + "\n";
    }

    function scheduleSave(): void {
        if (!root.ready)
            return;
        root._dirty = true;
        saveDebounce.restart();
    }

    function flush(): void {
        saveDebounce.stop();
        if (!root._dirty)
            return;
        root._dirty = false;
        root.writing = true;
        settingsFile.setText(root.toJsonString());
    }

    function resetToDefaults(): void {
        root.fontFamily = "main";
        root.fontSize = 17;
        root.lineHeight = 1.6;
        root.columnWidth = "comfortable";
        root.lineNumbers = true;
        root.highlightCurrentLine = true;
        root.typewriter = false;
        root.spellcheck = false;
        root.toolbarLabels = "iconsAndLabels";
        root.statusBar = "always";
        root.liveRender = true;
        root.autoPair = true;
        root.continueLists = true;
        root.math = false;
        root.pasteImagesTo = "./assets";
        root.autosave = "idle2s";
        root.restoreTabs = true;
        root.defaultFolder = String(Directories.documents || "").replace(/^file:\/\//, "") || (String(Quickshell.env("HOME") ?? "") + "/Documents");
        root.newFileLineEndings = "lf";
        root.defaultMode = "write";
        root.scheduleSave();
    }

    function adjustFontSize(delta: int): void {
        root.fontSize = _clampInt(root.fontSize + delta, 12, 28, 17);
        root.scheduleSave();
    }

    function resetFontSize(): void {
        root.fontSize = 17;
        root.scheduleSave();
    }

    Timer {
        id: saveDebounce
        interval: 500
        repeat: false
        onTriggered: root.flush()
    }

    FileView {
        id: settingsFile
        path: root.settingsPath
        atomicWrites: true
        blockAllReads: true
        onLoaded: {
            const raw = text();
            if (raw && raw.trim().length > 0) {
                try {
                    root._applyObject(JSON.parse(raw));
                } catch (e) {
                    console.warn("[TeSettings] invalid JSON, keeping previous values:", e);
                }
            }
            root.ready = true;
        }
        onLoadFailed: {
            root.ready = true;
        }
        onSaved: {
            root.writing = false;
        }
        onSaveFailed: error => {
            root.writing = false;
            console.warn("[TeSettings] failed to save settings:", error);
        }
    }

    Component.onCompleted: {
        // Ensure appsState directory exists before first write
        mkdirProc.running = true;
    }

    Process {
        id: mkdirProc
        command: ["mkdir", "-p", Directories.appsState]
    }
}
