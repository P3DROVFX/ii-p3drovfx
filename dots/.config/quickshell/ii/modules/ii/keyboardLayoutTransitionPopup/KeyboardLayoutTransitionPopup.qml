import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.core
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    readonly property bool ownedByIsland: Config.options.panelFamily === "ii" && IslandPolicy.ownsKeyboardPopup
    property bool isOpen: false
    property string _prevLayout: ""

    // Listen for keyboard layout changes to show the popup
    Connections {
        target: HyprlandXkb
        function onCurrentLayoutNameChanged() {
            if (!root.ownedByIsland && root._prevLayout !== "" && root._prevLayout !== HyprlandXkb.currentLayoutName && HyprlandXkb.layoutCodes.length > 1 && Config.options.bar.tooltips.enablePopups && Config.options.bar.tooltips.enableKeyboardLayoutTransitionPopup) {
                root.isOpen = true;
                hideTimer.restart();
            }
            root._prevLayout = HyprlandXkb.currentLayoutName;
        }
    }

    Connections {
        target: Config.options.bar.tooltips
        function onEnablePopupsChanged() {
            if (!Config.options.bar.tooltips.enablePopups)
                root.isOpen = false;
        }
        function onEnableKeyboardLayoutTransitionPopupChanged() {
            if (!Config.options.bar.tooltips.enableKeyboardLayoutTransitionPopup)
                root.isOpen = false;
        }
    }

    // Auto-dismiss popup 1 second after the last layout switch
    Timer {
        id: hideTimer
        interval: 1000
        repeat: false
        onTriggered: {
            root.isOpen = false;
        }
    }

    LazyLoader {
        active: !root.ownedByIsland
            && ((root.isOpen
                && Config.options.bar.tooltips.enablePopups
                && Config.options.bar.tooltips.enableKeyboardLayoutTransitionPopup)
            || (typeof popupContent !== "undefined" && popupContent ? popupContent.isExitAnimRunning : false))

        component: PanelWindow {
            id: popupWindow
            color: "transparent"
            visible: Quickshell.screens.length > 0
                && ((root.isOpen
                    && Config.options.bar.tooltips.enablePopups
                    && Config.options.bar.tooltips.enableKeyboardLayoutTransitionPopup)
                    || (typeof popupContent !== "undefined" && popupContent ? popupContent.isExitAnimRunning : false))
            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0] ?? null

            WlrLayershell.namespace: "quickshell:keyboardLayoutTransitionPopup"
            WlrLayershell.layer: WlrLayer.Overlay
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0

            anchors {
                top: true
                bottom: false
                left: false
                right: false
            }

            // Responsive top margin - offset from top bar (if active at the top) to avoid overlaps
            readonly property int topMarginValue: {
                if (!BarPlacement.vertical && !BarPlacement.bottom) {
                    const barH = GlobalStates.horizontalBarVisibleHeightFor(popupWindow.screen?.name ?? "");
                    return Math.max(24, Math.round(barH) + 12);
                }
                return 24; // Standard sleek top margin if bar is on the bottom or side
            }

            margins {
                top: 0
            }

            implicitWidth: popupContent.implicitWidth
            implicitHeight: popupContent.implicitHeight + topMarginValue

            mask: Region {
                item: popupContent.staticMaskTarget
            }

            KeyboardLayoutTransitionPopupContent {
                id: popupContent
                isOpen: root.isOpen
                topMarginValue: popupWindow.topMarginValue
            }
        }
    }
}
