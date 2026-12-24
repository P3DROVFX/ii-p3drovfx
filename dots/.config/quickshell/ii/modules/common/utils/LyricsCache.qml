import QtQuick
import Quickshell.Io
import qs.modules.common

/**
 * Lyrics cache of one provider: one small file per track, read when that track plays.
 *
 * A single JSON per provider was held whole for the life of the shell (bytes, text and
 * parsed objects), and every new song serialized and rewrote all of it.
 */
Item {
    id: root
    visible: false

    required property string source
    // Old single-file caches are split on the first run. Nothing is looked up, or
    // fetched by the providers, before that.
    property bool ready: false
    readonly property string folder: `${Directories.lyricsCacheDir}/${root.source}`

    signal loaded()

    function _path(key) {
        return `${root.folder}/${Qt.md5(key)}.json`;
    }

    function get(key) {
        if (!root.ready)
            return null;
        reader.path = root._path(key);
        const text = reader.text();
        reader.path = "";
        if (!text)
            return null;
        try {
            return JSON.parse(text)?.data ?? null;
        } catch (e) {
            return null;
        }
    }

    function put(key, data) {
        if (!root.ready)
            return;
        writer.path = root._path(key);
        writer.setText(JSON.stringify({ key: key, data: data }));
    }

    function remove(key) {
        if (root.get(key))
            root.put(key, null);
    }

    function _finishLoading() {
        if (root.ready)
            return;
        root.ready = true;
        root.loaded();
    }

    function _start() {
        if (!PanelSchedule.bootSettled || root.ready || splitter.running)
            return;
        reader.path = `${root.folder}/.split`;
        const done = reader.text() !== "";
        reader.path = "";
        if (done)
            root._finishLoading();
        else
            splitter.running = true;
    }

    Component.onCompleted: root._start()

    Connections {
        target: PanelSchedule
        function onBootSettledChanged() {
            root._start();
        }
    }

    FileView {
        id: reader
        preload: false
        blockLoading: true
        printErrors: false
    }

    FileView {
        id: writer
        preload: false
        printErrors: false
        // Not from the signal itself: the write still counts as running there.
        onSaved: Qt.callLater(() => writer.path = "")
        onSaveFailed: Qt.callLater(() => writer.path = "")
    }

    Process {
        id: splitter
        command: ["python3", `${Directories.scriptPath}/lyrics/split-cache.py`, Directories.lyricsCacheDir, root.source]
        onExited: root._finishLoading()
    }
}
