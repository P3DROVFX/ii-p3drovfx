import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import "../../../common/functions/recordingQuality.js" as RecordingQuality
import "../../../ii/recordingToolbar"

Item {
    id: subPageRoot
    anchors.fill: parent

    property bool showBackButton: false
    signal goBack()

    property bool gsrChecked: false
    property bool gsrAvailable: true

    Process {
        id: gsrAvailabilityCheck
        running: true
        command: ["bash", "-c", "command -v gpu-screen-recorder >/dev/null 2>&1 || [ -d /var/lib/flatpak/app/com.dec05eba.gpu_screen_recorder ] || [ -d \"$HOME/.local/share/flatpak/app/com.dec05eba.gpu_screen_recorder\" ] || flatpak list 2>/dev/null | grep -q com.dec05eba.gpu_screen_recorder"]
        onExited: (exitCode) => {
            subPageRoot.gsrAvailable = (exitCode === 0);
            subPageRoot.gsrChecked = true;
        }
    }

    // The estimate is only ever as good as the screen it is made for, so it is
    // made for the one the settings window is on.
    readonly property var estimateScreen: (QsWindow.window as QsWindow)?.screen ?? (Quickshell.screens[0] ?? null)
    readonly property int sourceWidth: subPageRoot.estimateScreen
        ? Math.round(subPageRoot.estimateScreen.width * subPageRoot.estimateScreen.devicePixelRatio) : 1920
    readonly property int sourceHeight: subPageRoot.estimateScreen
        ? Math.round(subPageRoot.estimateScreen.height * subPageRoot.estimateScreen.devicePixelRatio) : 1080
    readonly property var outputSize: RecordingQuality.outputSize(subPageRoot.sourceWidth, subPageRoot.sourceHeight,
        Config.options.screenRecord.resolution)
    readonly property real estimatedMbps: RecordingQuality.estimateMbps(subPageRoot.outputSize[0], subPageRoot.outputSize[1],
        Config.options.screenRecord.framerate, Config.options.screenRecord.quality)
    readonly property string estimateSummary: Translation.tr("≈ %1 Mbps · %2×%3 · %4 fps on this screen")
        .arg(subPageRoot.estimatedMbps)
        .arg(subPageRoot.outputSize[0])
        .arg(subPageRoot.outputSize[1])
        .arg(Config.options.screenRecord.framerate)

    readonly property var micNodes: Pipewire.nodes.values.filter(node =>
        node.audio && !node.isSink && !node.isStream && !(node.name ?? "").endsWith(".monitor")
    )

    PwObjectTracker {
        objects: subPageRoot.micNodes
    }

    ContentPage {
        id: page
        anchors.fill: parent
        forceWidth: false

        RowLayout {
            visible: subPageRoot.showBackButton
            spacing: 12

            RippleButton {
                implicitWidth: implicitHeight
                implicitHeight: 40
                topLeftRadius: Appearance.rounding.full
                topRightRadius: Appearance.rounding.full
                bottomLeftRadius: Appearance.rounding.full
                bottomRightRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colRipple: Appearance.colors.colSecondaryContainerActive
                onClicked: subPageRoot.goBack()

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_back"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }

            StyledText {
                text: Translation.tr("Screen Recording")
                font.pixelSize: Appearance.font.pixelSize.large
                font.family: Appearance.font.family.title
                color: Appearance.colors.colOnLayer0
            }
        }

        // ── Recording Toolbar ────────────────────────────────────────────────
        ContentSection {
            title: Translation.tr("Recording Toolbar")
            icon: "dock_to_bottom"

            ConfigSwitch {
                buttonIcon: "dock_to_bottom"
                text: Translation.tr("Show floating recording toolbar before recording")
                checked: Config.options.screenRecord.useToolbar
                onCheckedChanged: {
                    Config.options.screenRecord.useToolbar = checked;
                }
                StyledToolTip {
                    text: Translation.tr("When enabled, shortcuts and recording buttons open the floating toolbar with quick controls (region, window, format, fps, audio, mic) instead of recording immediately.")
                }
            }

            // Live Interactive Preview
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: Config.options.screenRecord.useToolbar

                StyledText {
                    text: Translation.tr("Live Preview")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.bold: true
                    color: Appearance.colors.colOnSurfaceVariant
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 90
                    radius: Appearance.rounding.large
                    color: Appearance.colors.colLayer1

                    RecordingToolbarContent {
                        anchors.centerIn: parent
                        isPreview: true
                    }
                }
            }
        }

        // ── Provider & Notifications ─────────────────────────────────────────
        ContentSection {
            title: Translation.tr("Recorder Provider")
            icon: "videocam"

            ContentSubsection {
                title: Translation.tr("Provider")
                icon: "video_settings"
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.service
                    onSelected: (newValue) => {
                        Config.options.screenRecord.service = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("wf-recorder"),
                        "value": "wf-recorder",
                        "icon": "radio_button_checked"
                    }, {
                        "displayName": Translation.tr("GPU Screen Recorder"),
                        "value": "gpu-screen-recorder",
                        "icon": "memory"
                    }, {
                        "displayName": "OBS Studio",
                        "value": "obs",
                        "icon": "videocam"
                    }]
                }
            }

            NoticeBox {
                Layout.fillWidth: true
                visible: Config.options.screenRecord.service === "gpu-screen-recorder" && subPageRoot.gsrChecked && !subPageRoot.gsrAvailable
                materialIcon: "warning"
                text: Translation.tr("GPU Screen Recorder is not installed.\n• Fedora: sudo dnf copr enable brycensranch/gpu-screen-recorder-git && sudo dnf install gpu-screen-recorder\n• Arch: sudo pacman -S gpu-screen-recorder\n• Flatpak: flatpak install --system flathub com.dec05eba.gpu_screen_recorder")
            }

            NoticeBox {
                Layout.fillWidth: true
                visible: Config.options.screenRecord.service === "obs"
                materialIcon: "info"
                text: Translation.tr("OBS WebSocket Setup:\n1. Open OBS Studio -> Tools -> WebSocket Server Settings.\n2. Enable WebSocket server (default port: 4455).\n3. Disable Authentication (uncheck 'Enable Authentication') OR set the OBS_API_PASSWORD environment variable.\n4. When starting recording, a screen picker portal dialog will appear to select the recording source/screen.")
            }

            ConfigSwitch {
                buttonIcon: "notifications"
                text: Translation.tr("Show recording notifications")
                checked: Config.options.screenRecord.showNotifications
                onCheckedChanged: {
                    Config.options.screenRecord.showNotifications = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Shows system notifications when screen recording starts, finishes, or errors.")
                }
            }

            ContentSubsectionLabel {
                text: Translation.tr("Video record path")
            }

            MaterialTextArea {
                Layout.fillWidth: true
                placeholderText: Translation.tr("Video record path")
                text: Config.options.screenRecord.savePath
                wrapMode: TextEdit.Wrap
                onTextChanged: {
                    Config.options.screenRecord.savePath = text;
                }
            }
        }

        // ── Post-Recording Actions ───────────────────────────────────────────
        ContentSection {
            title: Translation.tr("Post-Recording")
            icon: "movie_edit"

            ContentSubsection {
                title: Translation.tr("After recording")
                icon: "output"
                tooltip: Translation.tr("Choose what happens automatically once a screen recording is saved")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: {
                        if (!Config.options.screenRecord.showEditPrompt) return "nothing";
                        if (Config.options.screenRecord.openInLosslessCut) return "losslesscut";
                        return "ask_edit";
                    }
                    onSelected: (newValue) => {
                        if (newValue === "nothing") {
                            Config.options.screenRecord.showEditPrompt = false;
                            Config.options.screenRecord.openInLosslessCut = false;
                        } else if (newValue === "ask_edit") {
                            Config.options.screenRecord.showEditPrompt = true;
                            Config.options.screenRecord.openInLosslessCut = false;
                        } else if (newValue === "losslesscut") {
                            Config.options.screenRecord.showEditPrompt = true;
                            Config.options.screenRecord.openInLosslessCut = true;
                        }
                    }
                    options: [{
                        "displayName": Translation.tr("Nothing"),
                        "icon": "block",
                        "value": "nothing"
                    }, {
                        "displayName": Translation.tr("Ask to edit"),
                        "icon": "movie_edit",
                        "value": "ask_edit"
                    }, {
                        "displayName": Translation.tr("Open in LosslessCut"),
                        "icon": "open_in_new",
                        "value": "losslesscut"
                    }]
                }
            }
        }

        // ── GPU Screen Recorder settings ─────────────────────────────────────
        ContentSection {
            title: Translation.tr("GPU Screen Recorder")
            icon: "memory"
            visible: Config.options.screenRecord.service === "gpu-screen-recorder"

            ConfigSwitch {
                buttonIcon: "bolt"
                text: Translation.tr("GPU Hardware Acceleration")
                checked: Config.options.screenRecord.useGpu
                onCheckedChanged: {
                    Config.options.screenRecord.useGpu = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Encodes video directly on the GPU (-encoder gpu). Disable to use CPU encoding (-encoder cpu, H264 only).")
                }
            }

            ConfigSwitch {
                buttonIcon: "security"
                text: Translation.tr("Fallback to CPU encoding")
                visible: Config.options.screenRecord.useGpu
                checked: Config.options.screenRecord.gsr.fallbackCpuEncoding
                onCheckedChanged: {
                    Config.options.screenRecord.gsr.fallbackCpuEncoding = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Automatically falls back to CPU encoding if the GPU encoder fails to initialize (-fallback-cpu-encoding).")
                }
            }

            ConfigSwitch {
                buttonIcon: "eco"
                text: Translation.tr("Low-power encoding")
                visible: Config.options.screenRecord.useGpu
                checked: Config.options.screenRecord.gsr.lowPower
                onCheckedChanged: {
                    Config.options.screenRecord.gsr.lowPower = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Uses the GPU's low-power encoding path when supported (-low-power).")
                }
            }

            ConfigSwitch {
                buttonIcon: "mouse"
                text: Translation.tr("Record mouse cursor")
                checked: Config.options.screenRecord.gsr.recordCursor
                onCheckedChanged: {
                    Config.options.screenRecord.gsr.recordCursor = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Includes the mouse cursor in the recording (-cursor yes|no).")
                }
            }

            ContentSubsection {
                title: Translation.tr("Capture source")
                icon: "desktop_windows"
                tooltip: Translation.tr("Auto captures the focused Hyprland monitor or selected region directly via KMS. Portal opens the Wayland desktop portal picker.")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.gsr.captureSource
                    onSelected: (newValue) => {
                        Config.options.screenRecord.gsr.captureSource = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("Auto (Direct)"),
                        "value": "auto",
                        "icon": "desktop_windows"
                    }, {
                        "displayName": Translation.tr("Wayland Portal"),
                        "value": "portal",
                        "icon": "captive_portal"
                    }]
                }
            }

            ConfigSwitch {
                buttonIcon: "history"
                text: Translation.tr("Restore portal session")
                visible: Config.options.screenRecord.gsr.captureSource === "portal"
                checked: Config.options.screenRecord.gsr.restorePortalSession
                onCheckedChanged: {
                    Config.options.screenRecord.gsr.restorePortalSession = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Reuses the previous Wayland portal permission token instead of prompting every time (-restore-portal-session).")
                }
            }

            ConfigSwitch {
                buttonIcon: "volume_up"
                text: Translation.tr("Record desktop audio")
                checked: Config.options.screenRecord.recordAudio
                onCheckedChanged: {
                    Config.options.screenRecord.recordAudio = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Captures system desktop audio (default_output) in every recording.")
                }
            }

            ConfigSwitch {
                buttonIcon: "mic"
                text: Translation.tr("Record microphone")
                checked: Config.options.screenRecord.recordMic
                onCheckedChanged: {
                    Config.options.screenRecord.recordMic = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Captures your microphone in every recording.")
                }
            }

            ConfigSwitch {
                buttonIcon: "call_merge"
                text: Translation.tr("Merge desktop audio and microphone into one track")
                visible: Config.options.screenRecord.recordAudio && Config.options.screenRecord.recordMic
                checked: Config.options.screenRecord.gsr.mergeAudioTracks
                onCheckedChanged: {
                    Config.options.screenRecord.gsr.mergeAudioTracks = checked;
                }
                StyledToolTip {
                    text: Translation.tr("When enabled, desktop audio and microphone are mixed into a single track for normal playback. When disabled, they are saved as separate audio tracks for video editing.")
                }
            }

            ContentSubsectionLabel {
                text: Translation.tr("Microphone")
                opacity: Config.options.screenRecord.recordMic ? 1 : 0.5
            }

            StyledComboBox {
                id: gsrMicSelector
                enabled: Config.options.screenRecord.recordMic
                buttonIcon: "mic"
                textRole: "displayName"
                model: {
                    const options = [{
                        "displayName": Translation.tr("Default"),
                        "value": ""
                    }];
                    for (const node of subPageRoot.micNodes) {
                        if (!node.name) continue;
                        options.push({
                            "displayName": node.description || node.nickname || node.name,
                            "value": node.name
                        });
                    }
                    const configured = Config.options.screenRecord.micDevice;
                    if (configured && !options.some(item => item.value === configured)) {
                        options.push({
                            "displayName": configured,
                            "value": configured
                        });
                    }
                    return options;
                }
                currentIndex: {
                    const index = model.findIndex((item) => item.value === Config.options.screenRecord.micDevice);
                    return index !== -1 ? index : 0;
                }
                onActivated: (index) => {
                    Config.options.screenRecord.micDevice = model[index].value;
                }
            }

            ContentSubsection {
                title: Translation.tr("Audio Codec")
                icon: "audio_file"
                Layout.fillWidth: true
                visible: Config.options.screenRecord.recordAudio || Config.options.screenRecord.recordMic

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.gsr.audioCodec
                    onSelected: (newValue) => {
                        Config.options.screenRecord.gsr.audioCodec = newValue;
                    }
                    options: [{
                        "displayName": "Opus",
                        "value": "opus",
                        "icon": "graphic_eq"
                    }, {
                        "displayName": "AAC",
                        "value": "aac",
                        "icon": "music_note"
                    }, {
                        "displayName": "FLAC",
                        "value": "flac",
                        "icon": "high_quality"
                    }, {
                        "displayName": "MP3",
                        "value": "mp3",
                        "icon": "audiotrack"
                    }]
                }
            }

            ContentSubsectionLabel {
                text: Translation.tr("Audio Bitrate")
                visible: Config.options.screenRecord.recordAudio || Config.options.screenRecord.recordMic
            }

            StyledComboBox {
                id: gsrAudioBitrateSelector
                visible: Config.options.screenRecord.recordAudio || Config.options.screenRecord.recordMic
                buttonIcon: "speed"
                textRole: "displayName"
                model: [{
                    "displayName": Translation.tr("Auto (Default)"),
                    "value": 0
                }, {
                    "displayName": "128 kbps",
                    "value": 128
                }, {
                    "displayName": "192 kbps",
                    "value": 192
                }, {
                    "displayName": "256 kbps",
                    "value": 256
                }, {
                    "displayName": "320 kbps",
                    "value": 320
                }]
                currentIndex: {
                    const index = model.findIndex((item) => item.value === Config.options.screenRecord.gsr.audioBitrate);
                    return index !== -1 ? index : 0;
                }
                onActivated: (index) => {
                    Config.options.screenRecord.gsr.audioBitrate = model[index].value;
                }
            }

            ContentSubsection {
                title: Translation.tr("Container Format")
                icon: "video_file"
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: {
                        const fmt = Config.options.screenRecord.format;
                        return ["mp4", "mkv", "webm", "flv"].includes(fmt) ? fmt : "mp4";
                    }
                    onSelected: (newValue) => {
                        Config.options.screenRecord.format = newValue;
                    }
                    options: [{
                        "displayName": "MP4",
                        "value": "mp4",
                        "icon": "movie"
                    }, {
                        "displayName": "MKV",
                        "value": "mkv",
                        "icon": "movie"
                    }, {
                        "displayName": "WebM",
                        "value": "webm",
                        "icon": "movie"
                    }, {
                        "displayName": "FLV",
                        "value": "flv",
                        "icon": "movie"
                    }]
                }
            }

            ContentSubsectionLabel {
                text: Translation.tr("Video Codec")
            }

            StyledComboBox {
                id: gsrCodecSelector
                buttonIcon: "movie"
                textRole: "displayName"
                model: [{
                    "displayName": Translation.tr("Auto (Recommended)"),
                    "value": "auto"
                }, {
                    "displayName": "H264",
                    "value": "h264"
                }, {
                    "displayName": "HEVC (H265)",
                    "value": "hevc"
                }, {
                    "displayName": "HEVC 10-bit",
                    "value": "hevc_10bit"
                }, {
                    "displayName": "HEVC HDR",
                    "value": "hevc_hdr"
                }, {
                    "displayName": "AV1",
                    "value": "av1"
                }, {
                    "displayName": "AV1 10-bit",
                    "value": "av1_10bit"
                }, {
                    "displayName": "AV1 HDR",
                    "value": "av1_hdr"
                }, {
                    "displayName": "VP8",
                    "value": "vp8"
                }, {
                    "displayName": "VP9",
                    "value": "vp9"
                }]
                currentIndex: {
                    const index = model.findIndex((item) => item.value === Config.options.screenRecord.gsr.codec);
                    return index !== -1 ? index : 0;
                }
                onActivated: (index) => {
                    Config.options.screenRecord.gsr.codec = model[index].value;
                }

                StyledToolTip {
                    parent: gsrCodecSelector
                    text: Translation.tr("Selects the hardware video codec (-k). Auto chooses the best supported codec for your GPU and container.")
                }
            }

            ContentSubsectionLabel {
                text: Translation.tr("Resolution")
            }

            StyledComboBox {
                id: gsrResolutionSelector
                buttonIcon: "aspect_ratio"
                textRole: "displayName"
                model: [{
                    "displayName": Translation.tr("Native (no scaling)"),
                    "value": "native"
                }, {
                    "displayName": "2160p — 3840×2160",
                    "value": "2160p"
                }, {
                    "displayName": "1440p — 2560×1440",
                    "value": "1440p"
                }, {
                    "displayName": "1080p — 1920×1080",
                    "value": "1080p"
                }, {
                    "displayName": "720p — 1280×720",
                    "value": "720p"
                }, {
                    "displayName": "480p — 854×480",
                    "value": "480p"
                }]
                currentIndex: {
                    const index = model.findIndex((item) => item.value === Config.options.screenRecord.resolution);
                    return index !== -1 ? index : 0;
                }
                onActivated: (index) => {
                    Config.options.screenRecord.resolution = model[index].value;
                }
            }

            ContentSubsection {
                title: Translation.tr("Bitrate Mode")
                icon: "tune"
                tooltip: Translation.tr("Controls how GPU Screen Recorder manages video bitrate (-bm).")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.gsr.bitrateMode
                    onSelected: (newValue) => {
                        Config.options.screenRecord.gsr.bitrateMode = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("Auto"),
                        "value": "auto",
                        "icon": "auto_awesome"
                    }, {
                        "displayName": "QP",
                        "value": "qp",
                        "icon": "high_quality"
                    }, {
                        "displayName": "VBR",
                        "value": "vbr",
                        "icon": "show_chart"
                    }, {
                        "displayName": "CBR",
                        "value": "cbr",
                        "icon": "straighten"
                    }]
                }
            }

            ContentSubsection {
                title: Translation.tr("Quality")
                icon: "high_quality"
                visible: Config.options.screenRecord.gsr.bitrateMode !== "cbr"
                tooltip: Translation.tr("Video encoding quality preset (-q).")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.gsr.quality
                    onSelected: (newValue) => {
                        Config.options.screenRecord.gsr.quality = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("Medium"),
                        "value": "medium",
                        "icon": "data_saver_on"
                    }, {
                        "displayName": Translation.tr("High"),
                        "value": "high",
                        "icon": "balance"
                    }, {
                        "displayName": Translation.tr("Very High"),
                        "value": "very_high",
                        "icon": "hd"
                    }, {
                        "displayName": Translation.tr("Ultra"),
                        "value": "ultra",
                        "icon": "4k"
                    }]
                }
            }

            ConfigSlider {
                visible: Config.options.screenRecord.gsr.bitrateMode === "cbr"
                buttonIcon: "speed"
                text: Translation.tr("Constant Bitrate (kbps)")
                value: Config.options.screenRecord.gsr.cbrBitrateKbps
                from: 2000
                to: 80000
                stepSize: 1000
                usePercentTooltip: false
                onValueChanged: {
                    Config.options.screenRecord.gsr.cbrBitrateKbps = value;
                }
                StyledToolTip {
                    text: Translation.tr("Target constant bitrate in kbps when Bitrate Mode is CBR (e.g. 15000 kbps = 15 Mbps).")
                }
            }

            ConfigSlider {
                buttonIcon: "av_timer"
                text: Translation.tr("Target Frame Rate (FPS)")
                value: Config.options.screenRecord.framerate
                from: 15
                to: 240
                stepSize: 5
                usePercentTooltip: false
                onValueChanged: {
                    Config.options.screenRecord.framerate = value;
                }
                StyledToolTip {
                    text: Translation.tr("Target frames per second (-f). GPU Screen Recorder supports high refresh rates with minimal overhead.")
                }
            }

            ContentSubsection {
                title: Translation.tr("Frame timing")
                icon: "schedule"
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.frameSync
                    onSelected: (newValue) => {
                        Config.options.screenRecord.frameSync = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("Constant"),
                        "value": "cfr",
                        "icon": "straighten"
                    }, {
                        "displayName": Translation.tr("Variable"),
                        "value": "vfr",
                        "icon": "compress"
                    }, {
                        "displayName": Translation.tr("Content"),
                        "value": "content",
                        "icon": "sync"
                    }]
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    text: Config.options.screenRecord.frameSync === "vfr"
                        ? Translation.tr("Variable frame rate (-fm vfr): smaller files when the screen is idle.")
                        : (Config.options.screenRecord.frameSync === "content"
                            ? Translation.tr("Content frame rate (-fm content): matches the refresh rate of the captured content.")
                            : Translation.tr("Constant frame rate (-fm cfr): best compatibility with video editors."))
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            ContentSubsection {
                title: Translation.tr("Encoder Tune")
                icon: "psychology"
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.gsr.tune
                    onSelected: (newValue) => {
                        Config.options.screenRecord.gsr.tune = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("Performance"),
                        "value": "performance",
                        "icon": "speed"
                    }, {
                        "displayName": Translation.tr("Quality"),
                        "value": "quality",
                        "icon": "high_quality"
                    }]
                }
            }

            ContentSubsection {
                title: Translation.tr("Color Range")
                icon: "palette"
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.gsr.colorRange
                    onSelected: (newValue) => {
                        Config.options.screenRecord.gsr.colorRange = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("Limited"),
                        "value": "limited",
                        "icon": "contrast"
                    }, {
                        "displayName": Translation.tr("Full"),
                        "value": "full",
                        "icon": "tonality"
                    }]
                }
            }

            ContentSubsection {
                title: Translation.tr("Pixel Format")
                icon: "gradient"
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.gsr.pixelFormat
                    onSelected: (newValue) => {
                        Config.options.screenRecord.gsr.pixelFormat = newValue;
                    }
                    options: [{
                        "displayName": "YUV 4:2:0",
                        "value": "yuv420",
                        "icon": "grid_view"
                    }, {
                        "displayName": "YUV 4:4:4",
                        "value": "yuv444",
                        "icon": "grid_on"
                    }]
                }
            }

            ConfigSlider {
                buttonIcon: "key"
                text: Translation.tr("Keyframe Interval (seconds)")
                value: Config.options.screenRecord.gsr.keyint
                from: 0.5
                to: 10.0
                stepSize: 0.5
                usePercentTooltip: false
                onValueChanged: {
                    Config.options.screenRecord.gsr.keyint = value;
                }
                StyledToolTip {
                    text: Translation.tr("Interval between keyframes in seconds (-keyint). Default is 2.0 seconds.")
                }
            }
        }

        // ── Local recorder settings (wf-recorder) ────────────────────────────
        ContentSection {
            title: Translation.tr("Local Recorder Engine")
            icon: "tune"
            visible: Config.options.screenRecord.service === "wf-recorder"

            ConfigSwitch {
                buttonIcon: "bolt"
                text: Translation.tr("GPU Hardware Acceleration")
                checked: Config.options.screenRecord.useGpu
                onCheckedChanged: {
                    Config.options.screenRecord.useGpu = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Uses hardware-accelerated video encoding for lower CPU usage.")
                }
            }

            ConfigSwitch {
                buttonIcon: "volume_up"
                text: Translation.tr("Record desktop audio")
                checked: Config.options.screenRecord.recordAudio
                onCheckedChanged: {
                    Config.options.screenRecord.recordAudio = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Captures what plays through your speakers in every recording, including the bar buttons and shortcuts. The microphone is not recorded.")
                }
            }

            ConfigSwitch {
                buttonIcon: "mic"
                text: Translation.tr("Record microphone")
                checked: Config.options.screenRecord.recordMic
                onCheckedChanged: {
                    Config.options.screenRecord.recordMic = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Captures your microphone in every recording. When combined with desktop audio, both are mixed together.")
                }
            }

            ContentSubsectionLabel {
                text: Translation.tr("Microphone")
                opacity: Config.options.screenRecord.recordMic ? 1 : 0.5
            }

            StyledComboBox {
                id: recorderMicSelector
                enabled: Config.options.screenRecord.recordMic
                buttonIcon: "mic"
                textRole: "displayName"
                model: {
                    const options = [{
                        "displayName": Translation.tr("Default"),
                        "value": ""
                    }];
                    for (const node of subPageRoot.micNodes) {
                        if (!node.name) continue;
                        options.push({
                            "displayName": node.description || node.nickname || node.name,
                            "value": node.name
                        });
                    }
                    const configured = Config.options.screenRecord.micDevice;
                    if (configured && !options.some(item => item.value === configured)) {
                        options.push({
                            "displayName": configured,
                            "value": configured
                        });
                    }
                    return options;
                }
                currentIndex: {
                    const index = model.findIndex((item) => {
                        return item.value === Config.options.screenRecord.micDevice;
                    });
                    return index !== -1 ? index : 0;
                }
                onActivated: (index) => {
                    Config.options.screenRecord.micDevice = model[index].value;
                }

                StyledToolTip {
                    parent: recorderMicSelector
                    text: Translation.tr("Select which microphone source to record. \"Default\" uses your current system default input device.")
                }
            }

            ContentSubsectionLabel {
                text: Translation.tr("Video Codec")
            }

            StyledComboBox {
                id: recorderCodecSelector
                buttonIcon: "movie"
                textRole: "displayName"
                model: [{
                    "displayName": Translation.tr("Auto (Recommended)"),
                    "value": "auto"
                }, {
                    "displayName": "H264 (NVIDIA GPU - NVENC)",
                    "value": "h264_nvenc"
                }, {
                    "displayName": "H264 (Intel/AMD GPU - VAAPI)",
                    "value": "h264_vaapi"
                }, {
                    "displayName": "H264 (Intel GPU - Quick Sync)",
                    "value": "h264_qsv"
                }, {
                    "displayName": "H264 (AMD GPU - AMF)",
                    "value": "h264_amf"
                }, {
                    "displayName": "H264 (CPU - Compatibility)",
                    "value": "libx264"
                }, {
                    "displayName": "HEVC (NVIDIA GPU - NVENC)",
                    "value": "hevc_nvenc"
                }, {
                    "displayName": "HEVC (Intel/AMD GPU - VAAPI)",
                    "value": "hevc_vaapi"
                }, {
                    "displayName": "HEVC (Intel GPU - Quick Sync)",
                    "value": "hevc_qsv"
                }, {
                    "displayName": "HEVC (AMD GPU - AMF)",
                    "value": "hevc_amf"
                }, {
                    "displayName": "HEVC (CPU - Compatibility)",
                    "value": "libx265"
                }]
                currentIndex: {
                    const index = model.findIndex((item) => {
                        return item.value === Config.options.screenRecord.codec;
                    });
                    return index !== -1 ? index : 0;
                }
                onActivated: (index) => {
                    Config.options.screenRecord.codec = model[index].value;
                }

                StyledToolTip {
                    parent: recorderCodecSelector
                    text: Translation.tr("Auto automatically selects the best hardware encoder on your system. NVENC is for Nvidia, VA-API is for Intel/AMD, and AMF is for AMD. CPU encodes via software and uses more resources.")
                }
            }

            ContentSubsectionLabel {
                text: Translation.tr("Resolution")
            }

            StyledComboBox {
                id: recorderResolutionSelector
                buttonIcon: "aspect_ratio"
                textRole: "displayName"
                model: [{
                    "displayName": Translation.tr("Native (no scaling)"),
                    "value": "native"
                }, {
                    "displayName": "2160p — 3840×2160",
                    "value": "2160p"
                }, {
                    "displayName": "1440p — 2560×1440",
                    "value": "1440p"
                }, {
                    "displayName": "1080p — 1920×1080",
                    "value": "1080p"
                }, {
                    "displayName": "720p — 1280×720",
                    "value": "720p"
                }, {
                    "displayName": "480p — 854×480",
                    "value": "480p"
                }]
                currentIndex: {
                    const index = model.findIndex((item) => {
                        return item.value === Config.options.screenRecord.resolution;
                    });
                    return index !== -1 ? index : 0;
                }
                onActivated: (index) => {
                    Config.options.screenRecord.resolution = model[index].value;
                }

                StyledToolTip {
                    parent: recorderResolutionSelector
                    text: Translation.tr("The recording is fitted inside this size without distorting it, so a region or an ultrawide screen keeps its shape. Anything already smaller is left alone rather than scaled up.")
                }
            }

            ContentSubsection {
                title: Translation.tr("Quality")
                icon: "high_quality"
                tooltip: Translation.tr("Sets how many bits each pixel is worth. The resulting bitrate follows from the resolution and frame rate, so you never have to pick an Mbps figure yourself.")
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.quality
                    onSelected: (newValue) => {
                        Config.options.screenRecord.quality = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("Low"),
                        "value": "low",
                        "icon": "data_saver_on"
                    }, {
                        "displayName": Translation.tr("Balanced"),
                        "value": "balanced",
                        "icon": "balance"
                    }, {
                        "displayName": Translation.tr("High"),
                        "value": "high",
                        "icon": "hd"
                    }]
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    text: subPageRoot.estimateSummary
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }

            ConfigSlider {
                enabled: Config.options.screenRecord.frameSync !== "vfr"
                opacity: enabled ? 1 : 0.5
                buttonIcon: "av_timer"
                text: Translation.tr("Target Frame Rate (FPS)")
                value: Config.options.screenRecord.framerate
                from: 15
                to: 120
                stepSize: 5
                usePercentTooltip: false
                onValueChanged: {
                    Config.options.screenRecord.framerate = value;
                }
                StyledToolTip {
                    text: Translation.tr("Target frames per second for the recording. 60 FPS is standard for smooth desktop recordings. Ignored while the frame timing is variable, where the screen itself decides when a frame exists.")
                }
            }

            ContentSubsection {
                title: Translation.tr("Frame timing")
                icon: "schedule"
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.frameSync
                    onSelected: (newValue) => {
                        Config.options.screenRecord.frameSync = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("Constant"),
                        "value": "cfr",
                        "icon": "straighten"
                    }, {
                        "displayName": Translation.tr("Variable"),
                        "value": "vfr",
                        "icon": "compress"
                    }]
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    text: Config.options.screenRecord.frameSync === "vfr"
                        ? Translation.tr("A frame is only recorded when the screen changes. Much smaller files, but some editors handle the uneven timing badly.")
                        : Translation.tr("Frames are held at the target rate even when nothing moves. Bigger files, and what video editors expect.")
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }

        // ── Keystroke display ────────────────────────────────────────────────
        ContentSection {
            title: Translation.tr("Keystroke Display")
            icon: "keyboard"

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Shows the keys you press on top of everything, so they are captured by the recording. It can also be turned on at any time from the quick toggles.")
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            ConfigSwitch {
                buttonIcon: "keyboard_alt"
                text: Translation.tr("Show keystrokes while recording")
                checked: Config.options.screenRecord.keypress.showWhileRecording
                onCheckedChanged: {
                    Config.options.screenRecord.keypress.showWhileRecording = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Applies to every new recording. Each recording can still be switched over on its own from the recording indicator.")
                }
            }

            NoticeBox {
                Layout.fillWidth: true
                visible: KeypressService.lastError.length > 0
                materialIcon: "error"
                text: Translation.tr("Keystrokes cannot be read: %1").arg(KeypressService.lastError)
            }

            NoticeBox {
                Layout.fillWidth: true
                visible: KeypressService.lastError.length === 0 && !KeypressService.layoutAware
                materialIcon: "warning"
                text: Translation.tr("Key labels assume a US layout. Install python-xkbcommon to have them follow the keyboard layout you actually use.")
            }

            ContentSubsection {
                title: Translation.tr("Position on screen")
                icon: "pin_drop"
                Layout.fillWidth: true

                ConfigSelectionArray {
                    currentValue: Config.options.screenRecord.keypress.position
                    onSelected: (newValue) => {
                        Config.options.screenRecord.keypress.position = newValue;
                    }
                    options: [{
                        "displayName": Translation.tr("Top left"),
                        "value": "topLeft",
                        "icon": "north_west"
                    }, {
                        "displayName": Translation.tr("Top"),
                        "value": "top",
                        "icon": "north"
                    }, {
                        "displayName": Translation.tr("Top right"),
                        "value": "topRight",
                        "icon": "north_east"
                    }, {
                        "displayName": Translation.tr("Bottom left"),
                        "value": "bottomLeft",
                        "icon": "south_west"
                    }, {
                        "displayName": Translation.tr("Bottom"),
                        "value": "bottom",
                        "icon": "south"
                    }, {
                        "displayName": Translation.tr("Bottom right"),
                        "value": "bottomRight",
                        "icon": "south_east"
                    }]
                }
            }

            ConfigSlider {
                buttonIcon: "swap_horiz"
                text: Translation.tr("Distance from the side edge")
                value: Config.options.screenRecord.keypress.marginH
                from: 0
                to: 400
                stepSize: 8
                usePercentTooltip: false
                onValueChanged: {
                    Config.options.screenRecord.keypress.marginH = value;
                }
            }

            ConfigSlider {
                buttonIcon: "swap_vert"
                text: Translation.tr("Distance from the top or bottom edge")
                value: Config.options.screenRecord.keypress.marginV
                from: 0
                to: 400
                stepSize: 8
                usePercentTooltip: false
                onValueChanged: {
                    Config.options.screenRecord.keypress.marginV = value;
                }
            }

            ConfigSlider {
                buttonIcon: "format_size"
                text: Translation.tr("Size")
                value: Config.options.screenRecord.keypress.scale
                from: 0.6
                to: 2.0
                stepSize: 0.1
                usePercentTooltip: false
                onValueChanged: {
                    Config.options.screenRecord.keypress.scale = value;
                }
            }

            ConfigSlider {
                buttonIcon: "timer"
                text: Translation.tr("Time on screen (ms)")
                value: Config.options.screenRecord.keypress.hideDelayMs
                from: 500
                to: 8000
                stepSize: 250
                usePercentTooltip: false
                onValueChanged: {
                    Config.options.screenRecord.keypress.hideDelayMs = value;
                }
            }

            ConfigSlider {
                buttonIcon: "format_list_numbered"
                text: Translation.tr("Keys kept on screen")
                value: Config.options.screenRecord.keypress.maxKeys
                from: 1
                to: 12
                stepSize: 1
                usePercentTooltip: false
                onValueChanged: {
                    Config.options.screenRecord.keypress.maxKeys = value;
                }
            }

            ConfigSwitch {
                buttonIcon: "text_fields"
                text: Translation.tr("Join typed letters into words")
                checked: Config.options.screenRecord.keypress.mergeTyping
                onCheckedChanged: {
                    Config.options.screenRecord.keypress.mergeTyping = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Typing fills one chip instead of flooding the screen with a chip per letter. Shortcuts always get their own.")
                }
            }

            ConfigSwitch {
                buttonIcon: "keyboard_command_key"
                text: Translation.tr("Only show shortcuts")
                checked: Config.options.screenRecord.keypress.onlyShortcuts
                onCheckedChanged: {
                    Config.options.screenRecord.keypress.onlyShortcuts = checked;
                }
                StyledToolTip {
                    text: Translation.tr("Hides ordinary typing and reports only combinations with Ctrl, Alt or Super — useful when what you type is private.")
                }
            }

            ConfigSwitch {
                buttonIcon: "mouse"
                text: Translation.tr("Show mouse buttons")
                checked: Config.options.screenRecord.keypress.showMouseButtons
                onCheckedChanged: {
                    Config.options.screenRecord.keypress.showMouseButtons = checked;
                }
            }
        }
    }
}
