pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.common.functions as CF

import qs.modules.ii.background.widgets
import qs.modules.ii.background.wallpaper
import qs.modules.ii.background.lockscreen
import qs.modules.ii.background.parallax
import qs.modules.ii.background.overview
import qs.modules.ii.background.blur
import qs.modules.ii.editMode
import qs.modules.ii.background.shortcuts

PanelWindow {
    id: bgRoot

    required property var modelData
    required property var widgetStateManager
    property bool prioritizeStartup: false
    property bool sizeInitialized: false
    property bool initialDecode: false
    readonly property bool deferSizeProbe: initialDecode && !PanelSchedule.afterFirstPaint
    onDeferSizeProbeChanged: if (!deferSizeProbe && sizeInitialized) Qt.callLater(bgRoot.updateZoomScale)

    Connections {
        target: bgRoot.prioritizeStartup && PanelSchedule.waitingForWallpaperFrame
            && contentRoot.visible && wallpaperImage.startupPictureReady ? contentRoot.Window.window : null

        function onFrameSwapped() {
            PanelSchedule.finishStartupFrame("wallpaper", "frame");
        }
    }

    property bool anyWidgetIsDragging: (widgetStateManager?.draggingActive) ?? false

    // ── Edit Mode's viewport ──────────────────────────────────────────────────
    // The desktop stops being the whole screen and becomes an object on it. The wallpaper plane
    // here and the widget canvas in BackgroundWidgetsWindow take the same transform, derived
    // from the same pure function on the same inputs, on the one animated scalar GlobalStates
    // owns - so two windows in two scene graphs shrink as one rectangle. Only the screen the mode
    // is on shrinks (decision D4); every other screen reads progress 0 and the identity.
    readonly property string editScreenName: bgRoot.screen ? bgRoot.screen.name : ""
    readonly property bool isEditMonitor: GlobalStates.editModeMonitor !== "" && GlobalStates.editModeMonitor === bgRoot.editScreenName
    readonly property real editProgress: bgRoot.isEditMonitor ? GlobalStates.editProgress : 0
    readonly property var editViewport: EditModeInsets.viewportFor(bgRoot.editScreenName, bgRoot.width, bgRoot.height)
    readonly property real editShift: bgRoot.isEditMonitor
        ? CF.EditModeLogic.drawerTravel(bgRoot.editViewport) * GlobalStates.editDrawerProgress : 0
    readonly property var editTransform: CF.EditModeLogic.atProgress(bgRoot.editViewport, bgRoot.editProgress, bgRoot.editShift)
    // A scale about the top-left followed by a translation, as one matrix rather than a
    // [Scale, Translate] pair: the order a transform list composes in is exactly the kind of thing
    // that is wrong by a factor of the scale and still looks plausible. What it DRAWS is a scale
    // about the usable area's centre, and that is the geometry's doing: the offset it hands in is
    // the centring offset for the scale beside it, on every frame.
    readonly property matrix4x4 editMatrix: Qt.matrix4x4(
        bgRoot.editTransform.scale, 0, 0, bgRoot.editTransform.x,
        0, bgRoot.editTransform.scale, 0, bgRoot.editTransform.y,
        0, 0, 1, 0,
        0, 0, 0, 1)
    readonly property var editCardGeometry: CF.EditModeLogic.cardRect(bgRoot.editViewport, bgRoot.editProgress, bgRoot.width, bgRoot.height, bgRoot.editShift)
    readonly property rect editCard: Qt.rect(bgRoot.editCardGeometry.x, bgRoot.editCardGeometry.y, bgRoot.editCardGeometry.width, bgRoot.editCardGeometry.height)
    // The corner grows with the shrink, so a desktop at rest has no radius applied to it at all.
    readonly property real editCardRadius: Appearance.rounding.verylarge * bgRoot.editProgress
    property real baseWallpaperScale: 1 // Calculated scale from wallpaper size
    property int wallpaperWidth: modelData.width // Some reasonable init value, to be updated
    property int wallpaperHeight: modelData.height // Some reasonable init value, to be updated
    // Effects that capture the plane once wait for validated geometry.
    // The first image can decode against persisted dimensions or the output size.
    property bool wallpaperSizeKnown: false
    property bool wallpaperSizeFresh: false
    property int probedRevision: 0

    WallpaperSizeProbe {
        id: getWallpaperSizeProc
        property string requestedPath: ""
        property int requestedRevision: -1
        property bool current: requestedPath === bgRoot.wallpaperPath
            && requestedRevision === bgRoot.wallpaperRevision

        onSizeDetected: function(w, h) {
            if (!current)
                return;
            bgRoot.wallpaperWidth = w;
            bgRoot.wallpaperHeight = h;
            bgRoot.recalcWallpaperScale();
            const path = WallpaperLayout.cleanPath(requestedPath);
            const entries = Persistent.states.wallpaper.dimensions ?? {};
            if (path !== "" && (entries[path]?.width !== w || entries[path]?.height !== h)) {
                const next = {};
                for (const key of Object.keys(entries).filter(key => key !== path).slice(-15))
                    next[key] = entries[key];
                next[path] = { width: w, height: h };
                Persistent.states.wallpaper.dimensions = next;
            }
        }
        onExited: {
            wallpaperProbeTimeout.stop();
            if (current)
                bgRoot.finishSizeProbe();
            else
                Qt.callLater(bgRoot.updateZoomScale);
        }
    }

    Timer {
        id: wallpaperProbeTimeout
        interval: 3000
        onTriggered: {
            if (getWallpaperSizeProc.current)
                bgRoot.finishSizeProbe();
            getWallpaperSizeProc.running = false;
        }
    }

    function finishSizeProbe() {
        bgRoot.probedRevision = bgRoot.wallpaperRevision;
        bgRoot.wallpaperSizeKnown = true;
        bgRoot.wallpaperSizeFresh = true;
    }

    // ── Lock animation reusing the overview designs ─────────────────────────
    // "gnome" and "material-shape" hand the lock to the overview background
    // controller below, which then plays the exact same animations it plays
    // for the overview. A video wallpaper keeps the legacy zoom: image-based
    // effects cannot run on an animated plane.
    readonly property string lockEffectStyle: {
        const style = Config.options.lock.zoomAnimation?.style ?? "default";
        // The numeral styles draw over the plane or copy its geometry: one zoom fits both.
        if (Config.numeralLockLayout || (style !== "gnome" && style !== "material-shape"))
            return "default";
        return bgRoot.videoEffectsDisabled ? "default" : style;
    }
    readonly property bool lockEffectRequested: lockEffectStyle !== "default" && GlobalStates.screenLocked
    // Latched copy for the STYLE bindings only: it holds the lock's design
    // through the unlock rewind, so the close reverses the same effect instead
    // of morphing into the overview's preset mid-flight. `active` deliberately
    // reads the unlatched flag, or the progress would never rewind.
    property bool lockEffectActive: lockEffectRequested
    onLockEffectRequestedChanged: {
        if (lockEffectRequested)
            lockEffectActive = true;
        else if (Config.options.background.useBackgroundOverviewAlways ?? false)
            lockEffectActive = false; // progress is pinned at 1; nothing rewinds
        else
            lockEffectActive = lockEffectActive; // break the init binding, keep the value
    }
    Connections {
        target: overviewController
        function onProgressChanged() {
            if (!bgRoot.lockEffectRequested && overviewController.progress <= 0.001)
                bgRoot.lockEffectActive = false;
        }
    }

    LockAnimController {
        id: lockAnim
        baseScale: bgRoot.baseWallpaperScale
        hasWindowsInActiveWorkspace: bgRoot.hasWindowsInActiveWorkspace
        effectDriven: bgRoot.lockEffectStyle !== "default"
    }

    ParallaxController {
        id: parallax
        movableXSpace: bgRoot.movableXSpace
        movableYSpace: bgRoot.movableYSpace
        firstWorkspaceId: bgRoot.firstWorkspaceId
        lastWorkspaceId: bgRoot.lastWorkspaceId
        chunkSize: bgRoot.chunkSize
        verticalParallax: bgRoot.verticalParallax
        parallaxFrozen: lockAnim.parallaxFrozen
        wallpaperCentered: lockAnim.wallpaperCentered
        wallpaperIsVideo: bgRoot.videoEffectsDisabled
        activeWorkspaceId: {
            const monName = bgRoot.monitor?.name ?? "";
            if (GlobalStates.screenLocked && GlobalStates.lockSavedWorkspaces?.[monName])
                return GlobalStates.lockSavedWorkspaces[monName];
            if (GlobalStates.editMode && GlobalStates.editModeMonitor === monName && GlobalStates._editSavedWorkspace > 0)
                return GlobalStates._editSavedWorkspace;
            let activeId = bgRoot.monitor && bgRoot.monitor.activeWorkspace ? bgRoot.monitor.activeWorkspace.id : 1;
            return activeId > 1000000 ? (2147483647 - activeId) : activeId;
        }
    }

    OverviewBackgroundController {
        id: overviewController
        active: (Config.options.background.useBackgroundOverviewAlways ?? false)
            || bgRoot.lockEffectRequested
            || (GlobalStates.overviewBackgroundActive && (bgRoot.isOverviewMonitor || bgRoot.mirroredOverview))
            || (Boolean(Config.options.background?.zoomOutEnabled) && bgRoot.scratchpadOpenOnMonitor)
        // Only where the overview is what would zoom this wallpaper in the first place.
        held: GlobalStates.overviewDragging && bgRoot.isMonitorFocused && !bgRoot.lockEffectRequested
            && !GlobalStates.overviewUsesAppDrawer && Config.options.background.zoomOutEnabled
            && !(Config.options.background.useBackgroundOverviewAlways ?? false)
            && Config.options.overview.animationStyle !== "none"
        heldProgress: GlobalStates.gestureDragProgress
        style: bgRoot.lockEffectActive ? bgRoot.lockEffectStyle : Config.options.background.overviewBackgroundStyle
        lockDriven: bgRoot.lockEffectActive
        openHold: GlobalStates.overviewZoomHeld && (bgRoot.isOverviewMonitor || bgRoot.mirroredOverview) && !bgRoot.lockEffectActive
        legacyStyle: Config.options.background.zoomOutStyle
        videoEffectsDisabled: bgRoot.videoEffectsDisabled
        screenWidth: bgRoot.screen.width
        screenHeight: bgRoot.screen.height
        wallpaperWidth: bgRoot.wallpaperBoxWidth
        wallpaperHeight: bgRoot.wallpaperBoxHeight
        baseWallpaperScale: bgRoot.baseWallpaperScale
        parallaxX: bgRoot.videoEffectsDisabled ? 0 : parallax.parallaxX
        parallaxY: bgRoot.videoEffectsDisabled ? 0 : parallax.parallaxY
        wallpaperDisplacementX: bgRoot.videoEffectsDisabled ? 0 : (parallax.parallaxX - parallax.centeredX)
        wallpaperDisplacementY: bgRoot.videoEffectsDisabled ? 0 : (parallax.parallaxY - parallax.centeredY)
        wallpaperPath: bgRoot.wallpaperPath
        wallpaperSafetyTriggered: bgRoot.wallpaperSafetyTriggered
        realGnomeArea: {
            const name = bgRoot.screen?.name ?? "";
            const area = GlobalStates.realGnomeAreaFor(name) ?? Persistent.states.overview?.realGnomeAreas?.[name];
            return area ? Qt.rect(area.x, area.y, area.width, area.height) : Qt.rect(0, 0, 0, 0);
        }
    }

    readonly property bool isGnomeLikeOverview: overviewController.isGnomeLike

    // Publish the overview background transform for the overview's monitor.
    Binding {
        target: GlobalStates
        property: "overviewZoomScale"
        value: bgRoot.isGnomeLikeOverview ? overviewController.scale : 1.0
        when: bgRoot.isOverviewMonitor
    }
    Binding {
        target: GlobalStates
        property: "overviewZoomOriginX"
        value: bgRoot.isGnomeLikeOverview ? overviewController.scaleOriginX : 0.5
        when: bgRoot.isOverviewMonitor
    }
    Binding {
        target: GlobalStates
        property: "overviewZoomOriginY"
        value: bgRoot.isGnomeLikeOverview ? overviewController.scaleOriginY : 0.5
        when: bgRoot.isOverviewMonitor
    }

    // Expose properties from controllers for internal bindings
    readonly property bool lockAnimationActive: lockAnim.lockAnimationActive
    readonly property bool parallaxFrozen: lockAnim.parallaxFrozen
    readonly property real effectiveWallpaperScale: lockAnim.effectiveWallpaperScale
    readonly property real overviewCoverScale: overviewController.overviewCoverScale

    // Hide when fullscreen
    property var workspacesForMonitor: Hyprland.workspaces.values.filter(function(workspace) { return workspace.monitor && workspace.monitor.name == monitor.name; })
    readonly property bool isFullscreen: {
        const wl = HyprlandData.windowList;
        const monitorData = HyprlandData.monitors.find(m => m.name === (monitor ? monitor.name : ""));
        const activeWsId = monitorData?.activeWorkspace?.id;
        return wl.some(w => w.workspace?.id === activeWsId && w.fullscreen === 3);
    }
    property var activeWorkspace: workspacesForMonitor.filter(function(workspace) { return workspace.active; })[0]
    property bool hasWindowsInActiveWorkspace: {
        if (activeWorkspace == undefined) return false;
        let activeId = activeWorkspace.id;
        const monName = monitor?.name ?? "";
        if (GlobalStates.screenLocked && GlobalStates.lockSavedWorkspaces?.[monName])
            activeId = GlobalStates.lockSavedWorkspaces[monName];
        else if (GlobalStates.editMode && GlobalStates.editModeMonitor === monName && GlobalStates._editSavedWorkspace > 0)
            activeId = GlobalStates._editSavedWorkspace;
        else if (activeId > 1000000)
            activeId = 2147483647 - activeId;
        return HyprlandData.specialWindowsShown(monName)
            || HyprlandData.windowList.some(function(w) { return HyprlandData.sameWorkspace(w.workspace.id, activeId); });
    }
    // Deferred to avoid Wayland dispatch reentrancy crash in PanelWindow visibility
    property bool deferredFullscreen: false
    Timer {
        id: fullscreenDeferTimer
        interval: 50
        repeat: false
        onTriggered: bgRoot.deferredFullscreen = bgRoot.isFullscreen
    }
    onIsFullscreenChanged: fullscreenDeferTimer.restart()
    // Holds the first map until there is a picture (no black first frame), then
    // latches. startupPictureReady reads the items' `visible`, and an unmapped
    // layer surface has no window, so its items read invisible: un-gating again
    // (a static -> video switch reloads the poster while the video has no frame
    // yet) hid the window and nothing inside could ever bring it back.
    property bool pictureMappedOnce: false
    readonly property bool pictureReadyNow: wallpaperImage.startupPictureReady
        || bgRoot.videoEffectsDisabled
        || bgRoot.wallpaperSafetyTriggered
        || WallpaperLayout.cleanPath(bgRoot.wallpaperPath) === ""
    // Any change means it was true on one side of it (an initial true emits none).
    onPictureReadyNowChanged: bgRoot.pictureMappedOnce = true
    readonly property bool _pictureReadyToMap: bgRoot.pictureMappedOnce || bgRoot.pictureReadyNow
    visible: bgRoot._pictureReadyToMap
        && (GlobalStates.screenLocked || !bgRoot.deferredFullscreen || !(Config && Config.options && Config.options.background && Config.options.background.hideWhenFullscreen))

    // Workspaces calculations
    property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)
    readonly property var thisMonitorData: {
        const monName = bgRoot.monitor?.name ?? (bgRoot.screen?.name ?? "");
        return (HyprlandData.monitors ?? []).find(m => m.name === monName) ?? null;
    }
    readonly property bool scratchpadOpenOnMonitor: {
        const spec = bgRoot.thisMonitorData?.specialWorkspace;
        return Boolean(spec && spec.name !== "");
    }
    // Real Gnome shows the overview on every monitor, not just the focused one.
    readonly property bool mirroredOverview: GlobalStates.realGnomeMirrored && overviewController.isRealGnome
    readonly property bool isMonitorFocused: Quickshell.screens.length <= 1 || ((Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "") == (monitor ? monitor.name : ""))
    // The overview's monitor stays the one it opened on while the pointer roams.
    readonly property bool isOverviewMonitor: Quickshell.screens.length <= 1 || GlobalStates.overviewMonitor === (monitor ? monitor.name : "")
    readonly property bool loopEnabled: !videoEffectsDisabled && Config.options.background.parallax.loop
    readonly property var intensitySpans: [20, 15, 12, 10, 8, 7, 5, 4, 3, 2]
    readonly property int chunkSize: {
        let intensity = Config.options.background.parallax.intensity;
        if (intensity === undefined || isNaN(intensity)) intensity = 4;
        let idx = Math.max(1, Math.min(10, intensity)) - 1;
        return intensitySpans[idx] !== undefined ? intensitySpans[idx] : 10;
    }
    readonly property bool useWorkspaceMap: HyprlandData.workspaceMapActive
    readonly property var workspaceMap: Config.options.bar.workspaces.workspaceMap
    readonly property int monitorIndex: HyprlandData.workspaceMapIndex(modelData.name)
    readonly property int workspaceOffset: useWorkspaceMap ? workspaceMap[monitorIndex] : 0
    readonly property int workspaceGroup: {
        if (!loopEnabled)
            return 0;
        let activeId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : undefined;
        if (!activeId)
            return 0;
        const monName = monitor?.name ?? "";
        if (GlobalStates.screenLocked && GlobalStates.lockSavedWorkspaces?.[monName])
            activeId = GlobalStates.lockSavedWorkspaces[monName];
        else if (GlobalStates.editMode && GlobalStates.editModeMonitor === monName && GlobalStates._editSavedWorkspace > 0)
            activeId = GlobalStates._editSavedWorkspace;
        else if (activeId > 1000000)
            activeId = 2147483647 - activeId;
        if (activeId <= workspaceOffset)
            return 0;
        if (useWorkspaceMap && workspaceMap.length > monitorIndex + 1) {
            let nextMonitorStart = workspaceMap[monitorIndex + 1];
            if (activeId > nextMonitorStart)
                return 0;
        }
        let group = Math.floor((activeId - workspaceOffset - 1) / chunkSize);
        return Math.max(0, group);
    }
    property int firstWorkspaceId: workspaceOffset + workspaceGroup * chunkSize + 1
    property int lastWorkspaceId: workspaceOffset + (workspaceGroup + 1) * chunkSize

    // Wallpaper options
    property bool useSeparateLightModeWallpaper: Config.options && Config.options.background ? (Config.options.background.useSeparateLightModeWallpaper ?? false) : false
    property string lightModeWallpaperPath: Config.options && Config.options.background && Config.options.background.lightModeWallpaperPath ? Config.options.background.lightModeWallpaperPath : ""
    // ── This screen's own wallpaper and framing (services/WallpaperLayout.qml) ─
    // Edit Mode's Wallpaper catalogue can give a screen a picture of its own and
    // zoom, move or turn whichever picture it shows. A screen with neither is
    // exactly the desktop it always was: the shared wallpaper, in a plane of the
    // picture's own proportions.
    readonly property string ownWallpaperPath: WallpaperLayout.ownPathFor(bgRoot.editScreenName)
    // The file this screen's framings are keyed by (the video itself, for a
    // shared video, rather than its poster frame).
    readonly property string framingSourcePath: WallpaperLayout.sourcePathFor(bgRoot.editScreenName)
    // A framed picture is laid out in a plane of the SCREEN's proportions, so
    // the room the framing leaves - including what the cover fit crops off a
    // picture of another shape - is the user's to move through, and the
    // parallax, the lock's zoom-out and the overview all work on that plane
    // the way they work on any other. Read from the plane itself, so it turns
    // with the picture actually on screen rather than the config.
    readonly property bool wallpaperFramed: wallpaperImage.framed
    // Vertical workspace parallax sweeps the WHOLE picture: a framed plane of
    // the screen's proportions would leave it only the workspace zoom's sliver
    // around the framing's pan, so the plane keeps the picture's on-screen
    // height instead (the pan along that axis is the parallax's to drive).
    // A centred picture keeps the screen plane it letterboxes into.
    readonly property bool framedVerticalSweep: {
        if (!bgRoot.wallpaperFramed || bgRoot.videoEffectsDisabled || wallpaperImage.framingCentering > 0.001)
            return false;
        const p = Config.options.background.parallax;
        if (!p.enableWorkspace || bgRoot.wallpaperWidth <= 0 || bgRoot.wallpaperHeight <= 0)
            return false;
        return p.vertical || (p.autoVertical && bgRoot.framedPictureAspect > 1);
    }
    // Height over width of the picture as the framing turns it.
    readonly property real framedPictureAspect: CF.WallpaperFraming.isSideways(wallpaperImage.framingAngle)
        ? bgRoot.wallpaperWidth / Math.max(1, bgRoot.wallpaperHeight)
        : bgRoot.wallpaperHeight / Math.max(1, bgRoot.wallpaperWidth)
    readonly property real wallpaperBoxWidth: bgRoot.wallpaperFramed ? bgRoot.screen.width : bgRoot.wallpaperWidth
    readonly property real wallpaperBoxHeight: !bgRoot.wallpaperFramed ? bgRoot.wallpaperHeight
        : bgRoot.framedVerticalSweep ? Math.max(bgRoot.screen.height, bgRoot.screen.width * bgRoot.framedPictureAspect)
        : bgRoot.screen.height
    // The geometry Edit Mode's overlay turns a drag into a position with: the
    // plane a framed picture gets (the screen at the workspace zoom) and the
    // picture's own size in logical pixels (the unit the centred fit draws it
    // in), once the probe has measured it.
    readonly property var framingGeometry: ({
        "planeWidth": bgRoot.screen ? bgRoot.screen.width * bgRoot.baseWallpaperScale : 0,
        "planeHeight": bgRoot.screen ? bgRoot.screen.height * bgRoot.baseWallpaperScale : 0,
        "imageWidth": bgRoot.wallpaperSizeKnown ? wallpaperImage.logicalFileWidth : 0,
        "imageHeight": bgRoot.wallpaperSizeKnown ? wallpaperImage.logicalFileHeight : 0
    })
    onFramingGeometryChanged: bgRoot.publishFramingGeometry()
    function publishFramingGeometry() {
        const g = bgRoot.framingGeometry;
        WallpaperLayout.publishGeometry(bgRoot.editScreenName, g.planeWidth, g.planeHeight, g.imageWidth, g.imageHeight);
    }

    property bool wallpaperIsVideo: {
        // A screen of its own always shows a picture (WallpaperLayout only
        // takes images), whatever the shared wallpaper is.
        if (bgRoot.ownWallpaperPath !== "")
            return false;
        const path = Config.options && Config.options.background && Config.options.background.wallpaperPath ? Config.options.background.wallpaperPath : "";
        return Wallpapers.isVideoFile(path);
    }
    // The shell plays the video itself (background.videoBackend "shell"): image
    // effects keep working on it, and mpvpaper is not running.
    readonly property bool videoInShell: wallpaperIsVideo && Wallpapers.videoRenderedByShell
        && !(!Appearance.m3colors.darkmode && useSeparateLightModeWallpaper && lightModeWallpaperPath !== "")
    readonly property bool videoEffectsDisabled: (wallpaperIsVideo && !videoInShell) || Config.options.background.useWallpaperEngine
    // A picked video lands in the config at once, its poster frame only when switchwall.sh has
    // extracted it: until then thumbnailPath is the last video's. The picture on screen is
    // held over that gap, or the change played to the wrong poster and then jumped.
    readonly property bool videoPosterPending: {
        if (!bgRoot.videoInShell || bgRoot.heldWallpaperPath === "")
            return false;
        const video = String(Config.options.background.wallpaperPath ?? "");
        const name = video.slice(video.lastIndexOf("/") + 1);
        const thumb = String(Config.options.background.thumbnailPath ?? "");
        const poster = thumb.slice(thumb.lastIndexOf("/") + 1);
        return poster !== name + ".jpg" && !poster.startsWith(name + "@") && bgRoot.posterGivenUpFor !== video;
    }
    property string heldWallpaperPath: ""
    property string posterGivenUpFor: ""
    function holdWallpaperPath() {
        bgRoot.heldWallpaperPath = bgRoot.wallpaperPath;
    }
    Timer {
        // No poster is coming (ffmpeg failed, a thumbnail named by something else).
        interval: 4000
        running: bgRoot.videoPosterPending
        onTriggered: bgRoot.posterGivenUpFor = String(Config.options.background.wallpaperPath ?? "")
    }
    property string wallpaperPath: {
        if (bgRoot.ownWallpaperPath !== "")
            return bgRoot.ownWallpaperPath;
        if (!Appearance.m3colors.darkmode && useSeparateLightModeWallpaper && lightModeWallpaperPath !== "") {
            return lightModeWallpaperPath;
        }
        if (bgRoot.videoPosterPending)
            return bgRoot.heldWallpaperPath;
        if (wallpaperIsVideo) {
            const thumb = Config.options && Config.options.background && Config.options.background.thumbnailPath ? Config.options.background.thumbnailPath : "";
            if (thumb !== "") return thumb;
            return "";
        }
        const rawPath = Config.options && Config.options.background && Config.options.background.wallpaperPath ? Config.options.background.wallpaperPath : "";
        if (rawPath !== "")
            return rawPath;
        return `${Directories.assetsPath}/images/default_wallpaper.png`;
    }
    property bool useSeparateLockscreenWallpaper: Config.options && Config.options.background ? (Config.options.background.useSeparateLockscreenWallpaper ?? false) : false
    property string lockscreenWallpaperPath: {
        const rawPath = Config.options && Config.options.background && Config.options.background.lockscreenWallpaperPath ? Config.options.background.lockscreenWallpaperPath : "";
        if (rawPath !== "")
            return rawPath;
        return wallpaperPath;
    }
    property bool wallpaperSafetyTriggered: {
        const enabled = Config.options.workSafety.enable.wallpaper;
        const sensitiveWallpaper = (CF.StringUtils.stringListContainsSubstring(wallpaperPath.toLowerCase(), Config.options.workSafety.triggerCondition.fileKeywords));
        const sensitiveNetwork = (CF.StringUtils.stringListContainsSubstring(Network.networkName.toLowerCase(), Config.options.workSafety.triggerCondition.networkNameKeywords));
        return enabled && sensitiveWallpaper && sensitiveNetwork;
    }
    // The plane's proportions (wallpaperBox*), not the file's: the same thing
    // until the screen frames its picture.
    property real wallpaperToScreenRatio: Math.min(wallpaperBoxWidth / screen.width, wallpaperBoxHeight / screen.height)
    property real preferredWallpaperScale: videoEffectsDisabled ? 1.0 : Config.options.background.parallax.workspaceZoom
    property real movableXSpace: ((wallpaperBoxWidth / wallpaperToScreenRatio * baseWallpaperScale) - screen.width) / 2
    property real movableYSpace: ((wallpaperBoxHeight / wallpaperToScreenRatio * baseWallpaperScale) - screen.height) / 2

    readonly property real minSafeScale: {
        const w = wallpaperBoxWidth / wallpaperToScreenRatio * baseWallpaperScale;
        const h = wallpaperBoxHeight / wallpaperToScreenRatio * baseWallpaperScale;
        if (w <= 0 || h <= 0)
            return 1.0;
        return Math.max(screen.width / w, screen.height / h);
    }

    readonly property bool verticalParallax: !videoEffectsDisabled && ((Config.options.background.parallax.autoVertical && wallpaperBoxHeight > wallpaperBoxWidth) || Config.options.background.parallax.vertical)
    // Colors
    property bool shouldBlur: (GlobalStates.lockLookFor(bgRoot.editScreenName) && Config.options.lock.blur.enable)
    property color dominantColor: Appearance.colors.colPrimary // Default, to be changed
    property bool dominantColorIsDark: dominantColor.hslLightness < 0.5
    property color colText: {
        if (wallpaperSafetyTriggered)
            return CF.ColorUtils.mix(Appearance.colors.colOnLayer0, Appearance.colors.colPrimary, 0.75);
        return (GlobalStates.lockLookFor(bgRoot.editScreenName) && shouldBlur) ? Appearance.colors.colOnLayer0 : CF.ColorUtils.colorWithLightness(Appearance.colors.colPrimary, (dominantColorIsDark ? 0.8 : 0.12));
    }
    // Video Wallpaper Parallax via mpv IPC
    readonly property real videoPanX: (0.5 - parallax.effectiveValueX) * 0.08
    readonly property real videoPanY: (0.5 - parallax.effectiveValueY) * 0.08

    onVideoPanXChanged: bgRoot.sendMpvPan()
    onVideoPanYChanged: bgRoot.sendMpvPan()

    function sendMpvPan() {
        if (!bgRoot.wallpaperIsVideo || bgRoot.videoInShell || !bgRoot.screen) return;
        const sock = "/tmp/mpvpaper-" + bgRoot.screen.name + ".sock";
        const px = videoPanX.toFixed(4);
        const py = videoPanY.toFixed(4);
        const cmdX = '{"command":["set_property","video-pan-x",' + px + ']}';
        const cmdY = '{"command":["set_property","video-pan-y",' + py + ']}';
        Quickshell.execDetached(["bash", "-c", "printf '%s\\n%s\\n' '" + cmdX + "' '" + cmdY + "' | socat - UNIX-CONNECT:" + sock + " >/dev/null 2>&1"]);
    }

    Behavior on colText {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    readonly property bool isScrollingLayout: GlobalStates.scrollingLayoutActive

    property var zoomLevels: ({
        "in": {
            default: 1.04,
            zoomed: 1
        },
        "out": {
            default: 1,
            zoomed: 1.01
        }
    })

    property real defaultRatio: zoomInStyle ? zoomLevels.in.default : zoomLevels.out.default
    property real zoomedRatio: zoomInStyle ? zoomLevels.in.zoomed : zoomLevels.out.zoomed

    readonly property bool zoomInStyle: !videoEffectsDisabled && Config.options.overview.scrollingStyle.zoomStyle === "in"
    readonly property bool showOpeningAnimation: Config.options.overview.showOpeningAnimation && Config.options.overview.animationStyle !== "none"

    property bool overviewOpen: GlobalStates.classicOverviewOpen

    property real scaleAnimated: !videoEffectsDisabled && GlobalStates.classicOverviewOpen && showOpeningAnimation ? zoomedRatio : defaultRatio
    Behavior on scaleAnimated {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    // Layer props
    screen: modelData
    exclusionMode: ExclusionMode.Ignore
    // Keep the wallpaper below the dedicated widgets surface. Both used to be
    // mapped in WlrLayer.Bottom, where Hyprland's map order could leave the
    // wallpaper above the widgets after startup or a reload.
    // Media Mode has its own short-lived Overlay window. Promoting this
    // permanent fullscreen surface as well creates two competing input regions
    // and can leave the wallpaper above the interactive media controls.
    WlrLayershell.layer: WlrLayer.Background
    // Media Mode owns focus in a short-lived dedicated PanelWindow. Keeping the
    // persistent wallpaper window focusable would make both surfaces compete.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell:background"
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    // Keep PanelWindow.color as a literal "transparent" so QQuickWindow never
    // initializes its Wayland/EGL clear color with Qt's default Qt::white
    // before JS bindings settle (which caused a brief full-screen white flash).
    color: "transparent"

    function wallpaperGeometryChanged() {
        if (!bgRoot.sizeInitialized)
            return;
        bgRoot.initialDecode = false;
        bgRoot.wallpaperSizeFresh = false;
        Qt.callLater(bgRoot.updateZoomScale);
    }

    onWallpaperPathChanged: {
        // Later: the binding that is changing right now reads it.
        Qt.callLater(bgRoot.holdWallpaperPath);
        wallpaperGeometryChanged();
    }
    readonly property int wallpaperRevision: WallpaperLayout.revisionOf(bgRoot.wallpaperPath)
    onWallpaperRevisionChanged: wallpaperGeometryChanged()
    onPreferredWallpaperScaleChanged: bgRoot.recalcWallpaperScale()

    function recalcWallpaperScale() {
        const width = bgRoot.wallpaperWidth;
        const height = bgRoot.wallpaperHeight;
        const screenW = bgRoot.screen.width;
        const screenH = bgRoot.screen.height;
        if (width <= 0 || height <= 0 || screenW <= 0 || screenH <= 0) return;
        
        let targetScale = bgRoot.preferredWallpaperScale;
        
        if (Config.options.background.blurWhenWindowsOpen || Config.options.lock.blur.enable) {
            targetScale *= 1.03;
        }
        
        bgRoot.baseWallpaperScale = targetScale;
    }

    function updateZoomScale() {
        if (bgRoot.deferSizeProbe || getWallpaperSizeProc.running)
            return;
        const path = WallpaperLayout.cleanPath(bgRoot.wallpaperPath);
        if (path === "") {
            bgRoot.finishSizeProbe();
            return;
        }
        getWallpaperSizeProc.requestedPath = bgRoot.wallpaperPath;
        getWallpaperSizeProc.requestedRevision = bgRoot.wallpaperRevision;
        getWallpaperSizeProc.path = path;
        getWallpaperSizeProc.running = true;
        wallpaperProbeTimeout.restart();
    }

    property bool mediaModeOpen: mediaModeLoader.active
    property bool mediaModeRegistered: false
    property string registeredMediaModeScreenName: ""
    property int _lastCloseAllTrigger: 0
    property int _lastMediaModeRequestSerial: 0

    function registerMediaMode() {
        if (bgRoot.mediaModeRegistered)
            return;

        const screenName = bgRoot.screen ? bgRoot.screen.name : "";
        bgRoot.mediaModeRegistered = true;
        bgRoot.registeredMediaModeScreenName = screenName;
        GlobalStates.setMediaModeActiveForScreen(screenName, true);
        GlobalStates.mediaModeCount++;
        LyricsService.mediaModeOpenCount++;
    }

    function releaseMediaModeRegistration() {
        if (!bgRoot.mediaModeRegistered)
            return;

        // Video is shared. Stop only after the last committed close.
        if (GlobalStates.mediaModeCount === 1)
            MusicVideoService.stopVideo();
        const screenName = bgRoot.registeredMediaModeScreenName;
        bgRoot.mediaModeRegistered = false;
        bgRoot.registeredMediaModeScreenName = "";
        GlobalStates.setMediaModeActiveForScreen(screenName, false);
        GlobalStates.mediaModeCount = Math.max(0, GlobalStates.mediaModeCount - 1);
        LyricsService.mediaModeOpenCount = Math.max(0, LyricsService.mediaModeOpenCount - 1);
    }

    function openMediaMode() {
        // A second toggle can arrive during the existing focus handoff.
        if (mediaModeTeardown.running) {
            mediaModeTeardown.stop();
            if (mediaModeLoader.item)
                mediaModeLoader.item.releasingFocus = false;
        }
        if (mediaModeLoader.active)
            return;
        mediaModeLoader.active = true;
    }

    function toggleMediaMode() {
        if (!bgRoot.isMonitorFocused && Config.options.background.mediaMode.togglePerMonitor)
            return;
        if (mediaModeLoader.active && !mediaModeTeardown.running)
            bgRoot.closeMediaMode();
        else
            bgRoot.openMediaMode();
    }

    // The media mode surface takes keyboard focus on demand, and it is a
    // short-lived window: destroying it while it still holds that focus leaves
    // the compositor routing input at a surface that no longer exists, and every
    // click on the shell is swallowed until some other focus-taking window (the
    // dashboard, a popup) resets the seat.
    //
    // Before media mode got its own window this could not happen: the surface
    // was the wallpaper's, it outlived the mode, and its focus was bound to
    // `mediaModeOpen ? OnDemand : None` — released while the surface was still
    // alive. The dedicated window has to do that release explicitly.
    property Timer mediaModeTeardown: Timer {
        // One frame is enough for the set_keyboard_interactivity(none) commit to
        // reach the compositor; this is deliberately a little longer.
        interval: 60
        repeat: false
        onTriggered: {
            if (mediaModeLoader.active)
                mediaModeLoader.active = false;
            bgRoot.releaseMediaModeRegistration();
        }
    }

    function closeMediaMode() {
        if (!mediaModeLoader.active) {
            // Idempotent: teardown also has to work while a monitor is
            // disappearing, when the loader is already gone.
            bgRoot.releaseMediaModeRegistration();
            return;
        }
        if (mediaModeLoader.item) {
            mediaModeLoader.item.releasingFocus = true;
            bgRoot.mediaModeTeardown.restart();
            return;
        }
        mediaModeLoader.active = false;
        bgRoot.releaseMediaModeRegistration();
    }

    function restoreWallpaperColors() {
        if (Config.options.appearance.palette.type.startsWith("scheme")
                && !GlobalStates.mediaModeActive
                && bgRoot.isMonitorFocused) {
            // Restore only after every BackgroundRoot has released its media
            // mode registration.
            Quickshell.execDetached([
                Directories.wallpaperSwitchScriptPath,
                "--noswitch",
                "--color", "clear",
                "--mode", Appearance.m3colors.darkmode ? "dark" : "light"
            ]);
        }
    }

    function applyCurrentWallpaper() {
        if (useSeparateLightModeWallpaper && !Appearance.m3colors.darkmode && lightModeWallpaperPath !== "") {
            Wallpapers.applyLightModeWallpaper(lightModeWallpaperPath);
        } else if (Config.options.background.wallpaperPath !== "") {
            Wallpapers.apply(Config.options.background.wallpaperPath);
        }
    }

    Connections {
        target: GlobalStates
        function onMediaModeActiveChanged() {
            if (!GlobalStates.mediaModeActive) {
                LyricsService.shellColorChanged = false;
                bgRoot.restoreWallpaperColors();
            }
        }
    }

    // ── Media mode entrance ──────────────────────────────────────────────────
    // Promoting this window from WlrLayer.Background to WlrLayer.Overlay is a
    // hard cut: the wallpaper lands in front of every window in a single frame,
    // and the media UI fading in behind that reads as "no animation at all".
    // Fading the surface content instead makes media mode dissolve in over
    // whatever was on screen.
    //
    // Guarded on there being something behind us. On an empty workspace the
    // promotion is invisible anyway, and fading from zero would flash the
    // compositor's black through — this window *is* the wallpaper.
    property real mediaModeContentFade: 1.0

    SequentialAnimation {
        id: mediaModeEnterFade
        // Not a Behavior: the drop to zero has to land in the same frame as the
        // promotion, and only the way back up is animated.
        PropertyAction {
            target: bgRoot
            property: "mediaModeContentFade"
            value: 0
        }
        NumberAnimation {
            target: bgRoot
            property: "mediaModeContentFade"
            to: 1
            duration: Math.round(320 * Appearance.animMultiplier)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }
    }

    onMediaModeOpenChanged: {
        if (mediaModeOpen) {
            if (bgRoot.hasWindowsInActiveWorkspace)
                mediaModeEnterFade.restart();
            else
                bgRoot.mediaModeContentFade = 1;
        } else {
            mediaModeEnterFade.stop();
            bgRoot.mediaModeContentFade = 1;
        }
    }

    Component.onCompleted: {
        bgRoot.heldWallpaperPath = bgRoot.wallpaperPath;
        GlobalStates.registerOverviewBackgroundController(bgRoot.screen ? bgRoot.screen.name : "", overviewController);
        DepthEffect.registerPlane(bgRoot.screen ? bgRoot.screen.name : "", wallpaperImage);
        bgRoot.publishFramingGeometry();
        // Do not re-run matugen / switchwall on quickshell reload/startup.
        // Theme colors and wallpaper are already persisted on disk.
        bgRoot.probedRevision = bgRoot.wallpaperRevision;
        if (bgRoot.prioritizeStartup && PanelSchedule.waitingForWallpaperFrame) {
            const path = WallpaperLayout.cleanPath(bgRoot.wallpaperPath);
            const size = Persistent.states.wallpaper.dimensions?.[path];
            if (bgRoot.wallpaperRevision === 0 && size?.width > 0 && size?.height > 0) {
                bgRoot.wallpaperWidth = size.width;
                bgRoot.wallpaperHeight = size.height;
                bgRoot.recalcWallpaperScale();
                bgRoot.wallpaperSizeFresh = true;
            }
            if (PanelSchedule.traceStartup)
                console.info("II_BOOT wallpaper dimensions", bgRoot.wallpaperSizeFresh ? "cache-hit" : "uncached");
            bgRoot.initialDecode = true;
            if (bgRoot.videoEffectsDisabled || bgRoot.wallpaperSafetyTriggered || (path === "" && !bgRoot.videoInShell))
                PanelSchedule.finishStartupFrame("wallpaper", "no-shell-picture");
        }
        bgRoot.sizeInitialized = true;
        bgRoot.updateZoomScale();
    }

    Component.onDestruction: {
        bgRoot.releaseMediaModeRegistration();
        GlobalStates.unregisterOverviewBackgroundController(bgRoot.screen ? bgRoot.screen.name : "", overviewController);
        DepthEffect.unregisterPlane(bgRoot.screen ? bgRoot.screen.name : "", wallpaperImage);
    }

    Item {
        id: contentRoot
        anchors.fill: parent
        opacity: bgRoot.mediaModeContentFade
        visible: GlobalStates.screenLocked || !bgRoot.deferredFullscreen || !(Config && Config.options && Config.options.background && Config.options.background.hideWhenFullscreen)

        Rectangle {
            anchors.fill: parent
            visible: bgRoot.wallpaperSafetyTriggered && !(bgRoot.wallpaperIsVideo && !bgRoot.videoInShell)
            color: CF.ColorUtils.mix(Appearance.colors.colLayer0, Appearance.colors.colPrimary, 0.75)
            Behavior on color {
                enabled: bgRoot.sizeInitialized
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }

        LockRippleEffect {
            id: wallpaperRipple
            screenName: bgRoot.editScreenName
        }

        WallpaperImage {
            id: wallpaperImage
            parent: wallpaperRipple
            unlockRippleActive: wallpaperRipple.active
            desktopGroupOpen: DesktopShortcuts.openGroupScreens.includes(bgRoot.editScreenName)
            overviewController: overviewController
            screen: bgRoot.screen
            wallpaperPath: bgRoot.wallpaperPath
            lockscreenWallpaperPath: bgRoot.lockscreenWallpaperPath
            useSeparateLockscreenWallpaper: bgRoot.useSeparateLockscreenWallpaper
            wallpaperIsVideo: bgRoot.wallpaperIsVideo && !bgRoot.videoInShell
            shellVideoPosterPending: bgRoot.videoPosterPending
            shellVideoPath: bgRoot.videoInShell ? (Config.options.background.wallpaperPath ?? "") : ""
            wallpaperSafetyTriggered: bgRoot.wallpaperSafetyTriggered
            preferredWallpaperScale: bgRoot.preferredWallpaperScale
            effectiveWallpaperScale: bgRoot.effectiveWallpaperScale
            baseWallpaperScale: bgRoot.baseWallpaperScale
            wallpaperWidth: bgRoot.wallpaperBoxWidth
            wallpaperHeight: bgRoot.wallpaperBoxHeight
            fileWidth: bgRoot.wallpaperWidth
            fileHeight: bgRoot.wallpaperHeight
            framingKey: bgRoot.framingSourcePath
            wallpaperSizeKnown: bgRoot.wallpaperSizeKnown
            wallpaperSizeFresh: bgRoot.wallpaperSizeFresh
            allowInitialDecode: bgRoot.initialDecode
            probedRevision: bgRoot.probedRevision
            wallpaperToScreenRatio: bgRoot.wallpaperToScreenRatio
            movableXSpace: bgRoot.movableXSpace
            movableYSpace: bgRoot.movableYSpace
            minSafeScale: bgRoot.minSafeScale
            parallaxX: bgRoot.videoEffectsDisabled ? 0 : parallax.parallaxX
            parallaxY: bgRoot.videoEffectsDisabled ? 0 : parallax.parallaxY
            effectiveValueX: bgRoot.videoEffectsDisabled ? 0.5 : parallax.effectiveValueX
            effectiveValueY: bgRoot.videoEffectsDisabled ? 0.5 : parallax.effectiveValueY
            scaleValue: overviewController ? overviewController.scale : 1.0
            scaleOriginX: overviewController ? overviewController.scaleOriginX : bgRoot.screen.width / 2
            scaleOriginY: overviewController ? overviewController.scaleOriginY : bgRoot.screen.height / 2
            scaleProgress: overviewController ? overviewController.scaleProgress : 0.0
            anyWidgetIsDragging: bgRoot.anyWidgetIsDragging
            mediaModeOpen: bgRoot.mediaModeOpen
            lockAnimationActive: bgRoot.lockAnimationActive
            hasWindowsInActiveWorkspace: bgRoot.hasWindowsInActiveWorkspace
            editMatrix: bgRoot.editMatrix
            // The same per-monitor scalar the plane's own shrink is built from,
            // so the wallpaper's parallax ramps to centre on the mode's clock
            // exactly like the widget canvas does. Reading the global boolean
            // here would centre every monitor.
            editProgress: bgRoot.editProgress
        }

        // The desktop menu when there is no widget surface to ask for it: with no widget shown
        // the widgets window is unmapped and a right-click lands here, on the wallpaper.
        MouseArea {
            anchors.fill: parent
            z: 0
            // The button is filtered by hand rather than trusted to acceptedButtons:
            // parenting any pointer handler - the TapHandler below - makes Qt widen the
            // item to Qt.AllButtons, so the line above stops being the whole story and a
            // left click would open the menu too.
            acceptedButtons: Qt.RightButton
            onClicked: mouse => {
                if (mouse.button !== Qt.RightButton)
                    return;
                GlobalStates.openDesktopMenu(bgRoot.editScreenName, mouse.x, mouse.y);
            }

            // A long press on the wallpaper: opens the desktop menu at the touch position.
            DesktopHoldRing { handler: bgRootLongPress }
            TapHandler {
                id: bgRootLongPress
                gesturePolicy: TapHandler.DragThreshold
                onLongPressed: {
                    GlobalStates.openDesktopMenu(bgRoot.editScreenName, bgRootLongPress.point.position.x, bgRootLongPress.point.position.y);
                }
            }
        }

        DesktopShortcutDropArea {
            anchors.fill: parent
            screenName: bgRoot.editScreenName
        }

        DesktopIconPlates {
            anchors.fill: parent
            screenName: bgRoot.editScreenName
        }

        // Edit Mode's card: the blurred backdrop, corner, shadow and edge around the shrunk
        // desktop, drawn over the wallpaper and cut out to the card. Loaded only while the mode is
        // on or animating, so at rest nothing here exists. Non-interactive: the widgets surface
        // above owns every click.
        Loader {
            id: editCardLoader
            anchors.fill: parent
            z: 1
            enabled: false
            active: bgRoot.editProgress > 0
            opacity: Math.max(0, Math.min(1, bgRoot.editProgress))
            sourceComponent: EditModeCard {
                wallpaperLayer: wallpaperImage.wallpaperPlanesItem
                card: bgRoot.editCard
                cardRadius: bgRoot.editCardRadius
            }
        }

        // This composition layer must stay in the screen coordinate space.
        // WallpaperImage is transformed by the Gnome-like overview, but the
        // transparent-bar fade must remain anchored below the real bar. Sampling
        // WallpaperImage keeps the blur in sync with its rendered wallpaper.
        BarGradientOverlay {
            sourceItem: wallpaperImage
            lockLook: GlobalStates.lockLookFor(bgRoot.editScreenName)
            shellVideo: wallpaperImage.plainShellVideo
            shellVideoMotion: wallpaperImage.planeMotion
            screenWidth: bgRoot.screen.width
            screenHeight: bgRoot.screen.height
        }

        DockGradientOverlay {
            sourceItem: wallpaperImage
            screenName: bgRoot.editScreenName
            lockLook: GlobalStates.lockLookFor(bgRoot.editScreenName)
            shellVideo: wallpaperImage.plainShellVideo
            shellVideoMotion: wallpaperImage.planeMotion
            screenWidth: bgRoot.screen.width
            screenHeight: bgRoot.screen.height
        }

        // Always On Display over the lock: pure black in place of the wallpaper, under
        // the widgets window (which keeps the widgets, in grey) and the lock surface
        // (which slides its islands away). See OledSaver.qml for the desktop side.
        Rectangle {
            anchors.fill: parent
            z: 2
            color: "black"
            // Edit Mode's AOD tab shows the same black on the card, at the tab's pace.
            opacity: Math.max(GlobalStates.screenLocked && GlobalStates.oledSaverMonitors.includes(bgRoot.editScreenName) ? 1 : 0,
                bgRoot.isEditMonitor ? GlobalStates.editAodProgress : 0)
            visible: opacity > 0
            // The tab's scalar is already animated.
            Behavior on opacity {
                enabled: !GlobalStates.editMode
                animation: Appearance.animation.elementMoveSlow.numberAnimation.createObject(this)
            }
        }

        GlobalShortcut {
            name: "mediaModeToggle"
            description: "Toggles media mode on press"

            onPressed: {
                // The global shortcut exists once per BackgroundRoot and has
                // always owned the monitor-aware toggle directly. Keep this
                // proven route independent from the cross-surface intent used
                // by future quick toggles and MPRIS Raise.
                bgRoot.toggleMediaMode();
            }
        }

        Connections {
            target: GlobalStates
            function onMediaModeRequestSerialChanged() {
                if (GlobalStates.mediaModeRequestSerial <= bgRoot._lastMediaModeRequestSerial)
                    return;
                bgRoot._lastMediaModeRequestSerial = GlobalStates.mediaModeRequestSerial;
                if (GlobalStates.mediaModeRequestedAction === "open") {
                    if ((!bgRoot.mediaModeOpen || bgRoot.mediaModeTeardown.running) && (bgRoot.isMonitorFocused || !Config.options.background.mediaMode.togglePerMonitor))
                        bgRoot.openMediaMode();
                } else if (GlobalStates.mediaModeRequestedAction === "close") {
                    bgRoot.closeMediaMode();
                } else {
                    bgRoot.toggleMediaMode();
                }
            }

            function onMediaModeCloseAllTriggerChanged() {
                if (GlobalStates.mediaModeCloseAllTrigger <= bgRoot._lastCloseAllTrigger)
                    return;
                bgRoot._lastCloseAllTrigger = GlobalStates.mediaModeCloseAllTrigger;
                if (mediaModeLoader.active || bgRoot.mediaModeRegistered)
                    bgRoot.closeMediaMode();
            }
        }

        // Fullscreen effects must not share the wallpaper's permanent QQuickWindow.
        // Destroying only their Item tree leaves large render targets in that
        // window's scenegraph/resource pools. A dedicated short-lived window gives
        // Qt/RHI a real teardown boundary on every close.
        Scope {
            id: mediaModeWindowScope

            LazyLoader {
                id: mediaModeLoader

                active: false
                onActiveChanged: {
                    if (active) {
                        bgRoot.registerMediaMode();
                    } else {
                        bgRoot.releaseMediaModeRegistration();
                    }
                }

                component: PanelWindow {
                    id: mediaModeWindow

                    screen: bgRoot.screen
                    visible: true
                    color: "transparent"
                    exclusionMode: ExclusionMode.Ignore
                    exclusiveZone: 0

                    WlrLayershell.namespace: "quickshell:mediaMode"
                    WlrLayershell.layer: WlrLayer.Overlay
                    // Handed back before the window is destroyed — see
                    // closeMediaMode(). A short-lived layer surface must never
                    // die holding keyboard focus.
                    property bool releasingFocus: false
                    WlrLayershell.keyboardFocus: mediaModeWindow.releasingFocus
                        ? WlrKeyboardFocus.None
                        : WlrKeyboardFocus.OnDemand

                    anchors {
                        top: true
                        bottom: true
                        left: true
                        right: true
                    }

                    Loader {
                        id: mediaModeContent
                        anchors.fill: parent
                        source: Qt.resolvedUrl("MediaMode.qml")
                    }

                    Connections {
                        target: mediaModeContent.item
                        function onCloseRequested(allMonitors) {
                            if (allMonitors)
                                GlobalStates.mediaModeCloseAllTrigger++;
                            else
                                bgRoot.closeMediaMode();
                        }
                    }
                }
            }
        }
    }
}
