pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.wrappedFrame
import qs.modules.ii.bar.registry
import qs.modules.ii.bar.shared
import qs.modules.ii.bar.shared.popupMotion
import qs.modules.ii.bar

// Encapsulates the two PanelWindows (space-reserver + main bar)
// and all autohide / fullscreen detection logic.
// Bar.qml instantiates this once per monitor via Variants + LazyLoader.
Scope {
    id: root

    required property ShellScreen screen
    required property int monitorIndex
    property bool forceTop: false

    readonly property bool isBottom: !root.forceTop && BarPlacement.bottom
    readonly property bool lockUsesFade: Config.options.appearance.fakeScreenRounding === 3
    readonly property real lockTransitionProgress: GlobalStates.lockBarProgressFor(root.screen ? root.screen.name : "")
    readonly property bool lockTransitionActive: lockTransitionProgress > 0.01
    readonly property real lockSlideDistance: Appearance.sizes.barHeight + Appearance.rounding.screenRounding
    readonly property real lockSlideOffsetY: root.isBottom ? lockSlideDistance : -lockSlideDistance

    // ── Space reserver (reserves space so windows don't overlap bar) ──────────
    ExclusiveZoneReserver {
        id: barSpaceReserver
        screen: root.screen
        namespace: "quickshell:barSpaceReserver"
        // The tablet shade covers the bar from the Overlay layer, so the bar only fades — it
        // keeps its surface and its exclusive zone. Releasing the zone while the shade is open
        // let tiled windows expand into the bar's strip and jump back on close.
        visible: !(Config.ready && Config.options.bar.dynamicIsland.notchMode.enable && Config.options.bar.dynamicIsland.notchMode.overlapApps)
        anchorTop: !root.isBottom
        anchorBottom: root.isBottom
        anchorLeft: true
        anchorRight: true
        fallbackImplicitHeight: Appearance.sizes.barHeight + Appearance.rounding.screenRounding

        property real targetZone: Appearance.sizes.baseBarHeight + (BarInteraction.cornerStyle === 1 ? Appearance.sizes.hyprlandGapsOut : 0)
        property real minZone: (Config.options.appearance.fakeScreenRounding === 3) ? Config.options.appearance.wrappedFrameThickness : 0

        exclusiveZone: Math.round((BarInteraction.autoHide && !Config?.options.bar.autoHide.pushWindows)
            ? minZone
            : Math.max(minZone, targetZone - barRoot.hiddenAmount))
    }

    // ── Main bar window ───────────────────────────────────────────────────────
    PanelWindow {
        id: barRoot
        screen: root.screen

        BarStartupFrame {}

        property int monitorIndex: root.monitorIndex
        property bool hasActiveWindows: false
        readonly property bool isSearchActiveHere: {
            return GlobalStates.classicOverviewOpen && (barRoot.screen ? GlobalStates.activeSearchMonitor === barRoot.screen.name : false) && (Config.ready && Config.options.bar.dynamicIsland.notchMode.enable);
        }
        property bool showBarBackground: (hasActiveWindows && Config.options.bar.barBackgroundStyle === 2) || Config.options.bar.barBackgroundStyle === 1 || Config.options.bar.barBackgroundStyle === 3

        readonly property var activeTheme: BarWidgetRegistry.activeTheme

        // The Dynamic Island style reserves the whole strip but draws only a pill
        // centred in it: the dock reads what is really occupied to take the rest.
        // An autohiding bar animates its zone, and one that overlaps apps reserves
        // none, so neither publishes anything to reclaim.
        QtObject {
            id: islandPublisher
            readonly property string screenName: root.screen ? root.screen.name : ""
            readonly property string edge: root.isBottom ? "bottom" : "top"
            readonly property real extent: barContent.islandExtent
            readonly property real reserve: (BarInteraction.autoHide
                    || (Config.ready && Config.options.bar.dynamicIsland.notchMode.enable && Config.options.bar.dynamicIsland.notchMode.overlapApps)) ? 0
                : Math.max(0, Appearance.sizes.baseBarHeight - barSpaceReserver.minZone)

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
            id: visibleHeightPublisher
            readonly property string screenName: root.screen ? root.screen.name : ""
            readonly property real visibleHeight: barRoot.shellSeated
                ? Math.min(Appearance.sizes.barHeight,
                    Math.max(0, Appearance.sizes.barHeight + (root.isBottom ? barContent.anchors.bottomMargin : barContent.anchors.topMargin)))
                : 0
            onVisibleHeightChanged: GlobalStates.setHorizontalBarVisibleHeight(visibleHeightPublisher.screenName, visibleHeightPublisher.visibleHeight)
            Component.onCompleted: GlobalStates.setHorizontalBarVisibleHeight(visibleHeightPublisher.screenName, visibleHeightPublisher.visibleHeight)
            Component.onDestruction: GlobalStates.setHorizontalBarVisibleHeight(visibleHeightPublisher.screenName, 0)
        }

        function updateHasActiveWindows() {
            const monitor = HyprlandData.monitors.find(m => m.name === barRoot.screen.name);
            const wsId = monitor?.activeWorkspace?.id;
            barRoot.hasActiveWindows = wsId ? HyprlandData.windowList.some(w => w.workspace.id === wsId && !w.floating) : false;
        }

        // ── Window tracking (for showBarBackground) ──────────────────────────
        Connections {
            enabled: !barRoot.mediaCovered && (Config.options.bar.barBackgroundStyle === 2 || (Config.options.bar.barBackgroundStyle === 3 && (BarInteraction.cornerStyle === 0 || BarInteraction.cornerStyle === 1)))
            target: HyprlandData
            function onWindowListChanged() {
                barRoot.updateHasActiveWindows();
            }
        }

        // ── Super-key autohide trigger ────────────────────────────────────────
        Timer {
            id: showBarTimer
            interval: Config?.options.bar.autoHide.showWhenPressingSuper.delay ?? 100
            repeat: false
            onTriggered: barRoot.superShow = true
        }
        Connections {
            enabled: !barRoot.mediaCovered
            target: GlobalStates
            function onSuperDownChanged() {
                if (!Config?.options.bar.autoHide.showWhenPressingSuper.enable)
                    return;
                if (GlobalStates.superDown)
                    showBarTimer.restart();
                else {
                    showBarTimer.stop();
                    barRoot.superShow = false;
                }
            }
        }

        // ── Fullscreen detection ──────────────────────────────────────────────
        readonly property bool hasFullscreenWindowOnMonitor:
            HyprlandData.monitorHasFullscreenWindow(barRoot.screen?.name ?? "")
        readonly property bool mediaCovered: GlobalStates.mediaEdgeHideFor(root.screen?.name ?? "") >= 1
        onMediaCoveredChanged: {
            if (mediaCovered) {
                showBarTimer.stop();
                hoverOpenTimer.stop();
                barRoot.superShow = false;
                barRoot.hoverTriggered = false;
            } else if (Config.options.bar.barBackgroundStyle === 2 || (Config.options.bar.barBackgroundStyle === 3 && (BarInteraction.cornerStyle === 0 || BarInteraction.cornerStyle === 1))) {
                barRoot.updateHasActiveWindows();
            }
        }

        LockEdgeMotion {
            id: barMotion
            session: GlobalStates
            screenName: root.screen?.name ?? ""
            progress: root.lockTransitionProgress
            previewFade: root.lockUsesFade
            bottom: false
            aligned: !root.isBottom
            available: !barRoot.mediaCovered
            shown: barRoot.shellSeated && barRoot.hiddenAmount < Appearance.sizes.barHeight - 1
            span: barContent.islandExtent || barContent.width
            thickness: barContent.height
            inset: 0
        }
        readonly property bool barLive: barRoot.visible && barMotion.shown && barMotion.alpha > 0.01

        // ── Shell edge slide ─────────────────────────────────────────────
        // Going fullscreen used to cut the bar and the frame to opacity 0 in a
        // single frame. They now leave through their own edge instead: the bar
        // slides out past it and the frame folds into the screen edges. The
        // placement swap rides the same offset, so a bar that changes edge
        // exits through the old one and enters through the new one — the
        // direction flips on its own when the config does, halfway through.
        property real fullscreenHide: barRoot.hasFullscreenWindowOnMonitor && !barMotion.holdOpen ? 1 : 0
        Behavior on fullscreenHide {
            animation: Appearance.animation.shellEdgeSlide.numberAnimation.createObject(barRoot)
        }
        // ── Preset switch slide-out ───────────────────────────────────────
        // The last stage of a preset apply: the bar leaves through its edge so
        // the heavy config reload and restyle happen off-screen, then slides
        // back in wearing the new look. It rides the same shellHide as the
        // fullscreen slide, so the slide, the fade and the exclusive-zone
        // release all come for free.
        property real presetHide: GlobalStates.presetBarHidden ? 1 : 0
        Behavior on presetHide {
            animation: Appearance.animation.shellEdgeSlide.numberAnimation.createObject(barRoot)
        }
        readonly property real shellHide: Math.max(fullscreenHide, GlobalStates.barPlacementSwapProgress, presetHide,
            GlobalStates.mediaEdgeHideFor(root.screen?.name ?? ""))
        readonly property real shellSlideY: (Config.options.bar.bottom ? 1 : -1)
            * shellHide * (Appearance.sizes.barHeight + Appearance.rounding.screenRounding)
        readonly property bool shellSeated: shellHide < 0.999
        readonly property bool shellFullySeated: shellHide < 0.001

        // ── Hover delay trigger ───────────────────────────────────────────────
        property bool hoverTriggered: false
        readonly property int hoverDelay: Config?.options.bar.autoHide.hoverDelay ?? 0
        readonly property bool sidebarKeepsBarVisible: GlobalStates.sidebarKeepsBarVisibleFor(root.screen?.name ?? "", root.isBottom ? "bottom" : "top")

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
        property bool mustShow: barMotion.holdOpen || hoverTriggered || superShow || sidebarKeepsBarVisible || GlobalStates.editMode || GlobalStates.anyBarPopupOpen
            || PopupHandoff.coversBarOn(root.screen?.name ?? "")
        // BarInteraction, not the stored flag: a touch-first family forces auto-hide off
        // without rewriting the preference the user has saved.
        property real hiddenAmount: (BarInteraction.autoHide && !mustShow) ? Appearance.sizes.barHeight : 0
        Behavior on hiddenAmount {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(barRoot)
        }

        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        WlrLayershell.namespace: "quickshell:bar"
        WlrLayershell.keyboardFocus: isSearchActiveHere ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        // Mask extends only over bar content (plus autoHide hover region).
        // Shadow from MultiEffect is visual-only and outside the mask.
        // Keep the mask empty until the translated shell is fully seated. Item-based
        // regions can otherwise retain the geometry captured midway through the slide.
        mask: Region {
            item: barRoot.hasFullscreenWindowOnMonitor || root.lockTransitionActive || !barRoot.shellFullySeated
                ? null
                : hoverMaskRegion
        }
        color: "transparent"

        // Only two things ever draw outside the bar strip: the wrapped-frame visuals
        // (fakeScreenRounding 3, anchors.fill) and the dynamic island growing in notch mode. Every
        // other setup gets a strip-sized surface instead of a fullscreen one; popups and tooltips
        // are separate windows. The strip keeps room for the MultiEffect drop shadow (blurMax 32 +
        // offset 4) and for the autohide hover region, which can extend past the hidden bar.
        readonly property bool needsFullSurface: Config.options.appearance.fakeScreenRounding === 3 || (Config.ready && Config.options.bar.dynamicIsland.notchMode.enable)
        // Room for what is drawn outside the bar strip but still inside this window: the
        // MultiEffect drop shadow (blurMax 32 + offset 4), the autohide hover region, and
        // QtQuick.Controls tooltips, which unlike the tray's PopupToolTip render in the window
        // rather than in a popup of their own and can run to a few lines.
        readonly property real outsideStripPadding: 120
        implicitHeight: hoverRegion.height + Math.max(outsideStripPadding, hoverMaskRegion.topMaskExtend, hoverMaskRegion.bottomMaskExtend)
        anchors {
            top: barRoot.needsFullSurface || !Config.options.bar.bottom
            bottom: barRoot.needsFullSurface || Config.options.bar.bottom
            left: true
            right: true
        }

        Component.onCompleted: GlobalFocusGrab.addPersistent(barRoot)
        Component.onDestruction: GlobalFocusGrab.removePersistent(barRoot)

        // ── WrappedFrame visuals (fake screen rounding) ───────────────────────
        Loader {
            active: Config.options.appearance.fakeScreenRounding == 3
            anchors.fill: parent
            visible: barRoot.shellSeated
            opacity: (root.lockUsesFade ? 1.0 - root.lockTransitionProgress : 1.0) * (1.0 - barRoot.presetHide)
            sourceComponent: Component {
                Item {
                    anchors.fill: parent
                    WrappedFrameVisuals {
                        showBarBackground: barRoot.showBarBackground
                        hBarHiddenAmount: barRoot.hiddenAmount
                        vBarHiddenAmount: 0
                        hideProgress: barRoot.shellHide
                    }
                }
            }
        }

        // ── Hover region + BarContent ─────────────────────────────────────────
        MouseArea {
            id: hoverRegion
            hoverEnabled: true
            // A right-click on the bar itself (no widget under it) offers the
            // desktop's menu, told it is on the bar: no wallpaper row, and its
            // catalogue row opens the bar's widgets. The menu's surface is the
            // whole screen, so the point is lifted from the bar window to it.
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button !== Qt.RightButton)
                    return;
                const p = hoverRegion.mapToItem(null, mouse.x, mouse.y);
                const offsetY = Config.options.bar.bottom ? root.screen.height - barRoot.height : 0;
                GlobalStates.openDesktopMenu(root.screen.name, p.x, p.y + offsetY, "bar");
            }
            visible: barRoot.shellSeated
            opacity: barMotion.alpha * (1 - barRoot.presetHide)
            layer.enabled: barMotion.filtering && GraphicsInfo.api !== GraphicsInfo.Software
            layer.smooth: true
            layer.mipmap: true
            layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
            layer.effect: LockEdgeBlur { motion: barMotion }
            transform: Translate {
                y: barMotion.shiftY + root.lockSlideOffsetY * barMotion.slide + barRoot.shellSlideY
            }
            anchors {
                left: parent.left
                right: parent.right
                top: !root.isBottom ? parent.top : undefined
                bottom: root.isBottom ? parent.bottom : undefined
                rightMargin: (Config.options.interactions.deadPixelWorkaround.enable) * 1
                bottomMargin: (Config.options.interactions.deadPixelWorkaround.enable && root.isBottom) * 1
            }
            height: Appearance.sizes.barHeight + Appearance.rounding.screenRounding

            Item {
                id: hoverMaskRegion
                readonly property real shadowExtend: 0
                readonly property real bottomMaskExtend: BarInteraction.autoHide ? Math.max(Config.options.bar.autoHide.hoverRegionWidth, shadowExtend) : shadowExtend
                readonly property real topMaskExtend: BarInteraction.autoHide ? Math.max(Config.options.bar.autoHide.hoverRegionWidth, shadowExtend) : shadowExtend
                anchors {
                    fill: barContent
                    topMargin: -topMaskExtend - (barContent.verticalTopOffset ?? 0)
                    bottomMargin: -bottomMaskExtend - (barContent.verticalBottomOffset ?? 0)
                }
            }

            BarContent {
                id: barContent
                height: Appearance.sizes.barHeight
                anchors {
                    right: parent.right
                    left: parent.left
                    top: parent.top
                    bottom: undefined
                    topMargin: -barRoot.hiddenAmount
                    rightMargin: (Config.options.interactions.deadPixelWorkaround.enable) * -1
                }
                // No Behavior on the autohide margins: hiddenAmount is already animated
                // (elementMoveFast) and WrappedFrameVisuals reads that same animated
                // value for the ring/bar plate. A second Behavior here chases the
                // moving target every frame, so the bar opened/closed before the
                // widgets caught up. Binding straight to hiddenAmount gives the
                // frame and the widgets one shared clock.
                states: State {
                    name: "bottom"
                    when: root.isBottom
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
                        anchors.bottomMargin: -barRoot.hiddenAmount - ((Config.options.interactions.deadPixelWorkaround.enable) ? 1 : 0)
                    }
                }
            }

            // ── Round decorators (Hug style bottom corners) ───────────────────
            Loader {
                id: roundDecorators
                anchors {
                    left: parent.left
                    right: parent.right
                    top: barContent.bottom
                    bottom: undefined
                }
                height: Appearance.rounding.screenRounding
                active: barRoot.showBarBackground && BarInteraction.cornerStyle === 0 && Config.options.bar.barBackgroundStyle !== 3 && Config.options.appearance.fakeScreenRounding != 3

                states: State {
                    name: "bottom"
                    when: root.isBottom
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
                        }
                        implicitSize: Appearance.rounding.screenRounding
                        color: barRoot.showBarBackground ? (Config.options.bar.amoledBackground ? "#000000" : Config.options.bar.expressiveColors ? barRoot.activeTheme.barBackground : Appearance.colors.colLayer0) : "transparent"
                        corner: RoundCorner.CornerEnum.TopLeft
                        states: State {
                            name: "bottom"
                            when: root.isBottom
                            PropertyChanges {
                                leftCorner.corner: RoundCorner.CornerEnum.BottomLeft
                            }
                        }
                    }
                    RoundCorner {
                        id: rightCorner
                        anchors {
                            right: parent.right
                            top: !root.isBottom ? parent.top : undefined
                            bottom: root.isBottom ? parent.bottom : undefined
                        }
                        implicitSize: Appearance.rounding.screenRounding
                        color: barRoot.showBarBackground ? (Config.options.bar.amoledBackground ? "#000000" : Config.options.bar.expressiveColors ? barRoot.activeTheme.barBackground : Appearance.colors.colLayer0) : "transparent"
                        corner: RoundCorner.CornerEnum.TopRight
                        states: State {
                            name: "bottom"
                            when: root.isBottom
                            PropertyChanges {
                                rightCorner.corner: RoundCorner.CornerEnum.BottomRight
                            }
                        }
                    }
                }
            }
        }
    }
}
