import QtQuick
import qs.services

/**
 * The button or the key that does something, drawn as it is on the controller or the keyboard in use.
 */
Rectangle {
    id: root

    /// A name of Hub.command(), or "move".
    required property string name
    property color content: HubTheme.m3onSurface

    readonly property bool pad: HubState.device === "pad"
    /// { text } or { icon }.
    readonly property var face: {
        if (!root.pad)
            return ({
                    move: { text: "WASD" },
                    accept: { text: "Enter" },
                    back: { text: "Esc" },
                    favorite: { text: "F" },
                    search: { text: "/" },
                    menu: { text: "M" },
                    undo: { text: "Ctrl Z" },
                    tabNext: { text: "Q E" },
                    next: { text: "PgUp PgDn" }
                })[root.name] ?? { text: "" };
        const sides = ({
                xbox: { accept: { text: "A" }, back: { text: "B" }, favorite: { text: "X" }, search: { text: "Y" } },
                nintendo: { accept: { text: "A" }, back: { text: "B" }, favorite: { text: "Y" }, search: { text: "X" } },
                playstation: { accept: { icon: "close" }, back: { icon: "circle" }, favorite: { icon: "square" }, search: { icon: "change_history" } }
            })[HubPad.kind];
        const sony = HubPad.kind === "playstation";
        return sides[root.name] ?? ({
                move: { icon: "gamepad" },
                menu: { icon: "menu" },
                undo: { icon: "filter_none" },
                tabNext: { text: sony ? "L1 R1" : HubPad.kind === "nintendo" ? "L R" : "LB RB" },
                next: { text: sony ? "L2 R2" : HubPad.kind === "nintendo" ? "ZL ZR" : "LT RT" }
            })[root.name] ?? { text: "" };
    }

    implicitHeight: Math.round(30 * HubTheme.u)
    implicitWidth: Math.max(implicitHeight, label.visible ? label.implicitWidth + Math.round(16 * HubTheme.u) : 0)
    radius: root.pad ? height / 2 : Math.round(8 * HubTheme.u)
    color: HubTheme.alpha(root.content, 0.14)

    HubLabel {
        id: label
        visible: root.face.text !== undefined
        anchors.centerIn: parent
        text: root.face.text ?? ""
        color: root.content
        font.pixelSize: Math.round(15 * HubTheme.u)
        font.weight: Font.Bold
    }
    HubIcon {
        visible: root.face.icon !== undefined
        anchors.centerIn: parent
        text: root.face.icon ?? ""
        color: root.content
        size: 19
    }
}
