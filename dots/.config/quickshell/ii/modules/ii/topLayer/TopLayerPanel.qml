import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.dynamicIsland.core
import qs.modules.common.widgets
import qs.modules.ii.bar as Bar
import qs.modules.ii.bar.shared
import qs.modules.ii.bar.shared.popupMotion
import qs.modules.ii.verticalBar as VBar
// Register URL-loaded modules in the classic scanner. No visual type from these
// imports is needed to compile this window.
import qs.modules.ii.sidebarPolicies
import qs.modules.ii.sidebarDashboard
import qs.modules.ii.wrappedFrame as Frame
import qs.modules.ii.topLayer.search
import qs.modules.ii.topLayer.osd
import qs.modules.ii.overview

PanelWindow {
    id: topPanel
    color: "transparent"
    WlrLayershell.namespace: "quickshell:topLayer"
    WlrLayershell.layer: searchOpenOnMonitor ? WlrLayer.Overlay : WlrLayer.Top
    exclusionMode: ExclusionMode.Ignore

    BarStartupFrame {
        eligible: topPanel.hasBarOnThisMonitor && topPanel.shellSeated
            && (horizontalBarLoader.item !== null || verticalBarLoader.item !== null)
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    readonly property bool usingWrappedFrame: Config.options.appearance.fakeScreenRounding === 3 && hasBarOnThisMonitor
    readonly property real lockTransitionProgress: GlobalStates.lockBarProgressFor(topPanel.screen ? topPanel.screen.name : "")
    readonly property bool lockTransitionActive: lockTransitionProgress > 0.01
    readonly property real lockSlideDistance: topPanel.barVertical ? Appearance.sizes.verticalBarWindowWidth + Appearance.rounding.screenRounding : Appearance.sizes.barHeight + Appearance.rounding.screenRounding
    readonly property real lockSlideOffsetX: topPanel.barVertical ? (topPanel.barOnLeft ? -lockSlideDistance : lockSlideDistance) : 0
    readonly property real lockSlideOffsetY: topPanel.barVertical ? 0 : (topPanel.barBottom ? lockSlideDistance : -lockSlideDistance)
    readonly property real lockVisualOpacity: topPanel.usingWrappedFrame ? 1.0 - lockTransitionProgress : 1.0

    BarThemes {
        id: barThemes
    }

    component SidebarContentLoader: Loader {
        id: contentLoader

        required property bool dashboard
        property bool onLeft: false
        property bool keepWarm: false

        function selectContent() {
            if (dashboard) {
                setSource(Qt.resolvedUrl("../sidebarDashboard/SidebarDashboardContent.qml"), {
                    isLoadedOnLeft: onLeft,
                    keepWarm: Qt.binding(() => contentLoader.keepWarm)
                });
            } else {
                setSource(Qt.resolvedUrl("../sidebarPolicies/SidebarPoliciesContent.qml"), {
                    scopeRoot: topPanel
                });
            }
        }
        Component.onCompleted: selectContent()
        onDashboardChanged: selectContent()
    }

    readonly property var activeTheme: barThemes.getTheme(Config.options.bar.expressiveColorTheme)
    readonly property bool hasBarOnThisMonitor: GlobalStates.isScreenAllowedForBar(topPanel.screen)
    readonly property bool barVertical: BarPlacement.vertical && hasBarOnThisMonitor
    readonly property bool barBottom: BarPlacement.bottom && hasBarOnThisMonitor
    readonly property bool barOnLeft: barVertical && !barBottom
    readonly property bool barOnRight: barVertical && barBottom
    readonly property bool policiesOnLeft: Config.options.sidebar.position === "default" || Config.options.sidebar.position === "left"
    readonly property string policiesMonitorName: policiesOnLeft ? GlobalStates.effectiveLeftMonitor : GlobalStates.effectiveRightMonitor
    readonly property bool policiesOpenOnMonitor: GlobalStates.policiesPanelOpen && screen.name === topPanel.policiesMonitorName
    readonly property bool policiesRenderedOnLeft: {
        const pos = Config.options.sidebar.position;
        return pos === "default" || (pos === "left" && GlobalStates.policiesPanelOpen && !GlobalStates.dashboardPanelOpen);
    }
    readonly property bool policiesRenderedOnRight: {
        const pos = Config.options.sidebar.position;
        return pos === "inverted" || (pos === "right" && GlobalStates.policiesPanelOpen && !GlobalStates.dashboardPanelOpen);
    }
    readonly property bool policiesActiveOnMonitor: policiesOnLeft ? topPanel.leftSidebarActiveOnMonitor : topPanel.rightSidebarActiveOnMonitor
    readonly property bool policiesSurfaceHosted: GlobalStates.connectModeActive
        && !GlobalStates.connectSidebarsSeparate
        && !GlobalStates.policiesDetached
        && topPanel.policiesOpenOnMonitor

    function publishPoliciesSurface(): void {
        const myNs = topPanel.WlrLayershell.namespace;
        const myScreen = topPanel.screen?.name ?? "";
        if (topPanel.policiesSurfaceHosted) {
            GlobalStates.policiesSurfaceNamespace = myNs;
            GlobalStates.policiesSurfaceScreen = myScreen;
        } else if (GlobalStates.policiesSurfaceNamespace === myNs && GlobalStates.policiesSurfaceScreen === myScreen) {
            GlobalStates.policiesSurfaceNamespace = "";
            GlobalStates.policiesSurfaceScreen = "";
        }
    }

    onPoliciesSurfaceHostedChanged: topPanel.publishPoliciesSurface()
    onScreenChanged: topPanel.publishPoliciesSurface()

    function togglePoliciesExtended() {
        GlobalStates.policiesExtended = !GlobalStates.policiesExtended;
    }

    function togglePoliciesDetach() {
        GlobalStates.policiesDetached = !GlobalStates.policiesDetached;
    }

    function togglePoliciesPin() {
        GlobalStates.policiesPinned = !GlobalStates.policiesPinned;
    }

    readonly property bool isDynamicIslandTop: !topPanel.barVertical && !topPanel.barBottom && BarInteraction.cornerStyle === 3 && hasBarOnThisMonitor
    readonly property bool isDynamicIslandBottom: !topPanel.barVertical && topPanel.barBottom && BarInteraction.cornerStyle === 3 && hasBarOnThisMonitor
    // The compositor reserves a whole edge even for a centred island. The
    // connected sidebars can use the space beside it. A full-width tray,
    // pinned or not, instead shares its animated boundary with the panels.
    readonly property var dockInset: GlobalStates.dockInsets[topPanel.screen.name] ?? null
    readonly property bool dockShapesShell: GlobalStates.connectModeActive && !GlobalStates.connectSidebarsSeparate
    readonly property real dockReservedHeight: dockShapesShell && !dockInset?.shown && Config.options.dock.dockStyle !== "dynamic_island"
        ? (dockInset?.reserved ?? 0) : 0
    readonly property real dockTopZone: dockTopBand > 0 ? dockTopBand : (dockInset?.side === "top" ? dockReservedHeight : 0)
    readonly property real dockBottomZone: dockBottomBand > 0 ? dockBottomBand : (dockInset?.side === "bottom" ? dockReservedHeight : 0)
    readonly property real dockTopBandTarget: (dockShapesShell && dockInset && dockInset.side === "top") ? (dockInset.shown ?? 0) : 0
    readonly property real dockBottomBandTarget: (dockShapesShell && dockInset && dockInset.side === "bottom") ? (dockInset.shown ?? 0) : 0
    readonly property real dockLeftBandTarget: (dockShapesShell && dockInset && dockInset.side === "left") ? (dockInset.shown ?? 0) : 0
    readonly property real dockRightBandTarget: (dockShapesShell && dockInset && dockInset.side === "right") ? (dockInset.shown ?? 0) : 0
    property real dockLeftBand: dockLeftBandTarget
    property real dockRightBand: dockRightBandTarget
    Behavior on dockLeftBand {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(topPanel)
    }
    Behavior on dockRightBand {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(topPanel)
    }
    property real dockTopBand: dockTopBandTarget
    property real dockBottomBand: dockBottomBandTarget
    Behavior on dockTopBand {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(topPanel)
    }
    Behavior on dockBottomBand {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(topPanel)
    }
    // While search is open this layer climbs to Overlay and Hyprland stacks it over the
    // dock: the band would cover the dock's content. The dock paints its own tray then,
    // switched at once both ways so there is no frame with neither.
    readonly property bool dockUnderThisLayer: !topPanel.searchOpenOnMonitor
    // Without the wrapped frame the band is a plain strip (dockBandPlain) in the sidebar's colour.
    // The wrapped frame keeps its band through search (hollow, see dockBandHollow); only the
    // plain strip still hands the tray back to the dock.
    readonly property bool dockOnFrameBand: dockShapesShell && (frameLoader.active || (!usingWrappedFrame && dockUnderThisLayer))
    onDockOnFrameBandChanged: GlobalStates.setDockBand(topPanel.screen.name, topPanel.dockOnFrameBand)
    // Over the dock the band would hide its content: the frame keeps the band's geometry
    // (the joins stay rounded) but does not paint it, and the dock paints its tray in the
    // frame's colour instead.
    readonly property bool dockBandHollow: frameLoader.active && dockShapesShell && !dockUnderThisLayer
    // An opaque frame colour is handed over all the time: the dock's tray then already
    // covers the band, identical, before search lifts this layer, and nothing on the dock
    // changes in that frame (two surfaces never commit in sync; a hand-off showed a hole).
    readonly property var dockBandCoverColor: {
        if (!frameLoader.active || !dockShapesShell || !frameLoader.item)
            return null;
        const color = frameLoader.item.baseColor;
        return (dockBandHollow || color.a >= 0.999) ? color : null;
    }
    onDockBandCoverColorChanged: GlobalStates.setDockBandCover(topPanel.screen.name, topPanel.dockBandCoverColor)
    // The dock sits inside the frame's ring when nothing else holds that edge.
    readonly property real ringThickness: usingWrappedFrame ? Config.options.appearance.wrappedFrameThickness : 0
    readonly property real sidebarTopOffset: sidebarTopBarOffset + (dockTopZone > 0 ? dockTopZone + (sidebarTopBarOffset > 0 ? 0 : ringThickness) : 0)
    readonly property real sidebarBottomOffset: sidebarBottomBarOffset + (dockBottomZone > 0 ? dockBottomZone + (sidebarBottomBarOffset > 0 ? 0 : ringThickness) : 0)
    readonly property real sidebarTopBarOffset: isDynamicIslandTop ? (Appearance.sizes.barHeight + Appearance.sizes.hyprlandGapsOut) : ((!topPanel.barVertical && !topPanel.barBottom && (BarInteraction.cornerStyle === 0 || BarInteraction.cornerStyle === 2) && hasBarOnThisMonitor) ? Appearance.sizes.barHeight : 0)
    readonly property real sidebarBottomBarOffset: isDynamicIslandBottom ? (Appearance.sizes.barHeight + Appearance.sizes.hyprlandGapsOut) : ((!topPanel.barVertical && topPanel.barBottom && (BarInteraction.cornerStyle === 0 || BarInteraction.cornerStyle === 2) && hasBarOnThisMonitor) ? Appearance.sizes.barHeight : 0)

    property real leftSidebarMaskWidth: 0
    property real rightSidebarMaskWidth: 0

    readonly property real leftContentWidth: {
        const pos = Config.options.sidebar.position;
        if (pos === "inverted")
            return GlobalStates.dashboardWidth;
        if (pos === "left")
            return GlobalStates.dashboardPanelOpen ? GlobalStates.dashboardWidth : GlobalStates.policiesWidth;
        return GlobalStates.policiesWidth;
    }

    readonly property real rightContentWidth: {
        const pos = Config.options.sidebar.position;
        if (pos === "inverted")
            return GlobalStates.policiesWidth;
        if (pos === "right")
            return GlobalStates.sidebarLeftOpen ? GlobalStates.policiesWidth : GlobalStates.dashboardWidth;
        return GlobalStates.dashboardWidth;
    }

    Connections {
        target: GlobalStates
        ignoreUnknownSignals: true
        function onLeftSidebarTargetWidthChanged() {
            if (GlobalStates.leftSidebarTargetWidth > 0 && topPanel.leftSidebarWarmOnMonitor) {
                topPanel.leftSidebarMaskWidth = GlobalStates.leftSidebarTargetWidth;
            }
        }
        function onRightSidebarTargetWidthChanged() {
            if (GlobalStates.rightSidebarTargetWidth > 0 && topPanel.rightSidebarWarmOnMonitor) {
                topPanel.rightSidebarMaskWidth = GlobalStates.rightSidebarTargetWidth;
            }
        }
    }

    Component.onCompleted: {
        if (PanelSchedule.idle)
            topPanel.sidebarPreloadAllowed = true;
        if (GlobalStates.leftSidebarTargetWidth > 0 && topPanel.leftSidebarWarmOnMonitor) {
            topPanel.leftSidebarMaskWidth = GlobalStates.leftSidebarTargetWidth;
        }
        if (GlobalStates.rightSidebarTargetWidth > 0 && topPanel.rightSidebarWarmOnMonitor) {
            topPanel.rightSidebarMaskWidth = GlobalStates.rightSidebarTargetWidth;
        }
        topPanel.updateFocusGrab();
        topPanel.publishPoliciesSurface();
        GlobalStates.setDockBand(topPanel.screen.name, topPanel.dockOnFrameBand);
    }

    readonly property bool leftSidebarOpenOnMonitor: GlobalStates.sidebarLeftOpen && screen.name === GlobalStates.effectiveLeftMonitor
    readonly property bool rightSidebarOpenOnMonitor: GlobalStates.sidebarRightOpen && screen.name === GlobalStates.effectiveRightMonitor
    readonly property bool sidebarKeepsBarVisibleOnMonitor: GlobalStates.sidebarKeepsBarVisibleFor(
        topPanel.screen?.name ?? "",
        topPanel.barVertical ? (topPanel.barOnRight ? "right" : "left") : (topPanel.barBottom ? "bottom" : "top"))
    /// The "keep loaded" sidebars are built only once the panel queue has drained
    /// and any preset transition has settled. In connect mode this window also
    /// carries the bar, and building both sidebars during boot or a preset swap
    /// delayed the first paint and stretched the settle hold. Latched: a later
    /// preset hold must not unload already-warm sidebars.
    property bool sidebarPreloadAllowed: false
    Timer {
        id: sidebarPreloadTimer
        interval: 250
        repeat: false
        running: !topPanel.sidebarPreloadAllowed && PanelSchedule.idle && !PresetTransition.active && !GlobalStates.presetHoldMotion
        onTriggered: topPanel.sidebarPreloadAllowed = true
    }
    // A disabled sidebar (GlobalStates.dashboardEnabled / policiesEnabled) is never kept
    // warm: each slot only preloads when a sidebar it can show is enabled.
    readonly property bool leftSlotHasSidebar: {
        const pos = Config.options.sidebar.position;
        if (pos === "inverted")
            return GlobalStates.dashboardEnabled;
        if (pos === "left")
            return GlobalStates.dashboardEnabled || GlobalStates.policiesEnabled;
        return GlobalStates.policiesEnabled;
    }
    readonly property bool rightSlotHasSidebar: {
        const pos = Config.options.sidebar.position;
        if (pos === "inverted")
            return GlobalStates.policiesEnabled;
        if (pos === "right")
            return GlobalStates.dashboardEnabled || GlobalStates.policiesEnabled;
        return GlobalStates.dashboardEnabled;
    }
    readonly property bool keepRightSidebarContentLoaded: topPanel.sidebarPreloadAllowed && Config.ready && Config.options.sidebar.keepRightSidebarLoaded && topPanel.rightSlotHasSidebar
    // Every screen has a TopLayerPanel; only the one the sidebar opens on (the
    // warm monitor, which follows the last open) builds and keeps its content.
    // Without the monitor test each screen built both sidebars - on two
    // monitors the kept-loaded dashboard and policies were paid twice.
    readonly property bool rightSidebarContentWanted: (GlobalStates.sidebarRightOpen || topPanel.keepRightSidebarContentLoaded) && topPanel.rightSidebarWarmOnMonitor
    readonly property bool keepLeftSidebarContentLoaded: topPanel.sidebarPreloadAllowed && Config.ready && Config.options.sidebar.keepLeftSidebarLoaded && topPanel.leftSlotHasSidebar
    readonly property bool leftSidebarContentWanted: (GlobalStates.sidebarLeftOpen || topPanel.keepLeftSidebarContentLoaded) && topPanel.leftSidebarWarmOnMonitor
    readonly property bool leftSidebarActiveOnMonitor: (GlobalStates.animatedLeftSidebarWidth > 0 || GlobalStates.sidebarLeftOpen) && screen.name === GlobalStates.effectiveLeftMonitor && !(GlobalStates.policiesDetached && topPanel.policiesRenderedOnLeft)
    readonly property bool rightSidebarActiveOnMonitor: (GlobalStates.animatedRightSidebarWidth > 0 || GlobalStates.sidebarRightOpen) && screen.name === GlobalStates.effectiveRightMonitor && !(GlobalStates.policiesDetached && topPanel.policiesRenderedOnRight)

    readonly property bool leftSidebarDialogDimmed: leftSidebarContentLoader.status === Loader.Ready && leftSidebarContentLoader.item && leftSidebarContentLoader.item.hasOwnProperty("anyDialogVisible") && leftSidebarContentLoader.item.anyDialogVisible
    readonly property bool rightSidebarDialogDimmed: rightSidebarContentLoader.status === Loader.Ready && rightSidebarContentLoader.item && rightSidebarContentLoader.item.hasOwnProperty("anyDialogVisible") && rightSidebarContentLoader.item.anyDialogVisible

    readonly property color leftSidebarCornerColor: {
        var base = Qt.color(Config.options.bar.expressiveColors ? topPanel.activeTheme.barBackground : Appearance.colors.colLayer0);
        if (!leftSidebarDialogDimmed)
            return base;
        var scrim = Qt.color(Appearance.colors.colScrim);
        return Qt.rgba(base.r * (1 - scrim.a) + scrim.r * scrim.a, base.g * (1 - scrim.a) + scrim.g * scrim.a, base.b * (1 - scrim.a) + scrim.b * scrim.a, base.a);
    }
    readonly property color rightSidebarCornerColor: {
        var base = Qt.color(Config.options.bar.expressiveColors ? topPanel.activeTheme.barBackground : Appearance.colors.colLayer0);
        if (!rightSidebarDialogDimmed)
            return base;
        var scrim = Qt.color(Appearance.colors.colScrim);
        return Qt.rgba(base.r * (1 - scrim.a) + scrim.r * scrim.a, base.g * (1 - scrim.a) + scrim.g * scrim.a, base.b * (1 - scrim.a) + scrim.b * scrim.a, base.a);
    }
    readonly property bool searchDropSuppressed: (Config.ready && Config.options.bar.dynamicIsland.notchMode.enable) || GlobalStates.floatingNotchOwnsSearch || GlobalStates.islandHostsSearch || !GlobalStates.searchConnectActive
    readonly property bool searchOpenOnMonitor: (GlobalStates.overviewOpen || (searchDropLoader.item && searchDropLoader.item.openProgress > 0.001)) && GlobalStates.searchConnectActive && screen.name === GlobalStates.activeSearchMonitor && !topPanel.searchDropSuppressed
    readonly property bool osdOpenOnMonitor: GlobalStates.osdVolumeOpen && GlobalStates.osdConnectActive && !(Config.ready && (Config.options.osd.style === "minimalist" || Config.options.osd.style === "material" || Config.options.osd.style === "tuner")) && !(Config.ready && !BarPlacement.vertical && BarInteraction.cornerStyle === 3) && screen.name === (Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0])?.name && !IslandPolicy.ownsOsd

    readonly property bool hasFullscreenWindowOnMonitor: {
        const monitorData = HyprlandData.monitors.find(m => m.name === topPanel.screen.name);
        const specialWsName = monitorData?.specialWorkspace?.name;
        const workspaces = Hyprland.workspaces.values.filter(w => w.monitor && w.monitor.name === topPanel.screen.name);
        return workspaces.some(workspace => {
            const isWorkspaceActive = workspace.active || (specialWsName && specialWsName !== "" && (workspace.name === specialWsName || workspace.name === "special:" + specialWsName || (specialWsName === "special:special" && workspace.name === "special") || (specialWsName === "special" && workspace.name === "special:special")));

            return isWorkspaceActive && workspace.toplevels.values.some(toplevel => toplevel.wayland && toplevel.wayland.fullscreen);
        });
    }

    readonly property bool leftSidebarWarmOnMonitor: {
        if (GlobalStates.policiesDetached && topPanel.policiesRenderedOnLeft)
            return false;
        if (GlobalStates.effectiveLeftMonitor !== "") {
            return screen.name === GlobalStates.effectiveLeftMonitor;
        }
        // No monitor known yet (or no Hyprland): the first screen hosts it.
        return screen.name === (Quickshell.screens[0]?.name ?? "");
    }
    readonly property bool rightSidebarWarmOnMonitor: {
        if (GlobalStates.policiesDetached && topPanel.policiesRenderedOnRight)
            return false;
        if (GlobalStates.effectiveRightMonitor !== "") {
            return screen.name === GlobalStates.effectiveRightMonitor;
        }
        // No monitor known yet (or no Hyprland): the first screen hosts it.
        return screen.name === (Quickshell.screens[0]?.name ?? "");
    }

    onLeftSidebarActiveOnMonitorChanged: {
        // Debug removed for production performance
    }

    onRightSidebarActiveOnMonitorChanged: {
        // Debug removed for production performance
    }

    readonly property bool barMustShow: {
        if (!barVertical) {
            return horizontalBarLoader.item ? horizontalBarLoader.item.mustShow : false;
        } else {
            return verticalBarLoader.item ? verticalBarLoader.item.mustShow : false;
        }
    }

    readonly property real hBarHiddenAmount: horizontalBarLoader.item ? horizontalBarLoader.item.hiddenAmount : 0
    readonly property real vBarHiddenAmount: verticalBarLoader.item ? verticalBarLoader.item.hiddenAmount : 0

    // Float bar gaps: the bar is visually offset from screen edges by hyprlandGapsOut.
    // SearchDrop/OsdDrop need this offset so they emerge from the bar's visual top edge.
    readonly property real barMargin: BarInteraction.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0

    // A Float bar leaves no screen edge for a sidebar to run along, so each embedded sidebar
    // is a card floating at the bar's gaps, and the one on the bar's side fuses with the bar
    // into a single rounded shape (barFusedFill). Horizontal Float bars keep their sidebars
    // as separate windows (GlobalStates.connectSidebarsSeparate).
    readonly property bool floatSidebarCards: GlobalStates.connectModeActive && !GlobalStates.connectSidebarsSeparate && BarInteraction.cornerStyle === 1
    readonly property real floatSidebarGap: floatSidebarCards ? Appearance.sizes.hyprlandGapsOut : 0
    // The bar's own pill radius, so the fused shape is rounded alike at both ends.
    readonly property real floatSidebarRadius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut
    readonly property color floatSidebarColor: Config.options.bar.amoledBackground ? "#000000" : (Config.options.bar.expressiveColors ? topPanel.activeTheme.barBackground : Appearance.colors.colLayer0)
    readonly property bool floatSidebarShadow: Config.options.bar.dropShadow && !ShellModePolicy.barDropShadowBlocked
    // Only a seated bar with a background of its own fuses: island bars have none, and a bar
    // sliding off the edge hands the card its own fill back first.
    readonly property bool barCanFuse: floatSidebarCards && !!verticalBarLoader.item && topPanel.shellHide === 0
        && Config.options.bar.barBackgroundStyle !== 3
    readonly property bool leftSidebarFusesBar: barCanFuse && barOnLeft && leftSidebarActiveOnMonitor
    readonly property bool rightSidebarFusesBar: barCanFuse && barOnRight && rightSidebarActiveOnMonitor

    // With the wrapped frame on, a welded vertical bar's plate (WrappedFrameVisuals
    // leftBarPlate / rightBarPlate) already spans totalLeftPush / totalRightPush,
    // painting the sidebar and the bar as one continuous fill. Keep the sidebar's
    // own rectangle transparent then so translucent backgrounds are not blended twice.
    readonly property bool barWeldedToFrame: topPanel.usingWrappedFrame && topPanel.shellSeated
        && (BarInteraction.cornerStyle === 0 || BarInteraction.cornerStyle === 2)
        && Config.options.bar.barBackgroundStyle !== 3
        && (verticalBarLoader.item ? verticalBarLoader.item.showBarBackground : false)
    readonly property bool leftSidebarWeldedToBar: barWeldedToFrame && barOnLeft
    readonly property bool rightSidebarWeldedToBar: barWeldedToFrame && barOnRight

    // ── Shell edge slide ─────────────────────────────────────────────────────
    // Fullscreen and media mode used to drop the bar and the frame in a single
    // frame — `active` went false and the panels were simply gone. They now
    // leave through their own edge: the bar slides out past it, the frame folds
    // into the screen edges (WrappedFrameVisuals.hideProgress), and the loaders
    // are only torn down once the slide has finished. The placement swap rides
    // the same offset, so a bar that changes edge exits through the old one and
    // enters through the new one — the direction flips with the config, which
    // GlobalStates writes while we are off screen.
    readonly property bool mediaModeHere: GlobalStates.isMediaModeActiveForScreen(topPanel.screen ? topPanel.screen.name : "")
    readonly property bool shellHiddenWanted: (topPanel.hasFullscreenWindowOnMonitor
            && !GlobalStates.overviewOpen && !GlobalStates.sidebarLeftOpen && !GlobalStates.sidebarRightOpen)
        || topPanel.mediaModeHere
    property real shellHideProgress: topPanel.shellHiddenWanted && !barMotion.holdOpen ? 1 : 0
    Behavior on shellHideProgress {
        animation: Appearance.animation.shellEdgeSlide.numberAnimation.createObject(topPanel)
    }
    readonly property real shellHide: Math.max(shellHideProgress, GlobalStates.barPlacementSwapProgress)
    readonly property bool shellSeated: topPanel.shellHide < 0.999
    readonly property bool shellFullySeated: topPanel.shellHide < 0.001
    // Loaders outlive the hide request by exactly one slide, so there is
    // something on screen to animate out.
    readonly property bool shellContentWanted: !topPanel.mediaModeHere || topPanel.shellSeated
    readonly property real shellSlideY: topPanel.barVertical
        ? 0
        : (topPanel.barBottom ? 1 : -1) * topPanel.shellHide * (Appearance.sizes.barHeight + Appearance.rounding.screenRounding)
    readonly property real shellSlideX: topPanel.barVertical
        ? (topPanel.barOnRight ? 1 : -1) * topPanel.shellHide * (Appearance.sizes.verticalBarWindowWidth + Appearance.rounding.screenRounding)
        : 0

    readonly property bool leftSidebarNeedsKeyboard: leftSidebarOpenOnMonitor && !GlobalStates.connectSidebarsSeparate && !(GlobalStates.policiesDetached && topPanel.policiesRenderedOnLeft)
    readonly property bool rightSidebarNeedsKeyboard: rightSidebarOpenOnMonitor && !GlobalStates.connectSidebarsSeparate && !(GlobalStates.policiesDetached && topPanel.policiesRenderedOnRight)
    readonly property bool policiesNeedsKeyboard: topPanel.policiesOpenOnMonitor && !GlobalStates.connectSidebarsSeparate && !GlobalStates.policiesDetached

    WlrLayershell.keyboardFocus: (searchOpenOnMonitor || policiesNeedsKeyboard || leftSidebarNeedsKeyboard || rightSidebarNeedsKeyboard) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // Resolve policy commands at window level so focused/selected TextEdits cannot
    // consume Ctrl+D before the sidebar controller sees it.
    Shortcut {
        sequence: "Ctrl+D"
        enabled: GlobalStates.connectModeActive && !GlobalStates.connectSidebarsSeparate && topPanel.policiesOpenOnMonitor && !GlobalStates.policiesDetached
        onActivated: topPanel.togglePoliciesDetach()
    }
    Shortcut {
        sequence: "Ctrl+O"
        enabled: GlobalStates.connectModeActive && !GlobalStates.connectSidebarsSeparate && topPanel.policiesOpenOnMonitor && !GlobalStates.policiesDetached
        onActivated: topPanel.togglePoliciesExtended()
    }
    Shortcut {
        sequence: "Ctrl+P"
        enabled: GlobalStates.connectModeActive && !GlobalStates.connectSidebarsSeparate && topPanel.policiesOpenOnMonitor && !GlobalStates.policiesDetached
        onActivated: topPanel.togglePoliciesPin()
    }

    // Connect mode owns the bar here instead of in BarWindow/VerticalBar.
    // Only the actual strip gets a blur layer, never this full-screen panel.
    LockEdgeMotion {
        id: barMotion
        session: GlobalStates
        screenName: topPanel.screen?.name ?? ""
        progress: topPanel.lockTransitionProgress
        previewFade: topPanel.usingWrappedFrame
        bottom: false
        aligned: !topPanel.barVertical && !topPanel.barBottom
        available: topPanel.barVertical ? !!verticalBarLoader.item : !!horizontalBarLoader.item
        shown: available && topPanel.shellSeated && (topPanel.barVertical
            ? topPanel.vBarHiddenAmount < Appearance.sizes.verticalBarWindowWidth - 1
            : topPanel.hBarHiddenAmount < Appearance.sizes.barHeight - 1)
        span: horizontalBarLoader.item?.islandExtent || topPanel.width
        thickness: Appearance.sizes.barHeight
        inset: 0
    }
    // Read by dashboard icon drivers so looping animations pause while the bar
    // is slid off-screen (auto-hide, fullscreen, MediaMode, lock or swap).
    readonly property bool barLive: topPanel.visible && barMotion.shown && barMotion.alpha > 0.01

    // 1. Wrapped Frame Visuals
    Loader {
        id: frameLoader
        active: topPanel.usingWrappedFrame && topPanel.shellContentWanted
        visible: topPanel.shellSeated
        anchors.fill: parent
        opacity: topPanel.lockVisualOpacity
        sourceComponent: Frame.WrappedFrameVisuals {
            hideProgress: topPanel.shellHide
            showBarBackground: horizontalBarLoader.item ? horizontalBarLoader.item.showBarBackground : (verticalBarLoader.item ? verticalBarLoader.item.showBarBackground : false)
            screen: topPanel.screen

            // Plain bindings, not new properties: WrappedFrameVisuals already
            // declares both, and redeclaring them here shadowed the originals so
            // the frame (and now the shell shadow silhouette) never saw the bar
            // retract under autohide.
            hBarHiddenAmount: topPanel.hBarHiddenAmount
            vBarHiddenAmount: topPanel.vBarHiddenAmount

            leftSidebarMaskOffset: topPanel.leftSidebarMaskWidth
            rightSidebarMaskOffset: topPanel.rightSidebarMaskWidth

            sidebarTopOffset: topPanel.sidebarTopOffset
            sidebarBottomOffset: topPanel.sidebarBottomOffset
            dockTopInset: topPanel.dockTopBand
            dockBottomInset: topPanel.dockBottomBand
            dockLeftInset: topPanel.dockLeftBand
            dockRightInset: topPanel.dockRightBand
            dockBandHollow: topPanel.dockBandHollow
        }
    }

    // The window also receives input for the sidebars. Restrict bar hover
    // to its own moving strip, even over empty areas of another panel.
    component BarHoverArea: MouseArea {
        id: barHoverArea
        required property Item hitRegion

        hoverEnabled: true
        containmentMask: QtObject {
            function contains(point: point): bool {
                const region = barHoverArea.hitRegion;
                return region.contains(region.mapFromItem(barHoverArea, point));
            }
        }
    }

    // 2. Horizontal Bar Visual Layer
    Loader {
        id: horizontalBarLoader
        active: !topPanel.barVertical && GlobalStates.barOpen && hasBarOnThisMonitor && topPanel.shellContentWanted
        visible: topPanel.shellSeated
        anchors.fill: parent
        opacity: barMotion.alpha
        transform: Translate {
            y: barMotion.shiftY + topPanel.lockSlideOffsetY * barMotion.slide + topPanel.shellSlideY
        }
        sourceComponent: Component {
            Item {
                id: hBarItem
                anchors.fill: parent
                readonly property real islandExtent: barContent.islandExtent

                property int monitorIndex: Quickshell.screens.indexOf(topPanel.screen)
                property bool hasActiveWindows: false
                property bool showBarBackground: (hasActiveWindows && Config.options.bar.barBackgroundStyle === 2) || Config.options.bar.barBackgroundStyle === 1 || Config.options.bar.barBackgroundStyle === 3

                Connections {
                    enabled: Config.options.bar.barBackgroundStyle === 2
                    target: HyprlandData
                    function onWindowListChanged() {
                        const monitor = HyprlandData.monitors.find(m => m.name === topPanel.screen.name);
                        const wsId = monitor?.activeWorkspace?.id;
                        const hasWindow = wsId ? HyprlandData.windowList.some(w => w.workspace.id === wsId && !w.floating) : false;
                        hBarItem.hasActiveWindows = hasWindow;
                    }
                }

                Timer {
                    id: showBarTimer
                    interval: (Config?.options.bar.autoHide.showWhenPressingSuper.delay ?? 100)
                    repeat: false
                    onTriggered: hBarItem.superShow = true
                }

                Connections {
                    target: GlobalStates
                    function onSuperDownChanged() {
                        if (!Config?.options.bar.autoHide.showWhenPressingSuper.enable)
                            return;
                        if (GlobalStates.superDown)
                            showBarTimer.restart();
                        else {
                            showBarTimer.stop();
                            hBarItem.superShow = false;
                        }
                    }
                }

                // ── Hover delay trigger ───────────────────────────────────────
                property bool hoverTriggered: false
                readonly property int hoverDelay: Config?.options.bar.autoHide.hoverDelay ?? 0

                Timer {
                    id: hoverOpenTimer
                    interval: hBarItem.hoverDelay
                    repeat: false
                    onTriggered: hBarItem.hoverTriggered = true
                }

                Connections {
                    target: hoverRegion
                    function onContainsMouseChanged() {
                        if (hoverRegion.containsMouse) {
                            if (hBarItem.hoverDelay <= 0 || (Config?.options.bar.autoHide.enable && !hBarItem.mustShow) === false || hBarItem.superShow || topPanel.sidebarKeepsBarVisibleOnMonitor) {
                                hBarItem.hoverTriggered = true;
                            } else {
                                hoverOpenTimer.restart();
                            }
                        } else {
                            hoverOpenTimer.stop();
                            hBarItem.hoverTriggered = false;
                        }
                    }
                }

                property bool superShow: false
                property bool mustShow: barMotion.holdOpen || hoverTriggered || superShow || topPanel.sidebarKeepsBarVisibleOnMonitor
                    || PopupHandoff.coversBarOn(topPanel.screen?.name ?? "")

                BarHoverArea {
                    id: hoverRegion
                    hitRegion: hoverMaskRegion
                    layer.enabled: barMotion.filtering && GraphicsInfo.api !== GraphicsInfo.Software
                    layer.smooth: true
                    layer.mipmap: true
                    layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
                    layer.effect: LockEdgeBlur { motion: barMotion }
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: !topPanel.barBottom ? parent.top : undefined
                        bottom: topPanel.barBottom ? parent.bottom : undefined
                        rightMargin: (Config.options.interactions.deadPixelWorkaround.enable) * 1
                        bottomMargin: (Config.options.interactions.deadPixelWorkaround.enable && topPanel.barBottom) * 1
                    }
                    height: Appearance.sizes.barHeight + Appearance.rounding.screenRounding

                    Item {
                        id: hoverMaskRegion
                        anchors {
                            fill: barContent
                            topMargin: -Config.options.bar.autoHide.hoverRegionWidth
                            bottomMargin: -Config.options.bar.autoHide.hoverRegionWidth
                        }
                    }

                    Bar.BarContent {
                        id: barContent
                        monitorIndex: hBarItem.monitorIndex
                        implicitHeight: Appearance.sizes.barHeight
                        anchors {
                            right: parent.right
                            left: parent.left
                            top: parent.top
                            bottom: undefined
                            topMargin: (Config?.options.bar.autoHide.enable && !hBarItem.mustShow) ? -Appearance.sizes.barHeight : 0
                            rightMargin: (Config.options.interactions.deadPixelWorkaround.enable) * -1
                        }

                        Behavior on anchors.topMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(barContent)
                        }
                        Behavior on anchors.bottomMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(barContent)
                        }

                        states: State {
                            name: "bottom"
                            when: topPanel.barBottom
                            AnchorChanges {
                                target: barContent
                                anchors {
                                    right: parent.right
                                    left: parent.left
                                    top: undefined
                                    bottom: parent.bottom
                                }
                            }
                            PropertyChanges {
                                target: barContent
                                anchors.topMargin: 0
                                anchors.bottomMargin: (Config?.options.bar.autoHide.enable && !hBarItem.mustShow) ? -Appearance.sizes.barHeight : (Config.options.interactions.deadPixelWorkaround.enable) * -1
                            }
                        }
                    }

                    Loader {
                        id: roundDecorators
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: barContent.bottom
                            bottom: undefined
                        }
                        height: Appearance.rounding.screenRounding
                        active: hBarItem.showBarBackground && Config.options.bar.barBackgroundStyle !== 3 && BarInteraction.cornerStyle === 0 && !topPanel.usingWrappedFrame

                        states: State {
                            name: "bottom"
                            when: topPanel.barBottom
                            AnchorChanges {
                                target: roundDecorators
                                anchors {
                                    right: parent.right
                                    left: parent.left
                                    top: undefined
                                    bottom: barContent.top
                                }
                            }
                        }

                        sourceComponent: Item {
                            implicitHeight: Appearance.rounding.screenRounding
                            RoundCorner {
                                id: leftCorner
                                anchors {
                                    top: parent.top
                                    bottom: parent.bottom
                                    left: parent.left
                                    leftMargin: topPanel.leftSidebarActiveOnMonitor ? GlobalStates.animatedLeftSidebarWidth : 0
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: hBarItem.showBarBackground ? (Config.options.bar.amoledBackground ? "#000000" : Config.options.bar.expressiveColors ? topPanel.activeTheme.barBackground : Appearance.colors.colLayer0) : "transparent"
                                corner: RoundCorner.CornerEnum.TopLeft
                                states: State {
                                    name: "bottom"
                                    when: topPanel.barBottom
                                    PropertyChanges {
                                        target: leftCorner
                                        corner: RoundCorner.CornerEnum.BottomLeft
                                    }
                                }
                            }
                            RoundCorner {
                                id: rightCorner
                                anchors {
                                    top: !topPanel.barBottom ? parent.top : undefined
                                    bottom: topPanel.barBottom ? parent.bottom : undefined
                                    right: parent.right
                                    rightMargin: topPanel.rightSidebarActiveOnMonitor ? GlobalStates.animatedRightSidebarWidth : 0
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: hBarItem.showBarBackground ? (Config.options.bar.amoledBackground ? "#000000" : Config.options.bar.expressiveColors ? topPanel.activeTheme.barBackground : Appearance.colors.colLayer0) : "transparent"
                                corner: RoundCorner.CornerEnum.TopRight
                                states: State {
                                    name: "bottom"
                                    when: topPanel.barBottom
                                    PropertyChanges {
                                        target: rightCorner
                                        corner: RoundCorner.CornerEnum.BottomRight
                                    }
                                }
                            }
                        }
                    }
                }

                property alias maskItem: hoverMaskRegion
                property real hiddenAmount: (Config?.options.bar.autoHide.enable && !mustShow) ? Appearance.sizes.barHeight : 0

                Behavior on hiddenAmount {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(hBarItem)
                }

                QtObject {
                    id: hBarVisibleHeightPublisher
                    readonly property string screenName: topPanel.screen ? topPanel.screen.name : ""
                    readonly property real visibleHeight: Math.min(Appearance.sizes.barHeight,
                        Math.max(0, Appearance.sizes.barHeight + (topPanel.barBottom ? barContent.anchors.bottomMargin : barContent.anchors.topMargin)))
                    onVisibleHeightChanged: GlobalStates.setHorizontalBarVisibleHeight(hBarVisibleHeightPublisher.screenName, hBarVisibleHeightPublisher.visibleHeight)
                    Component.onCompleted: GlobalStates.setHorizontalBarVisibleHeight(hBarVisibleHeightPublisher.screenName, hBarVisibleHeightPublisher.visibleHeight)
                    Component.onDestruction: GlobalStates.setHorizontalBarVisibleHeight(hBarVisibleHeightPublisher.screenName, 0)
                }
            }
        }
    }

    // 3. Vertical Bar Visual Layer
    Loader {
        id: verticalBarLoader
        active: topPanel.barVertical && GlobalStates.barOpen && hasBarOnThisMonitor && topPanel.shellContentWanted
        visible: topPanel.shellSeated
        anchors.fill: parent
        opacity: barMotion.alpha
        transform: Translate {
            x: topPanel.lockSlideOffsetX * barMotion.slide + topPanel.shellSlideX
        }
        sourceComponent: Component {
            Item {
                id: vBarItem
                anchors.fill: parent

                property int monitorIndex: Quickshell.screens.indexOf(topPanel.screen)
                property bool hasActiveWindows: false
                property bool showBarBackground: (hasActiveWindows && Config.options.bar.barBackgroundStyle === 2) || Config.options.bar.barBackgroundStyle === 1 || Config.options.bar.barBackgroundStyle === 3

                Connections {
                    enabled: Config.options.bar.barBackgroundStyle === 2
                    target: HyprlandData
                    function onWindowListChanged() {
                        const monitor = HyprlandData.monitors.find(m => m.name === topPanel.screen.name);
                        const wsId = monitor?.activeWorkspace?.id;
                        const hasWindow = wsId ? HyprlandData.windowList.some(w => w.workspace.id === wsId && !w.floating) : false;
                        vBarItem.hasActiveWindows = hasWindow;
                    }
                }

                Timer {
                    id: showBarTimer
                    interval: (Config?.options.bar.autoHide.showWhenPressingSuper.delay ?? 100)
                    repeat: false
                    onTriggered: vBarItem.superShow = true
                }

                Connections {
                    target: GlobalStates
                    function onSuperDownChanged() {
                        if (!Config?.options.bar.autoHide.showWhenPressingSuper.enable)
                            return;
                        if (GlobalStates.superDown)
                            showBarTimer.restart();
                        else {
                            showBarTimer.stop();
                            vBarItem.superShow = false;
                        }
                    }
                }

                // ── Hover delay trigger ───────────────────────────────────────
                property bool hoverTriggered: false
                readonly property int hoverDelay: Config?.options.bar.autoHide.hoverDelay ?? 0

                Timer {
                    id: hoverOpenTimer
                    interval: vBarItem.hoverDelay
                    repeat: false
                    onTriggered: vBarItem.hoverTriggered = true
                }

                Connections {
                    target: hoverRegion
                    function onContainsMouseChanged() {
                        if (hoverRegion.containsMouse) {
                            if (vBarItem.hoverDelay <= 0 || (Config?.options.bar.autoHide.enable && !vBarItem.mustShow) === false || vBarItem.superShow || topPanel.sidebarKeepsBarVisibleOnMonitor) {
                                vBarItem.hoverTriggered = true;
                            } else {
                                hoverOpenTimer.restart();
                            }
                        } else {
                            hoverOpenTimer.stop();
                            vBarItem.hoverTriggered = false;
                        }
                    }
                }

                property bool superShow: false
                property bool mustShow: barMotion.holdOpen || hoverTriggered || superShow || topPanel.sidebarKeepsBarVisibleOnMonitor
                    || PopupHandoff.coversBarOn(topPanel.screen?.name ?? "")

                BarHoverArea {
                    id: hoverRegion
                    hitRegion: hoverMaskRegion
                    anchors.fill: parent

                    Item {
                        id: hoverMaskRegion
                        anchors {
                            fill: barContent
                            leftMargin: -Config.options.bar.autoHide.hoverRegionWidth
                            rightMargin: -Config.options.bar.autoHide.hoverRegionWidth
                        }
                    }

                    // A Float card fused with the bar: one fill from the card's outer edge to
                    // the bar's, standing in for the bar's own pill and shadow. At zero width
                    // it is exactly that pill, so the hand-over never shows.
                    RectangularShadow {
                        anchors.fill: barFusedFill
                        visible: barFusedFill.visible && topPanel.floatSidebarShadow
                        radius: barFusedFill.radius
                        blur: 32
                        offset: Qt.vector2d(topPanel.barOnRight ? -4 : 4, 0)
                        color: Qt.rgba(0, 0, 0, 0.28)
                    }

                    Rectangle {
                        id: barFusedFill
                        readonly property real gap: Appearance.sizes.hyprlandGapsOut
                        visible: topPanel.leftSidebarFusesBar || topPanel.rightSidebarFusesBar
                        x: topPanel.barOnRight ? barContent.x + gap : gap
                        y: barContent.y + gap
                        width: topPanel.barOnRight ? parent.width - barContent.x - 2 * gap : barContent.x + barContent.width - 2 * gap
                        height: barContent.height - 2 * gap
                        radius: topPanel.floatSidebarRadius
                        color: topPanel.floatSidebarColor
                    }

                    VBar.VerticalBarContent {
                        id: barContent
                        monitorIndex: vBarItem.monitorIndex
                        fusedToSidebar: barFusedFill.visible
                        implicitWidth: Appearance.sizes.verticalBarWindowWidth
                        width: implicitWidth
                        anchors {
                            top: parent.top
                            bottom: parent.bottom
                            left: undefined
                            right: undefined
                            // The full-width band owns both corners, with or without a frame.
                            topMargin: topPanel.usingWrappedFrame ? topPanel.sidebarTopOffset : topPanel.dockTopBand
                            bottomMargin: topPanel.usingWrappedFrame ? topPanel.sidebarBottomOffset : topPanel.dockBottomBand
                        }

                        x: {
                            if (topPanel.barOnLeft) {
                                let hide = (Config?.options.bar.autoHide.enable && !vBarItem.mustShow) ? -Appearance.sizes.verticalBarWindowWidth : 0;
                                let push = (topPanel.leftSidebarActiveOnMonitor) ? GlobalStates.animatedLeftSidebarWidth : 0;
                                return hide + push;
                            } else if (topPanel.barOnRight) {
                                let hide = (Config?.options.bar.autoHide.enable && !vBarItem.mustShow) ? Appearance.sizes.verticalBarWindowWidth : 0;
                                let push = (topPanel.rightSidebarActiveOnMonitor) ? GlobalStates.animatedRightSidebarWidth : 0;
                                return parent.width - width + hide - push;
                            }
                            return 0;
                        }

                        Behavior on x {
                            enabled: !GlobalStates.sidebarLeftOpen && !GlobalStates.sidebarRightOpen && GlobalStates.animatedLeftSidebarWidth === 0 && GlobalStates.animatedRightSidebarWidth === 0
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(barContent)
                        }
                    }

                    Loader {
                        id: roundDecorators
                        anchors {
                            top: barContent.top
                            bottom: barContent.bottom
                            left: barContent.right
                            right: undefined
                        }
                        width: Appearance.rounding.screenRounding
                        active: vBarItem.showBarBackground && Config.options.bar.barBackgroundStyle !== 3 && BarInteraction.cornerStyle === 0 && !topPanel.usingWrappedFrame

                        states: State {
                            name: "right"
                            when: topPanel.barBottom
                            AnchorChanges {
                                target: roundDecorators
                                anchors {
                                    top: barContent.top
                                    bottom: barContent.bottom
                                    left: undefined
                                    right: barContent.left
                                }
                            }
                        }

                        sourceComponent: Item {
                            implicitWidth: Appearance.rounding.screenRounding
                            RoundCorner {
                                id: topCorner
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    top: parent.top
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: vBarItem.showBarBackground ? (Config.options.bar.amoledBackground ? "#000000" : Config.options.bar.expressiveColors ? topPanel.activeTheme.barBackground : Appearance.colors.colLayer0) : "transparent"
                                corner: RoundCorner.CornerEnum.TopLeft
                                states: State {
                                    name: "bottom"
                                    when: topPanel.barBottom
                                    PropertyChanges {
                                        target: topCorner
                                        corner: RoundCorner.CornerEnum.TopRight
                                    }
                                }
                            }
                            RoundCorner {
                                id: bottomCorner
                                anchors {
                                    bottom: parent.bottom
                                    left: !topPanel.barBottom ? parent.left : undefined
                                    right: topPanel.barBottom ? parent.right : undefined
                                }
                                implicitSize: Appearance.rounding.screenRounding
                                color: vBarItem.showBarBackground ? (Config.options.bar.amoledBackground ? "#000000" : Config.options.bar.expressiveColors ? topPanel.activeTheme.barBackground : Appearance.colors.colLayer0) : "transparent"
                                corner: RoundCorner.CornerEnum.BottomLeft
                                states: State {
                                    name: "bottom"
                                    when: topPanel.barBottom
                                    PropertyChanges {
                                        target: bottomCorner
                                        corner: RoundCorner.CornerEnum.BottomRight
                                    }
                                }
                            }
                        }
                    }
                }

                property alias maskItem: hoverMaskRegion
                property real hiddenAmount: (Config?.options.bar.autoHide.enable && !mustShow) ? Appearance.sizes.verticalBarWindowWidth : 0

                Behavior on hiddenAmount {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(vBarItem)
                }

                QtObject {
                    id: vBarVisibleWidthPublisher
                    readonly property string screenName: topPanel.screen ? topPanel.screen.name : ""
                    readonly property real visibleWidth: topPanel.barOnRight
                        ? Math.max(0, hoverRegion.width - barContent.x)
                        : Math.max(0, barContent.x + barContent.width)
                    onVisibleWidthChanged: GlobalStates.setVerticalBarVisibleWidth(vBarVisibleWidthPublisher.screenName, vBarVisibleWidthPublisher.visibleWidth)
                    Component.onCompleted: GlobalStates.setVerticalBarVisibleWidth(vBarVisibleWidthPublisher.screenName, vBarVisibleWidthPublisher.visibleWidth)
                    Component.onDestruction: GlobalStates.setVerticalBarVisibleWidth(vBarVisibleWidthPublisher.screenName, 0)
                }
            }
        }
    }

    Loader {
        id: leftSidebarShadowLoader
        active: topPanel.leftSidebarActiveOnMonitor && (!GlobalStates.connectModeActive || topPanel.isDynamicIslandTop || topPanel.isDynamicIslandBottom)
        anchors.fill: leftSidebar
        sourceComponent: Component {
            StyledDropShadow {
                target: leftSidebar
                radius: Math.round(0.9 * Appearance.sizes.elevationMargin)
                opacity: leftSidebar.opacity
            }
        }
    }

    // Space reserver for pinned sidebar in Connect Mode (renderless on patched qs, PanelWindow fallback on stock)
    // Disabled with a horizontal Float bar — sidebars remain separate PanelWindows with own space
    ExclusiveZoneReserver {
        id: pinSpaceReserver
        screen: topPanel.screen
        namespace: "quickshell:pinReserver"
        visible: GlobalStates.connectModeActive && !GlobalStates.connectSidebarsSeparate && GlobalStates.policiesPinned && !GlobalStates.policiesDetached && topPanel.policiesActiveOnMonitor
        anchorTop: true
        anchorBottom: true
        anchorLeft: topPanel.policiesOnLeft
        anchorRight: !topPanel.policiesOnLeft
        readonly property bool besideBar: topPanel.barVertical && ((topPanel.barOnLeft && topPanel.policiesOnLeft) || (topPanel.barOnRight && !topPanel.policiesOnLeft))
        readonly property real reservedWidth: GlobalStates.policiesWidth + (besideBar ? 0 : topPanel.floatSidebarGap)
        fallbackImplicitWidth: Math.round(reservedWidth)
        // A Float card standing alone ends a gap further out; one beside the bar ends at it.
        exclusiveZone: Math.round(reservedWidth - (besideBar ? 0 : (Appearance.sizes.hyprlandGapsOut + Appearance.sizes.elevationMargin)))
    }

    // The dock's tray without the wrapped frame: painted here, like the frame's band, so it
    // blurs with the sidebars instead of on its own surface, rides on a sidebar pushing the
    // dock in the same frames, and leaves the screen corners above it (the dock's own tray
    // covered them). A horizontal band spans the screen below or above the vertical bar.
    readonly property bool barHoldsZones: hasBarOnThisMonitor && GlobalStates.barOpen
        && !(Config.options.bar.autoHide.enable && !Config.options.bar.autoHide.pushWindows)
    readonly property real hBarZone: (barHoldsZones && !barVertical) ? Math.max(0, Appearance.sizes.baseBarHeight + (BarInteraction.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0) - hBarHiddenAmount) : 0
    readonly property real vBarZone: (barHoldsZones && barVertical) ? Math.max(0, Appearance.sizes.baseVerticalBarWidth + (BarInteraction.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0) - vBarHiddenAmount) : 0
    readonly property real leftCornerShift: dockBandPlain.side === "left" ? dockBandPlain.cornerShift : 0
    readonly property real rightCornerShift: dockBandPlain.side === "right" ? dockBandPlain.cornerShift : 0
    Rectangle {
        id: dockBandPlain
        readonly property string side: topPanel.dockInset ? topPanel.dockInset.side : ""
        readonly property real band: side === "left" ? topPanel.dockLeftBand
            : side === "right" ? topPanel.dockRightBand
            : side === "top" ? topPanel.dockTopBand
            : side === "bottom" ? topPanel.dockBottomBand : 0
        readonly property real zoneLeft: topPanel.barOnLeft ? topPanel.vBarZone : 0
        readonly property real zoneRight: topPanel.barOnRight ? topPanel.vBarZone : 0
        readonly property real zoneTop: (!topPanel.barVertical && !topPanel.barBottom) ? topPanel.hBarZone : 0
        readonly property real zoneBottom: (!topPanel.barVertical && topPanel.barBottom) ? topPanel.hBarZone : 0
        readonly property real pushLeft: topPanel.leftSidebarActiveOnMonitor ? Math.round(GlobalStates.animatedLeftSidebarWidth) : 0
        readonly property real pushRight: topPanel.rightSidebarActiveOnMonitor ? Math.round(GlobalStates.animatedRightSidebarWidth) : 0
        visible: !topPanel.usingWrappedFrame && topPanel.dockOnFrameBand && band > 0 && !topPanel.hasFullscreenWindowOnMonitor
        // Where a sidebar pushes the dock, the band sits against the sidebar's edge: the
        // sidebar's outer corners move past it, or they paint over the band - a darker wedge.
        readonly property real cornerShift: visible ? band + ((side === "left") ? zoneLeft : zoneRight) : 0
        color: Config.options.bar.expressiveColors ? topPanel.activeTheme.barBackground : Appearance.colors.colLayer0
        x: side === "left" ? zoneLeft + pushLeft
            : side === "right" ? topPanel.width - zoneRight - pushRight - band
            : 0
        y: side === "top" ? zoneTop
            : side === "bottom" ? topPanel.height - zoneBottom - band
            : zoneTop
        width: (side === "left" || side === "right") ? band : topPanel.width
        height: (side === "left" || side === "right") ? Math.max(0, topPanel.height - zoneTop - zoneBottom) : band
    }

    // The full-width rounded style curves into the screen at both ends of its tray; the
    // dock drew those in its own tray colour, which is empty on the band.
    Repeater {
        model: (dockBandPlain.visible && (topPanel.dockInset?.concave ?? 0) > 0) ? 2 : 0
        delegate: RoundCorner {
            required property int index
            readonly property string pos: dockBandPlain.side
            readonly property bool startEnd: index === 0
            // The bar and sidebars draw their own joins at their inner edges.
            // A second corner at the screen edge would paint over their content.
            visible: pos === "left" || pos === "right" || (startEnd
                ? dockBandPlain.pushLeft === 0 && (dockBandPlain.zoneLeft === 0 || BarInteraction.cornerStyle === 3)
                : dockBandPlain.pushRight === 0 && (dockBandPlain.zoneRight === 0 || BarInteraction.cornerStyle === 3))
            implicitSize: Math.max(1, topPanel.dockInset?.concave ?? 0)
            color: dockBandPlain.color
            corner: pos === "top" ? (startEnd ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.TopRight)
                : pos === "left" ? (startEnd ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.BottomLeft)
                : pos === "right" ? (startEnd ? RoundCorner.CornerEnum.TopRight : RoundCorner.CornerEnum.BottomRight)
                : (startEnd ? RoundCorner.CornerEnum.BottomLeft : RoundCorner.CornerEnum.BottomRight)
            x: pos === "left" ? dockBandPlain.x + dockBandPlain.width
                : pos === "right" ? dockBandPlain.x - width
                : (startEnd ? dockBandPlain.x : dockBandPlain.x + dockBandPlain.width - width)
            y: pos === "bottom" ? dockBandPlain.y - height
                : pos === "top" ? dockBandPlain.y + dockBandPlain.height
                : (startEnd ? dockBandPlain.y : dockBandPlain.y + dockBandPlain.height - height)
        }
    }

    // A Float card standing alone casts the bar's shadow; a fused one is shadowed with the bar.
    RectangularShadow {
        anchors.fill: leftSidebar
        visible: leftSidebar.visible && topPanel.floatSidebarCards && !topPanel.leftSidebarFusesBar && topPanel.floatSidebarShadow
        radius: topPanel.floatSidebarRadius
        blur: 32
        offset: Qt.vector2d(4, 0)
        color: Qt.rgba(0, 0, 0, 0.28)
    }

    // Left Sidebar Policies Content
    // Disabled with a horizontal Float bar — sidebars remain separate PanelWindows
    // A Float card grows from its outer edge, clipping the content that rides its inner one.
    Rectangle {
        id: leftSidebar
        x: topPanel.floatSidebarCards ? topPanel.floatSidebarGap : -(width - GlobalStates.animatedLeftSidebarWidth)
        y: topPanel.sidebarTopOffset + topPanel.floatSidebarGap
        width: topPanel.floatSidebarCards ? Math.round(GlobalStates.animatedLeftSidebarWidth) : Math.round(Math.max(topPanel.leftContentWidth, GlobalStates.animatedLeftSidebarWidth))
        height: Math.max(0, Math.round(parent.height - topPanel.sidebarTopOffset - topPanel.sidebarBottomOffset - 2 * topPanel.floatSidebarGap))
        color: topPanel.floatSidebarCards ? (topPanel.leftSidebarFusesBar ? "transparent" : topPanel.floatSidebarColor) : (topPanel.leftSidebarWeldedToBar ? "transparent" : (Config.options.bar.expressiveColors ? activeTheme.barBackground : Appearance.colors.colLayer0))
        clip: topPanel.floatSidebarCards || topPanel.dockTopBand > 0 || topPanel.dockBottomBand > 0
        readonly property bool isConnectDynamicIslandTop: GlobalStates.connectModeActive && topPanel.isDynamicIslandTop
        readonly property bool isConnectDynamicIslandBottom: GlobalStates.connectModeActive && topPanel.isDynamicIslandBottom
        readonly property bool connectSheet: GlobalStates.connectModeActive && !topPanel.floatSidebarCards
        readonly property real defaultRadius: topPanel.floatSidebarCards ? topPanel.floatSidebarRadius : (GlobalStates.connectModeActive && !topPanel.isDynamicIslandTop && !topPanel.isDynamicIslandBottom) ? 0 : Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1
        radius: 0
        topLeftRadius: isConnectDynamicIslandTop ? 0 : defaultRadius
        topRightRadius: isConnectDynamicIslandBottom ? 0 : defaultRadius
        bottomLeftRadius: (isConnectDynamicIslandBottom) ? 0 : (connectSheet ? 0 : defaultRadius)
        bottomRightRadius: isConnectDynamicIslandBottom ? defaultRadius : (connectSheet ? 0 : defaultRadius)
        visible: topPanel.leftSidebarActiveOnMonitor && !GlobalStates.connectSidebarsSeparate

        // GPU compositing during animation: prevents per-frame mask/Region recalc
        // which was causing Wayland surface sync stalls on every animation frame.
        // Only active DURING the open/close animation — not while the sidebar is
        // statically open. Keeping it on while open caused massive CPU usage
        // because every minor visual change (timer ticks, notification syncs,
        // infinite pulse animations, gradient behaviors) forced a full FBO
        // re-render of the entire Phone tab subtree.
        // A Float card changes size every frame, so its constant-size content takes the layer.
        layer.enabled: GlobalStates.leftSidebarAnimating && !topPanel.floatSidebarCards

        SidebarContentLoader {
            id: leftSidebarContentLoader
            active: GlobalStates.connectModeActive && !GlobalStates.connectSidebarsSeparate && topPanel.leftSidebarContentWanted && !(GlobalStates.policiesDetached && topPanel.policiesRenderedOnLeft)
            anchors {
                top: parent.top
                bottom: parent.bottom
                right: parent.right
            }
            width: Math.round(Math.max(topPanel.leftContentWidth, GlobalStates.animatedLeftSidebarWidth))
            layer.enabled: GlobalStates.leftSidebarAnimating && topPanel.floatSidebarCards
            onLeft: true
            keepWarm: topPanel.keepLeftSidebarContentLoaded
            dashboard: Config.options.sidebar.position === "inverted"
                || (Config.options.sidebar.position === "left"
                    && (GlobalStates.dashboardPanelOpen || !GlobalStates.policiesEnabled))
        }
    }

    // Detached Sidebar Policies Window
    // Disabled in Float+Connect mode — sidebars remain separate PanelWindows
    Loader {
        active: GlobalStates.connectModeActive && !GlobalStates.connectSidebarsSeparate && GlobalStates.policiesDetached && topPanel.policiesOpenOnMonitor
        sourceComponent: FloatingWindow {
            id: detachedPoliciesWindow
            title: "ii Policies"
            screen: topPanel.screen
            color: "transparent"
            visible: true
            implicitWidth: GlobalStates.policiesWidth
            implicitHeight: Math.max(0, topPanel.height - topPanel.sidebarTopOffset - topPanel.sidebarBottomOffset - (Appearance.sizes.hyprlandGapsOut * 2))

            Shortcut {
                sequence: "Ctrl+D"
                enabled: detachedPoliciesWindow.visible
                onActivated: topPanel.togglePoliciesDetach()
            }
            Shortcut {
                sequence: "Ctrl+O"
                enabled: detachedPoliciesWindow.visible
                onActivated: topPanel.togglePoliciesExtended()
            }
            Shortcut {
                sequence: "Ctrl+P"
                enabled: detachedPoliciesWindow.visible
                onActivated: topPanel.togglePoliciesPin()
            }

            onVisibleChanged: {
                if (!visible && GlobalStates.sidebarLeftOpen)
                    GlobalStates.sidebarLeftOpen = false;
            }

            Rectangle {
                anchors.fill: parent
                focus: true
                color: Config.options.bar.expressiveColors ? activeTheme.barBackground : Appearance.colors.colLayer0
                radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1

                SidebarContentLoader {
                    anchors.fill: parent
                    dashboard: false
                }

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        GlobalStates.sidebarLeftOpen = false;
                        event.accepted = true;
                        return;
                    }
                    if ((event.modifiers & Qt.ControlModifier) !== 0) {
                        if (event.key === Qt.Key_D) {
                            topPanel.togglePoliciesDetach();
                        } else if (event.key === Qt.Key_O) {
                            topPanel.togglePoliciesExtended();
                        } else if (event.key === Qt.Key_P) {
                            topPanel.togglePoliciesPin();
                        } else {
                            return;
                        }
                        event.accepted = true;
                    }
                }
            }
        }
    }

    RectangularShadow {
        anchors.fill: rightSidebar
        visible: rightSidebar.visible && topPanel.floatSidebarCards && !topPanel.rightSidebarFusesBar && topPanel.floatSidebarShadow
        radius: topPanel.floatSidebarRadius
        blur: 32
        offset: Qt.vector2d(-4, 0)
        color: Qt.rgba(0, 0, 0, 0.28)
    }

    // Right Sidebar Dashboard Content
    // Disabled with a horizontal Float bar — sidebars remain separate PanelWindows
    Rectangle {
        id: rightSidebar
        x: parent.width - topPanel.floatSidebarGap - Math.round(GlobalStates.animatedRightSidebarWidth)
        y: topPanel.sidebarTopOffset + topPanel.floatSidebarGap
        width: topPanel.floatSidebarCards ? Math.round(GlobalStates.animatedRightSidebarWidth) : Math.round(Math.max(topPanel.rightContentWidth, GlobalStates.animatedRightSidebarWidth))
        height: Math.max(0, Math.round(parent.height - topPanel.sidebarTopOffset - topPanel.sidebarBottomOffset - 2 * topPanel.floatSidebarGap))
        color: topPanel.floatSidebarCards ? (topPanel.rightSidebarFusesBar ? "transparent" : topPanel.floatSidebarColor) : (topPanel.rightSidebarWeldedToBar ? "transparent" : (Config.options.bar.expressiveColors ? activeTheme.barBackground : Appearance.colors.colLayer0))
        clip: topPanel.floatSidebarCards || topPanel.dockTopBand > 0 || topPanel.dockBottomBand > 0
        readonly property bool isConnectDynamicIslandTop: GlobalStates.connectModeActive && topPanel.isDynamicIslandTop
        readonly property bool isConnectDynamicIslandBottom: GlobalStates.connectModeActive && topPanel.isDynamicIslandBottom
        readonly property bool connectSheet: GlobalStates.connectModeActive && !topPanel.floatSidebarCards
        readonly property real defaultRadius: topPanel.floatSidebarCards ? topPanel.floatSidebarRadius : (GlobalStates.connectModeActive && !topPanel.isDynamicIslandTop && !topPanel.isDynamicIslandBottom) ? 0 : Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1
        radius: 0
        topRightRadius: isConnectDynamicIslandTop ? 0 : defaultRadius
        topLeftRadius: isConnectDynamicIslandBottom ? 0 : defaultRadius
        bottomRightRadius: (isConnectDynamicIslandBottom) ? 0 : (connectSheet ? 0 : defaultRadius)
        bottomLeftRadius: isConnectDynamicIslandBottom ? defaultRadius : (connectSheet ? 0 : defaultRadius)
        visible: topPanel.rightSidebarActiveOnMonitor && (!topPanel.hasFullscreenWindowOnMonitor || topPanel.rightSidebarActiveOnMonitor) && !GlobalStates.connectSidebarsSeparate

        // GPU compositing during animation: prevents per-frame mask/Region recalc
        // which was causing Wayland surface sync stalls on every animation frame.
        // Only active DURING the open/close animation — not while the sidebar is
        // statically open. Keeping it on while open caused visible seam artifacts
        // at the corner junctions because the FBO edge anti-aliasing differs from
        // direct rendering of the RoundCorner overlays.
        // A Float card changes size every frame, so its constant-size content takes the layer.
        layer.enabled: GlobalStates.rightSidebarAnimating && !topPanel.floatSidebarCards

        SidebarContentLoader {
            id: rightSidebarContentLoader
            active: GlobalStates.connectModeActive && !GlobalStates.connectSidebarsSeparate && topPanel.rightSidebarContentWanted && !(GlobalStates.policiesDetached && topPanel.policiesRenderedOnRight)
            anchors {
                top: parent.top
                bottom: parent.bottom
                left: parent.left
            }
            width: Math.round(Math.max(topPanel.rightContentWidth, GlobalStates.animatedRightSidebarWidth))
            layer.enabled: GlobalStates.rightSidebarAnimating && topPanel.floatSidebarCards
            keepWarm: topPanel.keepRightSidebarContentLoaded
            dashboard: Config.options.sidebar.position !== "inverted"
                && (Config.options.sidebar.position !== "right"
                    || (!GlobalStates.sidebarLeftOpen && GlobalStates.dashboardEnabled))
        }
    }

    Loader {
        id: leftSidebarTopCornerLoader
        active: topPanel.leftSidebarActiveOnMonitor && BarInteraction.cornerStyle !== 1 && !topPanel.isDynamicIslandTop && !topPanel.usingWrappedFrame && (topPanel.barBottom || BarInteraction.cornerStyle !== 0 || !hasBarOnThisMonitor)
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.leftSidebarOpenOnMonitor
        x: GlobalStates.animatedLeftSidebarWidth + topPanel.leftCornerShift
        y: topPanel.sidebarTopOffset
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.TopLeft
            color: topPanel.leftSidebarCornerColor
        }
    }

    Loader {
        id: leftSidebarOuterTopCornerShadowLoader
        active: leftSidebarOuterTopCornerLoader.active
        anchors.fill: leftSidebarOuterTopCornerLoader
        sourceComponent: Component {
            StyledDropShadow {
                target: leftSidebarOuterTopCornerLoader
                radius: Math.round(0.9 * Appearance.sizes.elevationMargin)
                opacity: leftSidebar.opacity
            }
        }
    }

    Loader {
        id: leftSidebarOuterTopCornerLoader
        active: topPanel.leftSidebarActiveOnMonitor && topPanel.isDynamicIslandTop && !topPanel.usingWrappedFrame
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.leftSidebarOpenOnMonitor
        anchors.left: leftSidebar.left
        anchors.bottom: leftSidebar.top
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.BottomLeft
            color: topPanel.leftSidebarCornerColor
        }
    }

    Loader {
        id: leftSidebarBottomCornerLoader
        active: topPanel.leftSidebarActiveOnMonitor && (!topPanel.barBottom || !hasBarOnThisMonitor) && BarInteraction.cornerStyle !== 1 && !topPanel.usingWrappedFrame && (topPanel.barVertical === topPanel.barBottom || BarInteraction.cornerStyle !== 0 || !hasBarOnThisMonitor)
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.leftSidebarOpenOnMonitor
        x: GlobalStates.animatedLeftSidebarWidth + topPanel.leftCornerShift
        anchors.bottom: parent.bottom
        anchors.bottomMargin: topPanel.sidebarBottomOffset
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.BottomLeft
            color: topPanel.leftSidebarCornerColor
        }
    }

    Loader {
        id: rightSidebarTopCornerLoader
        active: topPanel.rightSidebarActiveOnMonitor && BarInteraction.cornerStyle !== 1 && !topPanel.isDynamicIslandTop && !topPanel.usingWrappedFrame && (topPanel.barVertical !== topPanel.barBottom || BarInteraction.cornerStyle !== 0 || !hasBarOnThisMonitor)
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.rightSidebarOpenOnMonitor
        anchors.right: parent.right
        anchors.rightMargin: GlobalStates.animatedRightSidebarWidth + topPanel.rightCornerShift
        y: topPanel.sidebarTopOffset
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.TopRight
            color: topPanel.rightSidebarCornerColor
        }
    }

    Loader {
        id: rightSidebarOuterTopCornerShadowLoader
        active: rightSidebarOuterTopCornerLoader.active
        anchors.fill: rightSidebarOuterTopCornerLoader
        sourceComponent: Component {
            StyledDropShadow {
                target: rightSidebarOuterTopCornerLoader
                radius: Math.round(0.9 * Appearance.sizes.elevationMargin)
                opacity: rightSidebar.opacity
            }
        }
    }

    Loader {
        id: rightSidebarOuterTopCornerLoader
        active: topPanel.rightSidebarActiveOnMonitor && topPanel.isDynamicIslandTop && !topPanel.usingWrappedFrame
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.rightSidebarOpenOnMonitor
        anchors.right: rightSidebar.right
        anchors.bottom: rightSidebar.top
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.BottomRight
            color: topPanel.rightSidebarCornerColor
        }
    }

    Loader {
        id: rightSidebarBottomCornerLoader
        active: topPanel.rightSidebarActiveOnMonitor && (!topPanel.barBottom || !hasBarOnThisMonitor) && BarInteraction.cornerStyle !== 1 && !topPanel.usingWrappedFrame
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.rightSidebarOpenOnMonitor
        anchors.right: parent.right
        anchors.rightMargin: GlobalStates.animatedRightSidebarWidth + topPanel.rightCornerShift
        anchors.bottom: parent.bottom
        anchors.bottomMargin: topPanel.sidebarBottomOffset
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.BottomRight
            color: topPanel.rightSidebarCornerColor
        }
    }

    Loader {
        id: leftSidebarBottomBarCornerLoader
        active: topPanel.leftSidebarActiveOnMonitor && !topPanel.barVertical && topPanel.barBottom && (BarInteraction.cornerStyle === 0 || BarInteraction.cornerStyle === 2) && !topPanel.usingWrappedFrame && hasBarOnThisMonitor
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.leftSidebarOpenOnMonitor
        x: GlobalStates.animatedLeftSidebarWidth + topPanel.leftCornerShift
        y: parent.height - topPanel.sidebarBottomOffset - Appearance.rounding.screenRounding
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.BottomLeft
            color: topPanel.leftSidebarCornerColor
        }
    }

    Loader {
        id: rightSidebarBottomBarCornerLoader
        active: topPanel.rightSidebarActiveOnMonitor && !topPanel.barVertical && topPanel.barBottom && (BarInteraction.cornerStyle === 0 || BarInteraction.cornerStyle === 2) && !topPanel.usingWrappedFrame && hasBarOnThisMonitor
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.rightSidebarOpenOnMonitor
        anchors.right: parent.right
        anchors.rightMargin: GlobalStates.animatedRightSidebarWidth + topPanel.rightCornerShift
        y: parent.height - topPanel.sidebarBottomOffset - Appearance.rounding.screenRounding
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.BottomRight
            color: topPanel.rightSidebarCornerColor
        }
    }

    Loader {
        id: leftSidebarOuterBottomCornerLoader
        active: topPanel.leftSidebarActiveOnMonitor && topPanel.isDynamicIslandBottom && !topPanel.usingWrappedFrame
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.leftSidebarOpenOnMonitor
        anchors.left: leftSidebar.left
        anchors.top: leftSidebar.bottom
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.TopLeft
            color: topPanel.leftSidebarCornerColor
        }
    }

    Loader {
        id: leftSidebarOuterBottomCornerShadowLoader
        active: leftSidebarOuterBottomCornerLoader.active
        anchors.fill: leftSidebarOuterBottomCornerLoader
        sourceComponent: Component {
            StyledDropShadow {
                target: leftSidebarOuterBottomCornerLoader
                radius: Math.round(0.9 * Appearance.sizes.elevationMargin)
                opacity: leftSidebar.opacity
            }
        }
    }

    Loader {
        id: rightSidebarOuterBottomCornerLoader
        active: topPanel.rightSidebarActiveOnMonitor && topPanel.isDynamicIslandBottom && !topPanel.usingWrappedFrame
        visible: !topPanel.hasFullscreenWindowOnMonitor || topPanel.rightSidebarOpenOnMonitor
        anchors.right: rightSidebar.right
        anchors.top: rightSidebar.bottom
        width: Appearance.rounding.screenRounding
        height: Appearance.rounding.screenRounding
        sourceComponent: RoundCorner {
            implicitSize: Appearance.rounding.screenRounding
            corner: RoundCorner.CornerEnum.TopRight
            color: topPanel.rightSidebarCornerColor
        }
    }

    Loader {
        id: rightSidebarOuterBottomCornerShadowLoader
        active: rightSidebarOuterBottomCornerLoader.active
        anchors.fill: rightSidebarOuterBottomCornerLoader
        sourceComponent: Component {
            StyledDropShadow {
                target: rightSidebarOuterBottomCornerLoader
                radius: Math.round(0.9 * Appearance.sizes.elevationMargin)
                opacity: rightSidebar.opacity
            }
        }
    }

    component ConnectDropLoader: Loader {
        required property bool search
        required property bool available
        required property bool requested
        property bool opened: false

        active: available && (opened || requested || PanelSchedule.bootSettled)
        onRequestedChanged: {
            if (requested)
                opened = true;
        }

        Component.onCompleted: {
            opened = requested;
            const initial = {
                screen: Qt.binding(() => topPanel.screen),
                panelWindow: topPanel,
                barVertical: Qt.binding(() => topPanel.barVertical),
                barBottom: Qt.binding(() => topPanel.barBottom),
                barOnLeft: Qt.binding(() => topPanel.barOnLeft),
                barOnRight: Qt.binding(() => topPanel.barOnRight),
                usingWrappedFrame: Qt.binding(() => topPanel.usingWrappedFrame),
                frameThickness: Qt.binding(() => Config.options.appearance.wrappedFrameThickness),
                barHeight: Qt.binding(() => topPanel.hasBarOnThisMonitor ? Appearance.sizes.barHeight : 0),
                verticalBarWidth: Qt.binding(() => topPanel.hasBarOnThisMonitor ? Appearance.sizes.verticalBarWindowWidth : 0),
                barMargin: Qt.binding(() => topPanel.barMargin),
                hBarHiddenAmount: Qt.binding(() => topPanel.hBarHiddenAmount),
                vBarHiddenAmount: Qt.binding(() => topPanel.vBarHiddenAmount),
                animatedLeftSidebarWidth: Qt.binding(() => GlobalStates.animatedLeftSidebarWidth),
                animatedRightSidebarWidth: Qt.binding(() => GlobalStates.animatedRightSidebarWidth),
                leftSidebarActiveOnMonitor: Qt.binding(() => topPanel.leftSidebarActiveOnMonitor),
                rightSidebarActiveOnMonitor: Qt.binding(() => topPanel.rightSidebarActiveOnMonitor)
            };
            if (search)
                initial.monitorIndex = Qt.binding(() => Quickshell.screens.indexOf(topPanel.screen));
            else
                initial.hasFullscreenWindow = Qt.binding(() => topPanel.hasFullscreenWindowOnMonitor);
            setSource(search ? Qt.resolvedUrl("search/SearchDrop.qml") : Qt.resolvedUrl("osd/OsdDrop.qml"), initial);
        }
    }

    ConnectDropLoader {
        id: searchDropLoader
        z: 10
        search: true
        available: !GlobalStates.screenLocked && !topPanel.searchDropSuppressed
        requested: topPanel.searchOpenOnMonitor
        focus: topPanel.searchOpenOnMonitor
    }

    ConnectDropLoader {
        id: osdDropLoader
        z: 11
        search: false
        // Only the horizontal Dynamic Island renders its own OSD.
        available: GlobalStates.osdConnectActive && !GlobalStates.screenLocked && !(Config.ready && (Config.options.osd.style === "minimalist" || Config.options.osd.style === "material" || Config.options.osd.style === "tuner")) && !(Config.ready && !BarPlacement.vertical && BarInteraction.cornerStyle === 3) && !(Config.ready && Config.options.bar.dynamicIsland.notchMode.enable) && !IslandPolicy.ownsOsd
        requested: topPanel.osdOpenOnMonitor
    }

    Item {
        id: leftSidebarMaskItem
        x: 0
        y: topPanel.sidebarTopOffset
        width: (GlobalStates.animatedLeftSidebarWidth > 0 && topPanel.leftSidebarWarmOnMonitor) ? topPanel.leftSidebarMaskWidth + topPanel.floatSidebarGap : 0
        height: parent.height - topPanel.sidebarTopOffset - topPanel.sidebarBottomOffset
    }

    Item {
        id: rightSidebarMaskItem
        x: parent.width - width
        y: topPanel.sidebarTopOffset
        width: (GlobalStates.animatedRightSidebarWidth > 0 && topPanel.rightSidebarWarmOnMonitor) ? topPanel.rightSidebarMaskWidth + topPanel.floatSidebarGap : 0
        height: parent.height - topPanel.sidebarTopOffset - topPanel.sidebarBottomOffset
    }

    // Static corner mask items to prevent per-frame Region recalculation
    Item {
        id: leftSidebarTopCornerMaskItem
        x: topPanel.leftSidebarMaskWidth
        y: topPanel.sidebarTopOffset
        width: leftSidebarTopCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: leftSidebarTopCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    Item {
        id: leftSidebarOuterTopCornerMaskItem
        x: leftSidebar.x
        y: topPanel.sidebarTopOffset - (leftSidebarOuterTopCornerLoader.active ? Appearance.rounding.screenRounding : 0)
        width: leftSidebarOuterTopCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: leftSidebarOuterTopCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    Item {
        id: leftSidebarBottomCornerMaskItem
        x: topPanel.leftSidebarMaskWidth
        y: topPanel.height - topPanel.sidebarBottomOffset - (leftSidebarBottomCornerLoader.active ? Appearance.rounding.screenRounding : 0)
        width: leftSidebarBottomCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: leftSidebarBottomCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    Item {
        id: rightSidebarTopCornerMaskItem
        x: topPanel.width - topPanel.rightSidebarMaskWidth - width
        y: topPanel.sidebarTopOffset
        width: rightSidebarTopCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: rightSidebarTopCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    Item {
        id: rightSidebarOuterTopCornerMaskItem
        x: rightSidebar.x + rightSidebar.width - width
        y: topPanel.sidebarTopOffset - (rightSidebarOuterTopCornerLoader.active ? Appearance.rounding.screenRounding : 0)
        width: rightSidebarOuterTopCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: rightSidebarOuterTopCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    Item {
        id: rightSidebarBottomCornerMaskItem
        x: topPanel.width - topPanel.rightSidebarMaskWidth - width
        y: topPanel.height - topPanel.sidebarBottomOffset - height
        width: rightSidebarBottomCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: rightSidebarBottomCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    Item {
        id: leftSidebarBottomBarCornerMaskItem
        x: topPanel.leftSidebarMaskWidth
        y: parent.height - topPanel.sidebarBottomOffset - (leftSidebarBottomBarCornerLoader.active ? Appearance.rounding.screenRounding : 0)
        width: leftSidebarBottomBarCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: leftSidebarBottomBarCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    Item {
        id: rightSidebarBottomBarCornerMaskItem
        x: topPanel.width - topPanel.rightSidebarMaskWidth - width
        y: parent.height - topPanel.sidebarBottomOffset - (rightSidebarBottomBarCornerLoader.active ? Appearance.rounding.screenRounding : 0)
        width: rightSidebarBottomBarCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: rightSidebarBottomBarCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    Item {
        id: leftSidebarOuterBottomCornerMaskItem
        x: leftSidebar.x
        y: leftSidebar.y + leftSidebar.height
        width: leftSidebarOuterBottomCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: leftSidebarOuterBottomCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    Item {
        id: rightSidebarOuterBottomCornerMaskItem
        x: rightSidebar.x + rightSidebar.width - width
        y: rightSidebar.y + rightSidebar.height
        width: rightSidebarOuterBottomCornerLoader.active ? Appearance.rounding.screenRounding : 0
        height: rightSidebarOuterBottomCornerLoader.active ? Appearance.rounding.screenRounding : 0
    }

    // Static mask item for search drop bounds
    Item {
        id: searchDropMaskItem
        readonly property bool activeMask: searchDropLoader.active && !!searchDropLoader.item && searchDropLoader.item.isWidgetActive
        visible: activeMask
        x: {
            if (!activeMask)
                return 0;
            if (searchDropLoader.item.coversScreen)
                return 0;
            return searchDropLoader.item.x + (searchDropLoader.item.maskItem ? searchDropLoader.item.maskItem.x : 0);
        }
        y: {
            if (!activeMask)
                return 0;
            if (searchDropLoader.item.coversScreen)
                return 0;
            return searchDropLoader.item.y + (searchDropLoader.item.maskItem ? searchDropLoader.item.maskItem.y : 0);
        }
        width: {
            if (!activeMask)
                return 0;
            if (searchDropLoader.item.coversScreen)
                return topPanel.width;
            return searchDropLoader.item.maskItem ? searchDropLoader.item.maskItem.width : 0;
        }
        height: {
            if (!activeMask)
                return 0;
            if (searchDropLoader.item.coversScreen)
                return topPanel.height;
            return searchDropLoader.item.maskItem ? searchDropLoader.item.maskItem.height : 0;
        }
    }

    // Static mask item for OSD drop bounds
    Item {
        id: osdDropMaskItem
        readonly property bool activeMask: osdDropLoader.active && !!osdDropLoader.item && osdDropLoader.item.isWidgetActive
        visible: activeMask
        x: activeMask ? osdDropLoader.item.x + (osdDropLoader.item.maskItem ? osdDropLoader.item.maskItem.x : 0) : 0
        y: activeMask ? osdDropLoader.item.y + (osdDropLoader.item.maskItem ? osdDropLoader.item.maskItem.y : 0) : 0
        width: activeMask ? (osdDropLoader.item.maskItem ? osdDropLoader.item.maskItem.width : 0) : 0
        height: activeMask ? (osdDropLoader.item.maskItem ? osdDropLoader.item.maskItem.height : 0) : 0
    }

    // Mask region definitions
    // Keep the bar masks empty until the translated shell is fully seated. Item-based
    // regions observe local geometry rather than the ancestor Translate and would
    // otherwise retain the off-screen coordinates captured when reloading after MediaMode.
    mask: Region {
        Region {
            // Bar horizontal
            item: !topPanel.lockTransitionActive && !topPanel.shellHiddenWanted && topPanel.shellFullySeated && (horizontalBarLoader.item && horizontalBarLoader.item.maskItem) ? horizontalBarLoader.item.maskItem : null
        }
        Region {
            // Bar vertical
            item: !topPanel.lockTransitionActive && !topPanel.shellHiddenWanted && topPanel.shellFullySeated && (verticalBarLoader.item && verticalBarLoader.item.maskItem) ? verticalBarLoader.item.maskItem : null
        }
        Region {
            // Frame
            regions: !topPanel.lockTransitionActive && frameLoader.item ? [frameLoader.item.frameMask] : []
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.leftSidebarWarmOnMonitor) ? leftSidebarMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.rightSidebarWarmOnMonitor) ? rightSidebarMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.leftSidebarWarmOnMonitor) ? leftSidebarTopCornerMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.leftSidebarWarmOnMonitor) ? leftSidebarOuterTopCornerMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.leftSidebarWarmOnMonitor) ? leftSidebarBottomCornerMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.rightSidebarWarmOnMonitor) ? rightSidebarTopCornerMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.rightSidebarWarmOnMonitor) ? rightSidebarOuterTopCornerMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.rightSidebarWarmOnMonitor) ? rightSidebarBottomCornerMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.leftSidebarWarmOnMonitor) ? leftSidebarBottomBarCornerMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.leftSidebarWarmOnMonitor) ? leftSidebarOuterBottomCornerMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.rightSidebarWarmOnMonitor) ? rightSidebarBottomBarCornerMaskItem : null
        }
        Region {
            item: (!GlobalStates.connectSidebarsSeparate && topPanel.rightSidebarWarmOnMonitor) ? rightSidebarOuterBottomCornerMaskItem : null
        }
        Region {
            // Search drop
            item: searchDropMaskItem.activeMask ? searchDropMaskItem : null
        }
        Region {
            // OSD drop
            item: osdDropMaskItem.activeMask ? osdDropMaskItem : null
        }
        Region {
            // Embedded phone mirror cut-out
            intersection: Intersection.Subtract
            x: (topPanel.policiesSurfaceHosted && GlobalStates.policiesPointerHoleActive) ? GlobalStates.policiesPointerHole.x : 0
            y: (topPanel.policiesSurfaceHosted && GlobalStates.policiesPointerHoleActive) ? GlobalStates.policiesPointerHole.y : 0
            width: (topPanel.policiesSurfaceHosted && GlobalStates.policiesPointerHoleActive) ? GlobalStates.policiesPointerHole.width : 0
            height: (topPanel.policiesSurfaceHosted && GlobalStates.policiesPointerHoleActive) ? GlobalStates.policiesPointerHole.height : 0
        }
    }

    function updateFocusGrab() {
        if (GlobalStates.connectSidebarsSeparate) {
            GlobalFocusGrab.removeDismissable(topPanel);
            return;
        }

        var shouldGrab = false;

        // Left sidebar on this monitor
        if (GlobalStates.sidebarLeftOpen && screen.name === GlobalStates.effectiveLeftMonitor) {
            if (topPanel.policiesOnLeft) {
                if (!GlobalStates.policiesDetached && !GlobalStates.policiesPinned) {
                    shouldGrab = true;
                }
            } else {
                shouldGrab = true;
            }
        }

        // Right sidebar on this monitor
        if (GlobalStates.sidebarRightOpen && screen.name === GlobalStates.effectiveRightMonitor) {
            if (!topPanel.policiesOnLeft) {
                if (!GlobalStates.policiesDetached && !GlobalStates.policiesPinned) {
                    shouldGrab = true;
                }
            } else {
                shouldGrab = true;
            }
        }

        if (shouldGrab && !(topPanel.policiesSurfaceHosted && GlobalStates.policiesPointerHoleActive)) {
            GlobalFocusGrab.addDismissable(topPanel);
        } else {
            GlobalFocusGrab.removeDismissable(topPanel);
        }
    }

    Component.onDestruction: {
        if (GlobalStates.policiesSurfaceNamespace === topPanel.WlrLayershell.namespace
            && GlobalStates.policiesSurfaceScreen === (topPanel.screen?.name ?? "")) {
            GlobalStates.policiesSurfaceNamespace = "";
            GlobalStates.policiesSurfaceScreen = "";
        }
        GlobalFocusGrab.removeDismissable(topPanel);
        GlobalStates.setDockBand(topPanel.screen.name, false);
        GlobalStates.setDockBandCover(topPanel.screen.name, null);
    }

    Connections {
        target: GlobalStates
        function onPoliciesPinnedChanged() {
            topPanel.updateFocusGrab();
        }
        function onPoliciesDetachedChanged() {
            topPanel.updateFocusGrab();
        }
        function onSidebarRightOpenChanged() {
            topPanel.updateFocusGrab();
        }
        function onSidebarLeftOpenChanged() {
            topPanel.updateFocusGrab();
        }
        function onConnectSidebarsSeparateChanged() {
            topPanel.updateFocusGrab();
        }
        function onPoliciesPointerHoleActiveChanged() {
            topPanel.updateFocusGrab();
        }
    }

    Connections {
        target: GlobalFocusGrab
        function onDismissed() {
            // In Float+Connect mode, sidebars handle their own dismissal
            if (GlobalStates.connectSidebarsSeparate)
                return;
            if (GlobalStates.sidebarRightOpen && topPanel.screen.name === GlobalStates.effectiveRightMonitor) {
                if (topPanel.policiesOnLeft)
                    GlobalStates.sidebarRightOpen = false;
                else if (!GlobalStates.policiesDetached && !GlobalStates.policiesPinned)
                    GlobalStates.sidebarRightOpen = false;
            }
            if (GlobalStates.sidebarLeftOpen && topPanel.screen.name === GlobalStates.effectiveLeftMonitor) {
                // A file dialog or the region snip the sidebar itself opened
                // holds it there until it is done.
                if (!topPanel.policiesOnLeft) {
                    GlobalStates.sidebarLeftOpen = false;
                } else if (!GlobalStates.policiesDetached && (!GlobalStates.policiesPinned && GlobalStates.policiesHoldOpen === 0)) {
                    GlobalStates.sidebarLeftOpen = false;
                }
            }
        }
    }

    // A pinned vertical dock pushed by a sidebar, drawn here for the slide so it moves
    // in the same frames as the sidebar (see GlobalStates.dockPushCopies).
    Image {
        id: dockPushCopy
        readonly property var copy: GlobalStates.dockPushCopies[topPanel.screen.name] ?? null
        visible: !!copy
        z: 1000
        source: copy ? copy.url : ""
        cache: false
        asynchronous: false
        width: copy ? copy.width : 0
        height: copy ? copy.height : 0
        y: copy ? copy.y : 0
        x: {
            if (!copy)
                return 0;
            if (copy.side === "left")
                return copy.inset + Math.round(GlobalStates.animatedLeftSidebarWidth);
            return topPanel.width - copy.inset - copy.width - Math.round(GlobalStates.animatedRightSidebarWidth);
        }
        readonly property bool ready: visible && status === Image.Ready
        // A swapped frame is not yet a presented one: the dock hid a frame early and blinked.
        property int framesOut: 0
        onReadyChanged: {
            framesOut = 0;
            if (!ready)
                GlobalStates.setDockPushCopyShown(topPanel.screen.name, false);
        }

        Connections {
            target: dockPushCopy.ready && !GlobalStates.dockPushCopyShown[topPanel.screen.name] ? dockPushCopy.Window.window : null
            function onFrameSwapped() {
                if (++dockPushCopy.framesOut >= 2)
                    GlobalStates.setDockPushCopyShown(topPanel.screen.name, true);
            }
        }
    }

    Item {
        id: keyFocusHandler
        focus: (topPanel.policiesOpenOnMonitor && !GlobalStates.policiesDetached) || (rightSidebarOpenOnMonitor && !(GlobalStates.policiesDetached && topPanel.policiesRenderedOnRight)) || searchOpenOnMonitor
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                GlobalStates.sidebarRightOpen = false;
                if (!GlobalStates.policiesDetached) {
                    GlobalStates.sidebarLeftOpen = false;
                }
                if (searchOpenOnMonitor) {
                    GlobalStates.overviewOpen = false;
                }
                event.accepted = true;
            }

            if ((event.modifiers & Qt.ControlModifier) !== 0 && topPanel.policiesOpenOnMonitor && !GlobalStates.policiesDetached) {
                if (event.key === Qt.Key_O) {
                    topPanel.togglePoliciesExtended();
                } else if (event.key === Qt.Key_D) {
                    topPanel.togglePoliciesDetach();
                } else if (event.key === Qt.Key_P) {
                    topPanel.togglePoliciesPin();
                } else {
                    return;
                }
                event.accepted = true;
            }
        }
    }
}
