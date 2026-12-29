pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common

// A crest or a two-letter monogram while remote artwork is absent.
Item {
    id: root

    required property var team
    required property bool lifted
    required property bool live
    property bool away: false
    readonly property string name: team?.name || team?.abbreviation || ""
    readonly property bool inlineName: width >= 100 && (height < 51 || width > height * 2.6)
    readonly property bool caption: inlineName || (height >= 51 && width >= 43)
    readonly property real captionHeight: caption && !inlineName ? Math.min(27, Math.max(17, height * 0.25)) : 0
    readonly property real size: Math.min(width * (inlineName ? 0.43 : 0.9), height - captionHeight - 2)
    readonly property bool lettersOnly: size < 24

    NeuralInset {
        id: badge
        x: root.inlineName ? (root.away ? parent.width - width : 0) : (parent.width - width) / 2
        y: (parent.height - height - root.captionHeight) / 2
        width: Math.max(0, root.size)
        height: width
        visible: !root.lettersOnly
        highlighted: root.lifted
        fill: root.away ? Appearance.colors.colSecondaryContainer : Appearance.colors.colPrimaryContainer
        ink: root.away ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnPrimaryContainer
        light: root.away ? Appearance.colors.colTertiary : Appearance.colors.colPrimary
        rotation: root.lifted ? (root.away ? 7 : -7) : 0
        Behavior on rotation {
            enabled: !Appearance.reducedMotion
            NumberAnimation {
                duration: Appearance.animation.elementMoveEnter.duration
                easing.type: Easing.OutBack
            }
        }
        Image {
            id: logo
            anchors.centerIn: parent
            width: parent.width * 0.72
            height: width
            source: visible && root.live && root.team?.logo ? root.team.logo : ""
            sourceSize: Qt.size(160, 160)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            mipmap: true
        }
    }
    TileLabel {
        visible: root.lettersOnly || logo.status !== Image.Ready
        width: root.lettersOnly ? parent.width : badge.width * 0.81
        height: root.lettersOnly ? parent.height : badge.height * 0.54
        x: badge.x + (badge.width - width) / 2
        y: badge.y + (badge.height - height) / 2
        text: (root.team?.abbreviation || root.name).slice(0, root.lettersOnly ? 3 : 2).toUpperCase()
        display: true
        stretch: 100
        horizontalAlignment: Text.AlignHCenter
        color: root.lettersOnly ? Appearance.colors.colPrimary : badge.ink
    }
    TileLabel {
        visible: root.caption
        width: root.inlineName ? parent.width - badge.width - 6 : parent.width
        height: root.inlineName ? parent.height : root.captionHeight
        x: root.inlineName && !root.away ? badge.width + 6 : 0
        y: root.inlineName ? 0 : Math.min(parent.height - height, badge.y + badge.height + 3)
        text: root.name
        fontSizeMode: Text.HorizontalFit
        font.pixelSize: Math.max(10, Math.min(19, Math.round(height * 0.74)))
        weight: 700
        horizontalAlignment: !root.inlineName ? Text.AlignHCenter : root.away ? Text.AlignRight : Text.AlignLeft
        color: root.team?.winner ? Appearance.colors.colPrimary : Appearance.colors.colOnSurface
    }
}
