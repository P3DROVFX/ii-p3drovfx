import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.services

/**
 * The menu of a program of the tray, over everything: it is also opened from the workspaces that
 * have windows. It exists only while it is open.
 */
PanelWindow {
    id: root

    /// It has left the screen.
    signal gone

    readonly property bool open: HubTray.chosen !== null
    /// From 0, out of the screen, to 1.
    property real shown: 0
    Component.onCompleted: root.shown = root.open ? 1 : 0
    onOpenChanged: {
        if (!root.open && root.shown === 0)
            root.gone();
        root.shown = root.open ? 1 : 0;
    }
    onShownChanged: if (root.shown === 0 && !root.open)
        root.gone()
    Behavior on shown {
        HubMove {
            motion: root.open ? Appearance.animation.elementMoveEnter : Appearance.animation.elementMoveExit
        }
    }

    function command(name: string): void {
        // One menu back, and out of it from the first one.
        if (name === "back" && menu.path.length > 0)
            menu.into(menu.path.slice(0, -1));
        else
            menu.act(name);
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell:gamesHubTray"

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: HubTray.chosen = null
    }

    FocusScope {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            const name = HubKeys.nameOf(event, false);
            HubState.device = "keys";
            event.accepted = true;
            if (name !== "")
                root.command(name);
        }

        TrayMenu {
            id: menu
            property var last: HubTray.chosen
            item: HubTray.chosen ?? last
            onItemChanged: last = item
            anchors {
                right: parent.right
                rightMargin: Math.round(16 * HubTheme.u)
            }
            y: Math.round((52 - 24 * (1 - root.shown)) * HubTheme.u)
            opacity: root.shown
            width: Math.round(480 * HubTheme.u)
            height: Math.min(implicitHeight, root.height - Math.round(80 * HubTheme.u))
            onClosed: HubTray.chosen = null
        }
    }
}
