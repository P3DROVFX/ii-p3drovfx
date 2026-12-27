pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// First-time download preferences dialog inside ii Music.
// Reuses DownloadOptionsForm and pins header + footer buttons outside the Flickable
// so Cancel and Download remain reachable on 770-800 px tall windows.
Item {
    id: root
    property bool open: false
    property var targetItem: null

    property var tracks: []
    property bool resolvingTracks: false
    property bool tracksFailed: false
    property real freeBytes: -1
    property real totalDiskBytes: -1
    property string mountPoint: ""
    property bool checkingDisk: false
    property int _probeSeq: 0

    property string downloadPath: ""
    property string mediaType: "audio"
    property string audioFormat: "mp3"
    property int audioBitrate: 320
    property int videoResolution: 720
    property string organization: "subfolder"
    property bool writeM3u: false
    property bool embedMetadata: true
    property bool embedCoverArt: true
    property bool embedLyrics: true

    readonly property var estimate: MusicDownloads.estimateTracks(root.tracks, {
        mediaType: root.mediaType,
        audioFormat: root.audioFormat,
        audioBitrate: root.audioBitrate,
        videoResolution: root.videoResolution,
        embedCoverArt: root.embedCoverArt,
        embedLyrics: root.embedLyrics
    })
    readonly property string spaceState: (root.resolvingTracks || root.tracks.length === 0)
        ? "pending"
        : MusicDownloads.spaceStatus(root.estimate.bytes, root.freeBytes)
    readonly property bool insufficientSpace: root.spaceState === "insufficient"
    readonly property string targetLabel: {
        const it = root.targetItem;
        if (!it) return "";
        const title = String(it.title || "").trim();
        if (it.videoId) return title;
        const kindLabel = it.type === "album" ? Translation.tr("Album") : Translation.tr("Playlist");
        return title ? (kindLabel + " · " + title) : kindLabel;
    }

    anchors.fill: parent
    z: 42
    visible: root.open

    onDownloadPathChanged: {
        if (root.open)
            diskProbeTimer.restart();
    }

    function refreshDiskSpace(): void {
        if (!root.open) return;
        const seq = ++root._probeSeq;
        root.checkingDisk = true;
        MusicDownloads.probeDisk(root.downloadPath, res => {
            if (!root.open || seq !== root._probeSeq)
                return;
            root.checkingDisk = false;
            if (res?.ok) {
                root.freeBytes = Number(res.freeBytes);
                root.totalDiskBytes = Number(res.totalBytes);
                root.mountPoint = String(res.mountPoint || "");
            } else {
                root.freeBytes = -1;
                root.totalDiskBytes = -1;
                root.mountPoint = "";
            }
        });
    }

    function setTracks(trackList, failed): void {
        root.resolvingTracks = false;
        root.tracksFailed = Boolean(failed);
        root.tracks = Array.isArray(trackList) ? trackList : [];
    }

    function show(item, prefs, initialTracks, isResolving): void {
        const p = prefs || MusicDownloads.currentPrefs();
        root.targetItem = item || null;
        root.tracks = Array.isArray(initialTracks) ? initialTracks : (item?.videoId ? [item] : []);
        root.resolvingTracks = Boolean(isResolving);
        root.tracksFailed = false;
        root.freeBytes = -1;
        root.totalDiskBytes = -1;
        root.mountPoint = "";
        root.downloadPath = String(p.path || MusicDownloads.defaultPath);
        root.mediaType = p.mediaType === "video" ? "video" : "audio";
        root.audioFormat = String(p.audioFormat || MusicDownloads.defaults.audioFormat);
        root.audioBitrate = Number(p.audioBitrate ?? MusicDownloads.defaults.audioBitrate);
        root.videoResolution = Number(p.videoResolution ?? MusicDownloads.defaults.videoResolution);
        root.organization = p.organization === "flat" ? "flat" : "subfolder";
        root.writeM3u = Boolean(p.writeM3u);
        root.embedMetadata = p.embedMetadata === undefined ? true : Boolean(p.embedMetadata);
        root.embedCoverArt = p.embedCoverArt === undefined ? true : Boolean(p.embedCoverArt);
        root.embedLyrics = p.embedLyrics === undefined ? true : Boolean(p.embedLyrics);
        root.open = true;
        diskProbeTimer.stop();
        root.refreshDiskSpace();
        Qt.callLater(() => (root.insufficientSpace ? cancelButton : confirmButton).forceActiveFocus());
    }

    function cancel(): void {
        if (!root.open) return;
        diskProbeTimer.stop();
        root._probeSeq++;
        root.open = false;
        root.targetItem = null;
        root.tracks = [];
        root.resolvingTracks = false;
        MusicDownloads.cancelSetup();
    }

    function confirm(): void {
        if (!root.open || root.insufficientSpace) return;
        diskProbeTimer.stop();
        root._probeSeq++;
        const cleanPath = String(root.downloadPath || "").trim() || MusicDownloads.defaultPath;
        root.open = false;
        root.targetItem = null;
        root.tracks = [];
        root.resolvingTracks = false;
        MusicDownloads.confirmSetup({
            path: cleanPath,
            mediaType: root.mediaType,
            audioFormat: root.audioFormat,
            audioBitrate: root.audioBitrate,
            videoResolution: root.videoResolution,
            organization: root.organization,
            writeM3u: root.writeM3u,
            embedMetadata: root.embedMetadata,
            embedCoverArt: root.embedCoverArt,
            embedLyrics: root.embedLyrics
        });
    }

    function applyOption(key: string, value): void {
        switch (key) {
        case "path": root.downloadPath = String(value); break;
        case "mediaType": root.mediaType = String(value); break;
        case "audioFormat": root.audioFormat = String(value); break;
        case "audioBitrate": root.audioBitrate = Number(value); break;
        case "videoResolution": root.videoResolution = Number(value); break;
        case "organization": root.organization = String(value); break;
        case "writeM3u": root.writeM3u = Boolean(value); break;
        case "embedMetadata": root.embedMetadata = Boolean(value); break;
        case "embedCoverArt": root.embedCoverArt = Boolean(value); break;
        case "embedLyrics": root.embedLyrics = Boolean(value); break;
        }
    }

    Timer {
        id: diskProbeTimer
        interval: 250
        repeat: false
        onTriggered: root.refreshDiskSpace()
    }

    Rectangle {
        anchors.fill: parent
        color: MusicStyle.colScrim
        MouseArea {
            anchors.fill: parent
            onClicked: root.cancel()
        }
    }

    Rectangle {
        id: box
        anchors.centerIn: parent
        width: Math.min(540, root.width - MusicStyle.windowPadding * 2)
        readonly property real maxH: Math.max(280, root.height - MusicStyle.windowPadding * 2)
        readonly property real desiredH: headerRow.implicitHeight
            + scrollCol.implicitHeight
            + footerRow.implicitHeight
            + MusicStyle.gap * 2
            + MusicStyle.dialogPadding * 2
        height: Math.min(desiredH, maxH)
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colFloatingSurface
        Accessible.role: Accessible.Dialog
        Accessible.name: Translation.tr("Choose how to download music")
        Keys.onEscapePressed: root.cancel()
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: MusicStyle.dialogPadding
            spacing: MusicStyle.gap

            // Fixed header
            RowLayout {
                id: headerRow
                Layout.fillWidth: true
                spacing: MusicStyle.gap

                MusicShapeIcon {
                    size: MusicStyle.dialogShape
                    iconSize: MusicStyle.dialogIcon
                    shape: "Cookie9Sided"
                    symbol: "download"
                    backgroundColor: MusicStyle.colPrimaryContainer
                    iconColor: MusicStyle.colOnPrimaryContainer
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    MusicText {
                        Layout.fillWidth: true
                        text: Translation.tr("Choose how to download music")
                        wrapMode: Text.Wrap
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.dialogTitleSize
                        font.weight: MusicStyle.textCardTitleWeight
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.dialogTitleLineHeight
                    }

                    MusicText {
                        Layout.fillWidth: true
                        visible: root.targetLabel.length > 0
                        text: root.targetLabel
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.colPrimary
                        font.pixelSize: MusicStyle.textSmallSize
                        font.weight: Font.Medium
                    }
                }
            }

            // Scrollable middle section
            Flickable {
                id: flick
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: scrollCol.implicitHeight
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: MusicScrollBar {
                    visible: flick.contentHeight > flick.height
                }

                ColumnLayout {
                    id: scrollCol
                    width: flick.width
                    spacing: MusicStyle.gap

                    MusicText {
                        Layout.fillWidth: true
                        text: Translation.tr("Pick your default format, folder, and tags. You can change these anytime in Preferences → Downloads.")
                        wrapMode: Text.Wrap
                        color: MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.dialogBodySize
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.dialogBodyLineHeight
                    }

                    DownloadOptionsForm {
                        Layout.fillWidth: true
                        fieldFill: MusicStyle.colFieldOnSheet
                        downloadPath: root.downloadPath
                        mediaType: root.mediaType
                        audioFormat: root.audioFormat
                        audioBitrate: root.audioBitrate
                        videoResolution: root.videoResolution
                        organization: root.organization
                        writeM3u: root.writeM3u
                        embedMetadata: root.embedMetadata
                        embedCoverArt: root.embedCoverArt
                        embedLyrics: root.embedLyrics
                        onOptionChanged: (key, value) => root.applyOption(key, value)
                        onFolderEdited: value => root.downloadPath = value
                        onFolderAccepted: value => root.downloadPath = value
                    }

                    // Storage estimate & available disk space check
                    Rectangle {
                        id: spaceCard
                        Layout.fillWidth: true
                        implicitHeight: spaceRow.implicitHeight + MusicStyle.gap * 2
                        radius: MusicStyle.trackGroupRadius
                        color: root.spaceState === "insufficient"
                            ? MusicStyle.colErrorContainer
                            : root.spaceState === "low"
                                ? MusicStyle.colTertiaryContainer
                                : MusicStyle.colFieldOnSheet

                        readonly property color fgMain: root.spaceState === "insufficient"
                            ? MusicStyle.colOnErrorContainer
                            : root.spaceState === "low"
                                ? MusicStyle.colOnTertiaryContainer
                                : MusicStyle.colOnSurface
                        readonly property color fgSub: root.spaceState === "insufficient"
                            ? MusicStyle.colOnErrorContainer
                            : root.spaceState === "low"
                                ? MusicStyle.colOnTertiaryContainer
                                : MusicStyle.colSubtext

                        RowLayout {
                            id: spaceRow
                            anchors.fill: parent
                            anchors.margins: MusicStyle.gap
                            spacing: MusicStyle.gap

                            MusicIcon {
                                Layout.alignment: Qt.AlignVCenter
                                symbol: root.spaceState === "insufficient"
                                    ? "sd_storage"
                                    : root.spaceState === "low"
                                        ? "warning"
                                        : root.spaceState === "ok"
                                            ? "check_circle"
                                            : "hard_drive"
                                size: MusicStyle.iconLarge
                                color: root.spaceState === "ok" ? MusicStyle.colPrimary : spaceCard.fgMain
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                MusicText {
                                    Layout.fillWidth: true
                                    text: {
                                        if (root.resolvingTracks)
                                            return Translation.tr("Calculating download size…");
                                        if (root.tracksFailed)
                                            return Translation.tr("Could not calculate collection size");
                                        if (root.tracks.length === 0)
                                            return Translation.tr("No downloadable tracks found");
                                        const sizeText = "~" + MusicDownloads.formatBytes(root.estimate.bytes);
                                        if (root.tracks.length === 1)
                                            return Translation.tr("Estimated size: %1").arg(sizeText);
                                        return Translation.tr("Estimated size: %1 · %2 songs").arg(sizeText).arg(root.tracks.length);
                                    }
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    color: spaceCard.fgMain
                                    font.pixelSize: MusicStyle.textLabelSize
                                    font.weight: Font.DemiBold
                                    font.features: MusicStyle.tabular
                                }

                                MusicText {
                                    Layout.fillWidth: true
                                    text: {
                                        if (root.checkingDisk && root.freeBytes < 0)
                                            return Translation.tr("Checking available disk space…");
                                        if (root.freeBytes < 0)
                                            return Translation.tr("Available disk space unavailable for this path");
                                        const freeText = MusicDownloads.formatBytes(root.freeBytes);
                                        const where = root.mountPoint
                                            ? Translation.tr("%1 free on %2").arg(freeText).arg(root.mountPoint)
                                            : Translation.tr("%1 free").arg(freeText);
                                        if (root.spaceState === "insufficient") {
                                            const shortBy = MusicDownloads.formatBytes(Math.max(0, root.estimate.bytes - root.freeBytes));
                                            return Translation.tr("Not enough space · %1 · need about %2 more").arg(where).arg(shortBy);
                                        }
                                        if (root.spaceState === "low") {
                                            const left = MusicDownloads.formatBytes(Math.max(0, root.freeBytes - root.estimate.bytes));
                                            return Translation.tr("Low space · %1 · ~%2 left after download").arg(where).arg(left);
                                        }
                                        if (root.spaceState === "ok")
                                            return Translation.tr("Enough space · %1").arg(where);
                                        return where;
                                    }
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    color: spaceCard.fgSub
                                    font.pixelSize: MusicStyle.textSmallSize
                                    font.features: MusicStyle.tabular
                                }
                            }
                        }
                    }
                }
            }

            // Fixed footer outside Flickable so Cancel/Download are always visible.
            RowLayout {
                id: footerRow
                Layout.fillWidth: true
                spacing: MusicStyle.gapSmall
                Item { Layout.fillWidth: true }
                MusicDashedButton {
                    id: cancelButton
                    label: Translation.tr("Cancel")
                    KeyNavigation.tab: confirmButton
                    KeyNavigation.backtab: confirmButton
                    onClicked: root.cancel()
                }
                MusicButton {
                    id: confirmButton
                    kind: "filled"
                    symbol: root.insufficientSpace ? "sd_storage" : "download"
                    label: root.insufficientSpace ? Translation.tr("Not enough space") : Translation.tr("Download")
                    isEnabled: !root.insufficientSpace
                    KeyNavigation.tab: cancelButton
                    KeyNavigation.backtab: cancelButton
                    onClicked: root.confirm()
                }
            }
        }
    }
}
