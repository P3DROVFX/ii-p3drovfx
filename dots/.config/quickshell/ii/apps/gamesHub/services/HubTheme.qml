pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The colours the shell last made from the wallpaper, and the size of things.
 *
 * Appearance does this in the full shell, and brings Config with it. This reads the same
 * colors.json and keeps only the roles the gaming mode draws with.
 * Named as there: without the m3, onPrimary would be a signal handler.
 */
Singleton {
    id: root

    /// The size of one pixel of a 1920x1080 design on the hub's screen. Everything is drawn in it.
    property real u: 1

    property color m3background: "#101316"
    property color m3onSurface: "#dfe6ec"
    property color m3onSurfaceVariant: "#a9b3bc"
    property color m3surfaceContainerLow: "#171b1f"
    property color m3surfaceContainer: "#1e2327"
    property color m3surfaceContainerHigh: "#23292e"
    property color m3surfaceContainerHighest: "#2d3339"
    property color m3outlineVariant: "#49525a"
    property color m3primary: "#9ccffc"
    property color m3onPrimary: "#042b4e"
    property color m3primaryContainer: "#045195"
    property color m3onPrimaryContainer: "#cfe7fc"
    property color m3secondaryContainer: "#2e4456"
    property color m3onSecondaryContainer: "#d4e7f7"
    property color m3tertiaryContainer: "#683a12"
    property color m3onTertiaryContainer: "#fae4d1"
    property color m3errorContainer: "#93000a"
    property color m3onErrorContainer: "#ffdad6"

    readonly property string font: "Google Sans Flex"
    readonly property string iconFont: "Material Symbols Rounded"

    /// Appearance.animation.elementMoveFast and elementMove.
    readonly property int fast: 200
    readonly property int slow: 320
    readonly property var curve: [0.34, 0.80, 0.34, 1.00, 1, 1]

    function alpha(color: color, a: real): color {
        return Qt.rgba(color.r, color.g, color.b, a);
    }

    FileView {
        id: file
        path: `${Quickshell.env("XDG_STATE_HOME") || `${GamesConfig.home}/.local/state`}/quickshell/user/generated/colors.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let read;
            try {
                read = JSON.parse(file.text());
            } catch (e) {
                return;
            }
            for (const key in read) {
                const name = "m3" + key.replace(/_([a-z])/g, m => m[1].toUpperCase());
                if (root[name] !== undefined && typeof read[key] === "string" && read[key].startsWith("#"))
                    root[name] = read[key];
            }
        }
    }
}
