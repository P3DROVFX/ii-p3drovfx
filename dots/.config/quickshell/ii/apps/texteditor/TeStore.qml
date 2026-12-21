pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import "logic/TeText.js" as TeText
import "logic/TeMarkdown.js" as TeMarkdown
import "logic/TeFormat.js" as TeFormat

/**
 * Single source of truth for ii Text Editor (§4.3, §5).
 *
 * UI components read properties from TeStore and emit intents by calling its methods.
 * All async file operations resolve documents by `docId` and `revision`, never by index.
 */
Item {
    id: root

    // ── Sub-managers ────────────────────────────────────────────────────
    required property TeSettings settings
    required property TeSession session
    required property TeRecovery recovery
    required property TeSystemIntegration integration

    // ── Documents & tabs ────────────────────────────────────────────────
    property var documents: []          // Array<TeDocument>
    property int activeDocId: -1
    property bool settingsTabOpen: false
    property bool settingsTabActive: false
    property var lruIds: []             // Most-recent first (eviction order only)
    readonly property ListModel liveEditors: ListModel {}
    property bool restoringSession: false
    property var closedHistory: []      // Stack of { path, text, mode, cursor } for Ctrl+Shift+T
    property int _nextDocId: 1
    property int _untitledCounter: 0

    readonly property int maxLiveEditors: 3

    readonly property TeDocument activeDoc: {
        if (root.settingsTabActive)
            return null;
        return root.findDocById(root.activeDocId);
    }

    // ── UI chrome / overlay state ───────────────────────────────────────
    property bool focusMode: false
    property bool goToOpen: false
    property string goToPrefix: ""
    property bool findOpen: false
    property bool findReplaceOpen: false
    property bool moreMenuOpen: false
    property bool saveMenuOpen: false
    property string sheetKind: ""       // "" | "saveAs" | "unsaved" | "resetSettings"
    property var sheetPayload: ({})
    property bool quittingAfterSave: false
    property string toastMessage: ""
    property bool pandocAvailable: false

    // Reference to active TeEditorHost so store can read/apply edits cleanly
    property var editorHost: null

    // ── Signals to editor / window ──────────────────────────────────────
    signal editRequested(int docId, var editDescriptor)
    signal formatActionRequested(int docId, string actionId)
    signal gotoLineRequested(int docId, int lineNumber)
    signal selectRangeRequested(int docId, int startPos, int endPos)
    signal focusEditorRequested(int docId)
    signal requestOpenFilePicker()
    signal requestOpenFolderPicker(var callback)
    signal readyToQuit()
    signal documentReloaded(int docId, string newText, int clampedCursor)

    // ── Single source of truth for keyboard shortcuts (§9) ──────────────
    readonly property var shortcutsTable: [
        { action: "New tab", keys: "Ctrl+N", category: "Files" },
        { action: "Open file", keys: "Ctrl+O", category: "Files" },
        { action: "Save", keys: "Ctrl+S", category: "Files" },
        { action: "Save as", keys: "Ctrl+Shift+S", category: "Files" },
        { action: "Close tab", keys: "Ctrl+W", category: "Tabs" },
        { action: "Reopen closed tab", keys: "Ctrl+Shift+T", category: "Tabs" },
        { action: "Next / previous tab", keys: "Ctrl+Tab / Ctrl+Shift+Tab", category: "Tabs" },
        { action: "Switch to tab 1–9", keys: "Alt+1…9", category: "Tabs" },
        { action: "Go to heading, file or command", keys: "Ctrl+P", category: "Navigation" },
        { action: "Go to line", keys: "Ctrl+G", category: "Navigation" },
        { action: "Find", keys: "Ctrl+F", category: "Search" },
        { action: "Find and replace", keys: "Ctrl+H", category: "Search" },
        { action: "Write / Split / Read", keys: "Ctrl+1 / Ctrl+2 / Ctrl+3", category: "View" },
        { action: "Bold / Italic / Link / Code", keys: "Ctrl+B / Ctrl+I / Ctrl+K / Ctrl+E", category: "Formatting" },
        { action: "Cycle heading", keys: "Ctrl+Shift+H", category: "Formatting" },
        { action: "Toggle checklist item", keys: "Ctrl+Enter", category: "Formatting" },
        { action: "Text size", keys: "Ctrl+= / Ctrl+- / Ctrl+0", category: "View" },
        { action: "Settings", keys: "Ctrl+,", category: "App" },
        { action: "Focus mode", keys: "F11", category: "View" },
        { action: "Dismiss overlay or bar", keys: "Esc", category: "App" }
    ]

    // ── Lookup helpers (always by id) ───────────────────────────────────
    function findDocById(docId: int): TeDocument {
        for (let i = 0; i < root.documents.length; i++) {
            if (root.documents[i].docId === docId)
                return root.documents[i];
        }
        return null;
    }

    function indexOfDocId(docId: int): int {
        for (let i = 0; i < root.documents.length; i++) {
            if (root.documents[i].docId === docId)
                return i;
        }
        return -1;
    }

    function findDocByPath(filePath: string): TeDocument {
        const clean = _cleanPath(filePath);
        if (!clean)
            return null;
        for (let i = 0; i < root.documents.length; i++) {
            const d = root.documents[i];
            if (d.path === clean || (d.canonicalPath && d.canonicalPath === clean))
                return d;
        }
        return null;
    }

    function _cleanPath(p: string): string {
        let s = String(p ?? "").trim();
        if (s.indexOf("file://") === 0)
            s = decodeURIComponent(s.slice(7));
        return s;
    }

    function _nextUntitledName(): string {
        let name;
        do {
            root._untitledCounter++;
            name = root._untitledCounter === 1 ? "Untitled" : ("Untitled " + root._untitledCounter);
        } while (root.documents.some(d => !d.path && d.displayName === name));
        return name;
    }

    function showToast(msg: string): void {
        root.toastMessage = String(msg ?? "");
        toastClearTimer.restart();
    }

    // ── LRU live editor management (§5.3) ───────────────────────────────
    function _snapshotAllLiveEditors(): void {
        if (!root.editorHost)
            return;
        for (let i = 0; i < root.lruIds.length; i++) {
            const id = root.lruIds[i];
            const d = findDocById(id);
            if (!d || !d.live)
                continue;
            const st = root.editorHost.captureEditorState(id);
            if (st)
                _storeEditorState(d, st);
        }
    }

    function _storeEditorState(d: TeDocument, st): void {
        d.textSnapshot = st.text;
        d.cursor = st.cursor;
        d.selectionStart = st.selectionStart;
        d.selectionEnd = st.selectionEnd;
        d.scrollY = st.scrollY;
    }

    function _touchLru(docId: int): void {
        const doc = findDocById(docId);
        if (!doc || doc.isEmptyTab)
            return;

        const nextLru = [docId];
        for (let i = 0; i < root.lruIds.length; i++) {
            if (root.lruIds[i] !== docId && findDocById(root.lruIds[i]) !== null)
                nextLru.push(root.lruIds[i]);
        }

        root.lruIds = nextLru.slice(0, root.maxLiveEditors);
        if (doc.live)
            return;

        // Mutate the model in place. Replacing an array recreates every TextEdit.
        if (nextLru.length > root.maxLiveEditors) {
            const evicted = findDocById(nextLru.pop());
            const st = root.editorHost?.captureEditorState(evicted.docId);
            if (st)
                _storeEditorState(evicted, st);
            _removeFromLru(evicted.docId);
            evicted.undoClearedNotice = true;
        }
        doc.live = true;
        root.liveEditors.append({ editorId: docId });
    }

    function _removeFromLru(docId: int): void {
        root.lruIds = root.lruIds.filter(id => id !== docId);
        const doc = findDocById(docId);
        if (doc)
            doc.live = false;
        for (let i = 0; i < root.liveEditors.count; i++) {
            if (root.liveEditors.get(i).editorId === docId) {
                root.liveEditors.remove(i);
                break;
            }
        }
    }

    // ── Document creation / opening ─────────────────────────────────────
    function createEmptyTab(): TeDocument {
        const doc = docComponent.createObject(root, {
            docId: root._nextDocId++,
            path: "",
            displayName: Translation.tr("New tab"),
            isEmptyTab: true,
            state: "Clean",
            eol: root.settings.newFileLineEndings,
            mode: root.settings.defaultMode,
            live: false
        });
        root.documents = root.documents.concat([doc]);
        root.settingsTabActive = false;
        root.activeDocId = doc.docId;
        return doc;
    }

    function newDocument(initialText: string): TeDocument {
        // Reuse current empty tab if active
        const cur = root.activeDoc;
        if (cur && cur.isEmptyTab) {
            cur.isEmptyTab = false;
            cur.displayName = _nextUntitledName();
            cur.state = initialText && initialText.length > 0 ? "Dirty" : "Clean";
            cur.revision = initialText && initialText.length > 0 ? 1 : 0;
            cur.savedRevision = 0;
            cur.textSnapshot = String(initialText ?? "");
            cur.eol = root.settings.newFileLineEndings;
            cur.mode = root.settings.defaultMode;
            cur.cursor = cur.textSnapshot.length;
            _touchLru(cur.docId);
            root.focusEditorRequested(cur.docId);
            _persistSession();
            return cur;
        }

        const text = String(initialText ?? "");
        const doc = docComponent.createObject(root, {
            docId: root._nextDocId++,
            path: "",
            displayName: _nextUntitledName(),
            isEmptyTab: false,
            state: text.length > 0 ? "Dirty" : "Clean",
            revision: text.length > 0 ? 1 : 0,
            savedRevision: 0,
            eol: root.settings.newFileLineEndings,
            mode: root.settings.defaultMode,
            textSnapshot: text,
            cursor: text.length
        });
        root.documents = root.documents.concat([doc]);
        root.settingsTabActive = false;
        root.activeDocId = doc.docId;
        _touchLru(doc.docId);
        root.focusEditorRequested(doc.docId);
        _persistSession();
        return doc;
    }

    function openPath(filePath: string, opts): TeDocument {
        const clean = _cleanPath(filePath);
        if (!clean)
            return null;

        // Deduplicate already-open file (§12)
        const existing = findDocByPath(clean);
        if (existing) {
            root.settingsTabActive = false;
            root.activeDocId = existing.docId;
            _touchLru(existing.docId);
            root.focusEditorRequested(existing.docId);
            return existing;
        }

        // Reuse empty tab if active
        let doc = root.activeDoc;
        const reuseEmpty = doc && doc.isEmptyTab;
        if (reuseEmpty) {
            doc.isEmptyTab = false;
            doc.path = clean;
            doc.canonicalPath = clean;
            doc.displayName = TeText.baseName(clean) || clean;
            doc.state = "Loading";
            doc.bannerKind = "";
            doc.bannerTitle = "";
            doc.bannerMessage = "";
            doc.mode = (opts && opts.mode) ? opts.mode : root.settings.defaultMode;
            doc.cursor = (opts && opts.cursor) ? opts.cursor : 0;
            doc.scrollY = (opts && opts.scrollY) ? opts.scrollY : 0;
        } else {
            doc = docComponent.createObject(root, {
                docId: root._nextDocId++,
                path: clean,
                canonicalPath: clean,
                displayName: TeText.baseName(clean) || clean,
                isEmptyTab: false,
                state: "Loading",
                eol: root.settings.newFileLineEndings,
                mode: (opts && opts.mode) ? opts.mode : root.settings.defaultMode,
                cursor: (opts && opts.cursor) ? opts.cursor : 0,
                scrollY: (opts && opts.scrollY) ? opts.scrollY : 0
            });
            root.documents = root.documents.concat([doc]);
        }

        root.settingsTabActive = false;
        root.activeDocId = doc.docId;
        _touchLru(doc.docId);
        root.session.addRecent(clean);
        _persistSession();
        return doc;
    }

    function openPaths(paths): void {
        if (!Array.isArray(paths))
            return;
        for (let i = 0; i < paths.length; i++) {
            const p = _cleanPath(paths[i]);
            if (p)
                openPath(p);
        }
    }

    function openRecoveredDocument(item): TeDocument {
        if (!item)
            return null;
        const text = String(item.text ?? "");
        const doc = docComponent.createObject(root, {
            docId: root._nextDocId++,
            path: String(item.path ?? ""),
            canonicalPath: String(item.path ?? ""),
            displayName: String(item.displayName || TeText.baseName(item.path) || _nextUntitledName()),
            isEmptyTab: false,
            state: "Dirty",
            revision: 1,
            savedRevision: 0,
            eol: root.settings.newFileLineEndings,
            mode: root.settings.defaultMode,
            textSnapshot: text,
            bannerKind: "warning",
            bannerTitle: Translation.tr("Recovered unsaved changes"),
            bannerMessage: Translation.tr("Restored from automatic recovery snapshot.")
        });
        root.documents = root.documents.concat([doc]);
        root.settingsTabActive = false;
        root.activeDocId = doc.docId;
        _touchLru(doc.docId);
        return doc;
    }

    // ── FileView load/save callbacks (addressed strictly by docId) ──────
    function handleFileLoaded(docId: int, rawText: string, isReload: bool): void {
        const doc = findDocById(docId);
        if (!doc)
            return;

        const inspected = TeText.inspectLoadedContent(rawText, rawText.length, root.settings.newFileLineEndings);
        if (!inspected.ok) {
            doc.state = "LoadFailed";
            doc.readOnly = true;
            doc.bannerKind = "error";
            if (inspected.errorCode === "binary") {
                doc.bannerTitle = Translation.tr("This looks like a binary file");
                doc.bannerMessage = Translation.tr("Binary files cannot be edited safely in Text Editor.");
            } else {
                doc.bannerTitle = Translation.tr("File is too large");
                doc.bannerMessage = Translation.tr("Files larger than 20 MB are not supported.");
            }
            return;
        }

        // External reload on already-loaded doc (§5.4)
        if (isReload) {
            if (doc.state === "Saving")
                return; // ignore our own atomic write notification
            if (doc.dirty) {
                if (inspected.text === getDocumentText(docId))
                    return;
                doc.externalChange = true;
                doc.externalDiskText = inspected.text;
                doc.bannerKind = "conflict";
                doc.bannerTitle = Translation.tr("Changed on disk");
                doc.bannerMessage = Translation.tr("Another program modified this file while you had unsaved edits.");
                return;
            }
            // Clean document -> silently reload, keeping cursor clamped
            const clamped = Math.min(doc.cursor, inspected.text.length);
            doc.textSnapshot = inspected.text;
            doc.savedLength = inspected.text.length;
            doc.savedText = inspected.largeFile ? "" : inspected.text;
            doc.eol = inspected.eol;
            doc.bom = inspected.bom;
            doc.largeFile = inspected.largeFile;
            doc.cursor = clamped;
            _recomputeMetadata(doc, inspected.text);
            root.documentReloaded(docId, inspected.text, clamped);
            return;
        }

        // Initial load — if restored with unsaved session draft, keep the draft
        if (doc.dirty) {
            doc.savedLength = inspected.text.length;
            doc.savedText = inspected.largeFile ? "" : inspected.text;
            doc.eol = inspected.eol;
            doc.bom = inspected.bom;
            doc.largeFile = inspected.largeFile;
            return;
        }

        // Initial load
        doc.textSnapshot = inspected.text;
        doc.savedLength = inspected.text.length;
        doc.savedText = inspected.largeFile ? "" : inspected.text;
        doc.eol = inspected.eol;
        doc.bom = inspected.bom;
        doc.largeFile = inspected.largeFile;
        doc.readOnly = inspected.readOnly;
        doc.revision = 0;
        doc.savedRevision = 0;
        doc.state = "Clean";
        doc.deletedOnDisk = false;
        doc.externalChange = false;
        doc.compareActive = false;

        if (inspected.warningCode === "not_utf8") {
            doc.bannerKind = "warning";
            doc.bannerTitle = Translation.tr("Not UTF-8. Opened read-only.");
            doc.bannerMessage = Translation.tr("Use Save as to write a UTF-8 copy.");
        } else if (inspected.warningCode === "large_file") {
            doc.bannerKind = "warning";
            doc.bannerTitle = Translation.tr("Large file");
            doc.bannerMessage = Translation.tr("Automatic preview is paused to keep typing fast.");
            if (doc.mode === "split")
                doc.mode = "write";
        } else {
            doc.bannerKind = "";
            doc.bannerTitle = "";
            doc.bannerMessage = "";
        }

        _recomputeMetadata(doc, inspected.text);
        root.documentReloaded(docId, inspected.text, Math.min(doc.cursor, inspected.text.length));
        if (root.activeDocId === docId)
            root.focusEditorRequested(docId);
    }

    function handleFileLoadFailed(docId: int, errorMsg: string, wasLoaded: bool): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        if (wasLoaded) {
            // File was deleted or renamed on disk while open (§12)
            doc.deletedOnDisk = true;
            if (!doc.dirty)
                doc.revision += 1;
            doc.state = "Dirty";
            doc.bannerKind = "deleted";
            doc.bannerTitle = Translation.tr("Deleted on disk");
            doc.bannerMessage = Translation.tr("This file no longer exists on disk. Save to recreate it.");
            return;
        }
        doc.state = "LoadFailed";
        doc.bannerKind = "error";
        doc.bannerTitle = Translation.tr("Could not open file");
        doc.bannerMessage = String(errorMsg || Translation.tr("Check that the file exists and is readable."));
    }

    // ── Text mutation & idle metadata ───────────────────────────────────
    function getDocumentText(docId: int): string {
        const doc = findDocById(docId);
        if (!doc)
            return "";
        if (doc.live && root.editorHost) {
            const liveText = root.editorHost.getEditorText(docId);
            if (liveText !== null && liveText !== undefined)
                return liveText;
        }
        return doc.textSnapshot;
    }

    function notifyTextChanged(docId: int, currentLength: int): void {
        const doc = findDocById(docId);
        if (!doc || doc.state === "Loading")
            return;
        doc.revision += 1;
        if (doc.state === "Clean" || doc.state === "SaveFailed")
            doc.state = "Dirty";
        // Large paste (> 2 MB) disables automatic preview (§12)
        if (currentLength > TeText.LARGE_FILE_BYTES && !doc.largeFile) {
            doc.largeFile = true;
            if (doc.mode === "split")
                doc.mode = "write";
        }
    }

    function notifyIdleSnapshot(docId: int, text: string, cursorPos: int): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        doc.textSnapshot = text;
        doc.cursor = cursorPos;

        // Undo back to saved state clears dirty (§5.5)
        if (doc.dirty && !doc.largeFile && !doc.deletedOnDisk && doc.path.length > 0
            && text.length === doc.savedLength && text === doc.savedText) {
            doc.savedRevision = doc.revision;
            if (doc.state === "Dirty")
                doc.state = "Clean";
            root.recovery.clearSnapshot(doc);
        } else if (doc.dirty) {
            if (root.settings.autosave === "idle2s" && doc.path.length > 0
                && !doc.readOnly && !doc.externalChange && !doc.deletedOnDisk) {
                autosaveTimer.docIdToSave = docId;
                autosaveTimer.restart();
            }
        }

        _recomputeMetadata(doc, text);
        // Always persist session on idle so unsaved/untitled buffers survive any close or crash
        _persistSession();
    }

    function notifyCursorMoved(docId: int, cursorPos: int, selStart: int, selEnd: int): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        doc.cursor = cursorPos;
        doc.selectionStart = selStart;
        doc.selectionEnd = selEnd;
        const lc = TeText.lineColForOffset(doc.lineStarts, cursorPos);
        doc.line = lc.line;
        doc.column = lc.column;
    }

    function _recomputeMetadata(doc: TeDocument, text: string): void {
        doc.lineStarts = TeText.buildLineIndex(text);
        doc.wordCount = TeText.countWords(text);
        doc.outline = doc.isMarkdown ? TeMarkdown.outline(text) : [];
        const lc = TeText.lineColForOffset(doc.lineStarts, doc.cursor);
        doc.line = lc.line;
        doc.column = lc.column;
    }

    // ── Save & Save As (§5.4) ───────────────────────────────────────────
    function requestSave(docId: int): void {
        const doc = findDocById(docId);
        if (!doc || doc.isEmptyTab)
            return;
        if (doc.state === "Loading" || doc.state === "LoadFailed") {
            console.warn("[TeStore] ignoring save in state:", doc.state);
            return;
        }
        if (doc.path.length === 0 || doc.readOnly) {
            openSheet("saveAs", { docId: doc.docId });
            return;
        }
        if (doc.state === "Saving") {
            doc.saveQueued = true;
            return;
        }
        _performSave(doc);
    }

    function _performSave(doc: TeDocument): void {
        const text = getDocumentText(doc.docId);
        doc.textSnapshot = text;
        doc.savingRevision = doc.revision;
        doc.saveQueued = false;
        doc.state = "Saving";
        doc.pendingSaveContent = TeText.encodeForSave(text, doc.eol, doc.bom);
        _triggerFileViewSave(doc.docId, doc.pendingSaveContent);
    }

    function handleFileSaved(docId: int): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        const revSaved = doc.savingRevision;
        doc.savingRevision = -1;
        doc.savedRevision = revSaved >= 0 ? revSaved : doc.revision;
        doc.savedLength = doc.textSnapshot.length;
        doc.savedText = doc.largeFile ? "" : doc.textSnapshot;
        doc.deletedOnDisk = false;
        doc.externalChange = false;
        doc.compareActive = false;
        if (doc.bannerKind === "error" || doc.bannerKind === "conflict" || doc.bannerKind === "deleted") {
            doc.bannerKind = "";
            doc.bannerTitle = "";
            doc.bannerMessage = "";
        }
        root.recovery.clearSnapshot(doc);
        root.session.addRecent(doc.path);

        if (doc.saveQueued || doc.revision !== doc.savedRevision) {
            doc.state = "Dirty";
            if (doc.saveQueued)
                _performSave(doc);
        } else {
            doc.state = "Clean";
            if (root.quittingAfterSave)
                _checkFinishQuitAfterSave();
        }
        _persistSession();
    }

    function handleFileSaveFailed(docId: int, errorMsg: string): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        doc.savingRevision = -1;
        doc.saveQueued = false;
        doc.state = "SaveFailed";
        doc.bannerKind = "error";
        doc.bannerTitle = Translation.tr("Could not save file");
        doc.bannerMessage = String(errorMsg || Translation.tr("Check disk space and permissions."));
        root.quittingAfterSave = false;
    }

    function requestSaveAs(docId: int, targetPath: string): void {
        const doc = findDocById(docId);
        const clean = _cleanPath(targetPath);
        if (!doc || !clean)
            return;
        doc.path = clean;
        doc.canonicalPath = clean;
        doc.displayName = TeText.baseName(clean) || clean;
        doc.readOnly = false;
        doc.deletedOnDisk = false;
        doc.externalChange = false;
        closeSheet();
        // Wait a tick for FileView repeater to bind to new path, then save
        saveAsDeferred.docId = doc.docId;
        saveAsDeferred.restart();
    }

    function exportHtml(docId: int, targetPath: string): void {
        const doc = findDocById(docId);
        const clean = _cleanPath(targetPath);
        if (!doc || !clean)
            return;
        const mdText = getDocumentText(docId);
        const blocks = TeMarkdown.parseBlocks(mdText);
        let body = "";
        for (let i = 0; i < blocks.length; i++) {
            const b = blocks[i];
            const esc = s => String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
            if (b.type === "heading")
                body += `<h${b.level}>${esc(b.text)}</h${b.level}>\n`;
            else if (b.type === "paragraph")
                body += `<p>${esc(b.text).replace(/\n/g, "<br>")}</p>\n`;
            else if (b.type === "code" || b.type === "math")
                body += `<pre><code>${esc(b.text)}</code></pre>\n`;
            else if (b.type === "quote")
                body += `<blockquote>${esc(b.text)}</blockquote>\n`;
            else if (b.type === "divider")
                body += `<hr>\n`;
            else if (b.type === "task")
                body += `<p><input type="checkbox" disabled ${b.checked ? "checked" : ""}> ${esc(b.text)}</p>\n`;
            else if (b.type === "list") {
                body += "<ul>" + b.items.map(it => `<li>${esc(it.text)}</li>`).join("") + "</ul>\n";
            } else if (b.type === "table") {
                body += "<table><thead><tr>" + b.headers.map(h => `<th>${esc(h)}</th>`).join("") + "</tr></thead><tbody>";
                body += b.rows.map(r => "<tr>" + r.map(c => `<td>${esc(c)}</td>`).join("") + "</tr>").join("");
                body += "</tbody></table>\n";
            } else if (b.type === "image") {
                body += `<p><img src="${esc(b.src)}" alt="${esc(b.alt)}"></p>\n`;
            }
        }
        const html = `<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>${doc.displayName}</title></head><body>\n${body}</body></html>\n`;
        exportProc.command = [
            "python3", "-c",
            "import os, sys; p=sys.argv[1]; open(p+'.tmp','w',encoding='utf-8').write(sys.argv[2]); os.replace(p+'.tmp', p)",
            clean, html
        ];
        exportProc.running = true;
        closeSheet();
        showToast(Translation.tr("Exported HTML to ") + TeText.baseName(clean));
    }

    function exportPdf(docId: int, targetPath: string): void {
        if (!root.pandocAvailable)
            return;
        const doc = findDocById(docId);
        const clean = _cleanPath(targetPath);
        if (!doc || !clean)
            return;
        const text = getDocumentText(docId);
        exportProc.command = [
            "bash", `${Directories.scriptPath}/texteditor/export_pdf.sh`,
            clean, text
        ];
        exportProc.running = true;
        closeSheet();
        showToast(Translation.tr("Exporting PDF…"));
    }

    // ── External conflict resolution (§5.4) ─────────────────────────────
    function applyExternalAction(docId: int, action: string): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        if (action === "compare") {
            doc.compareActive = !doc.compareActive;
            if (doc.compareActive)
                doc.mode = "split";
        } else if (action === "keepMine") {
            doc.externalChange = false;
            doc.compareActive = false;
            doc.bannerKind = "";
            doc.bannerTitle = "";
            doc.bannerMessage = "";
        } else if (action === "loadFromDisk") {
            // Preserve current edits in recovery before discarding
            root.recovery.scheduleSnapshot(doc, getDocumentText(docId));
            const disk = doc.externalDiskText;
            const clamped = Math.min(doc.cursor, disk.length);
            doc.textSnapshot = disk;
            doc.savedLength = disk.length;
            doc.savedText = doc.largeFile ? "" : disk;
            doc.revision += 1;
            doc.savedRevision = doc.revision;
            doc.state = "Clean";
            doc.externalChange = false;
            doc.compareActive = false;
            doc.bannerKind = "";
            doc.bannerTitle = "";
            doc.bannerMessage = "";
            _recomputeMetadata(doc, disk);
            root.documentReloaded(docId, disk, clamped);
        }
    }

    function revertToSaved(docId: int): void {
        const doc = findDocById(docId);
        if (!doc || !doc.path)
            return;
        _triggerFileViewReload(docId);
    }

    function dismissBanner(docId: int): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        doc.bannerKind = "";
        doc.bannerTitle = "";
        doc.bannerMessage = "";
    }

    function showInFiles(docId: int): void {
        const doc = findDocById(docId);
        if (!doc || !doc.path)
            return;
        Quickshell.execDetached([
            "bash", `${Directories.scriptPath}/filemanager/launch.sh`, "--select", doc.path
        ]);
    }

    // ── Tab switching & closing (§8.8) ──────────────────────────────────
    function switchTab(docId: int): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        root.settingsTabActive = false;
        root.activeDocId = doc.docId;
        _touchLru(doc.docId);
        root.focusEditorRequested(doc.docId);
        _persistSession();
    }

    function switchTabRelative(delta: int): void {
        if (root.documents.length <= 1)
            return;
        const idx = indexOfDocId(root.activeDocId);
        if (idx < 0)
            return;
        const nextIdx = (idx + delta + root.documents.length) % root.documents.length;
        switchTab(root.documents[nextIdx].docId);
    }

    function switchTabByIndex(zeroBasedIdx: int): void {
        if (zeroBasedIdx >= 0 && zeroBasedIdx < root.documents.length)
            switchTab(root.documents[zeroBasedIdx].docId);
    }

    function closeTab(docId: int, forceDiscard: bool): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        if (!forceDiscard && doc.dirty) {
            openSheet("unsaved", { mode: "single", docIds: [doc.docId] });
            return;
        }
        _destroyTab(docId, !forceDiscard);
    }

    function _destroyTab(docId: int, clearRecovery: bool): void {
        const idx = indexOfDocId(docId);
        if (idx < 0)
            return;
        const doc = root.documents[idx];
        if (!doc.isEmptyTab) {
            const text = getDocumentText(docId);
            const hist = root.closedHistory.slice(-19);
            hist.push({ path: doc.path, text: text, mode: doc.mode, cursor: doc.cursor });
            root.closedHistory = hist;
        }
        if (clearRecovery)
            root.recovery.clearSnapshot(doc);
        _removeFromLru(docId);

        const nextDocs = root.documents.slice();
        nextDocs.splice(idx, 1);
        root.documents = nextDocs;
        doc.destroy();

        if (root.activeDocId === docId) {
            if (nextDocs.length > 0) {
                const nextIdx = Math.min(idx, nextDocs.length - 1);
                root.activeDocId = nextDocs[nextIdx].docId;
                _touchLru(root.activeDocId);
            } else {
                createEmptyTab();
            }
        }
        _persistSession();
    }

    function reopenClosedTab(): void {
        if (root.closedHistory.length === 0)
            return;
        const hist = root.closedHistory.slice();
        const item = hist.pop();
        root.closedHistory = hist;
        if (item.path && item.path.length > 0)
            openPath(item.path, { mode: item.mode, cursor: item.cursor });
        else
            newDocument(item.text || "");
    }

    // ── Mode, EOL, formatting, tasks ────────────────────────────────────
    function setMode(docId: int, mode: string): void {
        const doc = findDocById(docId);
        if (!doc)
            return;
        if (mode !== "write" && mode !== "split" && mode !== "read")
            return;
        doc.mode = mode;
        _persistSession();
    }

    function toggleEol(docId: int): void {
        const doc = findDocById(docId);
        if (!doc || doc.isEmptyTab || doc.readOnly)
            return;
        doc.eol = doc.eol === "crlf" ? "lf" : "crlf";
        doc.revision += 1;
        if (doc.state === "Clean")
            doc.state = "Dirty";
    }

    function toggleTask(docId: int, lineIndex: int): void {
        const doc = findDocById(docId);
        if (!doc || doc.readOnly)
            return;
        const text = getDocumentText(docId);
        const edit = TeFormat.toggleTaskAtLine(text, lineIndex);
        if (edit)
            root.editRequested(docId, edit);
    }

    // ── Settings tab & overlays ─────────────────────────────────────────
    function openSettingsTab(): void {
        root.settingsTabOpen = true;
        root.settingsTabActive = true;
        root.goToOpen = false;
        root.moreMenuOpen = false;
        root.saveMenuOpen = false;
        root.integration.refreshStatus();
    }

    function closeSettingsTab(): void {
        root.settingsTabOpen = false;
        root.settingsTabActive = false;
        if (root.activeDocId < 0 && root.documents.length > 0)
            root.activeDocId = root.documents[0].docId;
    }

    function openGoTo(prefix: string): void {
        root.moreMenuOpen = false;
        root.saveMenuOpen = false;
        root.goToPrefix = String(prefix ?? "");
        root.goToOpen = true;
    }

    function closeGoTo(): void {
        root.goToOpen = false;
    }

    function openFind(withReplace: bool): void {
        if (root.settingsTabActive)
            return;
        root.findOpen = true;
        root.findReplaceOpen = Boolean(withReplace);
    }

    function closeFind(): void {
        root.findOpen = false;
        root.findReplaceOpen = false;
        if (root.activeDocId >= 0)
            root.focusEditorRequested(root.activeDocId);
    }

    function openSheet(kind: string, payload): void {
        root.moreMenuOpen = false;
        root.saveMenuOpen = false;
        root.goToOpen = false;
        root.sheetKind = kind;
        root.sheetPayload = payload ?? ({});
    }

    function closeSheet(): void {
        root.sheetKind = "";
        root.sheetPayload = ({});
    }

    function toggleFocusMode(): void {
        root.focusMode = !root.focusMode;
        if (root.focusMode) {
            root.goToOpen = false;
            root.moreMenuOpen = false;
            root.saveMenuOpen = false;
        }
    }

    // Esc closes one overlay/sheet/bar at a time, most recent first (§9)
    function handleEscape(): void {
        if (root.moreMenuOpen) {
            root.moreMenuOpen = false;
        } else if (root.saveMenuOpen) {
            root.saveMenuOpen = false;
        } else if (root.goToOpen) {
            root.closeGoTo();
        } else if (root.sheetKind.length > 0) {
            root.closeSheet();
        } else if (root.findOpen) {
            root.closeFind();
        } else if (root.focusMode) {
            root.focusMode = false;
        }
    }

    // ── Quit flow (§8.8) ────────────────────────────────────────────────
    function dirtyDocIds(): var {
        const out = [];
        for (let i = 0; i < root.documents.length; i++) {
            if (root.documents[i].dirty)
                out.push(root.documents[i].docId);
        }
        return out;
    }

    function restoreSession(): void {
        const tabs = root.session.savedTabs;
        const activePath = root.session.activePath;
        let selected = null;
        root.restoringSession = true;
        try {
            for (const tab of tabs) {
                if (!tab || (!tab.path && !tab.text))
                    continue;
                // Even with "Reopen files" off, never discard an unsaved buffer.
                if (!root.settings.restoreTabs && tab.path && !tab.dirty)
                    continue;
                const doc = restoreSessionTab(tab);
                if (doc && (doc.path || doc.displayName) === activePath)
                    selected = doc;
            }
            if (selected)
                switchTab(selected.docId);
        } finally {
            root.restoringSession = false;
        }
    }

    function restoreSessionTab(tabObj): TeDocument {
        if (!tabObj)
            return null;
        const p = _cleanPath(tabObj.path || "");
        const hasDraft = Boolean(tabObj.dirty && typeof tabObj.text === "string");
        if (p.length > 0 && !hasDraft)
            return openPath(p, tabObj);

        const text = typeof tabObj.text === "string" ? tabObj.text : "";
        const name = String(tabObj.displayName || (p ? TeText.baseName(p) : _nextUntitledName()));
        const doc = docComponent.createObject(root, {
            docId: root._nextDocId++,
            path: p,
            canonicalPath: p,
            displayName: name,
            isEmptyTab: false,
            state: tabObj.dirty ? "Dirty" : "Clean",
            revision: tabObj.dirty ? 1 : 0,
            savedRevision: 0,
            eol: root.settings.newFileLineEndings,
            mode: tabObj.mode || root.settings.defaultMode,
            textSnapshot: text,
            cursor: Number(tabObj.cursor) || 0,
            scrollY: Number(tabObj.scrollY) || 0
        });
        root.documents = root.documents.concat([doc]);
        root.settingsTabActive = false;
        root.activeDocId = doc.docId;
        _touchLru(doc.docId);
        _recomputeMetadata(doc, text);
        return doc;
    }

    function requestQuit(): void {
        // Hot-exit: close immediately without confirmation sheet, preserving
        // all open tabs and unsaved edits in the session automatically.
        closeSheet();
        flushAllAndQuit(true);
    }

    function saveAllAndQuit(): void {
        const dirty = dirtyDocIds();
        let needsSaveAs = -1;
        for (let i = 0; i < dirty.length; i++) {
            const d = findDocById(dirty[i]);
            if (d && (d.path.length === 0 || d.readOnly)) {
                needsSaveAs = d.docId;
                break;
            }
        }
        if (needsSaveAs >= 0) {
            switchTab(needsSaveAs);
            openSheet("saveAs", { docId: needsSaveAs, quitAfter: true });
            return;
        }
        root.quittingAfterSave = true;
        closeSheet();
        for (let j = 0; j < dirty.length; j++)
            requestSave(dirty[j]);
        _checkFinishQuitAfterSave();
    }

    function _checkFinishQuitAfterSave(): void {
        for (let i = 0; i < root.documents.length; i++) {
            if (root.documents[i].state === "Saving" || root.documents[i].dirty)
                return;
        }
        root.quittingAfterSave = false;
        flushAllAndQuit();
    }

    function quitWithoutSaving(): void {
        // Keep recovery snapshots for dirty docs (§8.8)
        for (let i = 0; i < root.documents.length; i++) {
            const d = root.documents[i];
            if (d.dirty)
                root.recovery.scheduleSnapshot(d, getDocumentText(d.docId));
        }
        closeSheet();
        flushAllAndQuit();
    }

    function flushAllAndQuit(clearRecovery): void {
        if (!root.session.ready || !root.settings.ready)
            return;
        _persistSession();
        if (!root.session.finishWrite()) {
            showToast(Translation.tr("Could not save file") + " · texteditor-session.json");
            return;
        }
        if (clearRecovery)
            root.recovery.clearAll();
        root.settings.flush();
        root.recovery.flushAll();
        root.readyToQuit();
    }

    property int lastWindowWidth: 0
    property int lastWindowHeight: 0

    function _persistSession(): void {
        if (root.restoringSession || !root.session.ready || !root.settings.ready)
            return;
        _snapshotAllLiveEditors();
        const tabs = [];
        for (let i = 0; i < root.documents.length; i++) {
            const d = root.documents[i];
            if (d.isEmptyTab)
                continue;
            const liveText = d.textSnapshot;
            if (d.path.length === 0 && liveText.length === 0)
                continue;
            tabs.push({
                path: d.path,
                displayName: d.displayName,
                dirty: d.dirty || (d.path.length === 0 && liveText.length > 0),
                text: (d.dirty || d.path.length === 0) ? liveText : "",
                mode: d.mode,
                cursor: d.cursor,
                scrollY: d.scrollY
            });
        }
        const active = findDocById(root.activeDocId);
        root.session.saveNow(tabs, active ? (active.path || active.displayName) : "", root.lastWindowWidth, root.lastWindowHeight);
    }

    // ── FileView IO registry (one FileView per path-backed doc) ─────────
    function _triggerFileViewSave(docId: int, content: string): void {
        for (let i = 0; i < fileWatchers.count; i++) {
            const item = fileWatchers.itemAt(i);
            if (item && item.docId === docId) {
                item.saveContent(content);
                return;
            }
        }
        handleFileSaveFailed(docId, "Internal file watcher not ready");
    }

    function _triggerFileViewReload(docId: int): void {
        for (let i = 0; i < fileWatchers.count; i++) {
            const item = fileWatchers.itemAt(i);
            if (item && item.docId === docId) {
                item.forceReload();
                return;
            }
        }
    }

    Repeater {
        id: fileWatchers
        model: root.documents

        delegate: Item {
            id: watcher
            required property var modelData
            readonly property int docId: modelData.docId
            readonly property string filePath: modelData.path
            property bool loadedOnce: false

            function saveContent(content: string): void {
                fv.setText(content);
            }

            function forceReload(): void {
                fv.reload();
            }

            FileView {
                id: fv
                path: watcher.filePath
                watchChanges: watcher.filePath.length > 0
                atomicWrites: true
                blockAllReads: true
                onFileChanged: {
                    if (watcher.filePath.length > 0)
                        reload();
                }
                onLoaded: {
                    if (watcher.filePath.length === 0)
                        return;
                    const wasLoaded = watcher.loadedOnce;
                    watcher.loadedOnce = true;
                    root.handleFileLoaded(watcher.docId, text(), wasLoaded);
                }
                onLoadFailed: error => {
                    if (watcher.filePath.length === 0)
                        return;
                    root.handleFileLoadFailed(watcher.docId, String(error), watcher.loadedOnce);
                }
                onSaved: {
                    root.handleFileSaved(watcher.docId);
                }
                onSaveFailed: error => {
                    root.handleFileSaveFailed(watcher.docId, String(error));
                }
            }
        }
    }

    Component {
        id: docComponent
        TeDocument {}
    }

    Timer {
        id: autosaveTimer
        property int docIdToSave: -1
        interval: 1600
        repeat: false
        onTriggered: {
            if (docIdToSave >= 0)
                root.requestSave(docIdToSave);
        }
    }

    Timer {
        id: saveAsDeferred
        property int docId: -1
        interval: 20
        repeat: false
        onTriggered: {
            const d = root.findDocById(docId);
            if (d)
                root._performSave(d);
        }
    }

    Timer {
        id: toastClearTimer
        interval: 3500
        repeat: false
        onTriggered: root.toastMessage = ""
    }

    Process {
        id: exportProc
    }

    Process {
        id: pandocProbe
        command: ["sh", "-c", "command -v pandoc >/dev/null 2>&1"]
        onExited: code => {
            root.pandocAvailable = (code === 0);
        }
    }

    Component.onCompleted: {
        pandocProbe.running = true;
    }
}
