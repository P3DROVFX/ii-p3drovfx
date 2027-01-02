pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * A round button of the lock styles, with a symbol, a text or both. `on` squares it.
 * It never takes the keyboard from the password.
 */
RippleButton {
    id: root

    required property string label
    property string symbol: ""
    property bool on: false
    property real size: 56
    property real symbolSize: root.size * 0.5
    property real textSize: root.size * 0.34
    property color color: Appearance.m3colors.m3surfaceContainerHigh
    property color ink: Appearance.colors.colOnSurface
    property bool showTip: false

    implicitHeight: root.size
    implicitWidth: root.buttonText === "" ? root.size : content.implicitWidth + root.size * 0.64
    padding: 0
    focusPolicy: Qt.NoFocus
    requireReleaseInside: true
    Accessible.name: root.label

    colBackground: root.color
    buttonRadius: Math.min(Appearance.rounding.full, root.on ? root.size * 0.31 : root.size / 2)
    // The styles fade their buttons on the lock's own clock.
    opacityBehaviorEnabled: false
    radiusBehaviorEnabled: !Appearance.reducedMotion
    scaleBehaviorEnabled: !Appearance.reducedMotion
    Behavior on colBackground {
        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
    }

    contentItem: Item {
        Row {
            id: content
            anchors.centerIn: parent
            spacing: root.size * 0.13
            MaterialSymbol {
                visible: text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.symbol
                iconSize: root.symbolSize
                fill: 1
                color: root.ink
            }
            StyledText {
                visible: text !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: root.buttonText
                color: root.ink
                font.pixelSize: root.textSize
                font.variableAxes: ({ "wght": 650, "ROND": 100 })
            }
        }
    }

    // A lock has no overlay window: the tip stays in its surface.
    StyledToolTipContent {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.bottom
        anchors.topMargin: 8
        shown: root.showTip && root.hovered && root.label !== ""
        text: root.label
        z: 10
    }
}
