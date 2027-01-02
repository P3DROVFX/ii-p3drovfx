import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services.games

/**
 * Where the gaming mode's interface goes. For now a black screen that says it works and how
 * to leave, so that the base can be tried before there is anything on top of it.
 */
PanelWindow {
    id: root

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    color: "black"
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "quickshell:gamesHub"

    Text {
        anchors.centerIn: parent
        horizontalAlignment: Text.AlignHCenter
        lineHeight: 1.5
        color: "#c4c6d0"
        font.pixelSize: 20
        text: {
            const game = GameSession.current;
            const lines = [GameLibrary.scanning && !GameLibrary.ready ? "Reading your games" : `${GameLibrary.shown.length} games`];
            if (game)
                lines.push(`${game.title}: ${game.paused ? "paused" : game.state}`);
            lines.push("Super + Shift + G leaves gaming mode");
            return lines.join("\n");
        }
    }
}
