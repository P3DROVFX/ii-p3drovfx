import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

/**
 * The menu over the game. The window exists only while it is open, and is only as large as the
 * menu: one over the whole screen would take a screen of video memory from the game, two or
 * three times over.
 */
PanelWindow {
    id: root

    signal hub

    function command(name: string): void {
        menu.act(name);
    }

    anchors.right: true
    margins.right: Math.round(28 * HubTheme.u)
    implicitWidth: Math.round(560 * HubTheme.u)
    implicitHeight: menu.height + hints.height + Math.round(12 * HubTheme.u)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    // The game must not get what is typed here, and there was no click to take the focus with.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "quickshell:gamesHubMenu"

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

        GameMenu {
            id: menu
            width: parent.width
            height: implicitHeight
            onClosed: HubState.closeMenu()
            onHub: root.hub()
        }
        HubHints {
            id: hints
            anchors {
                right: parent.right
                bottom: parent.bottom
            }
            place: "menu"
        }
    }
}
