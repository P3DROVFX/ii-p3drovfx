import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.utils
import qs.modules.common.widgets
import qs.modules.settings.configs.colors
import qs.modules.settings.configs.overlays
import qs.services

/**
 * Apps & Overlays. The shell's own apps (Notes, Clock, EasyEffects, Live Draw, App usage,
 * Modes & Routines) as a shelf of app cards — load switch, shortcut, Open — and the
 * on-screen overlays as a grouped list whose rows lead into sub-pages, where the long tail
 * of OSD, keyboard, game overlay and HUD options now lives.
 */
Item {
    id: overlaysConfigRoot

    property alias contentY: page.contentY
    property alias activeSubPage: subPageOverlay.activeSubPage

    function open(url) {
        overlaysConfigRoot.activeSubPage = Qt.resolvedUrl(url);
    }

    readonly property bool modesAvailable: ["ii", "waffle"].includes(PanelFamily.current)
    readonly property bool iiFamilyAvailable: PanelFamily.current === "ii"

    // Super + Y is bound in the Hyprland config, which the shell's update never touches
    property bool modesKeybindFound: true
    property bool galleryIsDefaultViewer: false
    property bool galleryIsDefaultVideo: false
    property bool videoIsDefaultPlayer: false
    property bool musicIsDefaultPlayer: false
    property bool _galleryDefaultMutated: false
    property bool fileManagerIsDefault: false
    property bool fileManagerPortalEnabled: false
    property bool fileManagerHyprKeybind: false
    property bool fileManagerDefaultBusy: false
    property string fileManagerDefaultError: ""
    property bool textEditorIsDefaultMarkdown: false
    property bool textEditorShowInLauncher: false
    property bool textEditorDefaultBusy: false
    property int fmBrandingRev: 0
    property int galleryBrandingRev: 0
    property int videoBrandingRev: 0
    property int shellAppsBrandingRev: 0
    readonly property string fmBrandingScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/filemanager/render_branding.py`
    readonly property string fmGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-filemanager.png`
    readonly property string galleryBrandingScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/gallery/render_icon.py`
    readonly property string galleryGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-gallery.png`
    readonly property string videoBrandingScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/video/render_icon.py`
    readonly property string videoGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-video.png`
    readonly property string shellAppsBrandingScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/apps/render_app_icons.py`
    readonly property string clockGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-clock.png`
    readonly property string calendarGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-calendar.png`
    readonly property string emailGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-email.png`
    readonly property string notesGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-notes.png`
    readonly property string textEditorGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-texteditor.png`
    readonly property string calculatorGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-calculator.png`
    readonly property string programsGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-programs.png`
    readonly property string monitorGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-monitor.png`
    readonly property string iiToolsGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-iitools.png`
    readonly property string weatherGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-weather.png`
    readonly property string cameraGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-camera.png`
    readonly property string musicGeneratedLogoPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-music.png`
    readonly property string galleryDefaultScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/gallery/set_default_viewer.sh`
    readonly property string videoDefaultScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/video/default_player.py`
    readonly property string musicDefaultScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ytmusic/default_music.py`
    readonly property string fileManagerIntegrationScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/filemanager/install_system_integration.sh`
    readonly property string textEditorIntegrationScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/texteditor/system_integration.sh`

    function refreshFileManagerBranding() {
        if (!fmBrandingProc.running)
            fmBrandingProc.running = true;
        if (!galleryBrandingProc.running)
            galleryBrandingProc.running = true;
        if (!videoBrandingProc.running)
            videoBrandingProc.running = true;
        if (!shellAppsBrandingProc.running)
            shellAppsBrandingProc.running = true;
    }

    Timer {
        id: fmBrandingDebounce
        interval: 350
        repeat: false
        onTriggered: overlaysConfigRoot.refreshFileManagerBranding()
    }

    Connections {
        target: Appearance.colors
        function onColPrimaryChanged() { fmBrandingDebounce.restart(); }
    }

    Process {
        id: fmBrandingProc
        running: true
        command: ["python3", overlaysConfigRoot.fmBrandingScript]
        onExited: (code, status) => {
            if (code === 0)
                overlaysConfigRoot.fmBrandingRev += 1;
        }
    }

    Process {
        id: galleryBrandingProc
        running: true
        command: ["python3", overlaysConfigRoot.galleryBrandingScript]
        onExited: (code, status) => {
            if (code === 0)
                overlaysConfigRoot.galleryBrandingRev += 1;
        }
    }

    Process {
        id: videoBrandingProc
        running: true
        command: ["python3", overlaysConfigRoot.videoBrandingScript]
        onExited: (code, status) => {
            if (code === 0)
                overlaysConfigRoot.videoBrandingRev += 1;
        }
    }

    Process {
        id: shellAppsBrandingProc
        running: true
        command: ["python3", overlaysConfigRoot.shellAppsBrandingScript]
        onExited: (code, status) => {
            if (code === 0)
                overlaysConfigRoot.shellAppsBrandingRev += 1;
        }
    }

    function refreshVideoDefaultStatus() {
        if (videoDefaultProc.running)
            return;
        videoDefaultProc.command = ["python3", overlaysConfigRoot.videoDefaultScript, "status"];
        videoDefaultProc.running = true;
    }

    function toggleGalleryDefaultViewer(video) {
        if (galleryDefaultProc.running || videoDefaultProc.running)
            return;
        const current = video ? galleryIsDefaultVideo : galleryIsDefaultViewer;
        overlaysConfigRoot._galleryDefaultMutated = true;
        galleryDefaultProc.command = ["bash", overlaysConfigRoot.galleryDefaultScript,
            current ? "disable" : "enable", video ? "video" : "image"];
        galleryDefaultProc.running = true;
    }

    function toggleVideoDefaultPlayer() {
        if (videoDefaultProc.running || galleryDefaultProc.running)
            return;
        const current = overlaysConfigRoot.videoIsDefaultPlayer;
        videoDefaultProc.command = ["python3", overlaysConfigRoot.videoDefaultScript,
            current ? "disable" : "enable", "video"];
        videoDefaultProc.running = true;
    }

    Process {
        id: galleryDefaultProc
        running: true
        command: ["bash", overlaysConfigRoot.galleryDefaultScript, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(this.text || "{}");
                    if (typeof res.isDefault === "boolean")
                        overlaysConfigRoot.galleryIsDefaultViewer = res.isDefault;
                    if (typeof res.isDefaultVideo === "boolean")
                        overlaysConfigRoot.galleryIsDefaultVideo = res.isDefaultVideo;
                } catch (e) {}
                if (overlaysConfigRoot._galleryDefaultMutated) {
                    overlaysConfigRoot._galleryDefaultMutated = false;
                    overlaysConfigRoot.refreshVideoDefaultStatus();
                }
            }
        }
    }

    Process {
        id: videoDefaultProc
        running: true
        command: ["python3", overlaysConfigRoot.videoDefaultScript, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(this.text || "{}");
                    if (res.ok !== false) {
                        if (typeof res.video?.isDefault === "boolean")
                            overlaysConfigRoot.videoIsDefaultPlayer = res.video.isDefault;
                        if (typeof res.gallery?.isDefault === "boolean")
                            overlaysConfigRoot.galleryIsDefaultVideo = res.gallery.isDefault;
                    }
                } catch (e) {}
            }
        }
    }

    function toggleMusicDefaultPlayer() {
        if (musicDefaultProc.running)
            return;
        musicDefaultProc.command = ["python3", overlaysConfigRoot.musicDefaultScript,
            overlaysConfigRoot.musicIsDefaultPlayer ? "disable" : "enable"];
        musicDefaultProc.running = true;
    }

    Process {
        id: musicDefaultProc
        running: true
        command: ["python3", overlaysConfigRoot.musicDefaultScript, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(this.text || "{}");
                    if (typeof res.isDefault === "boolean")
                        overlaysConfigRoot.musicIsDefaultPlayer = res.isDefault;
                    else if (res.error)
                        console.warn("[OverlaysConfig] Default music player:", res.error);
                } catch (e) {}
            }
        }
    }

    function toggleFileManagerDefault() {
        if (fileManagerIntegProc.running)
            return;
        overlaysConfigRoot.fileManagerDefaultBusy = true;
        overlaysConfigRoot.fileManagerDefaultError = "";
        const anyOn = overlaysConfigRoot.fileManagerIsDefault
            || overlaysConfigRoot.fileManagerPortalEnabled
            || overlaysConfigRoot.fileManagerHyprKeybind;
        fileManagerIntegProc.command = ["bash", overlaysConfigRoot.fileManagerIntegrationScript,
            anyOn ? "disable-all" : "enable-all"];
        fileManagerIntegProc.running = true;
    }

    Process {
        id: fileManagerIntegProc
        running: true
        command: ["bash", overlaysConfigRoot.fileManagerIntegrationScript, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                overlaysConfigRoot.fileManagerDefaultBusy = false;
                try {
                    const lines = String(this.text || "").trim().split("\n").filter(Boolean);
                    const res = JSON.parse(lines[lines.length - 1] || "{}");
                    const st = (res && typeof res.status === "object" && res.status) ? res.status : res;
                    if (typeof st.isDefaultFileManager === "boolean")
                        overlaysConfigRoot.fileManagerIsDefault = st.isDefaultFileManager;
                    if (typeof st.portalEnabled === "boolean")
                        overlaysConfigRoot.fileManagerPortalEnabled = st.portalEnabled;
                    if (typeof st.hyprKeybindEnabled === "boolean")
                        overlaysConfigRoot.fileManagerHyprKeybind = st.hyprKeybindEnabled;
                    overlaysConfigRoot.fileManagerDefaultError = res && res.ok === false
                        ? String(res.error || Translation.tr("Failed to update File Manager defaults."))
                        : "";
                } catch (e) {}
            }
        }
        onExited: (code, status) => {
            overlaysConfigRoot.fileManagerDefaultBusy = false;
            if (code !== 0 && overlaysConfigRoot.fileManagerDefaultError === "")
                overlaysConfigRoot.fileManagerDefaultError = Translation.tr("Failed to update File Manager defaults.");
        }
    }

    function toggleTextEditorDefaultMarkdown() {
        if (textEditorIntegProc.running)
            return;
        overlaysConfigRoot.textEditorDefaultBusy = true;
        textEditorIntegProc.command = ["bash", overlaysConfigRoot.textEditorIntegrationScript,
            overlaysConfigRoot.textEditorIsDefaultMarkdown ? "disable-default" : "enable-default", "markdown"];
        textEditorIntegProc.running = true;
    }

    function toggleTextEditorLauncher() {
        if (textEditorIntegProc.running)
            return;
        overlaysConfigRoot.textEditorDefaultBusy = true;
        if (overlaysConfigRoot.textEditorShowInLauncher) {
            textEditorIntegProc.command = overlaysConfigRoot.textEditorIsDefaultMarkdown
                ? ["bash", overlaysConfigRoot.textEditorIntegrationScript, "install-desktop", "--hidden"]
                : ["bash", overlaysConfigRoot.textEditorIntegrationScript, "uninstall-desktop"];
        } else {
            textEditorIntegProc.command = ["bash", overlaysConfigRoot.textEditorIntegrationScript, "install-desktop"];
        }
        textEditorIntegProc.running = true;
    }

    Process {
        id: textEditorIntegProc
        running: true
        command: ["bash", overlaysConfigRoot.textEditorIntegrationScript, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                overlaysConfigRoot.textEditorDefaultBusy = false;
                try {
                    const res = JSON.parse(this.text || "{}");
                    if (typeof res.defaultMarkdown === "boolean")
                        overlaysConfigRoot.textEditorIsDefaultMarkdown = res.defaultMarkdown;
                    if (typeof res.showInLauncher === "boolean")
                        overlaysConfigRoot.textEditorShowInLauncher = res.showInLauncher;
                } catch (e) {}
            }
        }
        onExited: overlaysConfigRoot.textEditorDefaultBusy = false
    }

    Process {
        running: overlaysConfigRoot.modesAvailable
        command: ["grep", "-rqsF", "quickshell:modesToggle", `${FileUtils.trimFileProtocol(Directories.config)}/hypr`]
        onExited: (code, status) => overlaysConfigRoot.modesKeybindFound = (code === 0)
    }

    ContentPage {
        id: page
        anchors.fill: parent
        forceWidth: false
        opacity: subPageOverlay.slideProgress
        visible: opacity > 0

        // ── intro ──
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            spacing: 0

            readonly property var allCards: [
                shelf.notes, shelf.clock, shelf.easyEffects, shelf.liveDraw,
                shelf.usage, shelf.modes, shelf.email, shelf.calendar,
                shelf.gallery, shelf.video, shelf.music, shelf.fileManager, shelf.health, shelf.vitals, shelf.weather, shelf.calculator, shelf.iiTools
            ]
            readonly property int loaded: allCards.filter(card => card && card.visible && card.checked).length
            readonly property int total: allCards.filter(card => card && card.visible).length

            StyledText {
                text: Translation.tr("Apps")
                font.family: Appearance.font.family.title
                font.variableAxes: Appearance.font.variableAxes.titleRounded
                font.pixelSize: Appearance.font.pixelSize.huge + 8
                color: Appearance.colors.colOnLayer0
            }
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("%1 of %2 loaded. An app that is off frees its memory; its shortcut and toggles stop opening it.").arg(parent.loaded).arg(parent.total)
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                wrapMode: Text.WordWrap
            }
        }

        // ── the shelf ──
        Grid {
            id: shelf
            Layout.fillWidth: true
            spacing: 12
            readonly property int count: overlaysConfigRoot.modesAvailable ? 7 : 6
            readonly property int maxCols: Math.max(1, Math.floor((width + spacing) / (290 + spacing)))
            columns: Math.min(maxCols, 3)
            readonly property real cardWidth: (width - spacing * (columns - 1)) / columns
            readonly property int cardHeight: 240

            property alias notes: notesCard
            property alias clock: clockCard
            property alias easyEffects: eeCard
            property alias liveDraw: drawCard
            property alias usage: usageCard
            property alias modes: modesCard
            property alias email: emailCard
            property alias calendar: calendarCard
            property alias gallery: galleryCard
            property alias video: videoCard
            property alias music: musicCard
            property alias fileManager: fileManagerCard
            property alias health: healthCard
            property alias vitals: vitalsCard
            property alias calculator: calculatorCard
            property alias programs: programsCard
            property alias monitor: monitorCard
            property alias iiTools: iiToolsCard
            property alias weather: weatherCard

            AppCard {
                id: notesCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "primary"
                symbol: "note_stack"
                customLogoSource: Config.appIconUrl("notes") || `file://${overlaysConfigRoot.notesGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-notes.svg")}`
                shape: MaterialShape.Shape.Cookie9Sided
                title: Translation.tr("Notes")
                summary: Translation.tr("Markdown notes, drawings, AI and cloud backup. Runs in its own process and frees all RAM on close; widgets and services stay active in the shell.")
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && (String(row.action ?? "").includes("quickshell:notesOpen")
                            || String(row.action ?? "").includes("quickshell:notesToggle")));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.notes?.enable ?? true
                onToggled: value => { if (Config.ready && Config.options.notes) Config.options.notes.enable = value; }
                onOpenRequested: GlobalStates.openNotes()

                ColorsChip {
                    readonly property bool isFloating: Config.options.notes?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: notesCard.colOnPlate
                    colChosen: notesCard.colStrong
                    colOnChosen: notesCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.notes)
                            Config.options.notes.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Notes opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: notesCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: notesCard.colOnPlate
                    colChosen: notesCard.colStrong
                    colOnChosen: notesCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the Notes keybind.")
                    }
                }
            }

            AppCard {
                id: clockCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "secondary"
                symbol: "alarm"
                customLogoSource: Config.appIconUrl("clock") || `file://${overlaysConfigRoot.clockGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-clock.svg")}`
                shape: MaterialShape.Shape.Sunny
                title: Translation.tr("Clock")
                summary: Translation.tr("Alarms, world clock, timers, stopwatch and pomodoro. Runs in its own process and frees all RAM on close; services stay active in the shell.")
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && (String(row.action ?? "").includes("quickshell:clockOpen")
                            || String(row.action ?? "").includes("quickshell:clockToggle")));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.clockApp?.enable ?? true
                onToggled: value => { if (Config.ready && Config.options.clockApp) Config.options.clockApp.enable = value; }
                onOpenRequested: GlobalStates.openClockApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.clockApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: clockCard.colOnPlate
                    colChosen: clockCard.colStrong
                    colOnChosen: clockCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.clockApp)
                            Config.options.clockApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Clock opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: clockCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: clockCard.colOnPlate
                    colChosen: clockCard.colStrong
                    colOnChosen: clockCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the Clock keybind.")
                    }
                }
            }

            AppCard {
                id: eeCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "tertiary"
                symbol: "graphic_eq"
                customLogoSource: Config.appIconUrl("easyEffects")
                shape: MaterialShape.Shape.Clover4Leaf
                title: Translation.tr("EasyEffects")
                summary: EasyEffects.available
                    ? Translation.tr("Presets, the effect chain and per-device defaults in one window.")
                    : Translation.tr("EasyEffects isn't installed.")
                keys: ["Super", "Ctrl", "E"]
                canOpen: EasyEffects.available
                checked: Config.options.easyEffects?.appEnable ?? true
                onToggled: value => { if (Config.ready && Config.options.easyEffects) Config.options.easyEffects.appEnable = value; }
                onOpenRequested: GlobalStates.openEasyEffectsApp("")

                ColorsChip {
                    visible: EasyEffects.bothInstalled
                    symbol: "deployed_code"
                    label: EasyEffects.preferFlatpak ? Translation.tr("Flatpak %1").arg(EasyEffects.flatpakMajor) : Translation.tr("Package %1").arg(EasyEffects.nativeMajor)
                    chosen: EasyEffects.preferFlatpak
                    colContent: eeCard.colOnPlate
                    colChosen: eeCard.colStrong
                    colOnChosen: eeCard.colOnStrong
                    onClicked: EasyEffects.setPreferFlatpak(!EasyEffects.preferFlatpak)
                    StyledToolTip {
                        text: Translation.tr("Both builds are installed. Switching restarts EasyEffects if it is running.")
                    }
                }
            }

            AppCard {
                id: drawCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "primary"
                symbol: "draw"
                shape: MaterialShape.Shape.Flower
                title: Translation.tr("Live Draw")
                summary: Translation.tr("Annotate the screen over every app; each drawing stays on its workspace. Pen options are in its toolbar.")
                keys: ["Super", "Alt", "D"]
                checked: Config.options.liveDraw?.enable ?? true
                onToggled: value => {
                    if (!Config.ready || !Config.options.liveDraw || Config.options.liveDraw.enable === value)
                        return;
                    if (!value) {
                        LiveDraw.close();
                        LiveDraw.clearAll();
                    }
                    Config.options.liveDraw.enable = value;
                }
                onOpenRequested: {
                    // Settings runs in its own process. The overlay belongs to the shell.
                    Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "liveDraw", "draw"]);
                    GlobalStates.settingsOpen = false;
                }
            }

            AppCard {
                id: usageCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "secondary"
                symbol: "bar_chart"
                customLogoSource: Config.appIconUrl("usage")
                shape: MaterialShape.Shape.Cookie12Sided
                title: Translation.tr("App usage")
                summary: Config.options.appStats.enable
                    ? Translation.tr("Recording screen time, network and battery. Views and retention live in the app.")
                    : Translation.tr("Not recording. The history already kept stays.")
                keys: ["Super", "U"]
                checked: Config.options.appStats.overlayEnabled
                onToggled: value => Config.options.appStats.overlayEnabled = value
                onOpenRequested: GlobalStates.openUsageApp("")

                ColorsChip {
                    symbol: "monitoring"
                    label: Translation.tr("Collect stats")
                    chosen: Config.options.appStats.enable
                    colContent: usageCard.colOnPlate
                    colChosen: usageCard.colStrong
                    colOnChosen: usageCard.colOnStrong
                    onClicked: Config.options.appStats.enable = !Config.options.appStats.enable
                    StyledToolTip {
                        text: Translation.tr("Turning this off stops the sampler but keeps the history already recorded")
                    }
                }
            }

            AppCard {
                id: modesCard
                visible: overlaysConfigRoot.modesAvailable
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "tertiary"
                symbol: "tune"
                customLogoSource: Config.appIconUrl("modes")
                shape: MaterialShape.Shape.SoftBurst
                title: Translation.tr("Modes & Routines")
                summary: {
                    const line = Translation.tr("%1 mode(s) and %2 routine(s).").arg(Modes.modes.length).arg(Modes.routines.length);
                    return Modes.active
                        ? line + " " + Translation.tr("%1 is on right now.").arg(Modes.activeMode?.name ?? "")
                        : line + " " + Translation.tr("Nothing is on right now.");
                }
                warning: checked && !overlaysConfigRoot.modesKeybindFound
                    ? Translation.tr("Hyprland has no binding for Super + Y. Re-run the setup with --hypr or bind quickshell:modesToggle.")
                    : ""
                keys: ["Super", "Y"]
                checked: Config.options.modes.overlayEnabled
                onToggled: value => Config.options.modes.overlayEnabled = value
                onOpenRequested: GlobalStates.openModesApp("")

                ColorsChip {
                    symbol: "autoplay"
                    label: Translation.tr("Automatic starts")
                    chosen: Config.options.modes.enable
                    colContent: modesCard.colOnPlate
                    colChosen: modesCard.colStrong
                    colOnChosen: modesCard.colOnStrong
                    onClicked: Config.options.modes.enable = !Config.options.modes.enable
                    StyledToolTip {
                        text: Translation.tr("Off: conditions are ignored everywhere. Modes and routines still work when you start them yourself")
                    }
                }
            }

            AppCard {
                id: emailCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "primary"
                symbol: "mail"
                customLogoSource: Config.appIconUrl("email") || `file://${overlaysConfigRoot.emailGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-email.svg")}`
                shape: MaterialShape.Shape.Flower
                title: Translation.tr("Email")
                summary: EmailService.authenticated
                    ? Translation.tr("Standalone Gmail client (%1). Runs in its own process and frees all RAM on close.").arg(EmailService.userEmail)
                    : Translation.tr("Standalone Gmail client. Runs in its own process and frees all RAM on close.")
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && String(row.action ?? "").includes("quickshell:emailOpen"));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.emailApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.emailApp)
                        Config.options.emailApp.enable = value;
                }
                onOpenRequested: GlobalStates.openEmailApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.emailApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: emailCard.colOnPlate
                    colChosen: emailCard.colStrong
                    colOnChosen: emailCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.emailApp)
                            Config.options.emailApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Email opens as a centered floating window (Cheatsheet size) or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: emailCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: emailCard.colOnPlate
                    colChosen: emailCard.colStrong
                    colOnChosen: emailCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the Email keybind.")
                    }
                }
            }

            AppCard {
                id: calendarCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "secondary"
                symbol: "calendar_month"
                customLogoSource: Config.appIconUrl("calendar") || `file://${overlaysConfigRoot.calendarGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-calendar.svg")}`
                shape: MaterialShape.Shape.Cookie12Sided
                title: Translation.tr("Calendar")
                summary: CalendarService.khalAvailable
                    ? Translation.tr("Standalone calendar app (%1 calendars). Runs in its own process and frees all RAM on close.").arg(CalendarService.calendars.length)
                    : Translation.tr("Standalone calendar app. Runs in its own process and frees all RAM on close.")
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && String(row.action ?? "").includes("quickshell:calendarOpen"));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.calendarApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.calendarApp)
                        Config.options.calendarApp.enable = value;
                }
                onOpenRequested: GlobalStates.openCalendarApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.calendarApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: calendarCard.colOnPlate
                    colChosen: calendarCard.colStrong
                    colOnChosen: calendarCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.calendarApp)
                            Config.options.calendarApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Calendar opens as a centered floating window (Cheatsheet size) or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: calendarCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: calendarCard.colOnPlate
                    colChosen: calendarCard.colStrong
                    colOnChosen: calendarCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the Calendar keybind.")
                    }
                }
            }

            AppCard {
                id: galleryCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "tertiary"
                symbol: "photo_library"
                customLogoSource: Config.appIconUrl("gallery") || `file://${overlaysConfigRoot.galleryGeneratedLogoPath}?r=${overlaysConfigRoot.galleryBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-gallery.svg")}`
                shape: MaterialShape.Shape.Cookie9Sided
                title: Translation.tr("Gallery")
                summary: Translation.tr("Standalone photo & video gallery with Albums and ii tools Phone Gallery. Runs in its own process and frees all RAM on close.")
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && String(row.action ?? "").includes("quickshell:galleryOpen"));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.galleryApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.galleryApp)
                        Config.options.galleryApp.enable = value;
                }
                onOpenRequested: GlobalStates.openGalleryApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.galleryApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: galleryCard.colOnPlate
                    colChosen: galleryCard.colStrong
                    colOnChosen: galleryCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.galleryApp)
                            Config.options.galleryApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Gallery opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: galleryCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: galleryCard.colOnPlate
                    colChosen: galleryCard.colStrong
                    colOnChosen: galleryCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the Gallery keybind.")
                    }
                }

                ColorsChip {
                    enabled: !galleryDefaultProc.running
                    symbol: "photo_library"
                    label: galleryCard.width < 360 ? Translation.tr("Photos") : Translation.tr("Default for photos")
                    chosen: overlaysConfigRoot.galleryIsDefaultViewer
                    colContent: galleryCard.colOnPlate
                    colChosen: galleryCard.colStrong
                    colOnChosen: galleryCard.colOnStrong
                    onClicked: overlaysConfigRoot.toggleGalleryDefaultViewer(false)
                    StyledToolTip {
                        text: overlaysConfigRoot.galleryIsDefaultViewer
                            ? Translation.tr("Gallery is your default Linux photo viewer. Click to restore your previous viewer.")
                            : Translation.tr("One-click setup to make Gallery your default Linux photo viewer in file managers.")
                    }
                }

                ColorsChip {
                    enabled: !galleryDefaultProc.running && !videoDefaultProc.running
                    symbol: "movie"
                    label: galleryCard.width < 360 ? Translation.tr("Videos") : Translation.tr("Default for videos")
                    chosen: overlaysConfigRoot.galleryIsDefaultVideo
                    colContent: galleryCard.colOnPlate
                    colChosen: galleryCard.colStrong
                    colOnChosen: galleryCard.colOnStrong
                    onClicked: overlaysConfigRoot.toggleGalleryDefaultViewer(true)
                    StyledToolTip {
                        text: overlaysConfigRoot.galleryIsDefaultVideo
                            ? Translation.tr("Restore your previous video player")
                            : Translation.tr("Set Gallery as your default video player")
                    }
                }
            }

            AppCard {
                id: videoCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "secondary"
                symbol: "movie"
                customLogoSource: Config.appIconUrl("video") || `file://${overlaysConfigRoot.videoGeneratedLogoPath}?r=${overlaysConfigRoot.videoBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-video.svg")}`
                shape: MaterialShape.Shape.Cookie7Sided
                title: Translation.tr("Video")
                summary: Translation.tr("Standalone video player with subtitles, tracks & hardware decoding. Runs in its own process and frees all RAM on close.")
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && String(row.action ?? "").includes("quickshell:videoOpen"));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.videoApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.videoApp)
                        Config.options.videoApp.enable = value;
                }
                onOpenRequested: GlobalStates.openVideoApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.videoApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: videoCard.colOnPlate
                    colChosen: videoCard.colStrong
                    colOnChosen: videoCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.videoApp)
                            Config.options.videoApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Video opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: videoCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: videoCard.colOnPlate
                    colChosen: videoCard.colStrong
                    colOnChosen: videoCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the Video keybind.")
                    }
                }

                ColorsChip {
                    enabled: !videoDefaultProc.running && !galleryDefaultProc.running
                    symbol: "movie"
                    label: videoCard.width < 360 ? Translation.tr("Default") : Translation.tr("Default player")
                    chosen: overlaysConfigRoot.videoIsDefaultPlayer
                    colContent: videoCard.colOnPlate
                    colChosen: videoCard.colStrong
                    colOnChosen: videoCard.colOnStrong
                    onClicked: overlaysConfigRoot.toggleVideoDefaultPlayer()
                    StyledToolTip {
                        text: overlaysConfigRoot.videoIsDefaultPlayer
                            ? Translation.tr("Video is your default Linux video player. Click to restore your previous player.")
                            : Translation.tr("Set Video as your default Linux video player in file managers.")
                    }
                }
            }

            AppCard {
                id: cameraCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "primary"
                symbol: "photo_camera"
                customLogoSource: `file://${overlaysConfigRoot.cameraGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-camera.svg")}`
                shape: MaterialShape.Shape.Cookie4Sided
                title: Translation.tr("Camera")
                summary: Translation.tr("V4L2 camera with live preview, photos and video with audio. Runs in its own process and frees all RAM on close.")
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && String(row.action ?? "").includes("quickshell:cameraOpen"));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.cameraApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.cameraApp)
                        Config.options.cameraApp.enable = value;
                }
                onOpenRequested: GlobalStates.openCameraApp()

                ColorsChip {
                    readonly property bool isFloating: Config.options.cameraApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: cameraCard.colOnPlate
                    colChosen: cameraCard.colStrong
                    colOnChosen: cameraCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.cameraApp)
                            Config.options.cameraApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Camera opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: cameraCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: cameraCard.colOnPlate
                    colChosen: cameraCard.colStrong
                    colOnChosen: cameraCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the Camera keybind.")
                    }
                }
            }

            AppCard {
                id: musicCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "primary"
                symbol: "music_note"
                customLogoSource: Config.appIconUrl("music") || `file://${overlaysConfigRoot.musicGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-music.svg")}`
                shape: MaterialShape.Shape.Flower
                title: Translation.tr("Music")
                summary: Translation.tr("Listen to YouTube Music, browse your library and play your playlists.")
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && String(row.action ?? "").includes("quickshell:musicOpen"));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.musicApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.musicApp)
                        Config.options.musicApp.enable = value;
                }
                onOpenRequested: GlobalStates.openMusicApp()

                ColorsChip {
                    readonly property bool isFloating: Config.options.musicApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: musicCard.colOnPlate
                    colChosen: musicCard.colStrong
                    colOnChosen: musicCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.musicApp)
                            Config.options.musicApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Music opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: musicCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: musicCard.colOnPlate
                    colChosen: musicCard.colStrong
                    colOnChosen: musicCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the Music keybind.")
                    }
                }

                ColorsChip {
                    enabled: !musicDefaultProc.running && (musicCard.checked || overlaysConfigRoot.musicIsDefaultPlayer)
                    symbol: "audio_file"
                    label: musicCard.width < 360 ? Translation.tr("Default") : Translation.tr("Default for music")
                    chosen: overlaysConfigRoot.musicIsDefaultPlayer
                    colContent: musicCard.colOnPlate
                    colChosen: musicCard.colStrong
                    colOnChosen: musicCard.colOnStrong
                    onClicked: overlaysConfigRoot.toggleMusicDefaultPlayer()
                    StyledToolTip {
                        text: overlaysConfigRoot.musicIsDefaultPlayer
                            ? Translation.tr("Restore your previous music player")
                            : Translation.tr("Open audio files in Music, straight into Now Playing")
                    }
                }
            }

            AppCard {
                id: fileManagerCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "primary"
                symbol: "folder_open"
                customLogoSource: Config.appIconUrl("filemanager") || `file://${overlaysConfigRoot.fmGeneratedLogoPath}?r=${overlaysConfigRoot.fmBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-filemanager.svg")}`
                shape: MaterialShape.Shape.Sunny
                title: Translation.tr("File Manager")
                summary: Translation.tr("Standalone Material 3 Expressive file manager. Runs in its own process and frees all RAM on close.")
                warning: overlaysConfigRoot.fileManagerDefaultError
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && (String(row.action ?? "").includes("quickshell:fileManagerOpen")
                            || String(row.action ?? "").includes("filemanager/launch.sh")
                            || String(row.action ?? "").includes("ii-filemanager")));
                    if (!bind)
                        return overlaysConfigRoot.fileManagerHyprKeybind ? ["Super", "E"] : [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.fileManagerApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.fileManagerApp)
                        Config.options.fileManagerApp.enable = value;
                }
                onOpenRequested: GlobalStates.openFileManagerApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.fileManagerApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: fileManagerCard.colOnPlate
                    colChosen: fileManagerCard.colStrong
                    colOnChosen: fileManagerCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.fileManagerApp)
                            Config.options.fileManagerApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether File Manager opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: fileManagerCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: fileManagerCard.colOnPlate
                    colChosen: fileManagerCard.colStrong
                    colOnChosen: fileManagerCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the File Manager keybind.")
                    }
                }

                ColorsChip {
                    id: fileManagerDefaultChip
                    readonly property bool allDefault: overlaysConfigRoot.fileManagerIsDefault
                        && overlaysConfigRoot.fileManagerPortalEnabled
                        && overlaysConfigRoot.fileManagerHyprKeybind
                    readonly property bool anyDefault: overlaysConfigRoot.fileManagerIsDefault
                        || overlaysConfigRoot.fileManagerPortalEnabled
                        || overlaysConfigRoot.fileManagerHyprKeybind
                    symbol: allDefault ? "verified" : (anyDefault ? "restore" : "folder_special")
                    label: overlaysConfigRoot.fileManagerDefaultBusy
                        ? Translation.tr("Updating…")
                        : (allDefault ? Translation.tr("Default")
                            : (anyDefault ? Translation.tr("Restore defaults") : Translation.tr("Set as default")))
                    chosen: allDefault
                    colContent: fileManagerCard.colOnPlate
                    colChosen: fileManagerCard.colStrong
                    colOnChosen: fileManagerCard.colOnStrong
                    onClicked: overlaysConfigRoot.toggleFileManagerDefault()
                    StyledToolTip {
                        text: fileManagerDefaultChip.allDefault
                            ? Translation.tr("File Manager is your default for folders, Open/Save dialogs (portal) and Super+E. Click to restore previous defaults.")
                            : (fileManagerDefaultChip.anyDefault
                                ? Translation.tr("Some File Manager defaults are active. Click to restore previous defaults.")
                                : Translation.tr("Set File Manager as default for folders, system file picker dialogs and Super+E."))
                    }
                }
            }

            AppCard {
                id: textEditorCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "tertiary"
                symbol: "edit_note"
                customLogoSource: Config.appIconUrl("texteditor") || `file://${overlaysConfigRoot.textEditorGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-texteditor.svg")}`
                shape: MaterialShape.Shape.Cookie12Sided
                title: Translation.tr("Text Editor")
                summary: Translation.tr("Standalone Markdown text editor with Write, Split and Read modes. Runs in its own process and frees all RAM on close.")
                keys: {
                    const bind = HyprlandBinds.effective.find(row => row.kind === "bind"
                        && String(row.action ?? "").includes("quickshell:textEditorOpen"));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.textEditorApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.textEditorApp)
                        Config.options.textEditorApp.enable = value;
                }
                onOpenRequested: GlobalStates.openTextEditorApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.textEditorApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: textEditorCard.colOnPlate
                    colChosen: textEditorCard.colStrong
                    colOnChosen: textEditorCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.textEditorApp)
                            Config.options.textEditorApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Text Editor opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: textEditorCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: textEditorCard.colOnPlate
                    colChosen: textEditorCard.colStrong
                    colOnChosen: textEditorCard.colOnStrong
                    onClicked: {
                        HyprlandGui.openTab("shortcuts");
                        GlobalStates.openSettingsPage("hyprland");
                    }
                    StyledToolTip {
                        text: Translation.tr("Open Hyprland Shortcuts to enable or edit the Text Editor keybind.")
                    }
                }

                ColorsChip {
                    symbol: overlaysConfigRoot.textEditorIsDefaultMarkdown ? "verified" : "markdown"
                    label: overlaysConfigRoot.textEditorDefaultBusy
                        ? Translation.tr("Updating…")
                        : Translation.tr("Default MD")
                    chosen: overlaysConfigRoot.textEditorIsDefaultMarkdown
                    colContent: textEditorCard.colOnPlate
                    colChosen: textEditorCard.colStrong
                    colOnChosen: textEditorCard.colOnStrong
                    onClicked: overlaysConfigRoot.toggleTextEditorDefaultMarkdown()
                    StyledToolTip {
                        text: overlaysConfigRoot.textEditorIsDefaultMarkdown
                            ? Translation.tr("Text Editor is your default Markdown app. Click to restore your previous app.")
                            : Translation.tr("Set Text Editor as the default app for Markdown files.")
                    }
                }
            }

            AppCard {
                id: healthCard
                visible: overlaysConfigRoot.iiFamilyAvailable
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "secondary"
                symbol: "monitor_heart"
                shape: MaterialShape.Shape.Cookie7Sided
                title: Translation.tr("System Health")
                summary: (Config.options.health?.enable ?? true)
                    ? Translation.tr("Monitors failed services, crashes, journal errors, drives, firmware and updates.")
                    : Translation.tr("Monitoring is off. The background watcher is stopped.")
                keys: {
                    const binds = HyprlandBinds.effective ?? [];
                    if (binds.length === 0)
                        return ["Super", "Ctrl", "H"];
                    const bind = binds.find(row => row.kind === "bind"
                        && (String(row.action ?? "").includes("quickshell:healthToggle")
                            || String(row.action ?? "").includes("quickshell:healthOpen")));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.health?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.health)
                        Config.options.health.enable = value;
                }
                onOpenRequested: GlobalStates.openHealthApp("")

                ColorsChip {
                    readonly property bool alertsOn: Config.options.health?.alerts?.island ?? true
                    symbol: "notifications_active"
                    label: Translation.tr("Island alerts")
                    chosen: alertsOn
                    colContent: healthCard.colOnPlate
                    colChosen: healthCard.colStrong
                    colOnChosen: healthCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.health?.alerts)
                            Config.options.health.alerts.island = !alertsOn;
                    }
                    StyledToolTip {
                        text: Translation.tr("Show a strip on the Dynamic Island when a new critical problem appears.")
                    }
                }
            }

            AppCard {
                id: vitalsCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "tertiary"
                symbol: "ecg_heart"
                customLogoSource: Config.appIconUrl("vitals")
                shape: MaterialShape.Shape.Flower
                title: Translation.tr("ii Vitals")
                summary: (Config.options.iiTools?.vitals?.enable ?? false)
                    ? Translation.tr("Steps, sleep, heart rate and workouts from your phone. Runs in its own process and frees all RAM on close.")
                    : Translation.tr("Phone sync is off. Runs in its own process and frees all RAM on close.")
                keys: {
                    const binds = HyprlandBinds.effective ?? [];
                    if (binds.length === 0)
                        return ["Super", "H"];
                    const bind = binds.find(row => row.kind === "bind"
                        && (String(row.action ?? "").includes("quickshell:vitalsToggle")
                            || String(row.action ?? "").includes("quickshell:vitalsOpen")));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.vitals?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.vitals)
                        Config.options.vitals.enable = value;
                }
                onOpenRequested: GlobalStates.openVitalsApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.vitals?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: vitalsCard.colOnPlate
                    colChosen: vitalsCard.colStrong
                    colOnChosen: vitalsCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.vitals)
                            Config.options.vitals.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether ii Vitals opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool syncOn: Config.options.iiTools?.vitals?.enable ?? false
                    symbol: "sync"
                    label: Translation.tr("Phone sync")
                    chosen: syncOn
                    colContent: vitalsCard.colOnPlate
                    colChosen: vitalsCard.colStrong
                    colOnChosen: vitalsCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.iiTools?.vitals)
                            Config.options.iiTools.vitals.enable = !syncOn;
                    }
                    StyledToolTip {
                        text: Translation.tr("Sync steps, sleep, heart rate and workouts from your phone over the ii link.")
                    }
                }
            }

            AppCard {
                id: calculatorCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "primary"
                symbol: "calculate"
                customLogoSource: Config.appIconUrl("calculator") || `file://${overlaysConfigRoot.calculatorGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-calculator.svg")}`
                shape: MaterialShape.Shape.Cookie12Sided
                title: Translation.tr("Calculator")
                summary: Translation.tr("Basic and scientific calculations, history and offline unit conversions.")
                keys: {
                    const binds = HyprlandBinds.effective ?? [];
                    const bind = binds.find(row => row.kind === "bind"
                        && (String(row.action ?? "").includes("quickshell:calculatorAppToggle")
                            || String(row.action ?? "").includes("quickshell:calculatorAppOpen")));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.calculatorApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.calculatorApp)
                        Config.options.calculatorApp.enable = value;
                }
                onOpenRequested: GlobalStates.openCalculatorApp("calc")

                ColorsChip {
                    readonly property bool isFloating: Config.options.calculatorApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: calculatorCard.colOnPlate
                    colChosen: calculatorCard.colStrong
                    colOnChosen: calculatorCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.calculatorApp)
                            Config.options.calculatorApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Calculator opens as a centered floating window or tiled.")
                    }
                }
            }

            AppCard {
                id: programsCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "secondary"
                symbol: "apps"
                customLogoSource: Config.appIconUrl("programs") || `file://${overlaysConfigRoot.programsGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-programs.svg")}`
                shape: MaterialShape.Shape.Cookie4Sided
                title: Translation.tr("Programs")
                summary: Translation.tr("Every program you installed, where it came from, and a clean uninstall.")
                keys: {
                    const binds = HyprlandBinds.effective ?? [];
                    const bind = binds.find(row => row.kind === "bind"
                        && (String(row.action ?? "").includes("quickshell:programsAppToggle")
                            || String(row.action ?? "").includes("quickshell:programsAppOpen")));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.programsApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.programsApp)
                        Config.options.programsApp.enable = value;
                }
                onOpenRequested: GlobalStates.openProgramsApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.programsApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: programsCard.colOnPlate
                    colChosen: programsCard.colStrong
                    colOnChosen: programsCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.programsApp)
                            Config.options.programsApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Programs opens as a centered floating window or tiled.")
                    }
                }
            }

            AppCard {
                id: monitorCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "tertiary"
                symbol: "monitoring"
                customLogoSource: Config.appIconUrl("monitor") || `file://${overlaysConfigRoot.monitorGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-monitor.svg")}`
                shape: MaterialShape.Shape.Cookie7Sided
                title: Translation.tr("System Monitor")
                summary: Translation.tr("Every part of the computer live, what uses it most, its services and what starts with it.")
                keys: {
                    const binds = HyprlandBinds.effective ?? [];
                    const bind = binds.find(row => row.kind === "bind"
                        && (String(row.action ?? "").includes("quickshell:monitorAppToggle")
                            || String(row.action ?? "").includes("quickshell:monitorAppOpen")));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.monitorApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.monitorApp)
                        Config.options.monitorApp.enable = value;
                }
                onOpenRequested: GlobalStates.openMonitorApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.monitorApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: monitorCard.colOnPlate
                    colChosen: monitorCard.colStrong
                    colOnChosen: monitorCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.monitorApp)
                            Config.options.monitorApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether System Monitor opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    readonly property bool keeps: Config.options.monitorApp?.history ?? true
                    symbol: "history"
                    label: Translation.tr("History")
                    chosen: keeps
                    colContent: monitorCard.colOnPlate
                    colChosen: monitorCard.colStrong
                    colOnChosen: monitorCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.monitorApp)
                            Config.options.monitorApp.history = !keeps;
                    }
                    StyledToolTip {
                        text: Translation.tr("Take one reading a minute while the app is closed, for its 1 hour and 24 hour charts and its warnings.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: monitorCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: monitorCard.colOnPlate
                    colChosen: monitorCard.colStrong
                    colOnChosen: monitorCard.colOnStrong
                    // No key ships for this app, so the list of shortcuts has nothing to edit:
                    // go straight to the editor, with the action already filled in.
                    onClicked: {
                        const bound = HyprlandBinds.boundToGlobal("quickshell:monitorAppToggle")
                            ?? HyprlandBinds.boundToGlobal("quickshell:monitorAppOpen");
                        if (bound)
                            HyprlandBinds.requestEditBind(bound);
                        else
                            HyprlandBinds.requestNewBind("global", "quickshell:monitorAppToggle",
                                Translation.tr("Toggle System Monitor"));
                    }
                    StyledToolTip {
                        text: Translation.tr("Choose the keys that open and close System Monitor.")
                    }
                }
            }

            AppCard {
                id: iiToolsCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "primary"
                symbol: "phonelink_ring"
                customLogoSource: Config.appIconUrl("iitools") || `file://${overlaysConfigRoot.iiToolsGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-iitools.svg")}`
                shape: MaterialShape.Shape.Cookie9Sided
                title: "ii tools"
                summary: Translation.tr("Your phone in a window of its own: notifications, screen, apps, camera, photos and contacts.")
                keys: {
                    const bind = HyprlandBinds.boundToGlobal("quickshell:iiToolsAppToggle") ?? HyprlandBinds.boundToGlobal("quickshell:iiToolsAppOpen");
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.iiToolsApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.iiToolsApp)
                        Config.options.iiToolsApp.enable = value;
                }
                onOpenRequested: GlobalStates.openIiToolsApp("")

                ColorsChip {
                    readonly property bool isFloating: Config.options.iiToolsApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: iiToolsCard.colOnPlate
                    colChosen: iiToolsCard.colStrong
                    colOnChosen: iiToolsCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.iiToolsApp)
                            Config.options.iiToolsApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether ii tools opens as a centered floating window or tiled.")
                    }
                }

                ColorsChip {
                    symbol: iiToolsMenuEntry.installed ? "check" : "add_to_home_screen"
                    label: ".desktop"
                    chosen: iiToolsMenuEntry.installed
                    colContent: iiToolsCard.colOnPlate
                    colChosen: iiToolsCard.colStrong
                    colOnChosen: iiToolsCard.colOnStrong
                    onClicked: iiToolsMenuEntry.toggle()
                    MenuEntry {
                        id: iiToolsMenuEntry
                        script: "iitools/menu_entry.sh"
                    }
                    StyledToolTip {
                        text: iiToolsMenuEntry.installed
                            ? Translation.tr("ii tools is in every app launcher. Click to remove its .desktop file.")
                            : Translation.tr("Create a .desktop file, so ii tools shows in every app launcher.")
                    }
                }

                ColorsChip {
                    readonly property bool hasShortcut: iiToolsCard.keys.length > 0
                    symbol: "keyboard"
                    label: hasShortcut ? Translation.tr("Shortcut") : Translation.tr("Set shortcut")
                    chosen: hasShortcut
                    colContent: iiToolsCard.colOnPlate
                    colChosen: iiToolsCard.colStrong
                    colOnChosen: iiToolsCard.colOnStrong
                    // No key ships for this app: go straight to the editor, with the action filled in.
                    onClicked: {
                        const bound = HyprlandBinds.boundToGlobal("quickshell:iiToolsAppToggle")
                            ?? HyprlandBinds.boundToGlobal("quickshell:iiToolsAppOpen");
                        if (bound)
                            HyprlandBinds.requestEditBind(bound);
                        else
                            HyprlandBinds.requestNewBind("global", "quickshell:iiToolsAppToggle", Translation.tr("Toggle ii tools"));
                    }
                    StyledToolTip {
                        text: Translation.tr("Choose the keys that open and close ii tools.")
                    }
                }
            }

            AppCard {
                id: weatherCard
                width: shelf.cardWidth
                height: shelf.cardHeight
                accent: "primary"
                symbol: "partly_cloudy_day"
                customLogoSource: Config.appIconUrl("weather") || `file://${overlaysConfigRoot.weatherGeneratedLogoPath}?r=${overlaysConfigRoot.shellAppsBrandingRev}`
                customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-weather.svg")}`
                shape: MaterialShape.Shape.Cookie12Sided
                title: Translation.tr("Weather")
                summary: Translation.tr("Live conditions, 5-day 3-hour forecast, air quality and weather maps. Runs in its own process and frees all RAM on close.")
                keys: {
                    const binds = HyprlandBinds.effective ?? [];
                    const bind = binds.find(row => row.kind === "bind"
                        && (String(row.action ?? "").includes("quickshell:weatherAppToggle")
                            || String(row.action ?? "").includes("quickshell:weatherAppOpen")));
                    if (!bind)
                        return [];
                    const mods = Array.from(bind.mods ?? []).map(m => m.charAt(0) + m.slice(1).toLowerCase());
                    return mods.concat([String(bind.key ?? "").toUpperCase()]).filter(Boolean);
                }
                checked: Config.options.weatherApp?.enable ?? true
                onToggled: value => {
                    if (Config.ready && Config.options.weatherApp)
                        Config.options.weatherApp.enable = value;
                }
                onOpenRequested: GlobalStates.openWeatherApp("overview")

                ColorsChip {
                    readonly property bool isFloating: Config.options.weatherApp?.openFloating ?? true
                    symbol: isFloating ? "picture_in_picture_alt" : "grid_view"
                    label: isFloating ? Translation.tr("Floating") : Translation.tr("Tiling")
                    chosen: isFloating
                    colContent: weatherCard.colOnPlate
                    colChosen: weatherCard.colStrong
                    colOnChosen: weatherCard.colOnStrong
                    onClicked: {
                        if (Config.ready && Config.options.weatherApp)
                            Config.options.weatherApp.openFloating = !isFloating;
                    }
                    StyledToolTip {
                        text: Translation.tr("Toggle whether Weather opens as a centered floating window or tiled.")
                    }
                }
            }
        }

        // ── on screen ──
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 20
            Layout.leftMargin: 4
            spacing: 0
            StyledText {
                text: Translation.tr("On screen")
                font.family: Appearance.font.family.title
                font.variableAxes: Appearance.font.variableAxes.titleRounded
                font.pixelSize: Appearance.font.pixelSize.huge + 8
                color: Appearance.colors.colOnLayer0
            }
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("What draws over your apps and games. Each one opens into its own options.")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                wrapMode: Text.WordWrap
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3

            OverlayNavRow {
                first: true
                symbol: "desktop_windows"
                shape: MaterialShape.Shape.Cookie7Sided
                title: Translation.tr("On-screen display")
                summary: {
                    if (Config.options.sidebar.sidebarStyle === "connect")
                        return Translation.tr("Connect mode draws its own OSD");
                    if (!Config.options.osd.enable)
                        return Translation.tr("Off");
                    const styles = { "default": Translation.tr("Android"), "minimalist": Translation.tr("Minimal"),
                                     "material": Translation.tr("Material"), "tuner": Translation.tr("Tuner") };
                    return Translation.tr("%1 style · %2 s").arg(styles[Config.options.osd.style ?? "default"] ?? "").arg(((Config.options.osd.timeout ?? 3000) / 1000).toFixed(1));
                }
                hasSwitch: true
                checked: Config.options.osd.enable
                onToggled: value => Config.options.osd.enable = value
                onOpenRequested: overlaysConfigRoot.open("overlays/OsdConfig.qml")
            }

            OverlayNavRow {
                symbol: "keyboard"
                shape: MaterialShape.Shape.Pill
                title: Translation.tr("On-screen keyboard")
                summary: {
                    const style = (Config.options.osk.style ?? "deck") === "deck" ? Translation.tr("Deck") : Translation.tr("Classic");
                    const auto = Config.options.osk.autoShow.enable ? Translation.tr("shows on touch") : Translation.tr("Super + K");
                    return `${style} · ${auto}`;
                }
                hasSwitch: true
                checked: GlobalStates.oskOpen
                onToggled: value => GlobalStates.oskOpen = value
                onOpenRequested: overlaysConfigRoot.open("overlays/KeyboardConfig.qml")
            }

            OverlayNavRow {
                symbol: "sports_esports"
                shape: MaterialShape.Shape.Clover4Leaf
                title: Translation.tr("Game overlay")
                summary: Translation.tr("Crosshair, media, notes, Discord voice and floating image")
                onOpenRequested: overlaysConfigRoot.open("widgets/GameOverlayConfig.qml")
            }

            OverlayNavRow {
                symbol: "auto_awesome"
                shape: MaterialShape.Shape.Sunny
                title: Translation.tr("Wallpaper upscaling")
                summary: Config.options.background.upscaylPrompt
                    ? Translation.tr("Offers Upscayl when a wallpaper is smaller than your screen")
                    : Translation.tr("Off: low-resolution wallpapers are applied without asking")
                hasOpen: false
                hasSwitch: true
                checked: Config.options.background.upscaylPrompt
                onToggled: value => Config.options.background.upscaylPrompt = value
            }

            OverlayNavRow {
                last: true
                symbol: "speed"
                shape: MaterialShape.Shape.SoftBurst
                title: Translation.tr("Performance HUD")
                summary: Translation.tr("FPS, 1% low, CPU, GPU, RAM, VRAM and battery over your games")
                onOpenRequested: overlaysConfigRoot.open("widgets/PerfMonitorConfig.qml")
            }
        }
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
