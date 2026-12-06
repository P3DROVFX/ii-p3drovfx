import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import Quickshell.Io
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    property int sidebarWidth: Appearance.sizes.sidebarWidth

    // Keep the lightweight panel controller alive, but make the expensive dashboard
    // tree obey the user's keep-alive preference. Defer background warm-up until
    // PanelSchedule is idle and no preset transition is running so switching from
    // Connect -> Default mode does not build hidden dashboard content mid-swap.
    property bool _preloadAllowed: false
    Timer {
        interval: 250
        repeat: false
        running: !root._preloadAllowed && PanelSchedule.idle && !PresetTransition.active && !GlobalStates.presetHoldMotion
        onTriggered: root._preloadAllowed = true
    }
    readonly property bool keepContentLoaded: root._preloadAllowed && Config.ready && Config.options.sidebar.keepRightSidebarLoaded
    readonly property bool contentWanted: !GlobalStates.controlCenterActive
        && (GlobalStates.sidebarRightOpen || GlobalStates.dashboardSlideProgress > 0 || root.keepContentLoaded)

    readonly property bool isOnRight: {
        const pos = Config.options.sidebar.position;
        return pos === "default" || pos === "right";
    }

    // The surface starts at the screen edge; the open content stops beside the bar.
    // Ignoring every zone (to keep the bar off) also ignores a pinned dock on this edge,
    // which lies beside the bar: the open content stops beside the dock as well.
    readonly property string dashboardMonitorName: root.isOnRight ? GlobalStates.effectiveRightMonitor : GlobalStates.effectiveLeftMonitor
    readonly property bool ignoresZones: BarPlacement.vertical && (BarPlacement.bottom === root.isOnRight)
    readonly property var dockInset: GlobalStates.dockInsets[root.dashboardMonitorName] ?? null
    readonly property real sideDockInset: (root.ignoresZones && root.dockInset && root.dockInset.side === (root.isOnRight ? "right" : "left"))
        ? (root.dockInset.reserved ?? 0) : 0
    // Respecting the zones, the surface began beside a pinned dock on this edge and slid
    // out from under it. It takes the dock's strip back (a negative margin) so the slide
    // starts at the screen edge like it does with no dock, and the content stops beside it.
    readonly property real dockReclaim: (!root.ignoresZones && root.dockInset && root.dockInset.side === (root.isOnRight ? "right" : "left"))
        ? (root.dockInset.reserved ?? 0) : 0
    readonly property real liveVerticalBarWidth: GlobalStates.verticalBarVisibleWidthFor(root.dashboardMonitorName)
    readonly property real maxBarOffset: (BarPlacement.vertical && GlobalStates.barOpen && (BarPlacement.bottom === root.isOnRight)
        ? Appearance.sizes.verticalBarWindowWidth : 0) + root.sideDockInset + root.dockReclaim
    readonly property real effectiveBarOffset: (BarPlacement.vertical && GlobalStates.barOpen && (BarPlacement.bottom === root.isOnRight)
        ? root.liveVerticalBarWidth : 0) + root.sideDockInset + root.dockReclaim

    // Loader guard: PanelWindow (Wayland surface) is never created in connect mode,
    // except in Float+Connect mode (cornerStyle 1) where sidebars remain separate.
    Loader {
        id: panelLoader
        // The control center (ControlCenter.qml) answers the same open flag instead.
        active: (!GlobalStates.connectModeActive || GlobalStates.connectSidebarsSeparate)
            && !GlobalStates.controlCenterActive
        sourceComponent: panelWindowComponent
    }

    Component {
        id: panelWindowComponent

        PanelWindow {
            id: panelWindow

            function hide() {
                GlobalStates.sidebarRightOpen = false;
            }

            // Mapped until the slide out has finished, or there is nothing to animate.
            visible: GlobalStates.sidebarRightOpen || GlobalStates.dashboardSlideProgress > 0
            // Setting exclusiveZone resets exclusionMode to Normal. Use the Wayland
            // sentinel directly so the bar cannot push this surface off the screen edge.
            exclusiveZone: BarPlacement.vertical && (BarPlacement.bottom === root.isOnRight) ? -1 : 0
            implicitWidth: sidebarWidth + root.maxBarOffset
            margins {
                left: root.isOnRight ? 0 : -root.dockReclaim
                right: root.isOnRight ? -root.dockReclaim : 0
            }
            // Keep the bar (and its auto-hide edge hover strip) clickable without
            // clipping the slide drawn over its strip.
            mask: Region {
                x: root.isOnRight
                    ? Math.max(0, panelWindow.width - root.effectiveBarOffset - root.sidebarWidth)
                    : (root.effectiveBarOffset + Appearance.sizes.hyprlandGapsOut)
                y: 0
                width: Math.max(0, root.sidebarWidth - Appearance.sizes.hyprlandGapsOut)
                height: panelWindow.height
            }
            WlrLayershell.namespace: root.isOnRight ? "quickshell:sidebarRight" : "quickshell:sidebarLeft"
            // Hyprland hands pointer focus to any layer surface that maps asking for keyboard
            // interactivity, no matter where the cursor really is, and only re-evaluates it on the
            // next pointer event — so the click meant to close the sidebar again gets spent
            // restoring focus instead. Mapping exclusive and downgrading to on-demand right after
            // makes Hyprland re-evaluate pointer focus itself, handing it back to whatever is
            // actually under the cursor, while the sidebar keeps its keyboard focus.
            // The downgrade has to happen after the surface is mapped, so it's driven by
            // Hyprland's own openlayer event; the timer is only a fallback if that never arrives.
            property bool keyboardExclusive: true
            WlrLayershell.keyboardFocus: panelWindow.keyboardExclusive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand

            Connections {
                target: Hyprland
                function onRawEvent(event) {
                    if (!panelWindow.keyboardExclusive) return;
                    if (event.name !== "openlayer") return;
                    if (event.data !== panelWindow.WlrLayershell.namespace) return;
                    panelWindow.keyboardExclusive = false;
                }
            }

            Timer {
                id: keyboardFocusDowngrade
                interval: 200
                onTriggered: panelWindow.keyboardExclusive = false
            }
            color: "transparent"

            anchors {
                top: true
                left: !root.isOnRight
                right: root.isOnRight
                bottom: true
            }

            onVisibleChanged: {
                if (visible) {
                    keyboardFocusDowngrade.restart();
                    GlobalFocusGrab.addDismissable(panelWindow);
                } else {
                    keyboardFocusDowngrade.stop();
                    panelWindow.keyboardExclusive = true;
                    GlobalFocusGrab.removeDismissable(panelWindow);
                }
            }

            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    panelWindow.hide();
                }
            }

            // Loaders take no child objects, so the marker sits beside it.
            ShellRegionTarget {
                target: sidebarContentLoader.item
                label: Translation.tr("Sidebar")
            }

            RetainedLoader {
                id: sidebarContentLoader

                requested: root.contentWanted
                retainFor: 60000
                // The slide in must find the content already built.
                asynchronous: false
                sourceComponent: SidebarDashboardContent {
                    keepWarm: root.keepContentLoaded
                }
                
                readonly property real surfaceHeight: parent.height > 0 ? parent.height : (panelWindow.screen?.height ?? Screen.height)
                height: Math.max(0, surfaceHeight - (Appearance.sizes.hyprlandGapsOut * 2))
                y: Appearance.sizes.hyprlandGapsOut

                // The slide lives here rather than in a Hyprland layer rule: the compositor's
                // layer curve is shared by every popup and dock, and the wallpaper parallax
                // has to follow this exact motion. A full sidebar width clears the shadow too.
                transform: Translate {
                    x: (1 - GlobalStates.dashboardSlideProgress) * (root.isOnRight ? 1 : -1) * (root.sidebarWidth + root.effectiveBarOffset)
                }

                focus: GlobalStates.sidebarRightOpen
                
                state: root.isOnRight ? "right" : "left"
                states: [
                    State {
                        name: "right"
                        AnchorChanges {
                            target: sidebarContentLoader
                            anchors.right: parent.right
                            anchors.left: undefined
                        }
                        PropertyChanges {
                            target: sidebarContentLoader
                            anchors.rightMargin: Appearance.sizes.hyprlandGapsOut + root.effectiveBarOffset
                            anchors.leftMargin: 0
                        }
                    },
                    State {
                        name: "left"
                        AnchorChanges {
                            target: sidebarContentLoader
                            anchors.left: parent.left
                            anchors.right: undefined
                        }
                        PropertyChanges {
                            target: sidebarContentLoader
                            anchors.leftMargin: Appearance.sizes.hyprlandGapsOut + root.effectiveBarOffset
                            anchors.rightMargin: 0
                        }
                    }
                ]

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        panelWindow.hide();
                    }
                }
            }
        }
    }
}
