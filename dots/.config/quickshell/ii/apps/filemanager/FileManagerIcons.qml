pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * The desktop's icon pack for files and folders, while FileManagerStyle.packIcons is on.
 *
 * scripts/filemanager/icon_pack.py resolves the pack (its parents and the MIME database) into
 * plain file paths. Reading them here instead of asking Qt keeps the answer right where Qt's
 * platform theme names another pack than the desktop, and lets it change while the app is open.
 */
Singleton {
    id: root

    readonly property bool enabled: FileManagerStyle.packIcons
    readonly property string themeName: root.enabled ? String(root._map?.title ?? "") : ""
    property var _map: null
    // Part of each URL: a recoloured pack keeps its paths, and Qt its cached pictures.
    property int _revision: 0

    onEnabledChanged: {
        if (root.enabled)
            settle.restart();
        else
            root._map = null;
    }

    function _url(path): string {
        return path ? "file://" + String(path).split("/").map(encodeURIComponent).join("/") + "#" + root._revision : "";
    }

    /// "" when the pack has nothing for it: the caller draws its own art.
    function fileIcon(name: string, kind: string): string {
        const map = root._map;
        if (!map)
            return "";
        const lower = name.toLowerCase();
        if (map.names[lower])
            return root._url(map.names[lower]);
        // Longest first: "a.tar.gz" is tar.gz, then gz.
        for (let dot = lower.indexOf("."); dot >= 0; dot = lower.indexOf(".", dot + 1)) {
            const hit = map.extensions[lower.slice(dot + 1)];
            if (hit)
                return root._url(hit);
        }
        return root._url(map.kinds[kind] ?? map.kinds.text);
    }

    function folderIcon(path: string): string {
        const map = root._map;
        return map ? root._url(map.folders[path] ?? map.folder) : "";
    }

    // Pack changes arrive in bursts, and a recolour swaps the whole directory.
    Timer {
        id: settle
        interval: root._map ? 1200 : 0
        onTriggered: {
            if (root.enabled)
                resolver.running = true;
        }
    }

    Process {
        id: resolver
        command: ["python3", Quickshell.shellPath("scripts/filemanager/icon_pack.py")]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.enabled)
                    return;
                try {
                    const map = JSON.parse(text);
                    root._revision++;
                    root._map = map;
                } catch (e) {
                    console.warn("[FileManagerIcons] Could not read the icon pack:", e);
                }
            }
        }
    }

    Process {
        running: root.enabled
        command: ["gsettings", "monitor", "org.gnome.desktop.interface", "icon-theme"]
        stdout: SplitParser { onRead: settle.restart() }
    }

    // Written when the shell finishes recolouring its themed pack for a new wallpaper.
    FileView {
        path: root.enabled ? Directories.home.replace("file://", "") + "/.local/share/icons/DynamicTheme.colhash" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload();
            settle.restart();
        }
    }
}
