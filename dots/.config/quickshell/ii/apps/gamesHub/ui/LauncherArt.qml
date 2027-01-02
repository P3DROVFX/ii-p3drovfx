import QtQuick
import Quickshell
import qs.services

/**
 * The banner of a launcher or an emulator: shapes in a colour of its own, and the icon it has in
 * the menus. Nobody's artwork is copied, and there is nothing to download.
 */
Rectangle {
    id: root

    required property var launcher
    /// Behind the whole hub, where the left is for the text.
    property bool wide: false

    readonly property string key: (root.launcher?.id ?? "").replace("launcher:", "")
    /// From 0 to 359. The others get one by their name, always the same.
    readonly property int hue: ({
            steam: 212, heroic: 268, lutris: 28, bottles: 350, itch: 352, prismlauncher: 128, retroarch: 250, dolphin: 190, pcsx2: 222,
            ppsspp: 205, rpcs3: 232, duckstation: 48, eden: 330, ryujinx: 8, cemu: 184, mgba: 285, moonlight: 200
        })[root.key] ?? root.sum % 360
    readonly property int sum: Array.from(root.key).reduce((sum, letter) => sum * 31 + letter.charCodeAt(0) & 0xffffff, 7)
    readonly property int lobes: 6 + root.sum % 7
    readonly property string iconPath: {
        const icon = root.launcher?.icon ?? "";
        return icon === "" ? "" : icon.startsWith("/") ? `file://${icon}` : Quickshell.iconPath(icon, true);
    }

    function tone(shift: int, saturation: real, lightness: real): color {
        return Qt.hsla((root.hue + shift + 360) % 360 / 360, saturation, lightness, 1);
    }

    readonly property real unit: root.height / 190
    /// Where the icon is, and everything goes around it.
    readonly property real cx: root.width * (root.wide ? 0.78 : 0.5)
    readonly property real cy: root.height * (root.wide ? 0.4 : 0.44)

    clip: true
    color: root.tone(0, 0.48, 0.13)

    Rectangle {
        width: 210 * root.unit
        height: width
        radius: width / 2
        x: root.cx + 30 * root.unit
        y: root.cy - 190 * root.unit
        color: root.tone(18, 0.5, 0.24)
    }
    Rectangle {
        width: 150 * root.unit
        height: width
        radius: 44 * root.unit
        rotation: 18 + root.sum % 50
        x: root.cx - 190 * root.unit
        y: root.cy + 10 * root.unit
        color: root.tone(-16, 0.5, 0.22)
    }
    Rectangle {
        width: 44 * root.unit
        height: 200 * root.unit
        radius: width / 2
        rotation: 38
        x: root.cx + 84 * root.unit
        y: root.cy - 40 * root.unit
        color: root.tone(36, 0.55, 0.38)
    }
    CookieShape {
        width: 104 * root.unit
        height: width
        x: root.cx - width / 2
        y: root.cy - height / 2
        lobes: root.lobes
        // As large as the screen, the light one would take the eyes from the lists over it.
        color: root.wide ? root.tone(0, 0.45, 0.3) : root.tone(0, 0.7, 0.84)
    }
    Image {
        id: icon
        visible: root.iconPath !== ""
        x: root.cx - width / 2
        y: root.cy - height / 2
        width: Math.round(58 * root.unit)
        height: width
        source: root.iconPath
        sourceSize: Qt.size(width, height)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
    }
    HubIcon {
        visible: root.iconPath === ""
        x: root.cx - width / 2
        y: root.cy - height / 2
        text: root.launcher?.platform === "Emulator" ? "videogame_asset" : "storefront"
        filled: true
        size: 54 * root.unit / HubTheme.u
        color: root.wide ? root.tone(0, 0.55, 0.7) : root.tone(0, 0.6, 0.2)
    }
}
