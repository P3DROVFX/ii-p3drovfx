pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.modules.common.video
import qs.modules.common.widgets

AbstractButton {
    id: root

    property string label: ""
    property bool selected: false

    implicitHeight: 34
    implicitWidth: Math.max(44, chipLabel.implicitWidth + 24)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus

    HoverHandler {
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    background: Rectangle {
        radius: VideoStyle.pill(height)
        color: root.selected
            ? (root.down ? VideoStyle.colSecondaryContainerActive : (root.hovered ? VideoStyle.colSecondaryContainerHover : VideoStyle.colSecondaryContainer))
            : (root.down ? VideoStyle.colFieldHover : (root.hovered ? VideoStyle.colFieldHover : VideoStyle.colField))
    }

    contentItem: StyledText {
        id: chipLabel
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: root.label
        font.family: VideoStyle.family
        font.pixelSize: 12
        font.variableAxes: root.selected ? VideoStyle.axesStrong : VideoStyle.axesText
        color: root.selected ? VideoStyle.colOnSecondaryContainer : VideoStyle.colText
    }
}
