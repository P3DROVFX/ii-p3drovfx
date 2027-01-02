import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.services

/**
 * The menu over the game. The window exists only while it is open, and is only as large as the
 * menu: one over the whole screen would take a screen of video memory from the game, two or
 * three times over.
 */
PanelWindow {
    id: root

    signal hub
    /// It has left the screen.
    signal gone

    /// From 0, out of the screen, to 1.
    property real shown: 0
    Component.onCompleted: root.shown = HubState.menu ? 1 : 0
    onShownChanged: if (root.shown === 0 && !HubState.menu)
        root.gone()
    Connections {
        target: HubState
        function onMenuChanged(): void {
            // Closed before it began to move.
            if (!HubState.menu && root.shown === 0)
                root.gone();
            root.shown = HubState.menu ? 1 : 0;
        }
    }
    Behavior on shown {
        HubMove {
            motion: HubState.menu ? Appearance.animation.elementMoveEnter : Appearance.animation.elementMoveExit
        }
    }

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
    WlrLayershell.keyboardFocus: HubState.menu ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell:gamesHubMenu"

    FocusScope {
        width: parent.width
        height: parent.height
        x: (1 - root.shown) * Math.round(120 * HubTheme.u)
        opacity: root.shown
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
