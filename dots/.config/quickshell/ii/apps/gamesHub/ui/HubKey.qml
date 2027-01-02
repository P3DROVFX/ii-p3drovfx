import QtQuick
import qs.modules.common.widgets
import qs.services

/**
 * The button or the key that does something, drawn as it is on the controller or the keyboard in use.
 */
Item {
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
                    details: { text: "I" },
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
                details: { text: "R3" },
                undo: { icon: "filter_none" },
                tabNext: { text: sony ? "L1 R1" : HubPad.kind === "nintendo" ? "L R" : "LB RB" },
                next: { text: sony ? "L2 R2" : HubPad.kind === "nintendo" ? "ZL ZR" : "LT RT" }
            })[root.name] ?? { text: "" };
    }

    implicitHeight: Math.round(30 * HubTheme.u)
    implicitWidth: cap.visible ? cap.implicitWidth : Math.max(implicitHeight, label.visible ? label.implicitWidth + Math.round(16 * HubTheme.u) : 0)

    // The shell's key, as in its list of shortcuts.
    KeyboardKey {
        id: cap
        visible: !root.pad
        anchors.centerIn: parent
        key: root.face.text ?? ""
        pixelSize: Math.round(15 * HubTheme.u)
        horizontalPadding: Math.round(8 * HubTheme.u)
        verticalPadding: Math.round(3 * HubTheme.u)
        borderRadius: Math.round(7 * HubTheme.u)
        borderColor: HubTheme.m3outline
        keyColor: HubTheme.m3surfaceContainerHigh
        textColor: root.content
    }
    Rectangle {
        visible: root.pad
        anchors.fill: parent
        radius: height / 2
        color: HubTheme.alpha(root.content, 0.14)

        HubLabel {
            id: label
            visible: root.face.text !== undefined
            anchors.centerIn: parent
            text: root.face.text ?? ""
            color: root.content
            font.pixelSize: Math.round(15 * HubTheme.u)
            weight: Font.Bold
        }
        HubIcon {
            visible: root.face.icon !== undefined
            anchors.centerIn: parent
            text: root.face.icon ?? ""
            color: root.content
            size: 19
        }
    }
}
