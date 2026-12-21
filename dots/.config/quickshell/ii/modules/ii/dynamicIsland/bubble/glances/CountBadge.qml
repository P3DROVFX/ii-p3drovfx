pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
id: badge
required property real diameter
property string label: ""

readonly property real reach: Math.max(0, badge.diameter / 2 - badge.height / 2 - 1) / Math.SQRT2

x: badge.diameter / 2 + badge.reach + badge.height / 2 - badge.width
y: badge.diameter / 2 + badge.reach - badge.height / 2
width: Math.max(badge.height, badgeText.implicitWidth + 6)
height: 14
radius: badge.height / 2
color: Appearance.colors.colPrimary

StyledText {
    id: badgeText
    anchors.centerIn: parent
    text: badge.label
    font.pixelSize: Appearance.font.pixelSize.smallest
    font.weight: Font.Bold
    color: Appearance.colors.colOnPrimary
}
}
