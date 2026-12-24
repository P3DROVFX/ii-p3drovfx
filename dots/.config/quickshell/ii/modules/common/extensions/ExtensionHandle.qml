import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

/**
 * What an extension receives as `extension`: its paths, its own config file and the
 * shell events it may follow. Public API, documented in .github/EXTENSIONS.md: renaming
 * or removing a member breaks installed extensions, so bump the API version for that.
 */
Scope {
    id: root

    required property string extensionId
    required property var entry
    /// Services run in the shell only. Settings is another process and opens just the pages.
    required property bool runsService

    readonly property string path: entry.path
    readonly property var manifest: entry.manifest
    /// The JsonAdapter the extension declares, bound to its own file. Null without one.
    property var config: null
    property bool ready: false
    property string error: ""
    property var translations: ({})

    signal hyprlandReloaded()

    /// Plain path of a file inside the extension, for Process commands.
    function resolve(relative: string): string {
        return `${root.path}/${relative}`;
    }

    function fileUrl(relative: string): url {
        return "file://" + root.resolve(relative).split("/").map(encodeURIComponent).join("/");
    }

    function _create(relative: string, properties: var): var {
        const component = Qt.createComponent(root.fileUrl(relative));
        const object = component.status === Component.Ready ? component.createObject(root, properties) : null;
        if (!object) {
            root.error = component.errorString().trim() || `Cannot create ${relative}`;
            console.warn(`[Extensions] ${root.extensionId}: ${root.error}`);
        }
        return object;
    }

    function _finish(): void {
        if (root.ready)
            return;
        root.ready = true;
        if (root.runsService && root.manifest.service)
            root._create(root.manifest.service, { extension: root });
    }

    Component.onCompleted: {
        if (!root.manifest.config) {
            root._finish();
            return;
        }
        const adapter = root._create(root.manifest.config, {});
        if (!adapter)
            return;
        root.config = adapter;
        configFile.adapter = adapter;
        configFile.path = `${Directories.extensionConfigsPath}/${root.extensionId}.json`;
    }

    Component.onDestruction: {
        if (configWrite.running)
            configFile.writeAdapter();
    }

    FileView {
        id: configFile
        path: ""
        watchChanges: true
        atomicWrites: true
        printErrors: false
        onLoaded: root._finish()
        // No file yet: the defaults in the extension's QML apply until something changes.
        onLoadFailed: root._finish()
        // A local change waiting to be written is newer than what is on disk.
        onFileChanged: if (!configWrite.running) reload()
        onAdapterUpdated: if (root.ready) configWrite.restart()
    }

    Timer {
        id: configWrite
        interval: 120
        onTriggered: configFile.writeAdapter()
    }

    FileView {
        path: root.manifest.translations
            ? root.resolve(`${root.manifest.translations}/${Translation.languageCode}.json`) : ""
        printErrors: false
        onLoaded: {
            try {
                root.translations = JSON.parse(text());
            } catch (e) {
                console.warn(`[Extensions] ${root.extensionId}: invalid translations: ${e}`);
            }
        }
        onLoadFailed: root.translations = {}
    }
}
