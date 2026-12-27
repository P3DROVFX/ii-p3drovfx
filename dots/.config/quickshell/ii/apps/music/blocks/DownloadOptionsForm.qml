pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music

// Single shared download options form used by MusicDownloadDialog and DownloadsPrefsPane.
// All option lists and defaults come from MusicDownloads (backed by download_options.json).
ColumnLayout {
    id: root
    spacing: MusicStyle.gap

    property string downloadPath: MusicDownloads.defaultPath
    property string mediaType: "audio"
    property string audioFormat: "mp3"
    property int audioBitrate: 320
    property int videoResolution: 720
    property string organization: "subfolder"
    property bool writeM3u: false
    property bool embedMetadata: true
    property bool embedCoverArt: true
    property bool embedLyrics: true
    property bool configured: false

    property color fieldFill: MusicStyle.colSurfaceHighest
    property bool showOpenFolder: false
    property bool showConfiguredToggle: false
    property bool useSwitchRows: false
    property string diskStatusText: ""
    property color diskStatusColor: MusicStyle.colSubtext

    readonly property bool isLossy: MusicDownloads.isLossyFormat(root.audioFormat)
    readonly property bool folderFocused: folderField.fieldFocused

    signal optionChanged(string key, var value)
    signal folderEdited(string value)
    signal folderAccepted(string value)

    function _emit(key: string, value): void {
        root.optionChanged(key, value);
    }

    function pickFolder(): void {
        if (folderPick.running) return;
        const start = String(root.downloadPath || MusicDownloads.defaultPath).trim();
        const command = [
            "python3",
            `${Directories.scriptPath}/portal_pick.py`,
            "--title",
            Translation.tr("Choose music download folder"),
            "--directory"
        ];
        if (start)
            command.push("--folder", start);
        folderPick.command = command;
        folderPick.running = true;
    }

    Process {
        id: folderPick
        stdout: StdioCollector { id: folderPickOut }
        onExited: code => {
            if (code === 2) {
                folderFallback.open();
                return;
            }
            if (code === 0) {
                const picked = String(folderPickOut.text).split("\n")[0].trim();
                if (picked) {
                    root.downloadPath = picked;
                    root.folderAccepted(picked);
                    root._emit("path", picked);
                }
            }
        }
    }

    FolderDialog {
        id: folderFallback
        title: Translation.tr("Choose music download folder")
        onAccepted: {
            const picked = decodeURIComponent(String(selectedFolder).replace(/^file:\/\//, ""));
            if (picked) {
                root.downloadPath = picked;
                root.folderAccepted(picked);
                root._emit("path", picked);
            }
        }
    }

    // 1 · Mode
    ColumnLayout {
        Layout.fillWidth: true
        spacing: MusicStyle.gapTiny
        MusicText {
            text: Translation.tr("Download mode")
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.letterSpacing: MusicStyle.textCaptionTracking
        }
        Flow {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            Repeater {
                model: MusicDownloads.mediaTypeOptions
                MusicChip {
                    required property var modelData
                    exclusiveRole: true
                    symbol: root.mediaType === modelData.id ? "check" : String(modelData.icon || "download")
                    label: Translation.tr(String(modelData.label))
                    selected: root.mediaType === modelData.id
                    onClicked: root._emit("mediaType", String(modelData.id))
                }
            }
        }
    }

    // 2 · Audio format
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.mediaType === "audio"
        spacing: MusicStyle.gapTiny
        MusicText {
            text: Translation.tr("Audio format")
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.letterSpacing: MusicStyle.textCaptionTracking
        }
        Flow {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            Repeater {
                model: MusicDownloads.audioFormatOptions
                MusicChip {
                    required property var modelData
                    exclusiveRole: true
                    label: Translation.tr(String(modelData.label))
                    selected: root.audioFormat === modelData.id
                    onClicked: root._emit("audioFormat", String(modelData.id))
                }
            }
        }
    }

    // 3 · Audio quality / bitrate
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.mediaType === "audio"
        spacing: MusicStyle.gapTiny
        MusicText {
            text: Translation.tr("Audio quality")
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.letterSpacing: MusicStyle.textCaptionTracking
        }
        Flow {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            Repeater {
                model: MusicDownloads.audioBitrateOptions
                MusicChip {
                    required property var modelData
                    exclusiveRole: true
                    isEnabled: root.isLossy
                    label: Translation.tr(String(modelData.label))
                    selected: root.audioBitrate === Number(modelData.value)
                    onClicked: root._emit("audioBitrate", Number(modelData.value))
                }
            }
        }
        MusicText {
            Layout.fillWidth: true
            visible: !root.isLossy
            text: root.audioFormat === "flac"
                ? Translation.tr("FLAC uses lossless compression; bitrate does not apply.")
                : Translation.tr("Best keeps the original stream bitrate.")
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textSmallSize
            wrapMode: Text.Wrap
        }
    }

    // 3b · Video resolution cap
    ColumnLayout {
        Layout.fillWidth: true
        visible: root.mediaType === "video"
        spacing: MusicStyle.gapTiny
        MusicText {
            text: Translation.tr("Video resolution")
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.letterSpacing: MusicStyle.textCaptionTracking
        }
        Flow {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            Repeater {
                model: MusicDownloads.videoResolutionOptions
                MusicChip {
                    required property var modelData
                    exclusiveRole: true
                    label: Translation.tr(String(modelData.label))
                    selected: root.videoResolution === Number(modelData.value)
                    onClicked: root._emit("videoResolution", Number(modelData.value))
                }
            }
        }
    }

    // 4 · Download folder
    ColumnLayout {
        Layout.fillWidth: true
        spacing: MusicStyle.gapTiny
        RowLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            MusicField {
                id: folderField
                Layout.fillWidth: true
                label: Translation.tr("Download folder")
                fill: root.fieldFill
                leadingSymbol: "folder"
                text: root.downloadPath
                placeholder: MusicDownloads.defaultPath
                onTextEdited: value => root.folderEdited(value)
                onAccepted: root.folderAccepted(root.downloadPath)
            }
            MusicIconButton {
                Layout.alignment: Qt.AlignBottom
                symbol: "folder_open"
                label: Translation.tr("Choose folder")
                kind: "tonal"
                size: MusicStyle.fieldHeight
                onClicked: root.pickFolder()
            }
            MusicIconButton {
                visible: root.showOpenFolder
                Layout.alignment: Qt.AlignBottom
                symbol: "open_in_new"
                label: Translation.tr("Open folder")
                kind: "tonal"
                size: MusicStyle.fieldHeight
                onClicked: MusicDownloads.openFolder(root.downloadPath || MusicDownloads.path)
            }
        }
        MusicText {
            Layout.fillWidth: true
            visible: root.diskStatusText.length > 0
            text: root.diskStatusText
            color: root.diskStatusColor
            font.pixelSize: MusicStyle.textSmallSize
            font.features: MusicStyle.tabular
            wrapMode: Text.Wrap
        }
    }

    // 5 · Collection organization
    ColumnLayout {
        Layout.fillWidth: true
        spacing: MusicStyle.gapTiny
        MusicText {
            text: Translation.tr("Album & playlist folders")
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.letterSpacing: MusicStyle.textCaptionTracking
        }
        Flow {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            Repeater {
                model: MusicDownloads.organizationOptions
                MusicChip {
                    required property var modelData
                    exclusiveRole: true
                    symbol: root.organization === modelData.id ? "check" : String(modelData.icon || "folder")
                    label: Translation.tr(String(modelData.label))
                    selected: root.organization === modelData.id
                    onClicked: root._emit("organization", String(modelData.id))
                }
            }
        }
    }

    // 6 · Tagging & extras (chips in dialog, switches in Preferences)
    ColumnLayout {
        Layout.fillWidth: true
        visible: !root.useSwitchRows
        spacing: MusicStyle.gapTiny
        MusicText {
            text: Translation.tr("Metadata & extras")
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.letterSpacing: MusicStyle.textCaptionTracking
        }
        Flow {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            MusicChip {
                symbol: root.embedMetadata ? "check" : "data_object"
                label: Translation.tr("Embed metadata")
                selected: root.embedMetadata
                onClicked: root._emit("embedMetadata", !root.embedMetadata)
            }
            MusicChip {
                symbol: root.embedCoverArt ? "check" : "image"
                label: Translation.tr("Embed cover art")
                selected: root.embedCoverArt
                onClicked: root._emit("embedCoverArt", !root.embedCoverArt)
            }
            MusicChip {
                symbol: root.embedLyrics ? "check" : "lyrics"
                label: Translation.tr("Embed lyrics")
                selected: root.embedLyrics
                onClicked: root._emit("embedLyrics", !root.embedLyrics)
            }
            MusicChip {
                symbol: root.writeM3u ? "check" : "queue_music"
                label: Translation.tr("Create .m3u")
                selected: root.writeM3u
                onClicked: root._emit("writeM3u", !root.writeM3u)
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: root.useSwitchRows
        spacing: 2
        MusicSwitchRow {
            Layout.fillWidth: true
            last: false
            symbol: "data_object"
            title: Translation.tr("Embed metadata")
            description: Translation.tr("Writes title, artist, album, and track number tags into downloaded files.")
            checked: root.embedMetadata
            onToggled: value => root._emit("embedMetadata", value)
        }
        MusicSwitchRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "image"
            title: Translation.tr("Embed cover art")
            description: Translation.tr("Adds album artwork inside downloaded audio files.")
            checked: root.embedCoverArt
            onToggled: value => root._emit("embedCoverArt", value)
        }
        MusicSwitchRow {
            Layout.fillWidth: true
            first: false
            last: false
            symbol: "lyrics"
            title: Translation.tr("Embed lyrics")
            description: Translation.tr("Saves the lyrics inside the file, from the same sources as Automatic in Now playing.")
            checked: root.embedLyrics
            onToggled: value => root._emit("embedLyrics", value)
        }
        MusicSwitchRow {
            Layout.fillWidth: true
            first: false
            last: !root.showConfiguredToggle
            symbol: "queue_music"
            title: Translation.tr("Create .m3u playlist file")
            description: Translation.tr("Writes an .m3u file alongside downloaded albums and playlists.")
            checked: root.writeM3u
            onToggled: value => root._emit("writeM3u", value)
        }
        MusicSwitchRow {
            Layout.fillWidth: true
            visible: root.showConfiguredToggle
            first: false
            symbol: "help"
            title: Translation.tr("Skip first-time setup prompt")
            description: Translation.tr("Turn off to choose format, quality, and folder again on your next download.")
            checked: root.configured
            onToggled: value => root._emit("configured", value)
        }
    }
}
