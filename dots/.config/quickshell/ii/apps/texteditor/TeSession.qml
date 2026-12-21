pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Session & recent files persistence (`${Directories.appsState}/texteditor-session.json`) (§4.4).
 */
Item {
    id: root

    property bool ready: false
    property bool writing: false
    property bool _saveFailed: false
    property int windowWidth: 0
    property int windowHeight: 0
    property var savedTabs: []      // Includes dirty text for both named and untitled documents.
    property string activePath: ""
    property var recentFiles: []    // max 20 unique paths

    signal sessionLoaded()

    readonly property string sessionPath: `${Directories.appsState}/texteditor-session.json`

    function addRecent(filePath: string): void {
        const p = String(filePath ?? "").trim();
        if (!p)
            return;
        const next = [p];
        for (let i = 0; i < root.recentFiles.length; i++) {
            const cur = String(root.recentFiles[i] ?? "");
            if (cur && cur !== p && next.length < 20)
                next.push(cur);
        }
        root.recentFiles = next;
    }

    function saveNow(tabsPayload, activeFilePath: string, winW: int, winH: int): void {
        root.savedTabs = tabsPayload ?? [];
        root.activePath = String(activeFilePath ?? "");
        if (winW > 0)
            root.windowWidth = winW;
        if (winH > 0)
            root.windowHeight = winH;

        const payload = JSON.stringify({
            version: 1,
            windowWidth: root.windowWidth,
            windowHeight: root.windowHeight,
            activePath: root.activePath,
            tabs: root.savedTabs,
            recentFiles: root.recentFiles
        }, null, 2) + "\n";

        root._saveFailed = false;
        root.writing = true;
        sessionFile.setText(payload);
    }

    // Only block at shutdown. A fixed quit timeout can truncate the last save.
    function finishWrite(): bool {
        if (root.writing)
            sessionFile.waitForJob();
        return !root._saveFailed;
    }

    FileView {
        id: sessionFile
        path: root.sessionPath
        atomicWrites: true
        blockAllReads: true
        onLoaded: {
            const raw = text();
            if (raw && raw.trim().length > 0) {
                try {
                    const obj = JSON.parse(raw);
                    if (obj && typeof obj === "object") {
                        root.windowWidth = Number(obj.windowWidth) || 0;
                        root.windowHeight = Number(obj.windowHeight) || 0;
                        root.activePath = String(obj.activePath ?? "");
                        root.savedTabs = Array.isArray(obj.tabs) ? obj.tabs : [];
                        root.recentFiles = Array.isArray(obj.recentFiles) ? obj.recentFiles.slice(0, 20) : [];
                    }
                } catch (e) {
                    console.warn("[TeSession] invalid session JSON:", e);
                }
            }
            root.ready = true;
            root.sessionLoaded();
        }
        onLoadFailed: {
            root.ready = true;
            root.sessionLoaded();
        }
        onSaved: {
            root._saveFailed = false;
            root.writing = false;
        }
        onSaveFailed: error => {
            root._saveFailed = true;
            root.writing = false;
            console.warn("[TeSession] save failed:", error);
        }
    }
}
