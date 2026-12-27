pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Downloads preferences tab inside ii Music -> Preferences.
// Reuses DownloadOptionsForm so options stay identical to MusicDownloadDialog.
ColumnLayout {
    id: root
    spacing: MusicStyle.gap

    property string folderDraft: MusicDownloads.path
    property real freeBytes: -1
    property string mountPoint: ""
    property bool checkingDisk: false
    property int _probeSeq: 0

    readonly property bool hasNetworkOverrides: Boolean(
        MusicDownloads.networkPrefs.proxy
        || MusicDownloads.networkPrefs.rateLimit > 0
        || MusicDownloads.networkPrefs.extraArgs
    )

    function commitFolder(rawPath): void {
        const clean = String(rawPath ?? root.folderDraft).trim() || MusicDownloads.defaultPath;
        root.folderDraft = clean;
        if (clean !== MusicDownloads.path)
            MusicDownloads.setPreference("path", clean);
        root.refreshDiskSpace(clean);
    }

    function refreshDiskSpace(targetPath): void {
        const path = String(targetPath ?? root.folderDraft ?? MusicDownloads.path).trim() || MusicDownloads.defaultPath;
        const seq = ++root._probeSeq;
        root.checkingDisk = true;
        MusicDownloads.probeDisk(path, res => {
            if (seq !== root._probeSeq) return;
            root.checkingDisk = false;
            if (res?.ok) {
                root.freeBytes = Number(res.freeBytes);
                root.mountPoint = String(res.mountPoint || "");
            } else {
                root.freeBytes = -1;
                root.mountPoint = "";
            }
        });
    }

    Connections {
        target: MusicDownloads
        function onPathChanged() {
            if (!optionsForm.folderFocused && root.folderDraft !== MusicDownloads.path)
                root.folderDraft = MusicDownloads.path;
            root.refreshDiskSpace(MusicDownloads.path);
        }
    }

    onVisibleChanged: {
        if (root.visible) {
            root.folderDraft = MusicDownloads.path;
            root.refreshDiskSpace(MusicDownloads.path);
        }
    }

    Component.onCompleted: root.refreshDiskSpace(MusicDownloads.path)

    Timer {
        id: saveFolderTimer
        interval: 400
        repeat: false
        onTriggered: root.commitFolder(root.folderDraft)
    }

    MusicPane {
        Layout.fillWidth: true
        title: Translation.tr("Download preferences")
        description: Translation.tr("Every change applies immediately to your next download.")

        DownloadOptionsForm {
            id: optionsForm
            Layout.fillWidth: true
            downloadPath: root.folderDraft
            mediaType: MusicDownloads.mediaType
            audioFormat: MusicDownloads.audioFormat
            audioBitrate: MusicDownloads.audioBitrate
            videoResolution: MusicDownloads.videoResolution
            organization: MusicDownloads.organization
            writeM3u: MusicDownloads.writeM3u
            embedMetadata: MusicDownloads.embedMetadata
            embedCoverArt: MusicDownloads.embedCoverArt
            embedLyrics: MusicDownloads.embedLyrics
            configured: MusicDownloads.configured
            showOpenFolder: true
            showConfiguredToggle: true
            useSwitchRows: true
            diskStatusText: {
                if (root.checkingDisk && root.freeBytes < 0)
                    return Translation.tr("Checking available disk space…");
                if (root.freeBytes < 0)
                    return Translation.tr("Available disk space unavailable for this path");
                const freeText = MusicDownloads.formatBytes(root.freeBytes);
                const where = root.mountPoint
                    ? Translation.tr("%1 free on %2").arg(freeText).arg(root.mountPoint)
                    : Translation.tr("%1 free").arg(freeText);
                return root.freeBytes < MusicDownloads.lowSpaceReserveBytes
                    ? Translation.tr("Low storage space · %1").arg(where)
                    : where;
            }
            diskStatusColor: root.freeBytes >= 0 && root.freeBytes < MusicDownloads.lowSpaceReserveBytes
                ? MusicStyle.colOnTertiaryContainer
                : MusicStyle.colSubtext
            onOptionChanged: (key, value) => {
                if (key === "path") {
                    saveFolderTimer.stop();
                    root.commitFolder(value);
                } else {
                    MusicDownloads.setPreference(key, value);
                }
            }
            onFolderEdited: value => {
                root.folderDraft = value;
                saveFolderTimer.restart();
            }
            onFolderAccepted: value => {
                saveFolderTimer.stop();
                root.commitFolder(value);
            }
        }
    }

    MusicPane {
        Layout.fillWidth: true
        visible: root.hasNetworkOverrides
        title: Translation.tr("Network settings")
        description: Translation.tr("Inherited from shell Settings → Media & Music → Media Downloader.")
        MusicText {
            Layout.fillWidth: true
            text: {
                const parts = [];
                if (MusicDownloads.networkPrefs.proxy)
                    parts.push(Translation.tr("Proxy: %1").arg(MusicDownloads.networkPrefs.proxy));
                if (MusicDownloads.networkPrefs.rateLimit > 0)
                    parts.push(Translation.tr("Rate limit: %1 KB/s").arg(MusicDownloads.networkPrefs.rateLimit));
                if (MusicDownloads.networkPrefs.extraArgs)
                    parts.push(Translation.tr("Extra args: %1").arg(MusicDownloads.networkPrefs.extraArgs));
                return parts.join(" · ");
            }
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textSmallSize
            wrapMode: Text.Wrap
        }
    }

    MusicPane {
        Layout.fillWidth: true
        title: Translation.tr("Library & activity")
        MusicFormRow {
            Layout.fillWidth: true
            symbol: "download_done"
            title: Translation.tr("Downloaded songs")
            description: MusicDownloads.path
            MusicButton {
                kind: "tonal"
                size: MusicStyle.iconButtonMedium
                symbol: "folder_open"
                label: Translation.tr("Open Downloads")
                onClicked: MusicNav.go("downloads")
            }
            MusicButton {
                kind: "tonal"
                size: MusicStyle.iconButtonMedium
                symbol: "history"
                label: MusicDownloads.activeCount > 0
                    ? Translation.tr("Queue & history (%1)").arg(MusicDownloads.activeCount)
                    : Translation.tr("Queue & history")
                onClicked: MusicDownloads.openPanel()
            }
        }
    }
}
