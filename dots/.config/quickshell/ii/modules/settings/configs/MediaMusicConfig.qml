import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

Item {
    id: mediaMusicRoot
    anchors.fill: parent

    property alias contentY: root.contentY
    property alias activeSubPage: subPageOverlay.activeSubPage

    readonly property string downloadSchemaPath: FileUtils.trimFileProtocol(`${Directories.scriptPath}/ytmusic/download_options.json`)
    readonly property FileView downloadSchemaFile: FileView {
        path: mediaMusicRoot.downloadSchemaPath
        blockLoading: true
        printErrors: false
    }
    readonly property var downloadSchema: {
        try {
            const parsed = JSON.parse(mediaMusicRoot.downloadSchemaFile.text());
            if (parsed && parsed.defaults && Array.isArray(parsed.audioFormats) && Array.isArray(parsed.videoResolutions))
                return parsed;
        } catch (_) {}
        return {
            defaults: {
                configured: false,
                mediaType: "audio",
                audioFormat: "mp3",
                audioBitrate: 320,
                videoResolution: 720,
                organization: "subfolder",
                writeM3u: false,
                embedMetadata: true,
                embedCoverArt: true,
                embedLyrics: true
            },
            mediaTypes: [],
            audioFormats: [],
            audioBitrates: [],
            videoResolutions: [],
            organizations: [],
            lowSpaceReserveBytes: 200 * 1024 * 1024
        };
    }
    readonly property var downloadDefaults: mediaMusicRoot.downloadSchema.defaults
    readonly property real downloadLowSpaceBytes: Number(mediaMusicRoot.downloadSchema.lowSpaceReserveBytes || 200 * 1024 * 1024)
    readonly property var musicDownloads: Config.options.musicApp?.downloads ?? null
    readonly property string defaultDownloadPath: FileUtils.trimFileProtocol(`${Directories.home}/Music/ii-music`)
    readonly property string effectiveDownloadPath: String(musicDownloads?.path || "").trim() || defaultDownloadPath
    readonly property string downloadMediaType: String(musicDownloads?.mediaType || downloadDefaults.mediaType)
    readonly property string downloadAudioFormat: String(musicDownloads?.audioFormat || downloadDefaults.audioFormat)
    readonly property int downloadAudioBitrate: musicDownloads?.audioBitrate !== undefined
        ? Number(musicDownloads.audioBitrate) : Number(downloadDefaults.audioBitrate)
    readonly property int downloadVideoResolution: musicDownloads?.videoResolution !== undefined
        ? Number(musicDownloads.videoResolution) : Number(downloadDefaults.videoResolution)
    readonly property bool isLossyAudioFormat: {
        const match = (mediaMusicRoot.downloadSchema.audioFormats || []).find(o => String(o.id) === mediaMusicRoot.downloadAudioFormat);
        return match ? Boolean(match.lossy) : false;
    }
    property real downloadFreeBytes: -1
    property string downloadMountPoint: ""

    function formatBytes(bytes) {
        const b = Number(bytes);
        if (!isFinite(b) || b <= 0) return "0 B";
        const units = ["B", "KB", "MB", "GB", "TB"];
        let val = b;
        let idx = 0;
        while (val >= 1024 && idx < units.length - 1) {
            val /= 1024;
            idx++;
        }
        if (idx === 0) return Math.round(val) + " B";
        const decimals = val >= 100 || idx === 1 ? 0 : (val >= 10 ? 1 : 2);
        return val.toFixed(decimals) + " " + units[idx];
    }

    function refreshDownloadDiskSpace() {
        const target = mediaMusicRoot.effectiveDownloadPath;
        if (downloadDiskProc.running) {
            downloadDiskTimer.restart();
            return;
        }
        downloadDiskProc.command = ["python3", `${Directories.scriptPath}/ytmusic/disk_space.py`, target];
        downloadDiskProc.running = true;
    }

    onEffectiveDownloadPathChanged: downloadDiskTimer.restart()
    Component.onCompleted: mediaMusicRoot.refreshDownloadDiskSpace()

    Timer {
        id: downloadDiskTimer
        interval: 300
        repeat: false
        onTriggered: mediaMusicRoot.refreshDownloadDiskSpace()
    }

    Process {
        id: downloadDiskProc
        stdout: StdioCollector { id: downloadDiskOut }
        onExited: code => {
            if (code === 0) {
                try {
                    const parsed = JSON.parse(String(downloadDiskOut.text || "").trim());
                    if (parsed && parsed.ok) {
                        mediaMusicRoot.downloadFreeBytes = Number(parsed.freeBytes);
                        mediaMusicRoot.downloadMountPoint = String(parsed.mountPoint || "");
                        return;
                    }
                } catch (_) {}
            }
            mediaMusicRoot.downloadFreeBytes = -1;
            mediaMusicRoot.downloadMountPoint = "";
        }
    }

    function setDownloadPath(path) {
        const clean = String(path || "").trim();
        if (!clean || !Config.options.musicApp?.downloads)
            return;
        Config.options.musicApp.downloads.path = clean;
        if (downloadPathField.textField.text !== clean)
            downloadPathField.textField.text = clean;
        downloadDiskTimer.restart();
    }

    function pickDownloadFolder() {
        if (downloadFolderPick.running)
            return;
        const command = [
            "python3",
            `${Directories.scriptPath}/portal_pick.py`,
            "--title",
            Translation.tr("Choose music download folder"),
            "--directory",
            "--folder",
            mediaMusicRoot.effectiveDownloadPath
        ];
        downloadFolderPick.command = command;
        downloadFolderPick.running = true;
    }

    function openDownloadFolder() {
        const target = mediaMusicRoot.effectiveDownloadPath;
        Quickshell.execDetached(["sh", "-c", 'mkdir -p -- "$1" && xdg-open "$1"', "sh", target]);
    }

    Process {
        id: downloadFolderPick
        stdout: StdioCollector { id: downloadFolderPickOut }
        onExited: code => {
            if (code === 2) {
                downloadFolderFallback.open();
                return;
            }
            if (code === 0)
                mediaMusicRoot.setDownloadPath(String(downloadFolderPickOut.text).split("\n")[0].trim());
        }
    }

    FolderDialog {
        id: downloadFolderFallback
        title: Translation.tr("Choose music download folder")
        onAccepted: mediaMusicRoot.setDownloadPath(decodeURIComponent(String(selectedFolder).replace(/^file:\/\//, "")))
    }

    ContentPage {
        id: root
        anchors.fill: parent
        forceWidth: false
        opacity: subPageOverlay.slideProgress

        ContentSection {
            icon: "album"
            title: Translation.tr("Media Integrations")

            MediaPlayerPriorityPicker {}

            ConfigSwitch {
                buttonIcon: "filter_list"
                text: Translation.tr("Filter duplicate players")
                checked: Config.options.media.filterDuplicatePlayers
                onCheckedChanged: {
                    Config.options.media.filterDuplicatePlayers = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Hide duplicate and empty players: the playerctld aggregator, players with no track and no controls, and native browser players repeating a Plasma Browser Integration one. Electron apps register as \"chromium\" but are only hidden when they repeat it.")
                }
            }

            ConfigSwitch {
                buttonIcon: "music_off"
                text: Translation.tr("Show media without metadata")
                checked: Config.options.media.showUntaggedMedia
                onCheckedChanged: {
                    Config.options.media.showUntaggedMedia = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Recognize actively playing tracks that have no title, artist, or cover metadata (such as untagged local files or raw audio streams). Turn off to require a track title or artist.")
                }
            }

            ConfigSwitch {
                buttonIcon: "palette"
                text: Translation.tr("Dynamic album art colors")
                checked: Config.options.media.dynamicAlbumColors
                onCheckedChanged: {
                    Config.options.media.dynamicAlbumColors = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Extract dominant colors from album art to theme media controls (buttons, text, progress bar)")
                }
            }

            ConfigSwitch {
                buttonIcon: "blur_on"
                text: Translation.tr("Album art blur animations")
                checked: Config.options.media.albumArtBlurAnimations
                onCheckedChanged: Config.options.media.albumArtBlurAnimations = checked
                StyledToolTip {
                    text: Translation.tr("Animate album art blur when pausing and blur/zoom when changing tracks in quick toggles, Android media popups and the Android desktop media widget.")
                }
            }

            ConfigSwitch {
                buttonIcon: "graphic_eq"
                text: Translation.tr("Music Recognition")
                checked: true
                configPage: Qt.resolvedUrl("widgets/MusicRecognitionConfig.qml")
                StyledToolTip {
                    text: Translation.tr("Click button text to configure music recognition timeout and polling interval.")
                }
            }

            ConfigSwitch {
                buttonIcon: "lyrics"
                text: Translation.tr("Enable lyrics service")
                checked: Config.options.lyricsService.enable
                configPage: Qt.resolvedUrl("widgets/LyricsConfig.qml")
                onCheckedChanged: {
                    Config.options.lyricsService.enable = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Toggle lyrics service. Click button text to configure Genius, LrcLib, BetterLyrics, and YouTube Music providers.")
                }
            }
        }

        ContentSection {
            icon: "download_for_offline"
            title: Translation.tr("ii Music Downloads")

            ConfigTextField {
                id: downloadPathField
                icon: "folder"
                text: Translation.tr("Download folder")
                tooltip: Translation.tr("Where songs, albums, and playlists downloaded from ii Music are saved.")
                inputText: mediaMusicRoot.effectiveDownloadPath
                placeholderText: mediaMusicRoot.defaultDownloadPath
                textField.onTextEdited: {
                    if (Config.options.musicApp?.downloads)
                        Config.options.musicApp.downloads.path = textField.text;
                }
                rightAction: Component {
                    RowLayout {
                        spacing: 6
                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colSecondaryContainer
                            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                            colRipple: Appearance.colors.colSecondaryContainerActive
                            onClicked: mediaMusicRoot.pickDownloadFolder()
                            StyledToolTip { text: Translation.tr("Choose folder") }
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "folder_open"
                                iconSize: 18
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }
                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colLayer3
                            colBackgroundHover: Appearance.colors.colLayer3Hover
                            colRipple: Appearance.colors.colLayer3Active
                            onClicked: mediaMusicRoot.openDownloadFolder()
                            StyledToolTip { text: Translation.tr("Open folder") }
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "open_in_new"
                                iconSize: 18
                                color: Appearance.colors.colOnLayer3
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                visible: mediaMusicRoot.downloadFreeBytes >= 0
                spacing: 6

                MaterialSymbol {
                    text: mediaMusicRoot.downloadFreeBytes < mediaMusicRoot.downloadLowSpaceBytes ? "warning" : "hard_drive"
                    iconSize: 16
                    color: mediaMusicRoot.downloadFreeBytes < mediaMusicRoot.downloadLowSpaceBytes
                        ? Appearance.colors.colError
                        : Appearance.colors.colSubtext
                }

                StyledText {
                    Layout.fillWidth: true
                    text: mediaMusicRoot.downloadMountPoint
                        ? Translation.tr("%1 available on %2").arg(mediaMusicRoot.formatBytes(mediaMusicRoot.downloadFreeBytes)).arg(mediaMusicRoot.downloadMountPoint)
                        : Translation.tr("%1 available").arg(mediaMusicRoot.formatBytes(mediaMusicRoot.downloadFreeBytes))
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: mediaMusicRoot.downloadFreeBytes < mediaMusicRoot.downloadLowSpaceBytes
                        ? Appearance.colors.colError
                        : Appearance.colors.colSubtext
                }
            }

            ContentSubsection {
                title: Translation.tr("Download mode")
                icon: "perm_media"
                tooltip: Translation.tr("Download audio only or the full music video as MP4.")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: mediaMusicRoot.downloadMediaType
                    onSelected: newValue => {
                        if (Config.options.musicApp?.downloads)
                            Config.options.musicApp.downloads.mediaType = newValue;
                    }
                    options: (mediaMusicRoot.downloadSchema.mediaTypes || []).map(o => ({
                        displayName: Translation.tr(String(o.label)),
                        icon: String(o.icon || "download"),
                        value: String(o.id)
                    }))
                }
            }

            ContentSubsection {
                visible: mediaMusicRoot.downloadMediaType === "audio"
                title: Translation.tr("Audio format")
                icon: "audio_file"
                tooltip: Translation.tr("Output container/codec for audio downloads. Best keeps the original YouTube audio stream without lossy re-encoding.")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: mediaMusicRoot.downloadAudioFormat
                    onSelected: newValue => {
                        if (Config.options.musicApp?.downloads)
                            Config.options.musicApp.downloads.audioFormat = newValue;
                    }
                    options: (mediaMusicRoot.downloadSchema.audioFormats || []).map(o => ({
                        displayName: Translation.tr(String(o.label)),
                        value: String(o.id)
                    }))
                }
            }

            ContentSubsection {
                visible: mediaMusicRoot.downloadMediaType === "audio"
                title: Translation.tr("Audio quality")
                icon: "high_quality"
                tooltip: Translation.tr("Target bitrate for lossy formats. FLAC and Best ignore bitrate limits.")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    enabled: mediaMusicRoot.isLossyAudioFormat
                    opacity: mediaMusicRoot.isLossyAudioFormat ? 1.0 : 0.55
                    currentValue: mediaMusicRoot.downloadAudioBitrate
                    onSelected: newValue => {
                        if (Config.options.musicApp?.downloads)
                            Config.options.musicApp.downloads.audioBitrate = Number(newValue);
                    }
                    options: (mediaMusicRoot.downloadSchema.audioBitrates || []).map(o => ({
                        displayName: Translation.tr(String(o.label)),
                        value: Number(o.value)
                    }))
                }

                StyledText {
                    visible: !mediaMusicRoot.isLossyAudioFormat
                    text: mediaMusicRoot.downloadAudioFormat === "flac"
                        ? Translation.tr("FLAC uses lossless compression; bitrate does not apply.")
                        : Translation.tr("Best keeps the original stream bitrate as delivered by YouTube.")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            ContentSubsection {
                visible: mediaMusicRoot.downloadMediaType === "video"
                title: Translation.tr("Video resolution")
                icon: "high_quality"
                tooltip: Translation.tr("Maximum height for downloaded MP4 videos. Best downloads the highest available resolution.")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: mediaMusicRoot.downloadVideoResolution
                    onSelected: newValue => {
                        if (Config.options.musicApp?.downloads)
                            Config.options.musicApp.downloads.videoResolution = Number(newValue);
                    }
                    options: (mediaMusicRoot.downloadSchema.videoResolutions || []).map(o => ({
                        displayName: Translation.tr(String(o.label)),
                        value: Number(o.value)
                    }))
                }
            }

            ContentSubsection {
                title: Translation.tr("Album & playlist folders")
                icon: "create_new_folder"
                tooltip: Translation.tr("Save each album or playlist inside its own subfolder, or place all tracks flat in the download folder.")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: mediaMusicRoot.musicDownloads?.organization || mediaMusicRoot.downloadDefaults.organization
                    onSelected: newValue => {
                        if (Config.options.musicApp?.downloads)
                            Config.options.musicApp.downloads.organization = newValue;
                    }
                    options: (mediaMusicRoot.downloadSchema.organizations || []).map(o => ({
                        displayName: Translation.tr(String(o.label)),
                        icon: String(o.icon || "folder"),
                        value: String(o.id)
                    }))
                }
            }

            ConfigSwitch {
                buttonIcon: "queue_music"
                text: Translation.tr("Create .m3u playlist file")
                checked: mediaMusicRoot.musicDownloads?.writeM3u ?? Boolean(mediaMusicRoot.downloadDefaults.writeM3u)
                onCheckedChanged: {
                    if (Config.options.musicApp?.downloads)
                        Config.options.musicApp.downloads.writeM3u = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Write an .m3u file preserving track order when downloading playlists or albums.")
                }
            }

            ConfigSwitch {
                buttonIcon: "data_object"
                text: Translation.tr("Embed metadata")
                checked: mediaMusicRoot.musicDownloads?.embedMetadata ?? Boolean(mediaMusicRoot.downloadDefaults.embedMetadata)
                onCheckedChanged: {
                    if (Config.options.musicApp?.downloads)
                        Config.options.musicApp.downloads.embedMetadata = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Write title, artist, album, and track number tags into downloaded files.")
                }
            }

            ConfigSwitch {
                buttonIcon: "image"
                text: Translation.tr("Embed cover art")
                checked: mediaMusicRoot.musicDownloads?.embedCoverArt ?? Boolean(mediaMusicRoot.downloadDefaults.embedCoverArt)
                onCheckedChanged: {
                    if (Config.options.musicApp?.downloads)
                        Config.options.musicApp.downloads.embedCoverArt = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Embed the track or album cover artwork inside downloaded files when supported by the format.")
                }
            }

            ConfigSwitch {
                buttonIcon: "lyrics"
                text: Translation.tr("Embed lyrics")
                checked: mediaMusicRoot.musicDownloads?.embedLyrics ?? Boolean(mediaMusicRoot.downloadDefaults.embedLyrics)
                onCheckedChanged: {
                    if (Config.options.musicApp?.downloads)
                        Config.options.musicApp.downloads.embedLyrics = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Save the lyrics inside the downloaded file, synced when available, from the same sources as Automatic in Now playing.")
                }
            }

            ConfigSwitch {
                buttonIcon: "tune"
                text: Translation.tr("Skip first-time setup prompt")
                checked: mediaMusicRoot.musicDownloads?.configured ?? Boolean(mediaMusicRoot.downloadDefaults.configured)
                onCheckedChanged: {
                    if (Config.options.musicApp?.downloads)
                        Config.options.musicApp.downloads.configured = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Turn off to ask how you want to download the next time you click Download in ii Music.")
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                wrapMode: Text.WordWrap
                text: Translation.tr("Proxy, rate limit, and extra yt-dlp arguments are reused from Media Downloader below. These options are also available in ii Music → Preferences → Downloads.")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }

        ContentSection {
            icon: "download"
            title: Translation.tr("Media Downloader")

            ConfigSwitch {
                buttonIcon: "download"
                text: Translation.tr("Enable Media Downloader panel")
                checked: Config.options.mediaDownloader.enabled
                configPage: Qt.resolvedUrl("widgets/MediaDownloaderConfig.qml")
                onCheckedChanged: Config.options.mediaDownloader.enabled = checked
                StyledToolTip {
                    text: Translation.tr("Enables the Media Downloader panel in search ('!' prefix). Click button text for download paths, formats, network proxies, and aria2c settings.")
                }
            }
        }

        ContentSection {
            icon: "link"
            title: Translation.tr("Related settings")

            Flow {
                Layout.fillWidth: true
                spacing: 8

                RelatedChip {
                    pageId: "launcher"
                    label: Translation.tr("Search prefixes")
                    sectionHighlight: Translation.tr("Search Prefixes")
                }
            }
        }
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
