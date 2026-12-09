pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.modules.common

PanelWindow {
    id: overlayWindow
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "quickshell:overlay"
    WlrLayershell.layer: WlrLayer.Overlay
    // Use OnDemand for pinned widgets to allow focus switching with mouse clicks
    WlrLayershell.keyboardFocus: GlobalStates.overlayOpen ? WlrKeyboardFocus.Exclusive : (OverlayContext.clickableWidgets.length > 0 ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)
    visible: true

    property Component regionComponent: Component {
        Region {}
    }

    Component.onCompleted: if (GlobalStates.overlayOpen) delayedGrabTimer.start()
    color: "transparent"

    mask: Region {
        item: GlobalStates.overlayOpen ? overlayContent : null
        regions: OverlayContext.clickableWidgets.map((widget) => regionComponent.createObject(this, {
            item: widget
        }));
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    HyprlandFocusGrab {
        id: grab
        windows: [overlayWindow]
        active: false
        onCleared: () => {
            if (!active) GlobalStates.overlayOpen = false;
        }
    }

    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            delayedGrabTimer.restart();
        }
    }

    Timer {
        id: delayedGrabTimer
        interval: Appearance.animation.elementMoveFast.duration
        onTriggered: {
            grab.active = GlobalStates.overlayOpen;
        }
    }

    OverlayContent {
        id: overlayContent
        anchors.fill: parent
    }
}
