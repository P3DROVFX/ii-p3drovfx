pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Qt5Compat.GraphicalEffects as GE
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
import qs.modules.ii.background.depth
import qs.modules.ii.lock
import qs.modules.common.panels.lock
import qs.modules.ii.editMode
import qs.modules.ii.oledSaver

import qs.modules.ii.background.shortcuts
PanelWindow {
    id: bgWidgetsWindow

    required property var modelData
    required property var widgetStateManager

    /**
     * Extra content for the widget canvas, supplied by the panel family.
     *
     * This surface owns the whole screen's input region on the Bottom layer, so a second
     * desktop surface underneath it can render but can never be touched. Anything else that
     * belongs *on the desktop* — the tablet family's home-screen app icons — therefore has
     * to live on this canvas rather than beside it. Loaded inside the canvas, so it shares
     * the same coordinate space, parallax and lock choreography as the widgets do.
     *
     * Null for the ii family, which puts nothing else on the desktop.
     */
    property Component canvasOverlay: null

    screen: modelData
    readonly property var overviewController: GlobalStates.overviewBackgroundControllerFor(bgWidgetsWindow.screen ? bgWidgetsWindow.screen.name : "")
    readonly property bool isGnomeLikeOverview: overviewController && overviewController.isGnomeLike
    // The window's NET content scale: the product of every transform the
    // scene graph stacks over layer coordinates before pixels reach the
    // monitor — the gnome-like opening ratio, the overview's Scale (camera-
    // push holds 1.09 while it is up, and the always-on background overview
    // keeps it up permanently), and Edit Mode's shrink. Modal cards undo
    // this one number to land at exactly 1:1; cancelling only the edit
    // matrix left the menu sampled at the overview's 1.09 — off its native
    // grid, jagged text and icons, which is what the 2026-09-18 editMode
    // screenshot showed. Mirrors transformContainer's three transforms
    // term for term; if one of them changes, this changes with it.
    readonly property real contentScale:
        (bgWidgetsWindow.isGnomeLikeOverview && !bgWidgetsWindow.isScrollingLayout
            ? bgWidgetsWindow.defaultRatio : 1.0)
        * (bgWidgetsWindow.overviewController && bgWidgetsWindow.overviewController.followWidgetsScale
            ? bgWidgetsWindow.overviewController.scale : 1.0)
        * bgWidgetsWindow.editTransform.scale

    // Edit Mode's viewport: the same pure function, on the same inputs, on the same scalar as the
    // wallpaper surface (BackgroundRoot), so the canvas and the wallpaper shrink as one rectangle
    // across the two scene graphs. Only the screen the mode is on shrinks (decision D4).
    readonly property string editScreenName: bgWidgetsWindow.screen ? bgWidgetsWindow.screen.name : ""
    readonly property bool isEditMonitor: GlobalStates.editModeMonitor !== "" && GlobalStates.editModeMonitor === bgWidgetsWindow.editScreenName
    readonly property real editProgress: bgWidgetsWindow.isEditMonitor ? GlobalStates.editProgress : 0
    readonly property var editViewport: EditModeInsets.viewportFor(bgWidgetsWindow.editScreenName, bgWidgetsWindow.width, bgWidgetsWindow.height)
    // The desktop's sideways travel while the drawer is open: the shortfall
    // between the card's free right margin and the drawer's width, on the
    // drawer's own scalar. Zero when the card already leaves room.
    readonly property real editShift: bgWidgetsWindow.isEditMonitor
        ? CF.EditModeLogic.drawerTravel(bgWidgetsWindow.editViewport) * GlobalStates.editDrawerProgress : 0
    readonly property var editTransform: CF.EditModeLogic.atProgress(bgWidgetsWindow.editViewport, bgWidgetsWindow.editProgress, bgWidgetsWindow.editShift)
    readonly property matrix4x4 editMatrix: Qt.matrix4x4(
        bgWidgetsWindow.editTransform.scale, 0, 0, bgWidgetsWindow.editTransform.x,
        0, bgWidgetsWindow.editTransform.scale, 0, bgWidgetsWindow.editTransform.y,
        0, 0, 1, 0,
        0, 0, 0, 1)
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Bottom
    // One namespace per screen: the compositor blur rule is per namespace, and a screen whose
    // widgets blur themselves under windows must not strip the glass off the others.
    WlrLayershell.namespace: "quickshell:backgroundWidgets:" + bgWidgetsWindow.editScreenName
    // Wayland gives no client the global key stream: without keyboard focus,
    // Qt's modifier state stays empty and mouse.modifiers is always 0, which
    // makes the Ctrl-to-bypass-snap drag gesture undetectable. While a widget
    // drag is active we take OnDemand focus so real modifier events flow in;
    // dropping it on release hands focus back to the previously focused app.
    // A marquee selection and Edit Mode hold it the same way: the arrows,
    // Escape and the mode's own keys arrive on this surface and nowhere else.
    // Edit Mode's keys - Escape, the arrows, Ctrl+Z, Ctrl+F - arrive on this
    // surface and nowhere else, but OnDemand focus is only granted once the
    // user clicks THIS surface: entering the mode from a keybind left the whole
    // Escape ladder dead until the wallpaper happened to be clicked. Exclusive
    // takes the keyboard at once, and is downgraded a beat later because
    // holding it also holds pointer focus, which would make the toolbar and the
    // drawer unclickable ([[layershell-keyboardfocus-steals-pointer]]).
    property bool editFocusSeed: false
    Timer {
        id: editFocusSeedTimer
        interval: 120
        onTriggered: bgWidgetsWindow.editFocusSeed = false
    }
    function seedEditFocus() {
        if (!GlobalStates.editMode || !bgWidgetsWindow.isEditMonitor || GlobalStates.editSearchFocused)
            return;
        bgWidgetsWindow.editFocusSeed = true;
        editFocusSeedTimer.restart();
    }
    Connections {
        target: GlobalStates
        function onEditModeChanged() {
            if (GlobalStates.editMode) {
                bgWidgetsWindow.seedEditFocus();
                return;
            }
            bgWidgetsWindow.editFocusSeed = false;
            editFocusSeedTimer.stop();
        }
        // The catalogue's search borrows the keyboard for the chrome's surface;
        // this takes it straight back, so Escape works again on the next press
        // rather than on the next click.
        function onEditSearchFocusedChanged() {
            if (!GlobalStates.editSearchFocused)
                bgWidgetsWindow.seedEditFocus();
        }
    }
    // A widget's text field on this screen wants the keyboard. Same seed as Edit
    // Mode: Exclusive for a beat so the keys arrive at once, then OnDemand so a
    // click elsewhere takes them away again.
    readonly property bool widgetTyping: GlobalStates.widgetTypingOwner.length > 0
        && GlobalStates.widgetTypingOwner.startsWith(bgWidgetsWindow.editScreenName + "|")
    property bool typingFocusSeed: false
    Timer {
        id: typingFocusSeedTimer
        interval: 120
        onTriggered: bgWidgetsWindow.typingFocusSeed = false
    }
    onWidgetTypingChanged: {
        bgWidgetsWindow.typingFocusSeed = bgWidgetsWindow.widgetTyping;
        if (bgWidgetsWindow.widgetTyping)
            typingFocusSeedTimer.restart();
    }
    // An icon's menu or rename opened from another surface (the desktop
    // menu's New folder) has no click on this one to earn OnDemand focus.
    readonly property bool iconsDialogOpen: desktopIcons.item?.dialogOpen ?? false
    onIconsDialogOpenChanged: {
        if (!bgWidgetsWindow.iconsDialogOpen)
            return;
        bgWidgetsWindow.typingFocusSeed = true;
        typingFocusSeedTimer.restart();
    }
    // A launch-pad caption renamed in place: the double-click that opened it
    // came before OnDemand, so it earned no focus either.
    readonly property bool iconsCaptionEditing: desktopIcons.item?.captionEditing ?? false
    onIconsCaptionEditingChanged: {
        if (!bgWidgetsWindow.iconsCaptionEditing)
            return;
        bgWidgetsWindow.typingFocusSeed = true;
        typingFocusSeedTimer.restart();
    }
    WlrLayershell.keyboardFocus: (bgWidgetsWindow.editFocusSeed || bgWidgetsWindow.typingFocusSeed) ? WlrKeyboardFocus.Exclusive
        : ((bgWidgetsWindow.widgetTyping || widgetCanvas.draggingActive || widgetCanvas.keyboardFocusHeld || desktopIcons.item?.dialogOpen || desktopIcons.item?.hasSelection || desktopIcons.item?.captionEditing) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Fullscreen deferral logic
    property var workspacesForMonitor: Hyprland.workspaces.values.filter(function (workspace) {
        return workspace.monitor && workspace.monitor.name == monitor.name;
    })
    readonly property bool isFullscreen: {
        const wl = HyprlandData.windowList;
        const monitorData = HyprlandData.monitors.find(m => m.name === (monitor ? monitor.name : ""));
        const activeWsId = monitorData?.activeWorkspace?.id;
        return wl.some(w => w.workspace?.id === activeWsId && w.fullscreen === 3);
    }
    property var activeWorkspace: workspacesForMonitor.filter(function (workspace) {
        return workspace.active;
    })[0]
    property bool hasWindowsInActiveWorkspace: {
        if (activeWorkspace == undefined)
            return false;
        let activeId = activeWorkspace.id;
        const monName = monitor?.name ?? "";
        if (GlobalStates.screenLocked && GlobalStates.lockSavedWorkspaces?.[monName])
            activeId = GlobalStates.lockSavedWorkspaces[monName];
        else if (GlobalStates.editMode && GlobalStates.editModeMonitor === monName && GlobalStates._editSavedWorkspace > 0)
            activeId = GlobalStates._editSavedWorkspace;
        else if (activeId > 1000000)
            activeId = 2147483647 - activeId;
        return HyprlandData.specialWindowsShown(monName) || HyprlandData.windowList.some(function (w) {
            return HyprlandData.sameWorkspace(w.workspace.id, activeId);
        });
    }
    // Widgets stop their clocks, repeating timers and endless animations while windows
    // cover the desktop: this layer is full screen, so one ticking widget re-renders every
    // widget on every frame for nobody to see. Never while the desktop itself is the point
    // (lock screen, Edit Mode, overview). See AbstractBackgroundWidget.live.
    readonly property bool widgetsPaused: hasWindowsInActiveWorkspace && !GlobalStates.screenLocked
        && !GlobalStates.lockAnimationActive && !GlobalStates.editMode && !GlobalStates.overviewOpen

    // Paused-render watchdog. A widget that keeps animating while paused (one that does
    // not gate on `live`, or a shared component inside it that animates on its own) shows
    // up as frames this layer keeps swapping with nothing new to show. Counted only while
    // paused and once the pause has settled; a burst (a cover crossfade, a weather update)
    // stays under it, three busy 5 s windows in a row do not. One warning per pause.
    property int _pausedFrames: 0
    property int _busyPausedWindows: 0
    property bool _pauseSettled: false
    property bool _pauseWarned: false
    onWidgetsPausedChanged: {
        bgWidgetsWindow._pausedFrames = 0;
        bgWidgetsWindow._busyPausedWindows = 0;
        bgWidgetsWindow._pauseSettled = false;
        bgWidgetsWindow._pauseWarned = false;
        pausedFrameWindow.stop();
        if (bgWidgetsWindow.widgetsPaused)
            pauseSettleTimer.restart();
        else
            pauseSettleTimer.stop();
    }
    Timer {
        id: pauseSettleTimer
        interval: 2000
        onTriggered: {
            bgWidgetsWindow._pausedFrames = 0;
            bgWidgetsWindow._pauseSettled = true;
            pausedFrameWindow.restart();
        }
    }
    Timer {
        id: pausedFrameWindow
        interval: 5000
        repeat: true
        onTriggered: {
            const frames = bgWidgetsWindow._pausedFrames;
            bgWidgetsWindow._pausedFrames = 0;
            bgWidgetsWindow._busyPausedWindows = frames > 10 ? bgWidgetsWindow._busyPausedWindows + 1 : 0;
            if (bgWidgetsWindow._busyPausedWindows < 3)
                return;
            bgWidgetsWindow._pauseWarned = true;
            stop();
            console.warn("[BackgroundWidgets] The widget layer on", bgWidgetsWindow.screen?.name ?? "?",
                "kept rendering while paused (" + frames + " frames in the last 5 s): a desktop widget animates without",
                "gating on `live`. Remove widgets one by one to find it; see tests/background/widget_live.test.cjs.");
        }
    }
    Connections {
        target: transformContainer.Window.window
        enabled: bgWidgetsWindow._pauseSettled && !bgWidgetsWindow._pauseWarned
        function onFrameSwapped() {
            bgWidgetsWindow._pausedFrames++;
        }
    }
    // Hold the initial widget entrance until this surface has painted its first
    // frame and startup panel compilation has settled, so the 400 ms entrance
    // is not consumed before the surface maps or stalled behind remaining
    // PanelUrlLoader compilations at login. Latched once.
    property bool _firstFrameSwapped: false
    property bool _entryFallbackElapsed: false
    property bool widgetsEntryReady: false
    function _syncWidgetsEntryReady() {
        if (bgWidgetsWindow.widgetsEntryReady)
            return;
        if (bgWidgetsWindow._entryFallbackElapsed
                || (bgWidgetsWindow._firstFrameSwapped && PanelSchedule.idle)) {
            bgWidgetsWindow.widgetsEntryReady = true;
        }
    }
    Connections {
        target: !bgWidgetsWindow._firstFrameSwapped && bgWidgetsWindow.visible
            ? transformContainer.Window.window : null
        function onFrameSwapped() {
            bgWidgetsWindow._firstFrameSwapped = true;
            bgWidgetsWindow._syncWidgetsEntryReady();
        }
    }
    Connections {
        target: !bgWidgetsWindow.widgetsEntryReady ? PanelSchedule : null
        function onIdleChanged() {
            bgWidgetsWindow._syncWidgetsEntryReady();
        }
    }
    Timer {
        interval: 1500
        repeat: false
        running: !bgWidgetsWindow.widgetsEntryReady && bgWidgetsWindow.visible
        onTriggered: {
            bgWidgetsWindow._entryFallbackElapsed = true;
            bgWidgetsWindow._syncWidgetsEntryReady();
        }
    }
    property bool deferredFullscreen: false
    Timer {
        id: fullscreenDeferTimer
        interval: 50
        repeat: false
        onTriggered: bgWidgetsWindow.deferredFullscreen = bgWidgetsWindow.isFullscreen
    }
    onIsFullscreenChanged: fullscreenDeferTimer.restart()

    readonly property bool isTargetMonitor: {
        const cfg = Config && Config.options && Config.options.background && Config.options.background.widgets;
        if (!cfg || !cfg.showOnlyOnSingleMonitor)
            return true;
        const target = cfg.targetMonitor ?? "";
        return target === "" || (modelData && modelData.name === target);
    }
    readonly property bool hasWidgets: widgetStateManager && widgetStateManager.model ? widgetStateManager.model.count > 0 : false

    // A mapped fullscreen layer costs a swapchain plus a render thread even when every widget on it
    // is hidden. Only keep it mapped while at least one widget is actually shown - the same rule
    // WidgetDelegate's FadeLoader uses - and for the whole lock/unlock sequence so lock-only widgets
    // fade in and out exactly as before. Setups with an always-visible widget never unmap.
    readonly property bool anyWidgetShown: {
        // Edit Mode needs the surface up even over an empty desktop: the
        // marquee, and later the drop targets, live on it.
        if (GlobalStates.editMode)
            return true;
        if (bgWidgetsWindow.canvasOverlay !== null)
            return true;
        if (PanelFamily.isIi && DesktopShortcuts.itemsFor(bgWidgetsWindow.editScreenName).length > 0)
            return true;
        if (!hasWidgets)
            return false;
        void widgetStateManager.syncVersion; // re-evaluate when the model's roles are rewritten
        // Only this screen's widgets count: a screen nothing is assigned to
        // unmaps its surface (swapchain + render thread) entirely.
        const list = Config.options.background.activeWidgets || [];
        const screenName = bgWidgetsWindow.editScreenName;
        const here = list.filter(entry => CF.WidgetPlacement.showsOn(entry, screenName));
        if (here.length === 0)
            return false;
        if (GlobalStates.screenLocked || lockAnim.lockAnimationActive)
            return true;
        return here.some(entry => (entry.lockBehavior || "hide") !== "lockOnly");
    }
    property bool widgetsNeedSurface: false
    Timer {
        // Hold the surface until the last widget's fade-out has finished.
        id: surfaceReleaseTimer
        interval: Appearance.animation.elementMoveFast.duration + 50
        repeat: false
        onTriggered: bgWidgetsWindow.widgetsNeedSurface = false
    }
    function updateSurfaceNeed() {
        if (anyWidgetShown) {
            surfaceReleaseTimer.stop();
            widgetsNeedSurface = true;
        } else if (widgetsNeedSurface) {
            surfaceReleaseTimer.restart();
        }
    }
    onAnyWidgetShownChanged: updateSurfaceNeed()
    Component.onCompleted: {
        updateSurfaceNeed();
        updateWallpaperSize();
        Appearance.setWidgetSelfBlur(bgWidgetsWindow.editScreenName, bgWidgetsWindow.widgetSelfBlurShown);
        // Already blurred at startup: no fade.
        if (bgWidgetsWindow.windowBlurActive)
            bgWidgetsWindow.windowBlurProgress = 1;
    }

    // ── Edit Mode's wallpaper framing ────────────────────────────────────────
    // While the Wallpaper catalogue is open over this screen the card belongs
    // to the picture: the overlay below takes the pointer and the widgets step
    // back. Also the one reason a screen that shows no widgets
    // (`showOnlyOnSingleMonitor`) needs this surface at all.
    readonly property bool wallpaperFramingHere: bgWidgetsWindow.isEditMonitor
        && WallpaperLayout.liveScreen !== ""
        && WallpaperLayout.liveScreen === bgWidgetsWindow.editScreenName
    property real wallpaperFramingProgress: bgWidgetsWindow.wallpaperFramingHere ? 1 : 0
    Behavior on wallpaperFramingProgress {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(bgWidgetsWindow)
    }

    visible: (isTargetMonitor || bgWidgetsWindow.wallpaperFramingHere) && widgetsNeedSurface && (GlobalStates.screenLocked || !bgWidgetsWindow.deferredFullscreen || !(Config && Config.options && Config.options.background && Config.options.background.hideWhenFullscreen))

    // Z-ordering fix: when BackgroundRoot transitions from WlrLayer.Overlay back to
    // WlrLayer.Bottom after media mode closes, the compositor re-stacks it at the top
    // of the Bottom layer, covering this widgets window with the wallpaper image.
    // Force a re-map by briefly toggling visibility.
    property int _lastReStackTrigger: 0

    Connections {
        target: GlobalStates
        function onWidgetReStackTriggerChanged() {
            if (GlobalStates.widgetReStackTrigger > bgWidgetsWindow._lastReStackTrigger) {
                bgWidgetsWindow._lastReStackTrigger = GlobalStates.widgetReStackTrigger;
                // Only re-stack if we're supposed to be visible
                if (bgWidgetsWindow.visible) {
                    bgWidgetsWindow.visible = false;
                    Qt.callLater(function() {
                        bgWidgetsWindow.visible = Qt.binding(function() {
                            return (isTargetMonitor || bgWidgetsWindow.wallpaperFramingHere) && widgetsNeedSurface && (GlobalStates.screenLocked || !bgWidgetsWindow.deferredFullscreen || !(Config && Config.options && Config.options.background && Config.options.background.hideWhenFullscreen));
                        });
                    });
                }
            }
        }
    }

    // Monitor & Workspaces calculations
    property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)
    readonly property bool isMonitorFocused: (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "") == (monitor ? monitor.name : "")
    readonly property bool loopEnabled: !videoEffectsDisabled && Config.options.background.parallax.loop
    readonly property var intensitySpans: [20, 15, 12, 10, 8, 7, 5, 4, 3, 2]
    readonly property int chunkSize: {
        let intensity = Config.options.background.parallax.intensity;
        if (intensity === undefined || isNaN(intensity))
            intensity = 4;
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

    // Wallpaper options & bounds
    // This screen's own wallpaper and framing, the same reading BackgroundRoot
    // makes (services/WallpaperLayout.qml): the widgets' parallax travels the
    // plane the wallpaper is actually drawn in.
    readonly property string ownWallpaperPath: WallpaperLayout.ownPathFor(bgWidgetsWindow.editScreenName)
    readonly property string framingSourcePath: WallpaperLayout.sourcePathFor(bgWidgetsWindow.editScreenName)
    readonly property bool wallpaperFramed: {
        const name = bgWidgetsWindow.editScreenName;
        const path = bgWidgetsWindow.framingSourcePath;
        return !CF.WallpaperFraming.isIdentity(WallpaperLayout.framingFor(name, path))
            || Math.abs(WallpaperLayout.angleFor(name, path) % 360) > 0.001;
    }
    // Same plane as BackgroundRoot.framedVerticalSweep: vertical parallax on a
    // framed picture travels the picture's whole height.
    readonly property real framedPictureAspect: CF.WallpaperFraming.isSideways(WallpaperLayout.angleFor(bgWidgetsWindow.editScreenName, bgWidgetsWindow.framingSourcePath))
        ? wallpaperWidth / Math.max(1, wallpaperHeight)
        : wallpaperHeight / Math.max(1, wallpaperWidth)
    readonly property bool framedVerticalSweep: {
        if (!bgWidgetsWindow.wallpaperFramed || bgWidgetsWindow.videoEffectsDisabled
                || WallpaperLayout.centeringFor(bgWidgetsWindow.editScreenName, bgWidgetsWindow.framingSourcePath) > 0.001)
            return false;
        const p = Config.options.background.parallax;
        if (!p.enableWorkspace || wallpaperWidth <= 0 || wallpaperHeight <= 0)
            return false;
        return p.vertical || (p.autoVertical && bgWidgetsWindow.framedPictureAspect > 1);
    }
    readonly property real wallpaperBoxWidth: bgWidgetsWindow.wallpaperFramed ? screen.width : wallpaperWidth
    readonly property real wallpaperBoxHeight: !bgWidgetsWindow.wallpaperFramed ? wallpaperHeight
        : bgWidgetsWindow.framedVerticalSweep ? Math.max(screen.height, screen.width * bgWidgetsWindow.framedPictureAspect)
        : screen.height
    property bool wallpaperIsVideo: {
        if (bgWidgetsWindow.ownWallpaperPath !== "")
            return false;
        const path = Config.options && Config.options.background && Config.options.background.wallpaperPath ? Config.options.background.wallpaperPath : "";
        return Wallpapers.isVideoFile(path);
    }
    // Matches BackgroundRoot: a video the shell plays itself keeps the effects.
    readonly property bool videoEffectsDisabled: (wallpaperIsVideo && !Wallpapers.videoRenderedByShell) || Config.options.background.useWallpaperEngine
    property string wallpaperPath: {
        if (bgWidgetsWindow.ownWallpaperPath !== "")
            return bgWidgetsWindow.ownWallpaperPath;
        const rawPath = wallpaperIsVideo ? (Config.options && Config.options.background && Config.options.background.thumbnailPath ? Config.options.background.thumbnailPath : "") : (Config.options && Config.options.background && Config.options.background.wallpaperPath ? Config.options.background.wallpaperPath : "");
        if (rawPath !== "")
            return rawPath;
        return `${Directories.assetsPath}/images/default_wallpaper.png`;
    }

    property int wallpaperWidth: modelData.width
    property int wallpaperHeight: modelData.height
    property real baseWallpaperScale: {
        let targetScale = preferredWallpaperScale;
        if (Config.options.background.blurWhenWindowsOpen || Config.options.lock.blur.enable) {
            targetScale *= 1.03;
        }
        return targetScale;
    }

    WallpaperSizeProbe {
        id: getWallpaperSizeProc
        path: bgWidgetsWindow.wallpaperPath
        onSizeDetected: function (w, h) {
            bgWidgetsWindow.wallpaperWidth = w;
            bgWidgetsWindow.wallpaperHeight = h;
            bgWidgetsWindow.recalcWallpaperScale();
        }
    }

    function updateWallpaperSize() {
        getWallpaperSizeProc.path = bgWidgetsWindow.wallpaperPath;
        getWallpaperSizeProc.running = true;
    }
    onWallpaperPathChanged: updateWallpaperSize()
    // The same file rewritten in place (a quarter turn written into it).
    readonly property int wallpaperRevision: WallpaperLayout.revisionOf(bgWidgetsWindow.wallpaperPath)
    onWallpaperRevisionChanged: updateWallpaperSize()

    property bool wallpaperSafetyTriggered: {
        const enabled = Config.options.workSafety.enable.wallpaper;
        const sensitiveWallpaper = (CF.StringUtils.stringListContainsSubstring(wallpaperPath.toLowerCase(), Config.options.workSafety.triggerCondition.fileKeywords));
        const sensitiveNetwork = (CF.StringUtils.stringListContainsSubstring(Network.networkName.toLowerCase(), Config.options.workSafety.triggerCondition.networkNameKeywords));
        return enabled && sensitiveWallpaper && sensitiveNetwork;
    }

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

    function recalcWallpaperScale() {
        const width = bgWidgetsWindow.wallpaperWidth;
        const height = bgWidgetsWindow.wallpaperHeight;
        const screenW = bgWidgetsWindow.screen.width;
        const screenH = bgWidgetsWindow.screen.height;
        if (width <= 0 || height <= 0 || screenW <= 0 || screenH <= 0)
            return;

        let targetScale = bgWidgetsWindow.preferredWallpaperScale;

        if (Config.options.background.blurWhenWindowsOpen || Config.options.lock.blur.enable) {
            targetScale *= 1.03;
        }

        bgWidgetsWindow.baseWallpaperScale = targetScale;
    }

    LockAnimController {
        id: lockAnim
        baseScale: bgWidgetsWindow.baseWallpaperScale
        hasWindowsInActiveWorkspace: bgWidgetsWindow.hasWindowsInActiveWorkspace
    }

    ParallaxController {
        id: parallax
        movableXSpace: bgWidgetsWindow.movableXSpace
        movableYSpace: bgWidgetsWindow.movableYSpace
        firstWorkspaceId: bgWidgetsWindow.firstWorkspaceId
        lastWorkspaceId: bgWidgetsWindow.lastWorkspaceId
        chunkSize: bgWidgetsWindow.chunkSize
        verticalParallax: bgWidgetsWindow.verticalParallax
        parallaxFrozen: lockAnim.parallaxFrozen
        wallpaperCentered: lockAnim.wallpaperCentered
        wallpaperIsVideo: bgWidgetsWindow.videoEffectsDisabled
        activeWorkspaceId: {
            const monName = bgWidgetsWindow.monitor?.name ?? "";
            if (GlobalStates.screenLocked && GlobalStates.lockSavedWorkspaces?.[monName])
                return GlobalStates.lockSavedWorkspaces[monName];
            if (GlobalStates.editMode && GlobalStates.editModeMonitor === monName && GlobalStates._editSavedWorkspace > 0)
                return GlobalStates._editSavedWorkspace;
            let activeId = bgWidgetsWindow.monitor && bgWidgetsWindow.monitor.activeWorkspace ? bgWidgetsWindow.monitor.activeWorkspace.id : 1;
            return activeId > 1000000 ? (2147483647 - activeId) : activeId;
        }
    }

    readonly property real wallpaperDisplacementX: (overviewController && overviewController.wallpaperDisplacementX !== undefined && !isNaN(overviewController.wallpaperDisplacementX))
        ? overviewController.wallpaperDisplacementX
        : (parallax.parallaxX - parallax.centeredX)
    readonly property real wallpaperDisplacementY: (overviewController && overviewController.wallpaperDisplacementY !== undefined && !isNaN(overviewController.wallpaperDisplacementY))
        ? overviewController.wallpaperDisplacementY
        : (parallax.parallaxY - parallax.centeredY)
    readonly property real widgetsParallaxFactor: videoEffectsDisabled ? 1.0 : (Config.options.background.parallax.widgetsFactor ?? 1.2)
    readonly property bool widgetsParallaxCentered: GlobalStates.lockScreenCentered
        || GlobalStates.workspaceRestoreInProgress
        || bgWidgetsWindow.wallpaperSafetyTriggered
    // Edit Mode does centre the desktop, but on the mode's own scalar rather
    // than on its boolean. Keyed on `editMode`, the widgets' parallax offset
    // went to zero in the very frame the card started shrinking, so the desktop
    // slid sideways under everything else at the start of every open and again,
    // the other way, on the way out - and it did it on every monitor, because
    // the boolean is global while only one screen shrinks. `editProgress` is
    // already per-monitor and already carries the shrink, so one multiplication
    // puts the two in step and leaves both ends unchanged: full parallax on the
    // desktop, centred once the card has landed.
    readonly property real widgetsParallaxOffset: 1.0 - bgWidgetsWindow.editProgress

    readonly property real widgetParallaxX: {
        if (widgetsParallaxCentered)
            return 0;
        const disp = overviewController && overviewController.progress > 0.001
            ? wallpaperDisplacementX * (1.0 - overviewController.progress)
            : wallpaperDisplacementX;
        return disp * widgetsParallaxFactor * bgWidgetsWindow.widgetsParallaxOffset;
    }
    readonly property real widgetParallaxY: {
        if (widgetsParallaxCentered)
            return 0;
        const disp = overviewController && overviewController.progress > 0.001
            ? wallpaperDisplacementY * (1.0 - overviewController.progress)
            : wallpaperDisplacementY;
        return disp * widgetsParallaxFactor * bgWidgetsWindow.widgetsParallaxOffset;
    }

    readonly property bool overviewOpen: GlobalStates.classicOverviewOpen

    readonly property bool zoomInStyle: !videoEffectsDisabled && Config.options.overview.scrollingStyle.zoomStyle === "in"
    readonly property bool showOpeningAnimation: Config.options.overview.showOpeningAnimation && Config.options.overview.animationStyle !== "none"
    readonly property bool isScrollingLayout: GlobalStates.scrollingLayoutActive
    readonly property var zoomLevels: ({
        "in": { default: 1.04, zoomed: 1 },
        "out": { default: 1, zoomed: 1.01 }
    })
    readonly property real defaultRatio: zoomInStyle ? zoomLevels.in.default : zoomLevels.out.default
    readonly property real zoomedRatio: zoomInStyle ? zoomLevels.in.zoomed : zoomLevels.out.zoomed

    // The window blur stays on through the launcher and the overview - the overview composes its
    // own dim on top of the blurred wallpaper rather than replacing it.
    // Always On Display over the lock on this screen (see OledSaver.qml).
    property real lockAodProgress: GlobalStates.screenLocked && GlobalStates.oledSaverMonitors.includes(bgWidgetsWindow.editScreenName) ? 1 : 0
    Behavior on lockAodProgress {
        animation: Appearance.animation.elementMoveSlow.numberAnimation.createObject(bgWidgetsWindow)
    }
    // Edit Mode's AOD tab drains the card the same way, at the tab's own pace.
    readonly property real aodProgress: Math.max(bgWidgetsWindow.lockAodProgress,
        bgWidgetsWindow.isEditMonitor ? GlobalStates.editAodProgress : 0)
    // Same gate as WindowBlur: the widgets live in their own layer surface, so the wallpaper's
    // capture never reaches them and they are blurred here instead. The edit card stays sharp.
    readonly property bool windowBlurActive: !videoEffectsDisabled && Config.options.background.blurWhenWindowsOpen && hasWindowsInActiveWorkspace && !GlobalStates.screenLocked && !GlobalStates.editMode
    Binding {
        target: Appearance
        property: "widgetBackgroundAlpha"
        value: WidgetColorScheme.backgroundAlpha
    }
    // Compositor blur behind the widgets steps aside while they blur themselves.
    readonly property bool widgetSelfBlurShown: bgWidgetsWindow.visible && bgWidgetsWindow.windowBlurActive
    onWidgetSelfBlurShownChanged: Appearance.setWidgetSelfBlur(bgWidgetsWindow.editScreenName, bgWidgetsWindow.widgetSelfBlurShown)
    Component.onDestruction: Appearance.forgetWidgetScreen(bgWidgetsWindow.editScreenName)
    // Fades in alongside the wallpaper's blur and drops at once with it, like WindowBlur. It is
    // the cross-fade's weight, never the radius: the wallpaper fades a fully blurred copy in over
    // the sharp one, so the widgets do the same (see widgetBlurLoader). A growing radius read as
    // a different, stepping animation next to the wallpaper's, and baked a shader per frame.
    //
    // An animation started by hand, not a Behavior gated on windowBlurActive: the gate and
    // the value both follow that flag, and when the value was re-evaluated first the Behavior
    // still caught the drop and played it over 400 ms - the blurred widgets lingered over the
    // already sharp wallpaper and its depth subject (recorded: ~8 frames).
    property real windowBlurProgress: 0
    NumberAnimation {
        id: windowBlurFadeIn
        target: bgWidgetsWindow
        property: "windowBlurProgress"
        to: 1
        duration: 400
        easing.type: Easing.OutCubic
    }
    function syncWindowBlur() {
        windowBlurFadeIn.stop();
        if (!bgWidgetsWindow.windowBlurActive)
            bgWidgetsWindow.windowBlurProgress = 0;
        else if (GlobalStates.presetRecoloring)
            bgWidgetsWindow.windowBlurProgress = 1;
        else
            windowBlurFadeIn.start();
    }
    onWindowBlurActiveChanged: bgWidgetsWindow.syncWindowBlur()
    // A true Gaussian, as in LockBlur: MultiEffect blurs large radii from upsampled mip levels,
    // which on the widgets' transparent edges shows up as blocky, grainy halos. Radius scales
    // like the wallpaper's MultiEffect (blurMax 64), on the same half-resolution texture.
    readonly property real windowBlurRadius: 64 * Config.options.background.blurWhenWindowsOpenRadius / 100.0
    property Component aodEffect: MultiEffect {
        saturation: -bgWidgetsWindow.aodProgress
    }
    readonly property bool overviewAnimationVisible: overviewController && (overviewController.active || overviewController.progress > 0.001)
    readonly property bool isMaterialShapeOverview: overviewController && overviewController.isMaterialShape && overviewAnimationVisible

    Item {
        id: transformContainer
        // Desktop-icon menus spill past the Edit Mode shrink: every level from
        // here down to them carries one (see PointerBoundsEscape).
        PointerBoundsEscape {}
        anchors.fill: parent

        // Match the wallpaper's stable layer lifetime: opening only changes
        // shader uniforms, without reallocating the fullscreen source texture.
        layer.enabled: bgWidgetsWindow.overviewController && bgWidgetsWindow.overviewController.isMaterialShape
        layer.effect: OverviewMaterialMask {
            controller: bgWidgetsWindow.overviewController
        }

        // Real Gnome keeps them on its plane (followWidgetsScale shrinks them with it,
        // as Edit Mode does) and steps them out only while a workspace slide hands the
        // plane to the strip's cards, which carry the wallpaper and windows alone:
        // per-workspace widgets would otherwise swap in place under the slide.
        opacity: GlobalStates.isMediaModeActiveForScreen(bgWidgetsWindow.screen ? bgWidgetsWindow.screen.name : "")
                || (bgWidgetsWindow.overviewController && bgWidgetsWindow.overviewController.isRealGnome && bgWidgetsWindow.overviewController.active
                    && Boolean(GlobalStates.realGnomePlaneHiddenScreens[bgWidgetsWindow.screen ? bgWidgetsWindow.screen.name : ""]))
            ? 0.0
            : (bgWidgetsWindow.isGnomeLikeOverview
                ? 1.0
                : (bgWidgetsWindow.overviewController ? bgWidgetsWindow.overviewController.opacityMultiplier : 1.0))
        visible: opacity > 0
        Behavior on opacity {
            NumberAnimation {
                // Real Gnome's slide hands the plane over in 40 ms: a short fade keeps
                // the widgets from lingering over the cards.
                duration: Math.round((bgWidgetsWindow.overviewController && bgWidgetsWindow.overviewController.isRealGnome ? 140 : 350) * Appearance.animMultiplier)
                easing.type: Easing.OutCubic
            }
        }
        antialiasing: true
        smooth: true

        transform: [
            Scale {
                origin.x: bgWidgetsWindow.overviewController ? bgWidgetsWindow.overviewController.scaleOriginX : bgWidgetsWindow.width / 2
                origin.y: bgWidgetsWindow.overviewController ? bgWidgetsWindow.overviewController.scaleOriginY : bgWidgetsWindow.height / 2
                xScale: bgWidgetsWindow.overviewController && bgWidgetsWindow.overviewController.followWidgetsScale ? bgWidgetsWindow.overviewController.scale : 1.0
                yScale: bgWidgetsWindow.overviewController && bgWidgetsWindow.overviewController.followWidgetsScale ? bgWidgetsWindow.overviewController.scale : 1.0
            },
            Translate {
                x: bgWidgetsWindow.overviewController && bgWidgetsWindow.overviewController.followWidgetsTranslation ? bgWidgetsWindow.overviewController.translateX : 0
                y: bgWidgetsWindow.overviewController && bgWidgetsWindow.overviewController.followWidgetsTranslation ? bgWidgetsWindow.overviewController.translateY : 0
            },
            // Edit Mode's shrink, a third transform after the overview's pair rather than a
            // replacement for it: the overview ends the mode, so the two only ever overlap for
            // the frames of one exit, and composing keeps that exit continuous.
            Matrix4x4 {
                matrix: bgWidgetsWindow.editMatrix
            }
        ]

        // No opening ratio on the scrolling layouts: the scrolloverview plugin
        // draws that overview, and the old 1% zoom in read as a glitch.
        scale: bgWidgetsWindow.isGnomeLikeOverview && !bgWidgetsWindow.isScrollingLayout
            ? bgWidgetsWindow.defaultRatio : 1.0
        Behavior on scale {
            animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(transformContainer)
        }

        // Edit Mode's Lockscreen tab: the lock's islands drawn over the widgets,
        // inside the same shrunk desktop, on the monitor being edited. The
        // context handed in is the plain preview object whose unlock paths are
        // empty by contract - never the real LockContext, which builds PAM
        // contexts the moment it exists. Nothing in here takes input: the
        // surface is inert, so clicks reach the widgets underneath.
        Loader {
            id: lockPreview
            anchors.fill: parent
            z: 5
            asynchronous: true
            // Kept alive by the tab's SCALAR, not by its boolean: the surface
            // fades in over the desktop and has to outlive the flip back long
            // enough to fade out again. Built on the boolean alone, it
            // appeared and vanished in one frame - the one part of the swap
            // that had no motion, while the widgets and the wallpaper's own
            // treatments were already cross-fading around it.
            opacity: GlobalStates.editTabProgress
            // Build the preview while Edit Mode is already open, instead of
            // constructing the complete lock surface on the first tab click.
            // It stays out of the scene while the desktop tab is active, so
            // preloading does not add another full-screen composition pass.
            active: (GlobalStates.editMode || GlobalStates.editTabProgress > 0.001)
                && bgWidgetsWindow.isTargetMonitor
                && GlobalStates.editModeMonitor === (bgWidgetsWindow.screen ? bgWidgetsWindow.screen.name : "")
            visible: status === Loader.Ready && opacity > 0.001
            sourceComponent: LockSurface {
                interactive: false
                context: LockPreviewContext {}
            }
        }

        // Edit Mode's AOD tab with one of the AOD's own clocks: drawn here, inside the
        // shrunk desktop, where the lock draws it in LockSurface. The widgets fade out
        // under it (widgetCanvas' opacity).
        Loader {
            anchors.fill: parent
            z: 5
            active: GlobalStates.aodUsesClockFace && bgWidgetsWindow.isEditMonitor && GlobalStates.editAodProgress > 0.001
            visible: active
            sourceComponent: AodClockFace {
                running: GlobalStates.editAodPreview
                opacity: GlobalStates.editAodProgress
            }
        }

        // The wallpaper's subject over the widgets (services/DepthEffect.qml),
        // painted only where the canvas has pixels: above every widget and
        // icon, under the lock preview and the framing overlay. Built only
        // while the effect is on.
        // Under the canvas: the wallpaper itself, painted here only while a
        // parallax slide moves it, so the cutout above cannot drift off it
        // (DepthWallpaperCopy.qml). Kept loaded while parallax is on.
        Loader {
            anchors.fill: parent
            z: -1
            active: depthCutoutLoader.item !== null
                && (Config.options.background.parallax.enableWorkspace || Config.options.background.parallax.enableSidebar)
            visible: depthCutoutLoader.item?.copyActive ?? false
            sourceComponent: DepthWallpaperCopy {
                plane: DepthEffect.planes[bgWidgetsWindow.editScreenName] ?? null
                lockLook: GlobalStates.lockLookFor(bgWidgetsWindow.editScreenName)
                overviewController: bgWidgetsWindow.overviewController
                containerEditMatrix: bgWidgetsWindow.editMatrix
                containerScale: transformContainer.scale
                maskSource: depthCutoutLoader.item?.widgetMaskTexture ?? null
                holeThreshold: depthCutoutLoader.item?.copyHoleThreshold ?? 0.02
                holeMaskActive: (depthCutoutLoader.item?.compositorBlurOnWidgets ?? false)
                    && (depthCutoutLoader.item?.copyActive ?? false)
            }
        }

        // The desktop as the window blur sees it: the canvas and the subject
        // over it, one item. The blur below captures this (the subject stays
        // in front of the blurred widgets) and the sharp half of its
        // cross-fade is this item's opacity. The two are parented here by
        // `parent:`, in window coordinates as before. Input is not gated by
        // opacity, so the desktop keeps every click while blurred.
        Item {
            id: desktopStack
            anchors.fill: parent
            opacity: (1 - bgWidgetsWindow.windowBlurProgress)

            // The canvas is a screen-sized MouseArea moved by the widgets'
            // parallax, so a long travel (a tall picture's vertical sweep) pulls
            // it off a strip of the screen. Behind it, fixed to the screen,
            // this keeps the desktop menu reachable on that strip.
            MouseArea {
                anchors.fill: parent
                z: -1
                visible: widgetCanvas.visible && widgetCanvas.enabled
                // Filtered by hand: the TapHandler below widens acceptedButtons.
                acceptedButtons: Qt.RightButton
                onClicked: mouse => {
                    if (mouse.button !== Qt.RightButton)
                        return;
                    const p = mapToItem(null, mouse.x, mouse.y);
                    GlobalStates.openDesktopMenu(bgWidgetsWindow.editScreenName, p.x, p.y);
                }
                TapHandler {
                    id: desktopStripLongPress
                    gesturePolicy: TapHandler.WithinBounds
                    onLongPressed: {
                        const pos = desktopStripLongPress.point.position;
                        const p = desktopStripLongPress.parent.mapToItem(null, pos.x, pos.y);
                        GlobalStates.openDesktopMenu(bgWidgetsWindow.editScreenName, p.x, p.y);
                    }
                }
            }
        }

        Loader {
            id: depthCutoutLoader
            parent: desktopStack
            anchors.fill: parent
            z: 1
            active: DepthEffect.active && bgWidgetsWindow.isTargetMonitor
            sourceComponent: DepthCutoutLayer {
                screenName: bgWidgetsWindow.editScreenName
                canvas: widgetCanvas
                overviewController: bgWidgetsWindow.overviewController
                containerEditMatrix: bgWidgetsWindow.editMatrix
                containerScale: transformContainer.scale
                aodProgress: bgWidgetsWindow.aodProgress
                editProgress: bgWidgetsWindow.editProgress
                windowBlurProgress: bgWidgetsWindow.windowBlurProgress
                dragging: widgetCanvas.draggingActive
                // The marquee's band (a plain click is a zero-size band:
                // nothing), the align bar, an icon's dialog: each uncovers
                // only itself.
                holeRects: [
                    widgetCanvas.marqueeActive
                        ? Qt.rect(Math.min(widgetCanvas.marqueeAnchorX, widgetCanvas.mouseX) + widgetCanvas.x - 2,
                            Math.min(widgetCanvas.marqueeAnchorY, widgetCanvas.mouseY) + widgetCanvas.y - 2,
                            Math.abs(widgetCanvas.mouseX - widgetCanvas.marqueeAnchorX) + 4,
                            Math.abs(widgetCanvas.mouseY - widgetCanvas.marqueeAnchorY) + 4)
                        : Qt.rect(0, 0, 0, 0),
                    alignBar.active
                        ? Qt.rect(alignBar.x + alignBar.width * (1 - alignBar.scale) / 2 + widgetCanvas.x,
                            alignBar.y + (alignBar.below ? 0 : alignBar.height * (1 - alignBar.scale)) + widgetCanvas.y,
                            alignBar.width * alignBar.scale, alignBar.height * alignBar.scale)
                        : Qt.rect(0, 0, 0, 0)
                ]
                holeItem: desktopIcons.item?.modalItem ?? null
            }
        }

        WidgetCanvas {
            id: widgetCanvas
            PointerBoundsEscape {}
            parent: desktopStack
            // A screen that shows no widgets only maps this surface for the
            // wallpaper framing below; the canvas stays off it.
            visible: bgWidgetsWindow.isTargetMonitor
            // The widgets step back while the wallpaper is being framed: still
            // there to frame the picture around, not in the way of it.
            // The window blur's sharp half is desktopStack's opacity.
            // An AOD drawing its own clock (LockSurface) fades the widgets out instead.
            opacity: (1 - 0.75 * bgWidgetsWindow.wallpaperFramingProgress)
                * (GlobalStates.aodUsesClockFace ? 1 - bgWidgetsWindow.aodProgress : 1)
            // Faded out under an AOD clock on the AOD tab: nothing left to drag there.
            enabled: !(GlobalStates.aodUsesClockFace && GlobalStates.editAodPreview && bgWidgetsWindow.isEditMonitor)
            // The canvas STAYS visible under the lock preview. The preview's
            // LockSurface only draws the islands over a transparent surface -
            // the lock wallpaper lives in the background window, and the
            // widgets in their lock state (keep/center/lockOnly, the centered
            // ones force-centered by `editLockPreview`) are this canvas. A
            // cross-fade here blanked the lock tab: do not re-add one. (The
            // window blur's is off while locked and in the mode, so it never runs there.)
            antialiasing: true
            smooth: true
            // Always On Display over the lock: the widgets stay where the lock put them,
            // drained of colour. The layer only exists while that is on screen.
            layer.enabled: bgWidgetsWindow.aodProgress > 0
            layer.smooth: true
            layer.effect: aodEffect
            gridOverlayEnabled: Config.options.background.widgets.enableGrid ?? false
            alignmentGridStep: 10
            visualGridStep: 28
            // In the mode the lattice is drawn on a card, not on a screen: the
            // card is this window's own rect, and its corner is the one the wallpaper's card
            // draws, divided back out of the shrink so both curves match.
            // Evaluated statically for the mode to avoid repainting on every animation tick of editProgress.
            gridCardRect: Qt.rect(0, 0, bgWidgetsWindow.width, bgWidgetsWindow.height)
            // Per-monitor, like everything else about the card: a second screen
            // has no corner to cut and no transition to wait on.
            gridCardRadius: bgWidgetsWindow.isEditMonitor && bgWidgetsWindow.editViewport
                && bgWidgetsWindow.editViewport.scale > 0
                ? Appearance.rounding.verylarge / bgWidgetsWindow.editViewport.scale : 0
            selectionEnabled: true
            // The desktop is the one canvas that opts into marquee selection;
            // the mode is handed in so this canvas, and not the overlay's,
            // follows it - and gated on THIS screen, so a monitor the mode is
            // not on neither behaves as if edited nor fades its lattice in.
            editMode: bgWidgetsWindow.isEditMonitor && GlobalStates.editMode
            editProgress: bgWidgetsWindow.editProgress
            // The widget menu, drawn by this screen's edit chrome. The point
            // is mapped through the canvas's transform chain (the mode's
            // shrink included), so it lands where the pointer is on screen.
            onContextMenuRequested: (instanceId, atX, atY) => {
                if (!GlobalStates.editMode)
                    return;
                const p = widgetCanvas.mapToItem(null, atX, atY);
                GlobalStates.openEditWidgetMenu(widgetCanvas, instanceId, bgWidgetsWindow.monitor ? bgWidgetsWindow.monitor.name : "", p.x, p.y);
            }
            // The desktop's own menu, in and out of the mode; same mapping.
            onCanvasContextMenuRequested: (atX, atY) => {
                const p = widgetCanvas.mapToItem(null, atX, atY);
                GlobalStates.openDesktopMenu(bgWidgetsWindow.editScreenName, p.x, p.y);
            }
            // A long press on the wallpaper/canvas: opens the desktop menu at the touch position.
            onCanvasLongPressed: (atX, atY) => {
                const p = widgetCanvas.mapToItem(null, atX, atY);
                GlobalStates.openDesktopMenu(bgWidgetsWindow.editScreenName, p.x, p.y);
            }

            // The selection's toolbar, over whatever is picked. A child of the
            // canvas so it shares the widgets' coordinate space and follows a
            // group drag with no mapping; the only thing it has to undo is the
            // mode's shrink, which is one number.
            //
            // Hidden while a drag is running: the cluster is moving, so what
            // the buttons would act on is not settled yet, and a toolbar riding
            // along under the pointer is one more thing to drag by accident.
            Loader {
                id: alignBar
                z: 200
                active: GlobalStates.editMode && !GlobalStates.screenLocked
                    && widgetCanvas.selectedWidgets.length >= 2
                    && !widgetCanvas.draggingActive
                    && bgWidgetsWindow.isEditMonitor

                readonly property real counterScale: 1 / Math.max(0.05, bgWidgetsWindow.contentScale)
                readonly property rect selection: widgetCanvas.selectionRect
                readonly property real gap: 12 * alignBar.counterScale
                readonly property real barHeight: alignBar.item ? alignBar.item.implicitHeight : 0
                // Above the selection, unless there is no room up there - a
                // widget at the top of the card would push the toolbar off it.
                readonly property bool below: alignBar.selection.y - alignBar.gap - alignBar.barHeight
                    < -widgetCanvas.y

                x: alignBar.selection.x + (alignBar.selection.width - width) / 2
                y: alignBar.below
                    ? alignBar.selection.y + alignBar.selection.height + alignBar.gap
                    : alignBar.selection.y - alignBar.gap - alignBar.barHeight
                // Around the edge that faces the selection, so the gap above
                // stays the gap however far the desktop has been shrunk.
                transformOrigin: alignBar.below ? Item.Top : Item.Bottom
                scale: alignBar.counterScale

                sourceComponent: EditAlignBar {
                    count: widgetCanvas.selectedWidgets.length
                    onRequested: mode => {
                        if (mode === "menu") {
                            const first = widgetCanvas.selectedWidgets[0];
                            if (first && first.widgetInstance) {
                                const p = widgetCanvas.mapToItem(null, alignBar.x + alignBar.width / 2, alignBar.y + (alignBar.below ? alignBar.barHeight + 8 : -8));
                                GlobalStates.openEditWidgetMenu(widgetCanvas, first.widgetInstance.id, bgWidgetsWindow.monitor ? bgWidgetsWindow.monitor.name : "", p.x, p.y);
                            }
                        } else {
                            widgetCanvas.alignSelection(mode);
                        }
                    }
                }
            }

            x: bgWidgetsWindow.widgetParallaxX + (bgWidgetsWindow.aodProgress > 0 ? GlobalStates.aodBurnInShiftX : 0)
            y: bgWidgetsWindow.widgetParallaxY + (bgWidgetsWindow.aodProgress > 0 ? GlobalStates.aodBurnInShiftY : 0)
            width: parent.width
            height: parent.height

            // One clock, in both directions. While the mode's scalar is in
            // flight the offset is already derived from it, so this Behavior has
            // to stay off — and it must stay off through the EXIT too, which the
            // old `!GlobalStates.editMode` test did not cover: leaving the mode
            // flips the boolean in the first frame while `editProgress` is still
            // ramping, so the 450ms chase stacked on top of the scalar and the
            // desktop slid twice, arriving late. Reading the scalar instead of
            // the boolean makes the entry and the exit the same movement.
            // Off while the sidebar parallax runs too — the offset is then already animated.
            Behavior on x {
                enabled: !bgWidgetsWindow.overviewAnimationVisible
                    && bgWidgetsWindow.editProgress <= 0.001
                    && !GlobalStates.sidebarParallaxAnimating
                NumberAnimation {
                    duration: Math.round(450 * Appearance.animMultiplier)
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on y {
                enabled: !bgWidgetsWindow.overviewAnimationVisible
                    && bgWidgetsWindow.editProgress <= 0.001
                NumberAnimation {
                    duration: Math.round(450 * Appearance.animMultiplier)
                    easing.type: Easing.OutCubic
                }
            }

            Binding {
                target: widgetStateManager
                property: "draggingActive"
                value: widgetCanvas.draggingActive
                when: typeof widgetStateManager !== "undefined" && widgetStateManager && widgetStateManager.hasOwnProperty("draggingActive")
            }

            // Declared before the widget Repeater, so widgets stack above the overlay and a
            // desktop icon never covers one the user placed.
            //
            // No negative z: the canvas is itself a MouseArea, and a child behind its parent
            // loses the press to that parent, so a z of -1 left the overlay visible but
            // completely untouchable.
            Loader {
                anchors.fill: parent
                active: bgWidgetsWindow.canvasOverlay !== null
                sourceComponent: bgWidgetsWindow.canvasOverlay
            }

            Loader {
                id: desktopIcons
                PointerBoundsEscape {}
                anchors.fill: parent
                // The widget Repeater is declared after this Loader, so at equal z
                // a placed widget buries the context menu and the editor. Raise the
                // layer only while one of those modal surfaces is open (above the
                // align bar's 200); at rest it stays under the widgets, so a desktop
                // icon never covers one the user placed.
                z: desktopIcons.item?.dialogOpen ? 1000 : 0
                active: PanelFamily.isIi && !GlobalStates.screenLocked
                    && DesktopShortcuts.itemsFor(bgWidgetsWindow.editScreenName).length > 0
                visible: !GlobalStates.isMediaModeActiveForScreen(bgWidgetsWindow.editScreenName)
                // The lock screen never shows desktop icons, so Edit Mode's Lock
                // screen and AOD tabs fade them out with the tab's own scalar
                // (opacity, not `visible`: the canvas can be a layer source under
                // the AOD) and take them out of the way of the widget drags.
                opacity: bgWidgetsWindow.isEditMonitor
                    ? 1 - Math.max(GlobalStates.editTabProgress, GlobalStates.editAodProgress) : 1
                enabled: !(GlobalStates.editLockLayout && bgWidgetsWindow.isEditMonitor)
                sourceComponent: DesktopShortcutsLayer {
                    screenName: bgWidgetsWindow.editScreenName
                    // The window's NET content scale (overview + edit
                    // shrink included), handed in so the modal cards undo
                    // all of it and draw at exactly 1:1 (their counterScale).
                    surfaceScale: bgWidgetsWindow.contentScale
                    // The canvas owns the press on empty desktop (its marquee
                    // predates the icons); it hands the settled band over so
                    // one rubber band selects widgets and icons alike.
                    canvas: widgetCanvas
                }
            }

            DesktopShortcutDropArea {
                anchors.fill: parent
                screenName: bgWidgetsWindow.editScreenName
                iconsLayer: desktopIcons.item
            }

            Repeater {
                model: widgetStateManager.model
                delegate: WidgetDelegate {
                    monitorName: bgWidgetsWindow.screen ? bgWidgetsWindow.screen.name : ""
                    widgetListModel: widgetStateManager.model
                    widgetSizes: widgetStateManager.widgetSizes
                    widgetSizesVersion: widgetStateManager.widgetSizesVersion
                    screenWidth: bgWidgetsWindow.screen.width
                    screenHeight: bgWidgetsWindow.screen.height
                    wallpaperScale: lockAnim.effectiveWallpaperScale
                    wallpaperSafetyTriggered: bgWidgetsWindow.wallpaperSafetyTriggered
                    lockAnimationActive: lockAnim.lockAnimationActive
                    widgetsPaused: bgWidgetsWindow.widgetsPaused
                    surfaceReady: bgWidgetsWindow.widgetsEntryReady
                }
            }
        }

        // The blurred half of the window blur, WindowBlur's method on the widgets: one capture
        // blurred at the full radius, faded in over the sharp canvas (whose opacity takes the
        // rest), and gone the instant the blur ends. The radius never moves, so the kernel is
        // built once. Half resolution, the trade WindowBlur makes, so the same radius reads the
        // same here as on the wallpaper beneath. Nothing in it takes the pointer: clicks fall
        // through to the canvas. It captures desktopStack - the canvas with the
        // depth subject over it - so the blurred widgets stay behind the subject.
        //
        // Blurring spreads each widget well past its edges, over the subject
        // around it, where the sharp cutout (painted only on widget pixels)
        // cannot follow. So with a subject on screen the subject's silhouette,
        // blurred by the same kernel, is cut out of the blurred widgets: the
        // blurred wallpaper shows through there, its own blurred subject in
        // front, colours and all.
        //
        // The whole chain runs on a half-size plane drawn at twice its size:
        // every pass and buffer is a quarter of the screen's pixels, the
        // radius and taps half, and a blur scaled up looks the same. At full
        // size the chain held ~170 MB of GPU memory while blurred.
        //
        // The capture is taken once and held through the fade: the subject's
        // dim (the cutout shader's uniform) moves every frame of it, and a
        // live capture re-ran both blurs on each one (~0.3 s of GPU time per
        // fade). It follows the desktop again once the fade has settled.
        Loader {
            id: widgetBlurLoader
            anchors.fill: parent
            active: widgetCanvas.visible && bgWidgetsWindow.windowBlurProgress > 0
            opacity: bgWidgetsWindow.windowBlurProgress
            sourceComponent: Item {
                id: widgetBlurRoot
                readonly property Item subject: depthCutoutLoader.item && depthCutoutLoader.item.opacity > 0.01
                    ? depthCutoutLoader.item.subjectItem : null
                readonly property bool settled: bgWidgetsWindow.windowBlurProgress >= 1
                readonly property real radius: bgWidgetsWindow.windowBlurRadius / 2
                readonly property int samples: Math.max(3, Math.round(widgetBlurRoot.radius * 2 + 1))
                readonly property size captureSize: Qt.size(
                    Math.max(1, Math.round(widgetBlurRoot.width / 2 * bgWidgetsWindow.devicePixelRatio)),
                    Math.max(1, Math.round(widgetBlurRoot.height / 2 * bgWidgetsWindow.devicePixelRatio)))
                Item {
                    width: widgetBlurRoot.width / 2
                    height: widgetBlurRoot.height / 2
                    scale: 2
                    transformOrigin: Item.TopLeft
                    // At this half-size plane's own pixels, the grid the blur passes run on.
                    // Without a textureSize the capture follows its source, the whole screen
                    // at native device pixels (19.8 MB at 2880x1800), four times what the
                    // blur reads from it.
                    ShaderEffectSource {
                        id: widgetBlurSource
                        anchors.fill: parent
                        sourceItem: desktopStack
                        textureSize: widgetBlurRoot.captureSize
                        live: widgetBlurRoot.settled
                        smooth: true
                        visible: false
                    }
                    GE.GaussianBlur {
                        id: widgetBlur
                        anchors.fill: parent
                        source: widgetBlurSource
                        radius: widgetBlurRoot.radius
                        samples: widgetBlurRoot.samples
                        transparentBorder: true
                        visible: widgetBlurRoot.subject === null
                    }
                    Loader {
                        anchors.fill: parent
                        active: widgetBlurRoot.subject !== null
                        sourceComponent: Item {
                            ShaderEffectSource {
                                id: subjectSource
                                anchors.fill: parent
                                sourceItem: widgetBlurRoot.subject
                                textureSize: widgetBlurRoot.captureSize
                                live: widgetBlurRoot.settled
                                smooth: true
                                visible: false
                            }
                            GE.GaussianBlur {
                                id: subjectBlur
                                anchors.fill: parent
                                source: subjectSource
                                radius: widgetBlurRoot.radius
                                samples: widgetBlurRoot.samples
                                transparentBorder: true
                                visible: false
                            }
                            GE.OpacityMask {
                                anchors.fill: parent
                                source: widgetBlur
                                maskSource: subjectBlur
                                invert: true
                            }
                        }
                    }
                }
            }
        }

        // Edit Mode's wallpaper, moved by hand. Over the canvas (which it
        // dims), in the same coordinates, so a drag on the card is a drag on
        // the desktop the picture is drawn behind.
        FadeLoader {
            id: wallpaperFramingOverlay
            anchors.fill: parent
            z: 300
            shown: bgWidgetsWindow.wallpaperFramingHere
            // Built for the mode and gone after its fade: nothing of it stays
            // resident on a desktop that is not being edited.
            active: bgWidgetsWindow.wallpaperFramingHere || wallpaperFramingOverlay.opacity > 0
            // Fading out, it no longer takes the pointer from the widgets.
            enabled: bgWidgetsWindow.wallpaperFramingHere
            sourceComponent: EditWallpaperFramingOverlay {
                screenName: bgWidgetsWindow.editScreenName
                contentScale: bgWidgetsWindow.contentScale
                shown: bgWidgetsWindow.wallpaperFramingHere
                // EditModeCard's corner, in screen pixels.
                cardRadius: Appearance.rounding.verylarge * bgWidgetsWindow.editProgress
            }
        }
    }
}
