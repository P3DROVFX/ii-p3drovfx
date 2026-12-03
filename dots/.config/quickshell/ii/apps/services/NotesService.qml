pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.services.notes
import "notes/NotesDocument.js" as Doc
import "notes/NotesMarkdown.js" as Markdown

/**
 * Lazy standalone NotesService for the `apps/` runtime.
 *
 * Other standalone apps (Calendar, Clock, Email, Gallery, Files) never activate
 * the full NotesStore, paying ~0 RAM and 0 extra file watchers. When `apps/notes.qml`
 * calls `activate()`, the full NotesStore mounts on top of the exact same on-disk
 * store (`Directories.notesDir`) that the shell's `NotesService` watches, keeping
 * desktop widgets, overlay, search, and AI integrations in live two-way sync.
 *
 * Reminder notifications stay exclusively in the main shell's `NotesService` so
 * they fire even when the Notes app is closed and never double-notify while open.
 */
Singleton {
    id: root

    property bool _activated: false
    property bool ready: false
    property string lastError: storeLoader.item ? storeLoader.item.lastError : ""

    readonly property var store: storeLoader.item
    readonly property bool writing: store ? store.writing : false
    readonly property var index: store ? store.index : Doc.emptyIndex()
    readonly property var notes: Doc.asArray(root.index.notes).filter(note => note.trashedAt === 0)
    readonly property var notebooks: Doc.asArray(root.index.notebooks)

    // Lightweight projection kept for standalone Calendar compatibility.
    property var tabsData: []

    signal dataChanged()
    signal writeFinished(bool success, string error)
    signal noteChanged(string noteId)
    signal assetImported(string noteId, string name)
    signal assetRead(string noteId, string name, var contents)
    signal assetsReady(string noteId)

    function activate(): void {
        if (root._activated)
            return;
        root._activated = true;
    }

    Loader {
        id: storeLoader
        active: root._activated
        sourceComponent: NotesStore {
            onReady: {
                root.ready = true;
                root.rebuildTabsProjection();
                root.dataChanged();
            }
            onIndexUpdated: {
                if (initialised && indexLoaded)
                    root.ready = true;
                root.rebuildTabsProjection();
                root.dataChanged();
            }
            onDocumentReady: (noteId, document) => {
                root.rebuildTabsProjection();
                root.noteChanged(noteId);
            }
            onWriteFinished: (ok, error) => root.writeFinished(ok, error)
            onAssetImported: (noteId, name) => root.assetImported(noteId, name)
            onAssetRead: (noteId, name, contents) => root.assetRead(noteId, name, contents)
            onAssetsReady: noteId => root.assetsReady(noteId)
        }
    }

    // Minimal read-only index watcher for non-Notes standalone apps (e.g., Calendar).
    FileView {
        id: lightIndexFile
        path: root._activated ? "" : Directories.notesIndexPath
        watchChanges: !root._activated
        onFileChanged: if (!root._activated) reload()
        onLoaded: {
            if (root._activated)
                return;
            try {
                const parsed = JSON.parse(lightIndexFile.text());
                const list = Doc.asArray(parsed?.notes).filter(n => (n?.trashedAt ?? 0) === 0);
                root.tabsData = list.map(n => ({
                    id: String(n.id ?? ""),
                    title: String(n.title ?? ""),
                    icon: String(n.icon ?? "article"),
                    content: String(n.preview ?? "")
                }));
            } catch (e) {
                root.tabsData = [];
            }
        }
        onLoadFailed: if (!root._activated) root.tabsData = []
    }

    function rebuildTabsProjection(): void {
        root.tabsData = root.notes.map(n => ({
            id: String(n.id ?? ""),
            title: String(n.title ?? ""),
            icon: String(n.icon ?? "article"),
            content: String(n.preview ?? "")
        }));
    }

    // ── Store API ─────────────────────────────────────────────────────────

    function noteById(noteId: string): var {
        return root.notes.find(note => note.id === noteId) ?? null;
    }

    function noteIndexOf(noteId: string): int {
        return root.notes.findIndex(note => note.id === noteId);
    }

    function documentOf(noteId: string): var {
        return store ? store.documentOf(noteId) : null;
    }

    function assetPath(noteId: string, asset: string): string {
        return store ? store.assetPath(noteId, asset) : "";
    }

    function importAsset(noteId: string, source: string): void {
        if (store)
            store.importAsset(noteId, source);
    }

    function prepareAssets(noteId: string): void {
        if (store)
            store.prepareAssets(noteId);
    }

    function newInkAsset(): string {
        return `ink-${new Date().toISOString().replace(/[:.]/g, "-")}.png`;
    }

    function readStrokes(noteId: string, name: string): void {
        if (store)
            store.readAsset(noteId, name);
    }

    function writeStrokes(noteId: string, name: string, strokes: var): void {
        if (store)
            store.writeAsset(noteId, name, { version: 1, strokes: strokes });
    }

    function newStrokesName(): string {
        return `strokes-${new Date().toISOString().replace(/[:.]/g, "-")}.json`;
    }

    function commitIndex(notesList: var, notebooksList = null): void {
        if (!store)
            return;
        store.putIndex({
            schema: Doc.INDEX_SCHEMA,
            notebooks: notebooksList === null ? store.index.notebooks : notebooksList,
            notes: notesList
        });
    }

    function allNoteRecords(): var {
        return Doc.asArray(root.index.notes).map(note => Doc.normalizeNote(note));
    }

    function defaultNotebookId(): string {
        const books = Doc.asArray(root.index.notebooks);
        return books.length > 0 ? books[0].id : "";
    }

    function defaultSectionId(): string {
        const books = Doc.asArray(root.index.notebooks);
        if (books.length === 0)
            return "";
        const sections = Doc.asArray(books[0].sections);
        return sections.length > 0 ? sections[0].id : "";
    }

    function ensureNotebook(): void {
        if (!store || Doc.asArray(store.index.notebooks).length > 0)
            return;
        const notebook = Doc.normalizeNotebook({
            title: Translation.tr("Notes"),
            icon: "book",
            sections: [{ title: Translation.tr("General") }]
        });
        store.putIndex({
            schema: Doc.INDEX_SCHEMA,
            notebooks: [notebook],
            notes: store.index.notes
        });
    }

    function createNote(options = null): string {
        if (!store)
            return "";
        root.ensureNotebook();
        const opts = options ?? ({});
        const note = Doc.newNote({
            title: opts.title,
            icon: opts.icon,
            notebookId: opts.notebookId ?? root.defaultNotebookId(),
            sectionId: opts.sectionId ?? root.defaultSectionId(),
            tags: opts.tags,
            created: Date.now()
        });
        const document = opts.document
            ? Doc.normalizeDocument(opts.document, note.id)
            : Doc.newDocument(note.id);

        store.seedDocument(note.id, document);
        const records = root.allNoteRecords();
        records.push(Doc.noteFromDocument(note, document, note.created));
        root.commitIndex(records);
        return note.id;
    }

    function create(title, content = "", provenance = null): var {
        if (!root._activated) {
            // Non-Notes standalone app (e.g. Calendar): open standalone Notes via shell IPC.
            Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "notes", "open"]);
            return { ok: true, index: 0 };
        }
        if (!root.ready)
            return { ok: false, error: "notReady" };
        const noteTitle = String(title ?? "").trim() || Translation.tr("AI note");
        const noteContent = String(content ?? "").trim();
        if (noteContent.length === 0)
            return { ok: false, error: "emptyText" };
        const parsed = Markdown.fromMarkdown(noteContent);
        const blocks = parsed.length > 0 ? parsed : [Doc.block("text", { text: noteContent })];
        const noteId = root.createNote({
            title: noteTitle.slice(0, 120),
            icon: "article",
            document: { blocks: blocks }
        });
        return {
            ok: true,
            id: noteId,
            index: root.noteIndexOf(noteId),
            title: noteTitle.slice(0, 120),
            content: noteContent
        };
    }

    property var snapshotTimes: ({})
    readonly property int snapshotInterval: 15 * 60 * 1000

    function snapshotIfDue(noteId, document): void {
        if (!document)
            return;
        const now = Date.now();
        const last = root.snapshotTimes[noteId] ?? 0;
        if (now - last < root.snapshotInterval)
            return;
        const times = Object.assign({}, root.snapshotTimes);
        times[noteId] = now;
        root.snapshotTimes = times;
        const record = root.allNoteRecords().find(note => note.id === noteId);
        NotesRevisions.saveSnapshot(noteId, record ? record.title : "", document.blocks, "auto");
    }

    function applyOps(noteId: string, ops: var): var {
        if (!store)
            return { ok: false, error: "notLoaded" };
        const current = store.documentOf(noteId);
        if (current === null)
            return { ok: false, error: "notLoaded" };
        const result = Doc.applyOps(current, ops);
        if (!result.changed)
            return { ok: true, changed: false, inverse: [] };
        root.snapshotIfDue(noteId, current);
        root.writeDocument(noteId, result.document);
        return { ok: true, changed: true, inverse: result.inverse };
    }

    function updateMeta(noteId: string, patch: var): bool {
        if (!store)
            return false;
        const records = root.allNoteRecords();
        const at = records.findIndex(note => note.id === noteId);
        if (at < 0)
            return false;
        const merged = Object.assign({}, records[at], patch ?? {});
        merged.id = records[at].id;
        records[at] = Doc.normalizeNote(merged);
        root.commitIndex(records);
        return true;
    }

    function deleteNote(noteId: string): bool {
        return root.updateMeta(noteId, { trashedAt: Date.now() });
    }

    function restoreNote(noteId: string): bool {
        return root.updateMeta(noteId, { trashedAt: 0 });
    }

    function purgeNote(noteId: string): bool {
        if (!store)
            return false;
        const records = root.allNoteRecords().filter(note => note.id !== noteId);
        root.commitIndex(records);
        store.purge(noteId);
        return true;
    }

    function flush(noteId = ""): void {
        if (!store)
            return;
        if (String(noteId ?? "").length > 0)
            store.flushDocument(noteId);
        else
            store.flushAll();
    }

    function reload(): void {
        if (store)
            store.reloadIndex();
    }

    property var pendingDocuments: ({})

    function writeDocument(noteId: string, document: var): void {
        if (!store)
            return;
        const normalised = Doc.normalizeDocument(document, noteId);
        if (!store.putDocument(noteId, normalised)) {
            root.pendingDocuments[noteId] = normalised;
            pendingWriteTimer.restart();
            return;
        }
        root.refreshNoteRecord(noteId, normalised);
        root.noteChanged(noteId);
    }

    function updateDocument(noteId, document): void {
        root.writeDocument(noteId, document);
    }

    function restoreRevision(noteId, revisionDoc): bool {
        if (!noteId || !revisionDoc)
            return false;
        root.writeDocument(noteId, revisionDoc);
        if (revisionDoc.title)
            root.updateMeta(noteId, { title: revisionDoc.title });
        return true;
    }

    Timer {
        id: pendingWriteTimer
        interval: 50
        repeat: true
        onTriggered: {
            if (!store) {
                pendingWriteTimer.stop();
                return;
            }
            let remaining = false;
            for (const noteId in root.pendingDocuments) {
                const document = root.pendingDocuments[noteId];
                if (document === undefined)
                    continue;
                if (store.putDocument(noteId, document)) {
                    root.pendingDocuments[noteId] = undefined;
                    root.refreshNoteRecord(noteId, document);
                    root.noteChanged(noteId);
                } else {
                    remaining = true;
                }
            }
            if (!remaining)
                pendingWriteTimer.stop();
        }
    }

    function refreshNoteRecord(noteId: string, document: var): void {
        const records = root.allNoteRecords();
        const at = records.findIndex(note => note.id === noteId);
        if (at < 0)
            return;
        const updated = Doc.noteFromDocument(records[at], document, Date.now());
        if (updated.icon === "article")
            updated.icon = Doc.iconFor(document);
        if (JSON.stringify(updated) === JSON.stringify(records[at]))
            return;
        records[at] = updated;
        root.commitIndex(records);
    }
}
