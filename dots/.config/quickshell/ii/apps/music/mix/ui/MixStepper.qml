// Compact numeric stepper (− value +) using RippleButtons with morphing press feel.
// Emits decremented() / incremented() and supports keyboard Left/Right.
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

RowLayout {
    id: root

    property string valueText: "0"
    property real controlHeight: MusicStyle.mixControlHeight
    property bool canDecrement: true
    property bool canIncrement: true
    property string decrementLabel: Translation.tr("Decrease")
    property string incrementLabel: Translation.tr("Increase")
    property real minValueWidth: 48
    // Tonal buttons around a bare number, as in the editor's range row.
    property bool bare: false
    property real buttonWidth: controlHeight
    property real fontSize: 13
    readonly property color buttonColor: root.bare ? MusicStyle.colSecondaryContainer : MusicStyle.colSurfaceHigh
    readonly property color buttonHoverColor: root.bare ? MusicStyle.colSecondaryContainerHover : MusicStyle.colSurfaceHighHover
    readonly property color buttonActiveColor: root.bare ? MusicStyle.colSecondaryContainerActive : MusicStyle.colSurfaceHighActive
    readonly property color iconColor: root.bare ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface

    signal decremented()
    signal incremented()

    spacing: root.bare ? 2 : MusicStyle.mixGroupGap
    implicitHeight: root.controlHeight

    Keys.onLeftPressed: if (root.canDecrement) root.decremented()
    Keys.onRightPressed: if (root.canIncrement) root.incremented()

    RippleButton {
        id: decBtn
        Layout.preferredWidth: root.buttonWidth
        Layout.preferredHeight: root.controlHeight
        enabled: root.canDecrement
        opacity: enabled ? 1 : 0.4
        topLeftRadius: MusicStyle.pill(root.controlHeight)
        bottomLeftRadius: MusicStyle.pill(root.controlHeight)
        topRightRadius: MusicStyle.mixInnerRadius
        bottomRightRadius: MusicStyle.mixInnerRadius
        colBackground: root.buttonColor
        colBackgroundHover: root.buttonHoverColor
        colRipple: root.buttonActiveColor
        Accessible.name: root.decrementLabel
        onClicked: root.decremented()
        contentItem: Item {
            MusicIcon {
                anchors.centerIn: parent
                symbol: "remove"
                size: 18
                color: root.iconColor
            }
        }
        MusicToolTip { visible: decBtn.hovered; text: root.decrementLabel }
        MusicFocusRing { target: decBtn }
    }

    Rectangle {
        Layout.preferredHeight: root.controlHeight
        Layout.minimumWidth: root.minValueWidth
        implicitWidth: Math.max(root.minValueWidth, valLbl.implicitWidth + (root.bare ? 4 : 20))
        radius: MusicStyle.mixInnerRadius
        color: root.bare ? "transparent" : MusicStyle.colSurfaceHigh

        MusicText {
            id: valLbl
            anchors.centerIn: parent
            text: root.valueText
            font.pixelSize: root.fontSize
            font.weight: 700
            color: MusicStyle.colOnSurface
        }
    }

    RippleButton {
        id: incBtn
        Layout.preferredWidth: root.buttonWidth
        Layout.preferredHeight: root.controlHeight
        enabled: root.canIncrement
        opacity: enabled ? 1 : 0.4
        topLeftRadius: MusicStyle.mixInnerRadius
        bottomLeftRadius: MusicStyle.mixInnerRadius
        topRightRadius: MusicStyle.pill(root.controlHeight)
        bottomRightRadius: MusicStyle.pill(root.controlHeight)
        colBackground: root.buttonColor
        colBackgroundHover: root.buttonHoverColor
        colRipple: root.buttonActiveColor
        Accessible.name: root.incrementLabel
        onClicked: root.incremented()
        contentItem: Item {
            MusicIcon {
                anchors.centerIn: parent
                symbol: "add"
                size: 18
                color: root.iconColor
            }
        }
        MusicToolTip { visible: incBtn.hovered; text: root.incrementLabel }
        MusicFocusRing { target: incBtn }
    }
}
