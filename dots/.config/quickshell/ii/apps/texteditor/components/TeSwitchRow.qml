pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.texteditor

/**
 * Settings switch row (§7.3).
 *
 * Height >= 64, grouped corner radii by position (23 outer / 6 inner).
 * Checked state highlights surface with colTonal / colOnTonal.
 */
Rectangle {
    id: root

    property string title: ""
    property string subtitle: ""
    property bool checked: false
    property bool isFirst: true
    property bool isLast: true
    property bool busy: false

    signal toggled(bool nextChecked)

    readonly property real rOuter: TeStyle.radiusLarge
    readonly property real rInner: TeStyle.radiusVerySmall

    implicitHeight: Math.max(64, rowLayout.implicitHeight + 24)
    color: checked ? TeStyle.colTonal : TeStyle.colControl
    opacity: enabled ? 1.0 : 0.45

    topLeftRadius: isFirst ? rOuter : rInner
    topRightRadius: isFirst ? rOuter : rInner
    bottomLeftRadius: isLast ? rOuter : rInner
    bottomRightRadius: isLast ? rOuter : rInner

    Behavior on color {
        enabled: !TeStyle.reducedMotion
        animation: TeStyle.motionFast.colorAnimation.createObject(this)
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: root.enabled && !root.busy ? Qt.PointingHandCursor : Qt.ArrowCursor
        enabled: root.enabled && !root.busy
        onClicked: root.toggled(!root.checked)
    }

    RowLayout {
        id: rowLayout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 18
        anchors.rightMargin: 16
        spacing: 16

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.title
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeBody
                font.weight: Font.DemiBold
                font.variableAxes: TeStyle.axesDemiBold
                color: root.checked ? TeStyle.colOnTonal : TeStyle.colOnControl
                elide: Text.ElideRight
            }

            StyledText {
                visible: root.subtitle.length > 0
                Layout.fillWidth: true
                text: root.subtitle
                font.family: TeStyle.fontMain
                font.pixelSize: TeStyle.sizeCaption
                color: root.checked ? Qt.alpha(TeStyle.colOnTonal, 0.8) : TeStyle.colSubtext
                wrapMode: Text.WordWrap
            }
        }

        StyledSwitch {
            Layout.alignment: Qt.AlignVCenter
            checked: root.checked
            enabled: root.enabled && !root.busy
            onToggled: root.toggled(checked)
        }
    }
}
