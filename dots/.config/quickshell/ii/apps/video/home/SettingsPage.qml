pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services
import qs.video
import "../../modules/common/video/VideoShortcuts.js" as Shortcuts

Item {
    id: root

    property var shell: null

    readonly property bool twoColumns: root.width >= 1000
    readonly property real sidePad: root.width < 600 ? 14 : 20
    readonly property string defaultPlayerScript: `${Directories.scriptPath}/video/default_player.py`
    readonly property string buildScript: {
        const override = String(Quickshell.env("II_VIDEO_BUILD_SCRIPT") || "").trim();
        return override.length > 0 ? override : `${Directories.scriptPath}/video/build-mpv-player-plugin.sh`;
    }

    property var playerStatus: null
    property string currentPlayerDisplayName: ""
    property var pluginStatus: null
    property string cacheInfoText: ""
    property string buildLog: ""
    property string buildLastLine: ""
    property bool buildRunning: false
    property bool manualBuildAttempted: false
    property bool confirmClearHistory: false
    property bool hasHybridGpu: false
    property bool _sectionsEntered: false

    Component.onCompleted: {
        VideoEngineSetup.ensure();
        root._refreshSystemInfo();
        root._detectHybridGpu();
        if (VideoStyle.reducedMotion) {
            root._sectionsEntered = true;
        } else {
            Qt.callLater(function () { root._sectionsEntered = true; });
        }
    }

    function _detectHybridGpu(): void {
        if (gpuDetectProc.running)
            return;
        const script = "import os, sys\nsysfs = os.environ.get('II_VIDEO_SYSFS_ROOT') or '/sys'\ndrm = os.path.join(sysfs, 'class', 'drm')\nhas_nv = False\nhas_ig = False\nif os.path.isdir(drm):\n  for name in os.listdir(drm):\n    if not name.startswith('renderD'):\n      continue\n    vp = os.path.join(drm, name, 'device', 'vendor')\n    try:\n      v = open(vp, 'r', encoding='utf-8').read().strip().lower()\n    except OSError:\n      continue\n    if v == '0x10de': has_nv = True\n    elif v in ('0x8086', '0x1002'): has_ig = True\nprint('1' if (has_nv and has_ig) else '0')\n";
        gpuDetectProc.command = ["python3", "-c", script];
        gpuDetectProc.running = true;
    }

    function _refreshSystemInfo(): void {
        if (!defaultProc.running) {
            defaultProc.command = ["python3", root.defaultPlayerScript, "status"];
            defaultProc.running = true;
        }
        if (!pluginStatusProc.running) {
            pluginStatusProc.command = ["bash", root.buildScript, "--status"];
            pluginStatusProc.running = true;
        }
        root._measureCache();
    }

    function _runDefaultCmd(args: var): void {
        if (defaultProc.running)
            return;
        defaultProc.command = ["python3", root.defaultPlayerScript].concat(args);
        defaultProc.running = true;
    }

    function _resolveDesktopName(desktopId: string): void {
        if (!desktopId || desktopNameProc.running)
            return;
        const script = [
            "import os, sys, locale",
            "did = sys.argv[1]",
            "dirs = [os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share')] + (os.environ.get('XDG_DATA_DIRS') or '/usr/local/share:/usr/share').split(':')",
            "lang = (os.environ.get('LC_MESSAGES') or os.environ.get('LANG') or '').split('.')[0]",
            "short = lang.split('_')[0] if '_' in lang else ''",
            "for d in dirs:",
            "  p = os.path.join(d, 'applications', did)",
            "  if not os.path.isfile(p): continue",
            "  in_de = False; vals = {}",
            "  for raw in open(p, encoding='utf-8', errors='replace'):",
            "    s = raw.strip()",
            "    if s.startswith('[') and s.endswith(']'): in_de = (s == '[Desktop Entry]'); continue",
            "    if in_de and '=' in s:",
            "      k, v = s.split('=', 1); vals.setdefault(k.strip(), v.strip())",
            "  for k in (f'Name[{lang}]', f'Name[{short}]', 'Name'):",
            "    if k and vals.get(k): print(vals[k]); sys.exit(0)",
            "print(did[:-8] if did.endswith('.desktop') else did)"
        ].join("\n");
        desktopNameProc.command = ["python3", "-c", script, desktopId];
        desktopNameProc.running = true;
    }

    VideoAudioOutputs {
        id: audioNames
        active: String(VideoStore.opt("audioDevice") || "auto") !== "auto"
    }

    function _measureCache(): void {
        if (cacheSizeProc.running)
            return;
        const script = "import os, re\nd = os.path.join(os.environ.get('XDG_CACHE_HOME') or os.path.expanduser('~/.cache'), 'quickshell', 'gallery_thumbs')\npat = re.compile(r'^[0-9a-f]{40}\\.jpg(\\.meta)?$')\ntotal = 0\ncnt = 0\nif os.path.isdir(d):\n  for e in os.scandir(d):\n    if pat.match(e.name) and e.is_file(follow_symlinks=False):\n      total += e.stat(follow_symlinks=False).st_size\n      cnt += 1\nprint(f'{total}|{cnt}')\n";
        cacheSizeProc.command = ["python3", "-c", script];
        cacheSizeProc.running = true;
    }

    function _startPluginBuild(): void {
        if (pluginBuildProc.running)
            return;
        root.manualBuildAttempted = true;
        root.buildLog = "";
        root.buildLastLine = Translation.tr("Starting build...");
        root.buildRunning = true;
        pluginBuildProc.command = ["bash", root.buildScript];
        pluginBuildProc.running = true;
    }

    readonly property bool _mpvMissing: VideoEngineSetup.mpvAvailable === false

    readonly property string _installRowCommand: root.manualBuildAttempted
        ? String((root.pluginStatus && root.pluginStatus.installCommand) || "")
        : String(VideoEngineSetup.mpvInstallCommand || "")

    readonly property bool _showInstallCommand: root.manualBuildAttempted
        ? Boolean(root.pluginStatus && root.pluginStatus.installCommand)
        : Boolean(root._mpvMissing && VideoEngineSetup.mpvInstallCommand)

    readonly property bool _engineFeaturesAvailable: VideoEngineSetup.state === "ready" && String(VideoStore.opt("backend")) !== "qt"

    function _engineErrorText(code: string): string {
        switch (code) {
        case "offline":
            return Translation.tr("No internet connection.");
        case "no_release":
            return Translation.tr("Not available for this system yet.");
        case "incompatible":
            return Translation.tr("This computer is not compatible with the prebuilt engine.");
        case "no_mpv":
            return Translation.tr("mpv library (libmpv) is not installed.");
        case "checksum":
            return Translation.tr("The download could not be verified.");
        case "no_curl":
            return Translation.tr("A download tool (curl) is required.");
        case "arch":
            return Translation.tr("Not available for this computer's processor.");
        default:
            return Translation.tr("Could not install the video engine.");
        }
    }

    function _engineStatusDesc(): string {
        if (VideoEngineSetup.state === "checking" || VideoEngineSetup.state === "unknown")
            return Translation.tr("Checking…");
        if (VideoEngineSetup.state === "installing")
            return Translation.tr("Downloading the video engine…");
        if (VideoEngineSetup.state === "ready") {
            const base = VideoEngineSetup.origin === "built"
                ? Translation.tr("Ready · built on this computer")
                : Translation.tr("Ready · installed automatically");
            return VideoEngineSetup.needsRestart
                ? `${base} · ${Translation.tr("Restart the app to use it")}`
                : base;
        }
        const reason = root._engineErrorText(VideoEngineSetup.error);
        return (root._mpvMissing && VideoEngineSetup.error !== "no_mpv")
            ? `${reason} ${Translation.tr("mpv is not installed.")}`
            : reason;
    }

    // Inline small reusable controls
    component ChoiceChips: Flow {
        id: cc
        property var options: [] // [{id, label}]
        property string value: ""
        signal picked(string id)
        spacing: 4

        Repeater {
            model: (cc.options && cc.options.length) ? cc.options.length : 0
            HomePillButton {
                required property int index
                readonly property var opt: cc.options[index]
                readonly property bool selected: String(opt.id) === String(cc.value)
                implicitHeight: 32
                sidePad: 12
                pixelSize: 12
                kind: selected ? "tonal" : "field"
                morphOnPress: selected
                label: opt.label
                onClicked: cc.picked(String(opt.id))
            }
        }
    }

    component StepControl: Row {
        id: sc
        property real value: 0
        property real step: 1
        property real minVal: 0
        property real maxVal: 100
        property string suffix: ""
        property int decimals: 0
        signal stepped(real nextVal)
        spacing: 4

        VideoIconButton {
            size: 30
            iconName: "remove"
            iconSize: 16
            kind: "tonal"
            onClicked: {
                const n = Math.max(sc.minVal, Math.round((sc.value - sc.step) * Math.pow(10, sc.decimals)) / Math.pow(10, sc.decimals));
                sc.stepped(n);
            }
        }
        StyledText {
            width: 48
            height: 30
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            text: (sc.decimals > 0 ? Number(sc.value).toFixed(sc.decimals) : String(Math.round(sc.value))) + sc.suffix
            font.family: VideoStyle.family
            font.pixelSize: 13
            font.variableAxes: VideoStyle.axesDigits
            color: VideoStyle.colText
        }
        VideoIconButton {
            size: 30
            iconName: "add"
            iconSize: 16
            kind: "tonal"
            onClicked: {
                const n = Math.min(sc.maxVal, Math.round((sc.value + sc.step) * Math.pow(10, sc.decimals)) / Math.pow(10, sc.decimals));
                sc.stepped(n);
            }
        }
    }

    component TextOptionField: Rectangle {
        id: tof
        property string text: ""
        property string placeholder: ""
        signal edited(string val)
        implicitWidth: 150
        implicitHeight: 34
        radius: VideoStyle.radiusSmall
        color: VideoStyle.colField

        TextInput {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            text: tof.text
            color: VideoStyle.colText
            font.family: VideoStyle.family
            font.pixelSize: 13
            font.variableAxes: VideoStyle.axesText
            clip: true
            onEditingFinished: tof.edited(text.trim())

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: !parent.text
                text: tof.placeholder
                font.family: VideoStyle.family
                font.pixelSize: 12
                font.variableAxes: VideoStyle.axesText
                color: VideoStyle.colSubtext
            }
        }
    }

    Flickable {
        id: scroller
        anchors.fill: parent
        contentWidth: width
        contentHeight: outerCol.implicitHeight + root.sidePad * 2 + 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
            id: outerCol
            x: root.sidePad
            y: root.sidePad
            width: Math.max(0, scroller.width - root.sidePad * 2)
            spacing: 20

            StyledText {
                width: parent.width
                text: Translation.tr("Settings")
                font.family: Appearance.font.family.title
                font.pixelSize: 22
                font.variableAxes: VideoStyle.axesTitle
                color: VideoStyle.colText
            }

            // Explicit positioning avoids GridLayout collapsing to 0 height/width below 1000 px.
            Item {
                id: columnsWrap
                width: outerCol.width
                readonly property real gap: 20
                readonly property real colW: root.twoColumns ? Math.floor((width - gap) / 2) : width
                height: root.twoColumns
                    ? Math.max(leftCol.implicitHeight, rightCol.implicitHeight)
                    : (leftCol.implicitHeight + gap + rightCol.implicitHeight)

                Column {
                    id: leftCol
                    x: 0
                    y: 0
                    width: columnsWrap.colW
                    spacing: 20
                    opacity: (root._sectionsEntered || VideoStyle.reducedMotion) ? 1.0 : 0.0
                    transform: Translate {
                        y: (root._sectionsEntered || VideoStyle.reducedMotion) ? 0 : 14
                        Behavior on y {
                            enabled: !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationEnter
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveEnter
                            }
                        }
                    }
                    Behavior on opacity {
                        enabled: !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationEnter
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveEnter
                        }
                    }

                    SettingsSection {
                        width: leftCol.width
                        title: Translation.tr("General")
                        iconName: "tune"
                        shape: MaterialShape.Shape.Cookie7Sided

                        SettingsRow {
                            first: true
                            title: Translation.tr("Resume playback")
                            ChoiceChips {
                                value: String(VideoStore.opt("resume"))
                                options: [
                                    { id: "always", label: Translation.tr("Always") },
                                    { id: "ask", label: Translation.tr("Ask") },
                                    { id: "never", label: Translation.tr("Never") }
                                ]
                                onPicked: id => VideoStore.set("resume", id)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Open in fullscreen")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("openFullscreen"))
                                onToggled: VideoStore.set("openFullscreen", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Load folder siblings")
                            description: Translation.tr("Add neighbouring videos to the queue when opening one file.")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("siblings"))
                                onToggled: VideoStore.set("siblings", checked)
                            }
                        }
                        SettingsRow {
                            last: true
                            title: Translation.tr("Expanded navigation rail")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("railOpen"))
                                onToggled: VideoStore.set("railOpen", checked)
                            }
                        }
                    }

                    SettingsSection {
                        width: leftCol.width
                        title: Translation.tr("Playback")
                        iconName: "play_circle"
                        shape: MaterialShape.Shape.Cookie9Sided

                        SettingsRow {
                            first: true
                            title: Translation.tr("Default speed")
                            StepControl {
                                value: Number(VideoStore.opt("speed"))
                                step: 0.25
                                minVal: 0.25
                                maxVal: 4.0
                                decimals: 2
                                suffix: "×"
                                onStepped: v => VideoStore.set("speed", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Remember speed")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("rememberSpeed"))
                                onToggled: VideoStore.set("rememberSpeed", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Short seek")
                            StepControl {
                                value: Number(VideoStore.opt("seekShort"))
                                step: 1
                                minVal: 1
                                maxVal: 60
                                suffix: "s"
                                onStepped: v => VideoStore.set("seekShort", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Long seek")
                            StepControl {
                                value: Number(VideoStore.opt("seekLong"))
                                step: 5
                                minVal: 5
                                maxVal: 300
                                suffix: "s"
                                onStepped: v => VideoStore.set("seekLong", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Button skip")
                            StepControl {
                                value: Number(VideoStore.opt("seekButton"))
                                step: 5
                                minVal: 1
                                maxVal: 120
                                suffix: "s"
                                onStepped: v => VideoStore.set("seekButton", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("At the end of a video")
                            ChoiceChips {
                                value: String(VideoStore.opt("atEnd"))
                                options: [
                                    { id: "stop", label: Translation.tr("Stop") },
                                    { id: "next", label: Translation.tr("Play next") },
                                    { id: "close", label: Translation.tr("Close player") }
                                ]
                                onPicked: id => VideoStore.set("atEnd", id)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Loop queue")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("loopQueue"))
                                onToggled: VideoStore.set("loopQueue", checked)
                            }
                        }
                        SettingsRow {
                            last: true
                            title: Translation.tr("Shuffle")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("shuffle"))
                                onToggled: VideoStore.set("shuffle", checked)
                            }
                        }
                    }

                    SettingsSection {
                        width: leftCol.width
                        title: Translation.tr("Video")
                        iconName: "movie"
                        shape: MaterialShape.Shape.Flower

                        SettingsRow {
                            first: true
                            title: Translation.tr("Hardware decoding")
                            ChoiceChips {
                                value: String(VideoStore.opt("hwdec"))
                                options: [
                                    { id: "auto", label: Translation.tr("Auto") },
                                    { id: "no", label: Translation.tr("Off") }
                                ]
                                onPicked: id => VideoStore.set("hwdec", id)
                            }
                        }
                        SettingsRow {
                            visible: root.hasHybridGpu
                            title: Translation.tr("Use the integrated GPU")
                            description: Translation.tr("Saves memory on laptops with two GPUs; takes effect next time the app opens.")
                            StyledSwitch {
                                checked: String(VideoStore.opt("gpu")) !== "system"
                                onToggled: VideoStore.set("gpu", checked ? "auto" : "system")
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Quality")
                            ChoiceChips {
                                value: String(VideoStore.opt("quality"))
                                options: [
                                    { id: "high", label: Translation.tr("High") },
                                    { id: "fast", label: Translation.tr("Battery saver") }
                                ]
                                onPicked: id => VideoStore.set("quality", id)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Scaling")
                            ChoiceChips {
                                value: String(VideoStore.opt("fillMode"))
                                options: [
                                    { id: "fit", label: Translation.tr("Fit") },
                                    { id: "fill", label: Translation.tr("Fill") },
                                    { id: "stretch", label: Translation.tr("Stretch") },
                                    { id: "original", label: "1:1" }
                                ]
                                onPicked: id => VideoStore.set("fillMode", id)
                            }
                        }
                        SettingsRow {
                            last: true
                            title: Translation.tr("Engine backend")
                            ChoiceChips {
                                value: String(VideoStore.opt("backend"))
                                options: [
                                    { id: "auto", label: Translation.tr("Auto (libmpv)") },
                                    { id: "qt", label: "Qt" }
                                ]
                                onPicked: id => VideoStore.set("backend", id)
                            }
                        }
                    }

                    SettingsSection {
                        width: leftCol.width
                        title: Translation.tr("Audio")
                        iconName: "volume_up"
                        shape: MaterialShape.Shape.Cookie6Sided

                        SettingsRow {
                            first: true
                            title: Translation.tr("Default volume")
                            StepControl {
                                value: Number(VideoStore.opt("volume"))
                                step: 5
                                minVal: 0
                                maxVal: VideoStore.opt("boost") ? 150 : 100
                                suffix: "%"
                                onStepped: v => VideoStore.set("volume", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Remember volume")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("rememberVolume"))
                                onToggled: VideoStore.set("rememberVolume", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Normalize loudness")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("normalize"))
                                onToggled: VideoStore.set("normalize", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Volume boost (150%)")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("boost"))
                                onToggled: VideoStore.set("boost", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Preferred language")
                            description: Translation.tr("ISO codes, e.g. pt, en, ja")
                            TextOptionField {
                                text: String(VideoStore.opt("audioLang") || "")
                                placeholder: "pt, en, ja"
                                onEdited: v => VideoStore.set("audioLang", v)
                            }
                        }
                        SettingsRow {
                            last: true
                            title: Translation.tr("Audio device")
                            description: Translation.tr("Can be changed in the player")

                            StyledText {
                                text: audioNames.labelFor(String(VideoStore.opt("audioDevice") || "auto"))
                                font.family: VideoStyle.family
                                font.pixelSize: 13
                                font.variableAxes: VideoStyle.axesStrong
                                color: VideoStyle.colSubtext
                            }
                        }
                    }
                }

                Column {
                    id: rightCol
                    x: root.twoColumns ? (columnsWrap.colW + columnsWrap.gap) : 0
                    y: root.twoColumns ? 0 : (leftCol.implicitHeight + columnsWrap.gap)
                    width: columnsWrap.colW
                    spacing: 20
                    opacity: (root._sectionsEntered || VideoStyle.reducedMotion) ? 1.0 : 0.0
                    transform: Translate {
                        y: (root._sectionsEntered || VideoStyle.reducedMotion) ? 0 : 20
                        Behavior on y {
                            enabled: !VideoStyle.reducedMotion
                            NumberAnimation {
                                duration: VideoStyle.durationEnter + 45
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: VideoStyle.curveEnter
                            }
                        }
                    }
                    Behavior on opacity {
                        enabled: !VideoStyle.reducedMotion
                        NumberAnimation {
                            duration: VideoStyle.durationEnter + 45
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: VideoStyle.curveEnter
                        }
                    }

                    SettingsSection {
                        width: rightCol.width
                        title: Translation.tr("Subtitles")
                        iconName: "subtitles"
                        shape: MaterialShape.Shape.Clover4Leaf

                        SettingsRow {
                            first: true
                            title: Translation.tr("Auto-load matching subtitles")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("subAuto"))
                                onToggled: VideoStore.set("subAuto", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Preferred language")
                            description: Translation.tr("ISO codes, e.g. pt, en, ja")
                            TextOptionField {
                                text: String(VideoStore.opt("subLang") || "")
                                placeholder: "pt, en, ja"
                                onEdited: v => VideoStore.set("subLang", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Scale")
                            StepControl {
                                value: Number(VideoStore.opt("subScale"))
                                step: 0.1
                                minVal: 0.25
                                maxVal: 4
                                decimals: 1
                                suffix: "×"
                                onStepped: v => VideoStore.set("subScale", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Outline")
                            StepControl {
                                value: Number(VideoStore.opt("subOutline"))
                                step: 0.5
                                minVal: 0
                                maxVal: 10
                                decimals: 1
                                suffix: "px"
                                onStepped: v => VideoStore.set("subOutline", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Position")
                            StepControl {
                                value: Number(VideoStore.opt("subPosition"))
                                step: 5
                                minVal: 0
                                maxVal: 100
                                suffix: "%"
                                onStepped: v => VideoStore.set("subPosition", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Font")
                            TextOptionField {
                                text: String(VideoStore.opt("subFont") || "")
                                placeholder: Translation.tr("Default")
                                onEdited: v => VideoStore.set("subFont", v)
                            }
                        }
                        SettingsRow {
                            last: true
                            title: Translation.tr("Keep ASS styling")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("subKeepAss"))
                                onToggled: VideoStore.set("subKeepAss", checked)
                            }
                        }
                    }

                    SettingsSection {
                        width: rightCol.width
                        title: Translation.tr("Interface")
                        iconName: "dashboard"
                        shape: MaterialShape.Shape.SoftBurst

                        SettingsRow {
                            first: true
                            title: Translation.tr("Auto-hide controls")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("hideControls"))
                                onToggled: VideoStore.set("hideControls", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Hide delay")
                            StepControl {
                                value: Number(VideoStore.opt("hideDelay")) / 1000
                                step: 0.5
                                minVal: 0.5
                                maxVal: 15
                                decimals: 1
                                suffix: "s"
                                onStepped: v => VideoStore.set("hideDelay", Math.round(v * 1000))
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Progress bar style")
                            ChoiceChips {
                                value: String(VideoStore.opt("progressStyle"))
                                options: [
                                    { id: "wavy", label: Translation.tr("Wavy") },
                                    { id: "flat", label: Translation.tr("Flat") }
                                ]
                                onPicked: id => VideoStore.set("progressStyle", id)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Seek preview thumbnails")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("seekPreview"))
                                onToggled: VideoStore.set("seekPreview", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Click video to pause")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("clickPauses"))
                                onToggled: VideoStore.set("clickPauses", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Scroll wheel changes volume")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("wheelVolume"))
                                onToggled: VideoStore.set("wheelVolume", checked)
                            }
                        }
                        SettingsRow {
                            last: true
                            title: Translation.tr("Show remaining time")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("showRemaining"))
                                onToggled: VideoStore.set("showRemaining", checked)
                            }
                        }
                    }

                    SettingsSection {
                        width: rightCol.width
                        title: Translation.tr("Library & privacy")
                        iconName: "folder_managed"
                        shape: MaterialShape.Shape.Cookie12Sided

                        SettingsRow {
                            first: true
                            title: Translation.tr("Watched folders")
                            description: {
                                const list = VideoStore.opt("folders") || [];
                                return list.length > 0 ? list.join(", ") : Translation.tr("Default Videos folder");
                            }
                            HomePillButton {
                                implicitHeight: 34
                                kind: "tonal"
                                label: Translation.tr("Add folder")
                                onClicked: if (root.shell) root.shell.addFolder()
                            }
                        }

                        Repeater {
                            model: (VideoStore.opt("folders") || []).length
                            SettingsRow {
                                id: folderOptRow
                                required property int index
                                readonly property string fPath: (VideoStore.opt("folders") || [])[index] || ""
                                property bool _rowIn: false
                                title: fPath
                                opacity: (_rowIn || VideoStyle.reducedMotion) ? 1.0 : 0.0
                                transform: Translate {
                                    x: (folderOptRow._rowIn || VideoStyle.reducedMotion) ? 0 : -10
                                    Behavior on x {
                                        enabled: !VideoStyle.reducedMotion
                                        NumberAnimation {
                                            duration: VideoStyle.durationDefault
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: VideoStyle.curveDefault
                                        }
                                    }
                                }
                                Behavior on opacity {
                                    enabled: !VideoStyle.reducedMotion
                                    NumberAnimation {
                                        duration: VideoStyle.durationFast
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: VideoStyle.curveFast
                                    }
                                }
                                Component.onCompleted: Qt.callLater(function () { folderOptRow._rowIn = true; })
                                VideoIconButton {
                                    size: 30
                                    iconName: "close"
                                    iconSize: 16
                                    tooltipText: Translation.tr("Remove folder")
                                    onClicked: {
                                        const next = (VideoStore.opt("folders") || []).slice();
                                        next.splice(index, 1);
                                        VideoStore.set("folders", next);
                                        VideoLibrary.scan(true);
                                    }
                                }
                            }
                        }

                        SettingsRow {
                            title: Translation.tr("Private mode")
                            description: Translation.tr("Do not record playback history or preferences.")
                            StyledSwitch {
                                checked: Boolean(VideoStore.opt("privateMode"))
                                onToggled: VideoStore.set("privateMode", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Thumbnail cache limit")
                            StepControl {
                                value: Number(VideoStore.opt("thumbCacheMB"))
                                step: 50
                                minVal: 20
                                maxVal: 2000
                                suffix: " MB"
                                onStepped: v => VideoStore.set("thumbCacheMB", v)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Clear thumbnail cache")
                            description: root.cacheInfoText || Translation.tr("Shared with Gallery.")
                            HomePillButton {
                                implicitHeight: 34
                                kind: "tonal"
                                label: Translation.tr("Clear")
                                onClicked: VideoLibrary.clearCache()
                            }
                        }
                        SettingsRow {
                            last: true
                            title: Translation.tr("Playback history")
                            Row {
                                spacing: 6
                                HomePillButton {
                                    visible: !root.confirmClearHistory
                                    implicitHeight: 34
                                    kind: "danger"
                                    label: Translation.tr("Clear")
                                    onClicked: root.confirmClearHistory = true
                                }
                                HomePillButton {
                                    visible: root.confirmClearHistory
                                    implicitHeight: 34
                                    kind: "tonal"
                                    label: Translation.tr("Cancel")
                                    onClicked: root.confirmClearHistory = false
                                }
                                HomePillButton {
                                    visible: root.confirmClearHistory
                                    implicitHeight: 34
                                    kind: "danger"
                                    label: Translation.tr("Confirm")
                                    onClicked: {
                                        VideoStore.clearHistory();
                                        root.confirmClearHistory = false;
                                        VideoStore.toast(Translation.tr("History cleared"), "history", "", null);
                                    }
                                }
                            }
                        }
                    }

                    SettingsSection {
                        width: rightCol.width
                        title: Translation.tr("System")
                        iconName: "settings_applications"
                        shape: MaterialShape.Shape.Sunny

                        SettingsRow {
                            first: true
                            title: Translation.tr("Default video player")
                            description: {
                                if (!root.playerStatus)
                                    return Translation.tr("Checking...");
                                if (root.playerStatus.owner === "video")
                                    return "ii Video";
                                if (root.playerStatus.owner === "gallery")
                                    return "ii Gallery";
                                return root.currentPlayerDisplayName || root.playerStatus.current || Translation.tr("Not set");
                            }
                            ChoiceChips {
                                value: root.playerStatus
                                    ? (root.playerStatus.owner === "other" ? String(root.playerStatus.current || "other") : String(root.playerStatus.owner || ""))
                                    : ""
                                options: {
                                    const out = [
                                        { id: "video", label: "ii Video" },
                                        { id: "gallery", label: "Gallery" }
                                    ];
                                    if (root.playerStatus && root.playerStatus.owner === "other" && root.playerStatus.current) {
                                        out.push({
                                            id: String(root.playerStatus.current),
                                            label: root.currentPlayerDisplayName || String(root.playerStatus.current)
                                        });
                                    }
                                    return out;
                                }
                                onPicked: id => {
                                    if (id === "video" || id === "gallery")
                                        root._runDefaultCmd(["enable", id]);
                                }
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Show in \"Open with\"")
                            StyledSwitch {
                                checked: Boolean(root.playerStatus && root.playerStatus.video && root.playerStatus.video.desktopInstalled)
                                onToggled: root._runDefaultCmd([checked ? "install-entry" : "remove-entry"])
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Media controls (MPRIS)")
                            description: root._engineFeaturesAvailable ? "" : Translation.tr("Requires the video engine.")
                            StyledSwitch {
                                enabled: root._engineFeaturesAvailable
                                opacity: enabled ? 1.0 : 0.45
                                checked: root._engineFeaturesAvailable && Boolean(VideoStore.opt("mpris"))
                                onToggled: VideoStore.set("mpris", checked)
                            }
                        }
                        SettingsRow {
                            title: Translation.tr("Keep screen awake while playing")
                            description: root._engineFeaturesAvailable ? "" : Translation.tr("Requires the video engine.")
                            StyledSwitch {
                                enabled: root._engineFeaturesAvailable
                                opacity: enabled ? 1.0 : 0.45
                                checked: root._engineFeaturesAvailable && Boolean(VideoStore.opt("inhibitIdle"))
                                onToggled: VideoStore.set("inhibitIdle", checked)
                            }
                        }
                        SettingsRow {
                            id: engineRow
                            title: Translation.tr("Video engine")
                            description: root._engineStatusDesc()
                            HomePillButton {
                                visible: VideoEngineSetup.state === "unavailable"
                                implicitHeight: 34
                                kind: "primary"
                                label: Translation.tr("Try again")
                                onClicked: VideoEngineSetup.retry()
                            }
                            MaterialLoadingIndicator {
                                visible: VideoEngineSetup.state === "checking" || VideoEngineSetup.state === "installing"
                                implicitSize: 24
                                loading: visible
                            }
                        }
                        SettingsRow {
                            visible: root._showInstallCommand
                            title: root.manualBuildAttempted
                                ? Translation.tr("Install missing packages")
                                : Translation.tr("Install mpv")
                            description: root._installRowCommand
                            HomePillButton {
                                implicitHeight: 34
                                kind: "tonal"
                                iconName: "content_copy"
                                label: Translation.tr("Copy")
                                onClicked: {
                                    if (root._installRowCommand) {
                                        Quickshell.clipboardText = root._installRowCommand;
                                        VideoStore.toast(Translation.tr("Command copied"), "content_copy", "", null);
                                    }
                                }
                            }
                        }
                        SettingsRow {
                            id: rebuildRow
                            last: !root.buildRunning && root.buildLastLine.length === 0
                            title: Translation.tr("Rebuild manually")
                            description: Translation.tr("Compiles the engine on this computer. Not needed in normal use.")
                            HomePillButton {
                                implicitHeight: 34
                                kind: "tonal"
                                enabled: !root.buildRunning && VideoEngineSetup.state !== "installing"
                                label: root.buildRunning
                                    ? Translation.tr("Building...")
                                    : Translation.tr("Rebuild")
                                onClicked: root._startPluginBuild()
                            }
                        }
                        SettingsRow {
                            visible: root.buildRunning || root.buildLastLine.length > 0
                            last: true
                            title: Translation.tr("Build log")
                            description: root.buildLastLine
                        }
                    }
                }
            }

            // Keyboard shortcuts reference grouped by category
            Column {
                id: shortcutsWrap
                width: outerCol.width
                spacing: 12

                readonly property var groups: Shortcuts.list()
                readonly property int half: Math.ceil(groups.length / 2)

                Row {
                    spacing: 10
                    MaterialShapeWrappedMaterialSymbol {
                        shape: MaterialShape.Shape.Cookie7Sided
                        text: "keyboard"
                        iconSize: 18
                        padding: 8
                        color: VideoStyle.colPrimaryContainer
                        colSymbol: VideoStyle.colOnPrimaryContainer
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Keyboard shortcuts")
                        font.family: Appearance.font.family.title
                        font.pixelSize: 17
                        font.variableAxes: VideoStyle.axesTitle
                        color: VideoStyle.colText
                    }
                }

                Item {
                    id: shortcutCols
                    width: shortcutsWrap.width
                    readonly property real gap: 20
                    readonly property real colW: root.twoColumns ? Math.floor((width - gap) / 2) : width
                    height: root.twoColumns
                        ? Math.max(scLeftCol.implicitHeight, scRightCol.implicitHeight)
                        : (scLeftCol.implicitHeight + gap + scRightCol.implicitHeight)

                    component ShortcutGroupCard: Column {
                        id: sgc
                        property var groupData: null
                        readonly property var items: (groupData && groupData.items) ? groupData.items : []
                        spacing: 4

                        StyledText {
                            leftPadding: 6
                            text: sgc.groupData ? Translation.tr(sgc.groupData.title) : ""
                            font.family: VideoStyle.family
                            font.pixelSize: 12
                            font.variableAxes: VideoStyle.axesStrong
                            color: VideoStyle.colPrimary
                        }

                        Repeater {
                            model: sgc.items.length
                            Rectangle {
                                required property int index
                                readonly property var entry: sgc.items[index]
                                readonly property bool isFirst: index === 0
                                readonly property bool isLast: index === sgc.items.length - 1
                                width: sgc.width
                                height: 38
                                color: Appearance.colors.colLayer2
                                topLeftRadius: isFirst ? (VideoStyle.roundingScale === 0 ? 0 : VideoStyle.radiusLarge) : (VideoStyle.roundingScale === 0 ? 0 : 6)
                                topRightRadius: isFirst ? (VideoStyle.roundingScale === 0 ? 0 : VideoStyle.radiusLarge) : (VideoStyle.roundingScale === 0 ? 0 : 6)
                                bottomLeftRadius: isLast ? (VideoStyle.roundingScale === 0 ? 0 : VideoStyle.radiusLarge) : (VideoStyle.roundingScale === 0 ? 0 : 6)
                                bottomRightRadius: isLast ? (VideoStyle.roundingScale === 0 ? 0 : VideoStyle.radiusLarge) : (VideoStyle.roundingScale === 0 ? 0 : 6)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr(entry.label)
                                        font.family: VideoStyle.family
                                        font.pixelSize: 13
                                        font.variableAxes: VideoStyle.axesText
                                        color: VideoStyle.colText
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        implicitHeight: 24
                                        implicitWidth: scKeyLbl.implicitWidth + 14
                                        radius: VideoStyle.radiusSmall
                                        color: VideoStyle.colField

                                        StyledText {
                                            id: scKeyLbl
                                            anchors.centerIn: parent
                                            text: entry.keys
                                            font.family: VideoStyle.family
                                            font.pixelSize: 12
                                            font.variableAxes: VideoStyle.axesDigits
                                            color: VideoStyle.colText
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Column {
                        id: scLeftCol
                        x: 0
                        y: 0
                        width: shortcutCols.colW
                        spacing: 14

                        Repeater {
                            model: shortcutsWrap.groups.slice(0, shortcutsWrap.half)
                            ShortcutGroupCard {
                                required property var modelData
                                width: scLeftCol.width
                                groupData: modelData
                            }
                        }
                    }

                    Column {
                        id: scRightCol
                        x: root.twoColumns ? (shortcutCols.colW + shortcutCols.gap) : 0
                        y: root.twoColumns ? 0 : (scLeftCol.implicitHeight + shortcutCols.gap)
                        width: shortcutCols.colW
                        spacing: 14

                        Repeater {
                            model: shortcutsWrap.groups.slice(shortcutsWrap.half)
                            ShortcutGroupCard {
                                required property var modelData
                                width: scRightCol.width
                                groupData: modelData
                            }
                        }
                    }
                }
            }
        }
    }

    Process {
        id: gpuDetectProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.hasHybridGpu = String(this.text || "").trim() === "1";
            }
        }
    }

    Connections {
        target: VideoLibrary
        function onCacheChanged() {
            root._measureCache();
        }
    }

    Process {
        id: desktopNameProc
        stdout: StdioCollector {
            onStreamFinished: {
                const name = String(this.text || "").trim();
                if (name.length > 0)
                    root.currentPlayerDisplayName = name;
            }
        }
    }

    Process {
        id: defaultProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(String(this.text || "{}"));
                    if (data && data.ok) {
                        root.playerStatus = data;
                        root.currentPlayerDisplayName = "";
                        if (data.owner === "other" && data.current) {
                            const players = Array.isArray(data.players) ? data.players : [];
                            for (let i = 0; i < players.length; i++) {
                                if (players[i].id === data.current && players[i].name) {
                                    root.currentPlayerDisplayName = String(players[i].name);
                                    break;
                                }
                            }
                            root._resolveDesktopName(String(data.current));
                        }
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: pluginStatusProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.pluginStatus = JSON.parse(String(this.text || "{}"));
                } catch (e) {}
            }
        }
    }

    Process {
        id: cacheSizeProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = String(this.text || "").trim();
                const parts = raw.split("|");
                if (parts.length === 2) {
                    const bytes = Number(parts[0] || 0);
                    const files = parts[1];
                    if (bytes < 102400) {
                        const kb = Math.round(bytes / 1024);
                        root.cacheInfoText = Translation.tr("%1 KB in %2 files").arg(kb).arg(files);
                    } else {
                        const mb = (bytes / (1024 * 1024)).toFixed(1);
                        root.cacheInfoText = Translation.tr("%1 MB in %2 files").arg(mb).arg(files);
                    }
                }
            }
        }
    }

    Process {
        id: pluginBuildProc
        stdout: SplitParser {
            onRead: line => {
                const s = String(line || "").trim();
                if (s.length > 0) {
                    root.buildLastLine = s;
                    root.buildLog = (root.buildLog + s + "\n").slice(-2000);
                }
            }
        }
        onExited: code => {
            root.buildRunning = false;
            if (code === 0)
                VideoEngineSetup.markPluginReplaced();
            root._refreshSystemInfo();
            VideoStore.toast(
                code === 0
                    ? (VideoEngineSetup.needsRestart ? Translation.tr("Restart the app to use it") : Translation.tr("Plugin installed"))
                    : Translation.tr("Plugin build failed"),
                code === 0 ? "check_circle" : "error",
                "",
                null
            );
        }
    }
}
