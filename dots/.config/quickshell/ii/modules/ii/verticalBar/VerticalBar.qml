import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.bar as Bar
import qs.modules.ii.bar.shared
import qs.modules.ii.bar.shared.popupMotion
import qs.modules.ii.wrappedFrame

Scope {
    id: bar

    readonly property bool lockUsesFade: Config.options.appearance.fakeScreenRounding === 3
    readonly property real lockSlideDistance: Appearance.sizes.verticalBarWindowWidth + Appearance.rounding.screenRounding
    readonly property real lockSlideOffsetX: Config.options.bar.bottom ? lockSlideDistance : -lockSlideDistance

    Variants {
        id: barVariant
        // For each monitor
        readonly property var variantModel: GlobalStates.allowedScreens
        model: variantModel
        LazyLoader {
            id: barLoader
            required property ShellScreen modelData
            property var monitorIndex: barVariant.variantModel.indexOf(barLoader.modelData)

            // Preserve the mapped PanelWindow through lock entry and MediaMode so
            // the compositor does not reflow the screen or race MediaMode's teardown
            // with GL context recreation. shellHide slides the bar off-screen and
            // clears its input mask via GlobalStates.mediaEdgeHideFor().
            // Edit Mode holds the bar mapped and revealed, as Bar.qml does.
            active: (GlobalStates.barOpen || GlobalStates.editMode) && !GlobalStates.connectModeActive
            component: Scope {
                id: barScope

                property HyprlandMonitor hyprMonitor: Hyprland.monitorFor(barLoader.modelData)

                ExclusiveZoneReserver {
                    id: barSpaceReserver
                    screen: barLoader.modelData
                    namespace: "quickshell:verticalBarSpaceReserver"
                    anchorLeft: !Config.options.bar.bottom
                    anchorRight: Config.options.bar.bottom
                    anchorTop: true
                    anchorBottom: true
                    fallbackImplicitWidth: Appearance.sizes.verticalBarWindowWidth + Appearance.rounding.screenRounding

                    property real targetZone: Appearance.sizes.baseVerticalBarWidth + (BarInteraction.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0)
                    property real minZone: Config.options.appearance.fakeScreenRounding === 3 ? Config.options.appearance.wrappedFrameThickness : 0

                    exclusiveZone: Math.round((Config.options.bar.autoHide.enable && !Config.options.bar.autoHide.pushWindows)
                        ? minZone
                        : Math.max(minZone, targetZone - (barRoot ? barRoot.hiddenAmount : 0)))
                }

                PanelWindow { // Bar window
                    id: barRoot
                    // Per screen: Edit Mode's lock preview moves only the edited screen's bar.
                    readonly property real lockTransitionProgress: GlobalStates.lockBarProgressFor(barLoader.modelData ? barLoader.modelData.name : "")
                    readonly property bool lockTransitionActive: lockTransitionProgress > 0.01
                    screen: barLoader.modelData
                    // Fullscreen windows naturally cover the bar via the Wayland compositor
                    // (Hyprland places fullscreen windows above WlrLayer.Top). No QML
                    // visibility toggling needed — that approach caused SIGSEGV crashes.

                    // Strip-sized surface (same pattern as BarWindow's needsFullSurface):
                    // the bar only ever spans the screen edge it sits on, so the window is
                    // sized to the bar plus room for the drop shadow. A fullscreen
                    // transparent window paid a full swapchain — 2-3 screen-sized buffers,
                    // tens of MB per monitor — to draw a ~72px strip, which was the entire
                    // empty-bar RAM delta vs end4. The welded frame (fakeScreenRounding 3)
                    // keeps the fullscreen surface: its visuals draw from this window.
                    readonly property bool needsFullSurface: Config.options.appearance.fakeScreenRounding === 3
                    // Room for what is drawn outside the bar strip but inside this window:
                    // the MultiEffect drop shadow (blur ~32px + offset 4) and the autohide
                    // hover region, which can extend past the hidden bar.
                    readonly property real outsideStripPadding: 120

                    property var brightnessMonitor: Brightness.getMonitorForScreen(barLoader.modelData)

                    // The Dynamic Island style reserves the whole strip but draws only a pill
                    // centred in it: the dock reads what is really occupied to take the rest.
                    // An autohiding bar animates its zone, so it publishes nothing to reclaim.
                    QtObject {
                        id: islandPublisher
                        readonly property string screenName: barLoader.modelData ? barLoader.modelData.name : ""
                        readonly property string edge: Config.options.bar.bottom ? "right" : "left"
                        readonly property real extent: barContent.islandExtent
                        readonly property real reserve: Config.options.bar.autoHide.enable ? 0
                            : Math.max(0, Appearance.sizes.baseVerticalBarWidth - barSpaceReserver.minZone)

                        function publish() {
                            GlobalStates.setBarIsland(islandPublisher.screenName, islandPublisher.edge, islandPublisher.extent, islandPublisher.reserve);
                        }

                        onEdgeChanged: publish()
                        onExtentChanged: publish()
                        onReserveChanged: publish()
                        Component.onCompleted: publish()
                        Component.onDestruction: GlobalStates.setBarIsland(islandPublisher.screenName, "", 0, 0)
                    }

                    QtObject {
                        id: visibleWidthPublisher
                        readonly property string screenName: barLoader.modelData ? barLoader.modelData.name : ""
                        readonly property real visibleWidth: barRoot.shellSeated
                            ? Math.max(0, Appearance.sizes.verticalBarWindowWidth
                                + (Config.options.bar.bottom ? barContent.anchors.rightMargin : barContent.anchors.leftMargin))
                            : 0
                        onVisibleWidthChanged: GlobalStates.setVerticalBarVisibleWidth(visibleWidthPublisher.screenName, visibleWidthPublisher.visibleWidth)
                        Component.onCompleted: GlobalStates.setVerticalBarVisibleWidth(visibleWidthPublisher.screenName, visibleWidthPublisher.visibleWidth)
                        Component.onDestruction: GlobalStates.setVerticalBarVisibleWidth(visibleWidthPublisher.screenName, 0)
                    }

                    property int monitorIndex: barLoader.monitorIndex
                    property bool hasActiveWindows: false
                    property bool showBarBackground: barRoot.hasActiveWindows && Config.options.bar.barBackgroundStyle === 2 || Config.options.bar.barBackgroundStyle === 1 || Config.options.bar.barBackgroundStyle === 3

                    BarThemes {
                        id: barThemes
                    }
                    property var activeTheme: barThemes.getTheme(Config.options.bar.expressiveColorTheme)

                    function updateHasActiveWindows() {
                        const monitor = HyprlandData.monitors.find(m => m.name === barRoot.screen.name);
                        const wsId = monitor ? (monitor.activeWorkspace ? monitor.activeWorkspace.id : undefined) : undefined;
                        barRoot.hasActiveWindows = wsId ? HyprlandData.windowList.some(w => w.workspace.id === wsId && !w.floating) : false;
                    }

                    Connections {
                        enabled: !barRoot.mediaCovered && (Config.options.bar.barBackgroundStyle === 2 || Config.options.bar.barBackgroundStyle === 3)
                        target: HyprlandData
                        function onWindowListChanged() {
                            barRoot.updateHasActiveWindows();
                        }
                    }

                    Timer {
                        id: showBarTimer
                        interval: (Config.options.bar.autoHide.showWhenPressingSuper.delay ?? 100)
                        repeat: false
                        onTriggered: {
                            barRoot.superShow = true;
                        }
                    }
                    Connections {
                        enabled: !barRoot.mediaCovered
                        target: GlobalStates
                        function onSuperDownChanged() {
                            if (!Config.options.bar.autoHide.showWhenPressingSuper.enable)
                                return;
                            if (GlobalStates.superDown)
                                showBarTimer.restart();
                            else {
                                showBarTimer.stop();
                                barRoot.superShow = false;
                            }
                        }
                    }
                    // ── Shell edge slide ─────────────────────────────────
                    // Placement swaps and returning to media mode move the bar.
                    // A fullscreen window is handled by the compositor stacking
                    // (see the note on barRoot above). The direction comes from
                    // the live config, so the bar exits through the edge it is
                    // on and the horizontal bar takes over from the other side.
                    readonly property bool mediaCovered: GlobalStates.mediaEdgeHideFor(barRoot.screen?.name ?? "") >= 1
                    onMediaCoveredChanged: {
                        if (mediaCovered) {
                            showBarTimer.stop();
                            hoverOpenTimer.stop();
                            barRoot.superShow = false;
                            barRoot.hoverTriggered = false;
                        } else if (Config.options.bar.barBackgroundStyle === 2 || Config.options.bar.barBackgroundStyle === 3) {
                            barRoot.updateHasActiveWindows();
                        }
                    }
                    readonly property real shellHide: Math.max(GlobalStates.barPlacementSwapProgress, GlobalStates.mediaEdgeHideFor(barRoot.screen?.name ?? ""))
                    readonly property real shellSlideX: (Config.options.bar.bottom ? 1 : -1)
                        * shellHide * (Appearance.sizes.verticalBarWindowWidth + Appearance.rounding.screenRounding)
                    readonly property bool shellSeated: shellHide < 0.999
                    readonly property bool shellFullySeated: shellHide < 0.001

                    // ── Hover delay trigger ───────────────────────────────────────
                    property bool hoverTriggered: false
                    readonly property int hoverDelay: Config.options.bar.autoHide.hoverDelay ?? 0
                    readonly property bool sidebarKeepsBarVisible: GlobalStates.sidebarKeepsBarVisibleFor(barRoot.screen?.name ?? "", BarPlacement.bottom ? "right" : "left")

                    Timer {
                        id: hoverOpenTimer
                        interval: barRoot.hoverDelay
                        repeat: false
                        onTriggered: barRoot.hoverTriggered = true
                    }

                    Connections {
                        target: hoverRegion
                        function onContainsMouseChanged() {
                            if (hoverRegion.containsMouse) {
                                if (barRoot.hoverDelay <= 0 || barRoot.hiddenAmount < 1 || barRoot.superShow || barRoot.sidebarKeepsBarVisible) {
                                    barRoot.hoverTriggered = true;
                                } else {
                                    hoverOpenTimer.restart();
                                }
                            } else {
                                hoverOpenTimer.stop();
                                barRoot.hoverTriggered = false;
                            }
                        }
                    }

                    property bool superShow: false
                    LockEdgeMotion {
                        id: barMotion
                        session: GlobalStates
                        screenName: barLoader.modelData?.name ?? ""
                        progress: barRoot.lockTransitionProgress
                        previewFade: bar.lockUsesFade
                        bottom: false
                        aligned: false
                        available: !barRoot.mediaCovered
                        shown: barRoot.shellSeated && barRoot.hiddenAmount < Appearance.sizes.verticalBarWindowWidth - 1
                        span: barRoot.height
                        thickness: Appearance.sizes.verticalBarWindowWidth
                        inset: 0
                    }
                    readonly property bool hasFullscreenWindowOnMonitor:
                        HyprlandData.monitorHasFullscreenWindow(barRoot.screen?.name ?? "")
                    readonly property bool barLive: barRoot.visible && barMotion.shown && barMotion.alpha > 0.01
                        && !barRoot.hasFullscreenWindowOnMonitor
                    property bool mustShow: barMotion.holdOpen || hoverTriggered || superShow || sidebarKeepsBarVisible || GlobalStates.editMode || GlobalStates.anyBarPopupOpen
                        || PopupHandoff.coversBarOn(barRoot.screen?.name ?? "")
                    property real hiddenAmount: (Config.options.bar.autoHide.enable && !mustShow) ? Appearance.sizes.verticalBarWindowWidth : 0
                    Behavior on hiddenAmount {
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(barRoot)
                    }

                    exclusionMode: ExclusionMode.Ignore
                    exclusiveZone: 0
                    WlrLayershell.namespace: "quickshell:verticalBar"

                    BarStartupFrame {}
                    // WlrLayershell.layer: WlrLayer.Overlay // TODO: enable this when bar can reliably hide when fullscreen without crashing

                    mask: Region {
                        item: barRoot.lockTransitionActive || !barRoot.shellFullySeated ? null : hoverMaskRegion
                    }
                    color: "transparent"

                    // Positioning: one screen edge (strip), or fullscreen for the welded frame
                    implicitWidth: Appearance.sizes.verticalBarWindowWidth
                        + Appearance.rounding.screenRounding + barRoot.outsideStripPadding
                    anchors {
                        left: !Config.options.bar.bottom || barRoot.needsFullSurface
                        right: Config.options.bar.bottom || barRoot.needsFullSurface
                        top: true
                        bottom: true
                    }

                    // Include in focus grab
                    Component.onCompleted: {
                        GlobalFocusGrab.addPersistent(barRoot);
                    }
                    Component.onDestruction: {
                        GlobalFocusGrab.removePersistent(barRoot);
                    }

                    // WrappedFrame Visuals merged here so blur calculates them together!
                    Loader {
                        active: Config.options.appearance.fakeScreenRounding == 3
                        anchors.fill: parent
                        visible: barRoot.shellSeated
                        opacity: bar.lockUsesFade ? 1.0 - barRoot.lockTransitionProgress : 1.0
                        sourceComponent: Component {
                            Item {
                                anchors.fill: parent
                                WrappedFrameVisuals {
                                    showBarBackground: barRoot.showBarBackground
                                    hBarHiddenAmount: 0
                                    vBarHiddenAmount: barRoot.hiddenAmount
                                    hideProgress: barRoot.shellHide
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: hoverRegion
                        hoverEnabled: true
                        anchors.fill: parent
                        visible: barRoot.shellSeated
                        opacity: barMotion.alpha
                        transform: Translate {
                            x: bar.lockSlideOffsetX * barMotion.slide + barRoot.shellSlideX
                        }

                        Item {
                            id: hoverMaskRegion
                            readonly property real shadowExtend: 0
                            readonly property real sideMaskExtend: Config.options.bar.autoHide.enable ? Math.max(Config.options.bar.autoHide.hoverRegionWidth, shadowExtend) : shadowExtend
                            anchors {
                                fill: barContent
                                leftMargin: -sideMaskExtend
                                rightMargin: -sideMaskExtend
                            }
                        }

                        VerticalBarContent {
                            id: barContent
                            monitorIndex: barRoot.monitorIndex
                            implicitWidth: Appearance.sizes.verticalBarWindowWidth
                            anchors {
                                top: parent.top
                                bottom: parent.bottom
                                left: parent.left
                                right: undefined
                                leftMargin: -barRoot.hiddenAmount
                                rightMargin: 0
                            }
                            // No Behavior on the autohide margins: hiddenAmount is already
                            // animated (elementMoveFast) and WrappedFrameVisuals reads that
                            // same animated value for the ring/bar plate. A second Behavior
                            // here chases the moving target every frame, so the bar opened/
                            // closed before the widgets caught up. Sharing hiddenAmount
                            // keeps the frame and the widgets on one clock.
                            states: State {
                                name: "right"
                                when: Config.options.bar.bottom
                                AnchorChanges {
                                    target: barContent
                                    anchors {
                                        top: parent.top
                                        bottom: parent.bottom
                                        left: undefined
                                        right: parent.right
                                    }
                                }
                                PropertyChanges {
                                    target: barContent
                                    anchors.leftMargin: 0
                                    anchors.rightMargin: -barRoot.hiddenAmount
                                }
                            }
                        }

                        // Round decorators
                        Loader {
                            id: roundDecorators
                            anchors {
                                top: parent.top
                                bottom: parent.bottom
                                left: barContent.right
                                right: undefined
                            }
                            width: Appearance.rounding.screenRounding
                            active: barRoot.showBarBackground && BarInteraction.cornerStyle === 0 && Config.options.bar.barBackgroundStyle !== 3 && Config.options.appearance.fakeScreenRounding != 3 // Hug

                            states: State {
                                name: "right"
                                when: Config.options.bar.bottom
                                AnchorChanges {
                                    target: roundDecorators
                                    anchors {
                                        top: parent.top
                                        bottom: parent.bottom
                                        left: undefined
                                        right: barContent.left
                                    }
                                }
                            }

                            sourceComponent: Item {
                                implicitHeight: Appearance.rounding.screenRounding
                                RoundCorner {
                                    id: topCorner
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        top: parent.top
                                    }

                                    implicitSize: Appearance.rounding.screenRounding
                                    color: barRoot.showBarBackground ? (Config.options.bar.amoledBackground ? "#000000" : Config.options.bar.expressiveColors ? barRoot.activeTheme.barBackground : Appearance.colors.colLayer0) : "transparent"

                                    corner: RoundCorner.CornerEnum.TopLeft
                                    states: State {
                                        name: "bottom"
                                        when: Config.options.bar.bottom
                                        PropertyChanges {
                                            topCorner.corner: RoundCorner.CornerEnum.TopRight
                                        }
                                    }
                                }
                                RoundCorner {
                                    id: bottomCorner
                                    anchors {
                                        bottom: parent.bottom
                                        left: !Config.options.bar.bottom ? parent.left : undefined
                                        right: Config.options.bar.bottom ? parent.right : undefined
                                    }
                                    implicitSize: Appearance.rounding.screenRounding
                                    color: barRoot.showBarBackground ? (Config.options.bar.amoledBackground ? "#000000" : Config.options.bar.expressiveColors ? barRoot.activeTheme.barBackground : Appearance.colors.colLayer0) : "transparent"

                                    corner: RoundCorner.CornerEnum.BottomLeft
                                    states: State {
                                        name: "bottom"
                                        when: Config.options.bar.bottom
                                        PropertyChanges {
                                            bottomCorner.corner: RoundCorner.CornerEnum.BottomRight
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "bar"

        function toggle() {
            GlobalStates.barOpen = !GlobalStates.barOpen;
        }

        function close() {
            GlobalStates.barOpen = false;
        }

        function open() {
            GlobalStates.barOpen = true;
        }
    }

    GlobalShortcut {
        name: "barToggle"
        description: "Toggles bar on press"

        onPressed: {
            GlobalStates.barOpen = !GlobalStates.barOpen;
        }
    }

    GlobalShortcut {
        name: "barOpen"
        description: "Opens bar on press"

        onPressed: {
            GlobalStates.barOpen = true;
        }
    }

    GlobalShortcut {
        name: "barClose"
        description: "Closes bar on press"

        onPressed: {
            GlobalStates.barOpen = false;
        }
    }
}
