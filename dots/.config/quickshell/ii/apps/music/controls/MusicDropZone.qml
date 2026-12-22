import QtQuick
import qs.modules.common.widgets
import qs.music

// Where dragged tracks can land. Fills its parent, takes no pointer input, and shows only
// while a drag is on: dashes say "here", the full fill says "let go now".
Item {
    id: root
    property string label: ""
    property string symbol: "add"
    property real radiusValue: MusicStyle.radiusRow
    property var accepts: null              // function(items) → bool
    readonly property bool available: visible && MusicSelection.dragging
        && (!accepts || accepts(MusicSelection.dragItems))
    readonly property bool over: MusicSelection.zone === root
    signal dropped(var items)

    anchors.fill: parent
    z: 50
    Component.onCompleted: MusicSelection.register(root)
    Component.onDestruction: MusicSelection.unregister(root)

    DashedBorder {
        anchors.fill: parent
        visible: root.available && !root.over
        radius: root.radiusValue
        color: MusicStyle.colPrimary
        borderWidth: MusicStyle.dashedBorderWidth
        dashLength: MusicStyle.dashedDashLength
        gapLength: MusicStyle.dashedGapLength
    }
    Rectangle {
        anchors.fill: parent
        radius: root.radiusValue
        color: MusicStyle.colPrimary
        opacity: root.available && root.over ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration }
        }
        Row {
            anchors.centerIn: parent
            spacing: MusicStyle.gapSmall
            MusicIcon {
                anchors.verticalCenter: parent.verticalCenter
                symbol: root.symbol
                size: MusicStyle.iconNormal
                color: MusicStyle.colOnPrimary
            }
            MusicText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, root.width - MusicStyle.iconNormal - MusicStyle.gapLarge * 2)
                text: root.label
                elide: Text.ElideRight
                color: MusicStyle.colOnPrimary
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textLabelWeight
            }
        }
    }
}
