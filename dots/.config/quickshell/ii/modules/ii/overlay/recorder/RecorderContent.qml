pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.overlay

/**
 * Body of the game overlay's Recorder widget, apart from its overlay frame so
 * it can be rendered on its own. `recordState` and `lastRecording` are the only
 * inputs; both default to the live ones.
 */
OverlayBackground {
    id: root
    implicitWidth: Math.max(310, contentColumn.implicitWidth + 24)
    implicitHeight: contentColumn.implicitHeight + 24

    // The state record.sh keeps in states.json. Every surface (bar, island,
    // this widget) reads the same object, so a recording started elsewhere shows
    // up here as soon as the file changes.
    property var recordState: Persistent.states.screenRecord
    // Off for a static render: no folder scan, the given lastRecording stays.
    property bool liveLastRecording: true
    readonly property bool recording: recordState?.active === true
    readonly property bool paused: recording && recordState?.paused === true
    readonly property bool starting: !recording && recordState?.loading === true
    readonly property int elapsed: recordState?.seconds ?? 0
    readonly property bool isGsr: Config.options.screenRecord.service === "gpu-screen-recorder"
    readonly property bool isWf: Config.options.screenRecord.service === "wf-recorder"
    property bool paramsExpanded: false

    readonly property string serviceSummary: {
        const sr = Config.options.screenRecord;
        if (sr.service === "gpu-screen-recorder") {
            const q = sr.gsr.bitrateMode === "cbr"
                ? `${Math.round(sr.gsr.cbrBitrateKbps / 1000)}M`
                : sr.gsr.quality.replace("_", " ");
            return `GSR · ${sr.gsr.codec.toUpperCase()} · ${q} · ${sr.framerate}fps · ${(sr.format || "mp4").toUpperCase()}`;
        }
        if (sr.service === "obs") {
            return "OBS Studio";
        }
        return `wf-recorder · ${sr.quality} · ${sr.framerate}fps · ${(sr.format || "mp4").toUpperCase()}`;
    }

    function cycleValue(current, list) {
        const idx = list.indexOf(current);
        return list[(idx + 1) % list.length];
    }

    readonly property string savePath: Config.options.screenRecord.savePath
    property var lastRecording: null
    readonly property string thumbDir: FileUtils.trimFileProtocol(`${Directories.cache}/recorder/thumbs`)

    function clock(totalSeconds) {
        const s = Math.max(0, Math.floor(totalSeconds));
        const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
        const pad = value => String(value).padStart(2, "0");
        return h > 0 ? `${h}:${pad(m)}:${pad(sec)}` : `${pad(m)}:${pad(sec)}`;
    }

    function humanSize(bytes) {
        if (!(bytes > 0)) return "";
        const units = ["B", "KB", "MB", "GB"];
        let value = bytes, unit = 0;
        while (value >= 1024 && unit < units.length - 1) { value /= 1024; unit++; }
        return `${value.toFixed(unit >= 2 ? 1 : 0)} ${units[unit]}`;
    }

    // Closing the overlay unloads this widget on the spot (its window only
    // stays mapped while something is pinned), so every action that closes it
    // does its work first and closes last: nothing on `root` exists afterwards.
    function closeOverlay() { GlobalStates.overlayOpen = false; }

    function runRecordScript(args) {
        Quickshell.execDetached([Directories.recordScriptPath].concat(args || []));
    }

    function refreshLastRecording() {
        if (!root.savePath || !root.liveLastRecording) return;
        lastRecordingProcess.running = false;
        lastRecordingProcess.running = true;
    }

    function openLastVideo() {
        if (!root.lastRecording?.path) return;
        Qt.openUrlExternally(`file://${root.lastRecording.path}`);
        root.closeOverlay();
    }

    // Opens the folder with the file selected where the file manager supports
    // FileManager1 (Dolphin, Nautilus, Nemo…), the plain folder otherwise.
    function showLastVideoInFolder() {
        if (!root.lastRecording?.path) return;
        Quickshell.execDetached(["bash", "-c",
            'gdbus call --session --dest org.freedesktop.FileManager1 --object-path /org/freedesktop/FileManager1 '
            + '--method org.freedesktop.FileManager1.ShowItems "[\'file://$1\']" "" >/dev/null 2>&1 || xdg-open "$(dirname "$1")"',
            "_", root.lastRecording.path]);
        root.closeOverlay();
    }

    // Same route as the "Recording finished" prompt: LosslessCut when the user
    // chose it, the built-in editor otherwise.
    function editLastVideo() {
        const path = root.lastRecording?.path;
        if (!path) return;
        GlobalStates.videoEditorPopupOpen = false;
        if (Config.options.screenRecord.openInLosslessCut) {
            GlobalStates.launchLosslessCut(path);
        } else {
            GlobalStates.videoEditorPath = path;
            GlobalStates.videoEditorRenderPageOpen = false;
            GlobalStates.videoEditorOpen = true;
        }
        root.closeOverlay();
    }

    Component.onCompleted: refreshLastRecording()
    onSavePathChanged: refreshLastRecording()
    onRecordingChanged: if (!recording) finishedRefresh.restart()

    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            if (GlobalStates.overlayOpen) root.refreshLastRecording();
        }
        // record.sh hands every finished file to the editor prompt: the most
        // reliable moment to know the file is complete.
        function onVideoEditorPathChanged() { root.refreshLastRecording(); }
    }

    // wf-recorder flushes on SIGINT and OBS needs a moment to finalise; reading
    // the folder right as `active` drops would still see the half-written file.
    Timer {
        id: finishedRefresh
        interval: 2500
        onTriggered: root.refreshLastRecording()
    }

    Process {
        id: lastRecordingProcess
        // While recording, the newest file is the one being written, so the
        // second newest is the last finished recording.
        command: ["bash", "-c", `
            dir="$1"; cache="$2"; skip="$3"
            mkdir -p "$cache"
            f=$(find "$dir" -maxdepth 1 -type f \\( -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.webm' -o -iname '*.mov' -o -iname '*.gif' \\) \\
                -printf '%T@\\t%p\\n' 2>/dev/null | sort -nr | sed -n "$((skip + 1))p" | cut -f2-)
            [ -z "$f" ] && { echo '{}'; exit 0; }
            mtime=$(stat -c %Y "$f"); size=$(stat -c %s "$f")
            key=$(printf '%s:%s' "$f" "$mtime" | md5sum | cut -c1-16)
            thumb="$cache/$key.png"
            [ -s "$thumb" ] || ffmpegthumbnailer -i "$f" -o "$thumb" -s 320 -t 20% >/dev/null 2>&1 || rm -f "$thumb"
            ls -1t "$cache"/*.png 2>/dev/null | tail -n +9 | xargs -r rm -f
            dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f" 2>/dev/null)
            jq -nc --arg path "$f" --arg thumb "$([ -s "$thumb" ] && echo "$thumb")" --arg dur "$dur" \\
                --argjson mtime "$mtime" --argjson size "$size" \\
                '{path: $path, thumb: $thumb, duration: ($dur | tonumber? // 0), mtime: $mtime, size: $size}'
        `, "_", root.savePath, root.thumbDir, root.recording ? "1" : "0"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const info = JSON.parse(text.trim() || "{}");
                    root.lastRecording = info?.path ? info : null;
                } catch (error) {
                    root.lastRecording = null;
                }
            }
        }
    }

    ColumnLayout {
        id: contentColumn
        anchors.centerIn: parent
        width: Math.max(implicitWidth, parent.width - 24)
        spacing: 10

        // ── Recording status ─────────────────────────────────────────
        Rectangle {
            id: statusPill
            visible: root.recording || root.starting
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: statusRow.implicitWidth + 24
            implicitHeight: statusRow.implicitHeight + 10
            radius: Appearance.rounding.full
            color: root.paused ? Appearance.colors.colSecondaryContainer : Appearance.colors.colErrorContainer
            Behavior on color { ColorAnimation { duration: Appearance.animation.elementMoveFast.duration } }
            readonly property color ink: root.paused ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnErrorContainer

            RowLayout {
                id: statusRow
                anchors.centerIn: parent
                spacing: 8
                Rectangle {
                    implicitWidth: 10
                    implicitHeight: 10
                    radius: 5
                    color: root.paused ? statusPill.ink : Appearance.colors.colError
                    visible: !root.starting
                    SequentialAnimation on opacity {
                        running: root.recording && !root.paused && GlobalStates.overlayOpen
                        loops: Animation.Infinite
                        onRunningChanged: if (!running) parent.opacity = 1
                        NumberAnimation { to: 0.3; duration: 700; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
                    }
                }
                MaterialSymbol {
                    visible: root.starting
                    text: "hourglass_top"
                    iconSize: Appearance.font.pixelSize.normal
                    color: statusPill.ink
                }
                StyledText {
                    text: root.starting ? Translation.tr("Starting…")
                        : (root.paused ? Translation.tr("Paused") : Translation.tr("Recording"))
                    font.weight: Font.DemiBold
                    color: statusPill.ink
                }
                StyledText {
                    visible: !root.starting
                    text: root.clock(root.elapsed)
                    font.family: Appearance.font.family.numbers
                    font.features: ({ "tnum": 1 })
                    color: statusPill.ink
                }
            }
        }

        // ── Main actions ─────────────────────────────────────────────
        Row {
            Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
            spacing: 10

            BigRecorderButton {
                materialSymbol: "screenshot_region"
                name: Translation.tr("Screenshot region")
                onClicked: {
                    GlobalStates.overlayOpen = false;
                    Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "screenshot"]);
                }
            }

            BigRecorderButton {
                materialSymbol: "photo_camera"
                name: Translation.tr("Screenshot")
                onClicked: {
                    GlobalStates.overlayOpen = false;
                    Quickshell.execDetached(["bash", "-c", "grim - | wl-copy"]);
                }
            }

            // Idle: the two ways to start. Recording: pause/resume and stop,
            // whoever started it (bar, keybind, island or this widget).
            BigRecorderButton {
                visible: !root.recording
                enabled: !root.starting
                materialSymbol: "screen_record"
                name: Translation.tr("Record region")
                onClicked: {
                    GlobalStates.overlayOpen = false;
                    Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "recordWithSound"]);
                }
            }

            BigRecorderButton {
                visible: !root.recording
                enabled: !root.starting
                materialSymbol: "capture"
                name: Translation.tr("Record screen")
                onClicked: {
                    const args = ["--force-record", "--fullscreen"];
                    if (Config.options.screenRecord.recordAudio) args.push("--sound");
                    if (Config.options.screenRecord.recordMic) args.push("--mic");
                    root.runRecordScript(args);
                    root.closeOverlay();
                }
            }

            BigRecorderButton {
                visible: root.recording
                materialSymbol: root.paused ? "play_arrow" : "pause"
                name: root.paused ? Translation.tr("Resume recording") : Translation.tr("Pause recording")
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colRipple: Appearance.colors.colSecondaryContainerActive
                symbolColor: Appearance.colors.colOnSecondaryContainer
                onClicked: root.runRecordScript(["--pause"])
            }

            BigRecorderButton {
                visible: root.recording
                materialSymbol: "stop"
                name: Translation.tr("Stop recording")
                colBackground: Appearance.colors.colError
                colBackgroundHover: ColorUtils.mix(Appearance.colors.colError, Appearance.colors.colOnError, 0.88)
                colRipple: ColorUtils.mix(Appearance.colors.colError, Appearance.colors.colOnError, 0.75)
                symbolColor: Appearance.colors.colOnError
                onClicked: root.runRecordScript([])
            }
        }

        // ── Quick toggles ────────────────────────────────────────────
        // Before a recording they set what the next one starts with; during
        // one they act on it right away.
        RowLayout {
            Layout.fillWidth: true
            Layout.maximumWidth: 4 * 66 + 3 * 10
            Layout.alignment: Qt.AlignHCenter
            spacing: 4

            QuickChip {
                symbol: "keyboard"
                label: Translation.tr("Keys")
                active: root.recording ? KeypressService.recordingEnabled
                    : Config.options.screenRecord.keypress.showWhileRecording
                tooltip: root.recording ? Translation.tr("Show keystrokes on screen now")
                    : Translation.tr("Show keystrokes while recording")
                onClicked: {
                    if (root.recording)
                        KeypressService.toggleForRecording();
                    else
                        Config.options.screenRecord.keypress.showWhileRecording = !Config.options.screenRecord.keypress.showWhileRecording;
                }
            }

            QuickChip {
                symbol: "mouse"
                label: Translation.tr("Clicks")
                active: Config.options.screenRecord.keypress.showMouseButtons
                tooltip: Translation.tr("Include mouse clicks in the keystroke display")
                onClicked: Config.options.screenRecord.keypress.showMouseButtons = !Config.options.screenRecord.keypress.showMouseButtons
            }

            QuickChip {
                visible: LiveDraw.enabled
                symbol: "draw"
                label: Translation.tr("Draw")
                active: LiveDraw.trayOpen
                tooltip: Translation.tr("Draw on screen (closes the overlay)")
                onClicked: {
                    LiveDraw.toggle();
                    root.closeOverlay();
                }
            }

            QuickChip {
                readonly property bool micMuted: Pipewire.defaultAudioSource?.audio?.muted ?? false
                visible: Pipewire.defaultAudioSource !== null
                symbol: micMuted ? "mic_off" : "mic"
                label: Translation.tr("Mic")
                active: !micMuted
                warn: micMuted
                tooltip: micMuted ? Translation.tr("Microphone muted") : Translation.tr("Microphone on")
                onClicked: Audio.toggleMicMute()
            }

            QuickChip {
                symbol: Notifications.silent ? "notifications_off" : "notifications"
                label: Translation.tr("Silent")
                active: Notifications.silent
                tooltip: Translation.tr("Do not disturb: keep notification popups out of the recording")
                onClicked: Notifications.silent = !Notifications.silent
            }

            QuickChip {
                visible: !root.recording
                symbol: "tune"
                label: Translation.tr("Params")
                active: root.paramsExpanded
                tooltip: Translation.tr("Configure recorder provider and encoding parameters")
                onClicked: root.paramsExpanded = !root.paramsExpanded
            }
        }

        // ── Active engine summary bar ────────────────────────────────
        RippleButton {
            visible: !root.recording
            Layout.fillWidth: true
            Layout.maximumWidth: 4 * 66 + 3 * 10
            Layout.alignment: Qt.AlignHCenter
            implicitHeight: engineSummaryRow.implicitHeight + 10
            buttonRadius: Appearance.rounding.normal
            colBackground: root.paramsExpanded ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer3
            colBackgroundHover: root.paramsExpanded ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer3Hover
            colRipple: root.paramsExpanded ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer3Active
            onClicked: root.paramsExpanded = !root.paramsExpanded

            contentItem: RowLayout {
                id: engineSummaryRow
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 6

                MaterialSymbol {
                    text: root.isGsr ? "memory" : (root.isWf ? "radio_button_checked" : "videocam")
                    iconSize: 16
                    color: root.paramsExpanded ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: root.serviceSummary
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Medium
                    color: root.paramsExpanded ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer3
                    elide: Text.ElideRight
                }
                MaterialSymbol {
                    text: root.paramsExpanded ? "expand_less" : "expand_more"
                    iconSize: 18
                    color: root.paramsExpanded ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                }
            }
        }

        // ── Expandable recording parameters drawer ───────────────────
        Rectangle {
            visible: root.paramsExpanded && !root.recording
            Layout.fillWidth: true
            Layout.maximumWidth: 4 * 66 + 3 * 10
            Layout.alignment: Qt.AlignHCenter
            implicitHeight: paramsCol.implicitHeight + 16
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer3

            ColumnLayout {
                id: paramsCol
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: 8
                }
                spacing: 6

                // Provider selector
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    ParamPill {
                        Layout.fillWidth: true
                        label: "wf-rec"
                        active: Config.options.screenRecord.service === "wf-recorder"
                        onClicked: Config.options.screenRecord.service = "wf-recorder"
                    }
                    ParamPill {
                        Layout.fillWidth: true
                        label: "GSR"
                        active: Config.options.screenRecord.service === "gpu-screen-recorder"
                        onClicked: Config.options.screenRecord.service = "gpu-screen-recorder"
                    }
                    ParamPill {
                        Layout.fillWidth: true
                        label: "OBS"
                        active: Config.options.screenRecord.service === "obs"
                        onClicked: Config.options.screenRecord.service = "obs"
                    }
                }

                // Shared video & audio controls (wf-recorder & GSR)
                GridLayout {
                    visible: root.isGsr || root.isWf
                    Layout.fillWidth: true
                    columns: 3
                    columnSpacing: 4
                    rowSpacing: 4

                    ParamPill {
                        Layout.fillWidth: true
                        label: Translation.tr("Audio")
                        symbol: Config.options.screenRecord.recordAudio ? "volume_up" : "volume_off"
                        active: Config.options.screenRecord.recordAudio
                        onClicked: Config.options.screenRecord.recordAudio = !Config.options.screenRecord.recordAudio
                    }
                    ParamPill {
                        Layout.fillWidth: true
                        label: Translation.tr("Mic")
                        symbol: Config.options.screenRecord.recordMic ? "mic" : "mic_off"
                        active: Config.options.screenRecord.recordMic
                        onClicked: Config.options.screenRecord.recordMic = !Config.options.screenRecord.recordMic
                    }
                    ParamPill {
                        Layout.fillWidth: true
                        label: Translation.tr("GPU")
                        symbol: "bolt"
                        active: Config.options.screenRecord.useGpu
                        onClicked: Config.options.screenRecord.useGpu = !Config.options.screenRecord.useGpu
                    }

                    ParamPill {
                        Layout.fillWidth: true
                        label: (Config.options.screenRecord.format || "mp4").toUpperCase()
                        tooltip: Translation.tr("Container format")
                        onClicked: {
                            const fmts = root.isGsr ? ["mp4", "mkv", "webm", "flv"] : ["mp4", "mkv", "webm", "gif"];
                            Config.options.screenRecord.format = root.cycleValue(Config.options.screenRecord.format, fmts);
                        }
                    }
                    ParamPill {
                        Layout.fillWidth: true
                        label: `${Config.options.screenRecord.framerate} FPS`
                        tooltip: Translation.tr("Target frame rate")
                        onClicked: {
                            const rates = root.isGsr ? [30, 60, 120, 144] : [30, 60, 120];
                            Config.options.screenRecord.framerate = root.cycleValue(Config.options.screenRecord.framerate, rates);
                        }
                    }
                    ParamPill {
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.resolution === "native" ? Translation.tr("Native") : Config.options.screenRecord.resolution
                        tooltip: Translation.tr("Output resolution")
                        onClicked: {
                            const res = ["native", "2160p", "1440p", "1080p", "720p", "480p"];
                            Config.options.screenRecord.resolution = root.cycleValue(Config.options.screenRecord.resolution, res);
                        }
                    }

                    // wf-recorder specific row
                    ParamPill {
                        visible: root.isWf
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.quality
                        tooltip: Translation.tr("Encoding quality")
                        onClicked: Config.options.screenRecord.quality = root.cycleValue(Config.options.screenRecord.quality, ["low", "balanced", "high"])
                    }
                    ParamPill {
                        visible: root.isWf
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.frameSync.toUpperCase()
                        tooltip: Translation.tr("Frame timing (CFR / VFR)")
                        onClicked: Config.options.screenRecord.frameSync = root.cycleValue(Config.options.screenRecord.frameSync, ["cfr", "vfr"])
                    }
                    Item { visible: root.isWf; Layout.fillWidth: true }

                    // GPU Screen Recorder specific rows
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.codec.toUpperCase()
                        tooltip: Translation.tr("Video codec (-k)")
                        onClicked: {
                            const codecs = ["auto", "h264", "hevc", "hevc_10bit", "hevc_hdr", "av1", "av1_10bit", "av1_hdr", "vp8", "vp9"];
                            Config.options.screenRecord.gsr.codec = root.cycleValue(Config.options.screenRecord.gsr.codec, codecs);
                        }
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.bitrateMode.toUpperCase()
                        tooltip: Translation.tr("Bitrate mode (-bm)")
                        onClicked: Config.options.screenRecord.gsr.bitrateMode = root.cycleValue(Config.options.screenRecord.gsr.bitrateMode, ["auto", "qp", "vbr", "cbr"])
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.bitrateMode === "cbr"
                            ? `${Math.round(Config.options.screenRecord.gsr.cbrBitrateKbps / 1000)} Mbps`
                            : Config.options.screenRecord.gsr.quality.replace("_", " ")
                        tooltip: Config.options.screenRecord.gsr.bitrateMode === "cbr"
                            ? Translation.tr("Constant bitrate (-q kbps)")
                            : Translation.tr("Quality preset (-q)")
                        onClicked: {
                            if (Config.options.screenRecord.gsr.bitrateMode === "cbr") {
                                Config.options.screenRecord.gsr.cbrBitrateKbps = root.cycleValue(
                                    Config.options.screenRecord.gsr.cbrBitrateKbps, [5000, 10000, 15000, 25000, 40000, 60000]);
                            } else {
                                Config.options.screenRecord.gsr.quality = root.cycleValue(
                                    Config.options.screenRecord.gsr.quality, ["medium", "high", "very_high", "ultra"]);
                            }
                        }
                    }

                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.frameSync.toUpperCase()
                        tooltip: Translation.tr("Frame timing (-fm): cfr / vfr / content")
                        onClicked: Config.options.screenRecord.frameSync = root.cycleValue(Config.options.screenRecord.frameSync, ["cfr", "vfr", "content"])
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Translation.tr("Cursor")
                        active: Config.options.screenRecord.gsr.recordCursor
                        tooltip: Translation.tr("Record mouse cursor (-cursor)")
                        onClicked: Config.options.screenRecord.gsr.recordCursor = !Config.options.screenRecord.gsr.recordCursor
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.colorRange === "full" ? Translation.tr("Full") : Translation.tr("Limited")
                        active: Config.options.screenRecord.gsr.colorRange === "full"
                        tooltip: Translation.tr("Color range (-cr)")
                        onClicked: Config.options.screenRecord.gsr.colorRange = Config.options.screenRecord.gsr.colorRange === "full" ? "limited" : "full"
                    }

                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.pixelFormat.toUpperCase()
                        active: Config.options.screenRecord.gsr.pixelFormat === "yuv444"
                        tooltip: Translation.tr("Pixel format (-pixfmt)")
                        onClicked: Config.options.screenRecord.gsr.pixelFormat = Config.options.screenRecord.gsr.pixelFormat === "yuv444" ? "yuv420" : "yuv444"
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.tune === "quality" ? Translation.tr("Quality") : Translation.tr("Perf")
                        active: Config.options.screenRecord.gsr.tune === "quality"
                        tooltip: Translation.tr("Encoder tune (-tune): performance / quality")
                        onClicked: Config.options.screenRecord.gsr.tune = Config.options.screenRecord.gsr.tune === "quality" ? "performance" : "quality"
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.captureSource === "portal" ? Translation.tr("Portal") : Translation.tr("Direct")
                        active: Config.options.screenRecord.gsr.captureSource === "portal"
                        tooltip: Translation.tr("Capture source (-w): Direct KMS / Wayland Portal")
                        onClicked: Config.options.screenRecord.gsr.captureSource = Config.options.screenRecord.gsr.captureSource === "portal" ? "auto" : "portal"
                    }

                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.audioCodec.toUpperCase()
                        tooltip: Translation.tr("Audio codec (-ac)")
                        onClicked: Config.options.screenRecord.gsr.audioCodec = root.cycleValue(Config.options.screenRecord.gsr.audioCodec, ["opus", "aac", "flac", "mp3"])
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.mergeAudioTracks ? Translation.tr("Merge") : Translation.tr("Split")
                        active: Config.options.screenRecord.gsr.mergeAudioTracks
                        tooltip: Translation.tr("Merge desktop audio and microphone into one track")
                        onClicked: Config.options.screenRecord.gsr.mergeAudioTracks = !Config.options.screenRecord.gsr.mergeAudioTracks
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: `${Config.options.screenRecord.gsr.keyint}s KI`
                        tooltip: Translation.tr("Keyframe interval (-keyint)")
                        onClicked: Config.options.screenRecord.gsr.keyint = root.cycleValue(Config.options.screenRecord.gsr.keyint, [1.0, 2.0, 4.0, 8.0])
                    }

                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.audioBitrate > 0
                            ? `${Config.options.screenRecord.gsr.audioBitrate}k`
                            : Translation.tr("Auto AB")
                        tooltip: Translation.tr("Audio bitrate (-ab kbps)")
                        onClicked: Config.options.screenRecord.gsr.audioBitrate = root.cycleValue(Config.options.screenRecord.gsr.audioBitrate, [0, 128, 192, 256, 320])
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Translation.tr("Low-Pwr")
                        active: Config.options.screenRecord.gsr.lowPower
                        tooltip: Translation.tr("Low-power encoding (-low-power)")
                        onClicked: Config.options.screenRecord.gsr.lowPower = !Config.options.screenRecord.gsr.lowPower
                    }
                    ParamPill {
                        visible: root.isGsr
                        Layout.fillWidth: true
                        label: Config.options.screenRecord.gsr.captureSource === "portal"
                            ? Translation.tr("Token")
                            : Translation.tr("CPU FB")
                        active: Config.options.screenRecord.gsr.captureSource === "portal"
                            ? Config.options.screenRecord.gsr.restorePortalSession
                            : Config.options.screenRecord.gsr.fallbackCpuEncoding
                        tooltip: Config.options.screenRecord.gsr.captureSource === "portal"
                            ? Translation.tr("Restore portal session (-restore-portal-session)")
                            : Translation.tr("Fallback to CPU encoding (-fallback-cpu-encoding)")
                        onClicked: {
                            if (Config.options.screenRecord.gsr.captureSource === "portal") {
                                Config.options.screenRecord.gsr.restorePortalSession = !Config.options.screenRecord.gsr.restorePortalSession;
                            } else {
                                Config.options.screenRecord.gsr.fallbackCpuEncoding = !Config.options.screenRecord.gsr.fallbackCpuEncoding;
                            }
                        }
                    }
                }
            }
        }

        // ── Last recording ───────────────────────────────────────────
        Rectangle {
            visible: root.lastRecording !== null
            Layout.fillWidth: true
            Layout.maximumWidth: 4 * 66 + 3 * 10
            Layout.alignment: Qt.AlignHCenter
            implicitHeight: lastRow.implicitHeight + 16
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer3

            RowLayout {
                id: lastRow
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: 8
                }
                spacing: 10

                // Thumbnail; a click plays the video.
                Rectangle {
                    implicitWidth: 96
                    implicitHeight: 54
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer2
                    clip: true

                    StyledImage {
                        id: thumbImage
                        anchors.fill: parent
                        source: root.lastRecording?.thumb ? `file://${root.lastRecording.thumb}` : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                    }
                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: thumbImage.status !== Image.Ready
                        text: "movie"
                        iconSize: 24
                        color: Appearance.colors.colSubtext
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 3
                        visible: (root.lastRecording?.duration ?? 0) > 0
                        implicitWidth: durationText.implicitWidth + 8
                        implicitHeight: durationText.implicitHeight + 2
                        radius: Appearance.rounding.verysmall
                        color: ColorUtils.transparentize("#000000", 0.35)
                        StyledText {
                            id: durationText
                            anchors.centerIn: parent
                            text: root.clock(root.lastRecording?.duration ?? 0)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: "white"
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openLastVideo()
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Last recording")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: FileUtils.fileNameForPath(root.lastRecording?.path ?? "")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer3
                        elide: Text.ElideMiddle
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: [
                            root.lastRecording ? Qt.formatDateTime(new Date(root.lastRecording.mtime * 1000), "dd/MM HH:mm") : "",
                            root.humanSize(root.lastRecording?.size ?? 0)
                        ].filter(part => part !== "").join(" · ")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        Layout.topMargin: 4
                        spacing: 2
                        SmallActionButton {
                            symbol: "play_arrow"
                            tooltip: Translation.tr("Open video")
                            onClicked: root.openLastVideo()
                        }
                        SmallActionButton {
                            symbol: "folder_open"
                            tooltip: Translation.tr("Show in folder")
                            onClicked: root.showLastVideoInFolder()
                        }
                        SmallActionButton {
                            symbol: "movie_edit"
                            tooltip: Config.options.screenRecord.openInLosslessCut
                                ? Translation.tr("Edit in LosslessCut") : Translation.tr("Edit in video editor")
                            onClicked: root.editLastVideo()
                        }
                    }
                }
            }
        }

        RippleButton {
            visible: root.lastRecording === null
            Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
            Layout.fillWidth: false
            readonly property int fullRadius: Config.options.appearance.sharpMode ? Appearance.rounding.full : height / 2
            buttonRadius: fullRadius
            colBackground: Appearance.colors.colLayer3
            colBackgroundHover: Appearance.colors.colLayer3Hover
            colRipple: Appearance.colors.colLayer3Active
            onClicked: {
                Qt.openUrlExternally(`file://${root.savePath}`);
                root.closeOverlay();
            }
            contentItem: Row {
                anchors.centerIn: parent
                spacing: 6
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "animated_images"
                    iconSize: 20
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("Open recordings folder")
                }
            }
        }
    }

    component BigRecorderButton: RippleButton {
        id: bigButton
        required property string materialSymbol
        required property string name
        property color symbolColor: Appearance.colors.colOnLayer3
        implicitHeight: 66
        implicitWidth: 66
        opacity: enabled ? 1 : 0.5
        readonly property int fullRadius: Config.options.appearance.sharpMode ? Appearance.rounding.full : height / 2
        buttonRadius: fullRadius

        colBackground: Appearance.colors.colLayer3
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colRipple: Appearance.colors.colLayer3Active

        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: bigButton.materialSymbol
            iconSize: 28
            fill: 1
            color: bigButton.symbolColor
        }

        StyledToolTip {
            text: bigButton.name
        }
    }

    component QuickChip: RippleButton {
        id: chip
        required property string symbol
        required property string label
        property bool active: false
        property bool warn: false
        property string tooltip: ""
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: chipColumn.implicitHeight + 14
        implicitWidth: chipColumn.implicitWidth + 8
        buttonRadius: Appearance.rounding.normal
        colBackground: chip.warn ? Appearance.colors.colErrorContainer
            : (chip.active ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer3)
        colBackgroundHover: chip.warn ? Appearance.colors.colErrorContainerHover
            : (chip.active ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer3Hover)
        colRipple: chip.active ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer3Active
        readonly property color ink: chip.warn ? Appearance.colors.colOnErrorContainer
            : (chip.active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer3)

        contentItem: Item {
            ColumnLayout {
                id: chipColumn
                anchors.centerIn: parent
                spacing: 1
                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: chip.symbol
                    iconSize: 20
                    fill: chip.active || chip.warn ? 1 : 0
                    color: chip.ink
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: chip.label
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: chip.ink
                }
            }
        }

        StyledToolTip {
            extraVisibleCondition: chip.tooltip !== ""
            text: chip.tooltip
        }
    }

    component SmallActionButton: RippleButton {
        id: smallButton
        required property string symbol
        property string tooltip: ""
        implicitWidth: 32
        implicitHeight: 32
        buttonRadius: Appearance.rounding.full
        colBackground: "transparent"
        colBackgroundHover: Appearance.colors.colLayer3Hover
        colRipple: Appearance.colors.colLayer3Active
        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: smallButton.symbol
            iconSize: 20
            color: Appearance.colors.colOnLayer3
        }
        StyledToolTip { text: smallButton.tooltip }
    }

    component ParamPill: RippleButton {
        id: pill
        required property string label
        property string symbol: ""
        property bool active: false
        property string tooltip: ""
        implicitHeight: 28
        implicitWidth: pillRow.implicitWidth + 14
        buttonRadius: Appearance.rounding.small
        colBackground: pill.active ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
        colBackgroundHover: pill.active ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
        colRipple: pill.active ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer2Active

        contentItem: RowLayout {
            id: pillRow
            anchors.centerIn: parent
            spacing: 4
            MaterialSymbol {
                visible: pill.symbol !== ""
                text: pill.symbol
                iconSize: 14
                color: pill.active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
            }
            StyledText {
                text: pill.label
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.weight: pill.active ? Font.DemiBold : Font.Normal
                color: pill.active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                elide: Text.ElideRight
            }
        }

        StyledToolTip {
            extraVisibleCondition: pill.tooltip !== ""
            text: pill.tooltip
        }
    }
}
