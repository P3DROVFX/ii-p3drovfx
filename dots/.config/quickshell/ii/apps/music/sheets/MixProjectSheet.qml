pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.music

// Side sheet for exporting the mixed set (MP3/WAV) and saving/opening .json projects.
// Uses MusicMix.files for real folder picking, rendering progress, cancellation, and import/export.
Rectangle {
    id: root
    property var args: ({})
    signal done()

    readonly property string playlistId: String(args?.playlistId || "")
    readonly property string playlistTitle: String(args?.title || "")
    readonly property var tracks: Array.isArray(args?.tracks) ? args.tracks : []
    readonly property int trackCount: tracks.length

    property string format: "mp3"
    readonly property string lastExportPath: String(MusicMix.files.lastExportPath || "")
    property bool choosingFolder: false

    // Sum real track durations minus rough transition overlaps (~15 s per pair when mix enabled)
    readonly property real totalSeconds: {
        let sum = 0;
        const list = Array.from(root.tracks || []);
        for (let i = 0; i < list.length; i++) {
            const t = list[i] || {};
            const a = MusicMix.analysis.analysisOf(String(t.videoId || ""));
            const d = Number(t.duration || t.duration_seconds || a?.duration || 0);
            if (d > 0) sum += d;
        }
        return sum;
    }

    readonly property real mixedSeconds: {
        const pairs = Math.max(0, root.trackCount - 1);
        const estOverlap = MusicMix.isMixEnabled(root.playlistId) ? pairs * 16 : 0;
        return Math.max(0, root.totalSeconds - estOverlap);
    }

    readonly property int mixedMinutes: Math.max(0, Math.round(root.mixedSeconds / 60))

    readonly property string sizeEstimateText: {
        const secs = Math.max(0, root.mixedSeconds);
        if (root.format === "wav") {
            const mb = Math.max(1, Math.round((secs * 44100 * 4) / (1024 * 1024)));
            return Translation.tr("WAV lossless · about %1 MB").arg(mb);
        }
        const mb = Math.max(1, Math.round((secs * 320000 / 8) / (1024 * 1024)));
        return Translation.tr("MP3 320 kbps · about %1 MB").arg(mb);
    }

    readonly property string exportStage: String(MusicMix.files.exportStage || "")
    readonly property real exportPercent: Math.max(0, Math.min(100, Number(MusicMix.files.exportPercent || 0)))
    readonly property bool isExporting: Boolean(MusicMix.files.exportActive)
    readonly property bool isDone: !isExporting && exportStage === "done"
    readonly property bool isError: !isExporting && exportStage === "error"
    readonly property bool isIdle: !isExporting && !isDone && !isError && !choosingFolder

    // What went wrong in words, never the engine's code.
    readonly property string errorLabel: {
        const code = String(MusicMix.files.exportError || "");
        if (code.indexOf("unsupported_or_missing_track:") >= 0) {
            const id = code.split("unsupported_or_missing_track:")[1].trim();
            const t = Array.from(root.tracks || []).find(x => String(x?.videoId || "") === id);
            if (t?.title) return Translation.tr("Couldn't get the audio of %1").arg(t.title);
        }
        return Translation.tr("Could not export the set");
    }
    Component.onCompleted: {
        MusicMix.files.exportWatched = true;
        const last = MusicMix.files.exportPlaylistId;
        if (last.length > 0 && last !== root.playlistId) MusicMix.files.forgetResult();
    }
    Component.onDestruction: {
        MusicMix.files.exportWatched = false;
        MusicMix.files.forgetResult();
    }

    readonly property string stageLabel: {
        switch (root.exportStage) {
        case "preparing": return Translation.tr("Preparing the tracks");
        case "rendering": return Translation.tr("Rendering the transitions");
        case "encoding": return Translation.tr("Encoding the file");
        case "done": return Translation.tr("Saved");
        default: return Translation.tr("Rendering the transitions");
        }
    }

    Connections {
        target: MusicMix.files
        // The folder window closed, with or without a choice.
        function onChoosingAudioFolderChanged() {
            if (!MusicMix.files.choosingAudioFolder) root.choosingFolder = false;
        }
        function onExportActiveChanged() {
            if (MusicMix.files.exportActive) root.choosingFolder = false;
        }
        function onExportStageChanged() {
            if (MusicMix.files.exportStage === "done" || MusicMix.files.exportStage === "error" || MusicMix.files.exportStage === "cancelled") {
                root.choosingFolder = false;
            }
        }
    }

    function startExport(): void {
        if (root.trackCount < 2 || root.isExporting) return;
        root.choosingFolder = true;
        MusicMix.files.exportAudioSet(root.playlistId, root.playlistTitle, root.tracks, root.format);
    }

    function openOutputFolder(): void {
        const p = root.lastExportPath;
        if (p.length > 0) {
            const dir = p.substring(0, Math.max(0, p.lastIndexOf("/")));
            if (dir.length > 0) {
                Qt.openUrlExternally("file://" + dir);
                return;
            }
        }
        Qt.openUrlExternally("file://" + (Quickshell.env("HOME") || "") + "/Music");
    }

    function closeRequested(): void {
        // A long export goes on by itself; a notice tells when the file is ready.
        root.done();
    }

    radius: MusicStyle.radiusHuge
    color: MusicStyle.colBackground

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Set project")
                font.pixelSize: 32
                font.letterSpacing: -0.6
                lineHeightMode: Text.FixedHeight
                lineHeight: 38
                axes: MusicStyle.axesMixNumber
                color: MusicStyle.colOnSurface
                elide: Text.ElideRight
            }

            MusicIconButton {
                symbol: "close"
                label: Translation.tr("Close")
                size: 44
                kind: "text-neutral"
                colBackground: MusicStyle.colLayer2
                enabled: !root.isExporting
                onClicked: root.closeRequested()
            }
        }

        // Export audio card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: exportCol.implicitHeight + 40
            radius: 28
            color: MusicStyle.colPrimaryContainer

            ColumnLayout {
                id: exportCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 20
                spacing: 14

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    MusicText {
                        Layout.fillWidth: true
                        text: Translation.tr("The set in one file")
                        font.pixelSize: 26
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 30
                        axes: MusicStyle.axesMixTitle
                        color: MusicStyle.colOnPrimaryContainer
                    }

                    MusicText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: root.trackCount > 0 && root.mixedMinutes > 0
                            ? Translation.tr("All %1 songs mixed, %2 min non-stop.").arg(root.trackCount).arg(root.mixedMinutes)
                            : Translation.tr("All %1 songs mixed without pause.").arg(root.trackCount)
                        font.pixelSize: 14
                        font.weight: 450
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 20
                        color: MusicStyle.colOnPrimaryContainer
                    }
                }

                // Format toggle (MP3 / WAV)
                MixSegment {
                    Layout.fillWidth: true
                    equalWidths: true
                    controlHeight: 52
                    innerRadius: 8
                    fontSize: 16
                    fontWeight: 700
                    selectedId: root.format
                    enabled: !root.isExporting
                    idleColor: MusicStyle.colSecondaryContainer
                    idleTextColor: MusicStyle.colOnSecondaryContainer
                    selectedColor: MusicStyle.colPrimary
                    selectedTextColor: MusicStyle.colOnPrimary
                    items: [
                        { id: "mp3", label: "MP3", enabled: true },
                        { id: "wav", label: "WAV", enabled: true }
                    ]
                    onPicked: id => {
                        root.format = id;
                        if (root.isDone || root.isError)
                            MusicMix.files.exportStage = "";
                    }
                }

                MusicText {
                    Layout.fillWidth: true
                    text: root.totalSeconds > 0
                        ? root.sizeEstimateText
                        : (root.format === "wav" ? Translation.tr("WAV lossless") : Translation.tr("MP3 320 kbps"))
                    font.pixelSize: 13
                    font.weight: 450
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    color: MusicStyle.colOnPrimaryContainer
                }

                // Idle state
                RippleButton {
                    visible: root.isIdle
                    Layout.fillWidth: true
                    Layout.preferredHeight: 56
                    buttonRadius: 28
                    enabled: root.trackCount >= 2
                    opacity: enabled ? 1 : 0.5
                    colBackground: MusicStyle.colOnPrimaryContainer
                    colBackgroundHover: Qt.darker(MusicStyle.colOnPrimaryContainer, 1.08)
                    colRipple: Qt.rgba(MusicStyle.colPrimaryContainer.r, MusicStyle.colPrimaryContainer.g, MusicStyle.colPrimaryContainer.b, 0.25)
                    activeFocusOnTab: true
                    Accessible.name: Translation.tr("Export audio")
                    onClicked: root.startExport()

                    contentItem: Item {
                        Row {
                            anchors.centerIn: parent
                            spacing: 8
                            MusicIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                symbol: "download"
                                size: 22
                                filled: MusicStyle.mixIconFilled
                                color: MusicStyle.colPrimaryContainer
                            }
                            MusicText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Translation.tr("Export audio")
                                font.pixelSize: 16
                                font.weight: 650
                                color: MusicStyle.colPrimaryContainer
                            }
                        }
                    }
                    MusicFocusRing { target: parent }
                }

                // Choosing folder state
                RowLayout {
                    visible: root.choosingFolder && !root.isExporting
                    Layout.fillWidth: true
                    Layout.preferredHeight: 56
                    spacing: 10

                    MusicText {
                        Layout.fillWidth: true
                        text: Translation.tr("Choosing folder…")
                        font.pixelSize: 15
                        font.weight: 650
                        color: MusicStyle.colOnPrimaryContainer
                    }
                    RippleButton {
                        Layout.preferredHeight: 40
                        implicitWidth: cancelPickLbl.implicitWidth + 28
                        buttonRadius: 20
                        colBackground: Qt.rgba(MusicStyle.colOnPrimaryContainer.r, MusicStyle.colOnPrimaryContainer.g, MusicStyle.colOnPrimaryContainer.b, 0.2)
                        onClicked: {
                            MusicMix.files.cancelFolderChoice();
                            root.choosingFolder = false;
                        }
                        contentItem: MusicText {
                            id: cancelPickLbl
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Cancel")
                            font.pixelSize: 14
                            font.weight: 650
                            color: MusicStyle.colOnPrimaryContainer
                        }
                    }
                }

                // Exporting state
                ColumnLayout {
                    visible: root.isExporting
                    Layout.fillWidth: true
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MusicText {
                            Layout.fillWidth: true
                            text: root.stageLabel
                            font.pixelSize: 15
                            font.weight: 650
                            color: MusicStyle.colOnPrimaryContainer
                            elide: Text.ElideRight
                        }

                        MusicText {
                            text: Math.round(root.exportPercent) + "%"
                            font.pixelSize: 26
                            font.features: ({ "tnum": 1 })
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 30
                            axes: MusicStyle.axesMixText
                            color: MusicStyle.colOnPrimaryContainer
                        }
                    }

                    MixWave {
                        Layout.fillWidth: true
                        value: root.exportPercent / 100.0
                        running: root.isExporting && root.visible
                        strokeWidth: 4.0
                        activeColor: MusicStyle.colOnPrimaryContainer
                        trackColor: Qt.rgba(MusicStyle.colOnPrimaryContainer.r, MusicStyle.colOnPrimaryContainer.g, MusicStyle.colOnPrimaryContainer.b, 0.32)
                    }

                    RippleButton {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        buttonRadius: 22
                        colBackground: Qt.rgba(MusicStyle.colOnPrimaryContainer.r, MusicStyle.colOnPrimaryContainer.g, MusicStyle.colOnPrimaryContainer.b, 0.2)
                        colBackgroundHover: Qt.rgba(MusicStyle.colOnPrimaryContainer.r, MusicStyle.colOnPrimaryContainer.g, MusicStyle.colOnPrimaryContainer.b, 0.28)
                        activeFocusOnTab: true
                        Accessible.name: Translation.tr("Cancel export")
                        onClicked: MusicMix.files.cancelExport()

                        contentItem: MusicText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Cancel")
                            font.pixelSize: 14
                            font.weight: 650
                            color: MusicStyle.colOnPrimaryContainer
                        }
                        MusicFocusRing { target: parent }
                    }
                }

                // Done state
                ColumnLayout {
                    visible: root.isDone
                    Layout.fillWidth: true
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MusicIcon {
                            symbol: "check_circle"
                            filled: true
                            size: 22
                            color: MusicStyle.colOnPrimaryContainer
                        }

                        MusicText {
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            text: root.lastExportPath.length > 0
                                ? Translation.tr("Saved to %1").arg(root.lastExportPath)
                                : Translation.tr("Export complete")
                            font.pixelSize: 15
                            font.weight: 650
                            color: MusicStyle.colOnPrimaryContainer
                        }
                    }

                    RippleButton {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 56
                        buttonRadius: 28
                        colBackground: MusicStyle.colOnPrimaryContainer
                        colBackgroundHover: Qt.darker(MusicStyle.colOnPrimaryContainer, 1.08)
                        activeFocusOnTab: true
                        Accessible.name: Translation.tr("Open folder")
                        onClicked: root.openOutputFolder()

                        contentItem: Item {
                            Row {
                                anchors.centerIn: parent
                                spacing: 8
                                MusicIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    symbol: "folder_open"
                                    size: 22
                                    filled: MusicStyle.mixIconFilled
                                    color: MusicStyle.colPrimaryContainer
                                }
                                MusicText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Translation.tr("Open folder")
                                    font.pixelSize: 16
                                    font.weight: 650
                                    color: MusicStyle.colPrimaryContainer
                                }
                            }
                        }
                        MusicFocusRing { target: parent }
                    }
                }

                // Error state
                ColumnLayout {
                    visible: root.isError
                    Layout.fillWidth: true
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MusicIcon {
                            symbol: "error"
                            size: 20
                            filled: MusicStyle.mixIconFilled
                            color: MusicStyle.colOnPrimaryContainer
                        }

                        MusicText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: root.errorLabel
                            font.pixelSize: 14
                            font.weight: 600
                            color: MusicStyle.colOnPrimaryContainer
                        }
                    }

                    RippleButton {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        buttonRadius: 22
                        colBackground: MusicStyle.colOnPrimaryContainer
                        colBackgroundHover: Qt.darker(MusicStyle.colOnPrimaryContainer, 1.08)
                        activeFocusOnTab: true
                        Accessible.name: Translation.tr("Try again")
                        onClicked: root.startExport()

                        contentItem: MusicText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Try again")
                            font.pixelSize: 14
                            font.weight: 650
                            color: MusicStyle.colPrimaryContainer
                        }
                        MusicFocusRing { target: parent }
                    }
                }
            }
        }

        // Section heading
        MusicText {
            Layout.fillWidth: true
            Layout.topMargin: 8
            Layout.leftMargin: 4
            text: Translation.tr("Save or resume editing")
            font.pixelSize: 18
            font.weight: 700
            lineHeightMode: Text.FixedHeight
            lineHeight: 24
            color: MusicStyle.colOnSurface
        }

        // Stacked Save / Open project actions
        ColumnLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.mixGroupGap

            RippleButton {
                id: saveBtn
                Layout.fillWidth: true
                Layout.preferredHeight: 72
                topLeftRadius: 23
                topRightRadius: 23
                bottomLeftRadius: 6
                bottomRightRadius: 6
                colBackground: MusicStyle.colLayer2
                colBackgroundHover: MusicStyle.colSurfaceHighHover
                colRipple: MusicStyle.colSurfaceHighActive
                activeFocusOnTab: true
                Accessible.name: Translation.tr("Save project")
                onClicked: MusicMix.files.exportMix(root.playlistId, root.playlistTitle)

                contentItem: Row {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 14

                    MusicIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: "upload_file"
                        size: 24
                        filled: MusicStyle.mixIconFilled
                        color: MusicStyle.colOnSurface
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 38
                        spacing: 1
                        MusicText {
                            width: parent.width
                            elide: Text.ElideRight
                            text: Translation.tr("Save project")
                            font.pixelSize: 16
                            font.weight: 650
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 22
                            color: MusicStyle.colOnSurface
                        }
                        MusicText {
                            width: parent.width
                            elide: Text.ElideRight
                            text: Translation.tr("Order, transitions and tweaks in a .json file")
                            font.pixelSize: 13
                            font.weight: 450
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 18
                            color: MusicStyle.colSubtext
                        }
                    }
                }
                MusicFocusRing { target: saveBtn }
            }

            RippleButton {
                id: openBtn
                Layout.fillWidth: true
                Layout.preferredHeight: 72
                topLeftRadius: 6
                topRightRadius: 6
                bottomLeftRadius: 23
                bottomRightRadius: 23
                colBackground: MusicStyle.colLayer2
                colBackgroundHover: MusicStyle.colSurfaceHighHover
                colRipple: MusicStyle.colSurfaceHighActive
                activeFocusOnTab: true
                Accessible.name: Translation.tr("Open project")
                onClicked: MusicMix.files.importMix(root.playlistId)

                contentItem: Row {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 14

                    MusicIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: "file_open"
                        size: 24
                        filled: MusicStyle.mixIconFilled
                        color: MusicStyle.colOnSurface
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 38
                        spacing: 1
                        MusicText {
                            width: parent.width
                            elide: Text.ElideRight
                            text: Translation.tr("Open project")
                            font.pixelSize: 16
                            font.weight: 650
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 22
                            color: MusicStyle.colOnSurface
                        }
                        MusicText {
                            width: parent.width
                            elide: Text.ElideRight
                            text: Translation.tr("Replaces the order and transitions of this playlist")
                            font.pixelSize: 13
                            font.weight: 450
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 18
                            color: MusicStyle.colSubtext
                        }
                    }
                }
                MusicFocusRing { target: openBtn }
            }
        }

        Item { Layout.fillHeight: true }

        // Scope footer
        MixScope {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            iconName: "queue_music"
            text: Translation.tr("Applies to this playlist")
        }
    }
}
