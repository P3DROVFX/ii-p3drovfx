import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// Cover Now Playing: One half of the Music / Video switch (999 6 6 999 | 6 999 999 6).
Rectangle {
    id: root
    required property var pal
    property bool selected: false
    property bool first: false
    property string symbol: ""
    property string label: ""
    signal activated()
    implicitWidth: segRow.implicitWidth + MusicStyle.npCoverSegPad * 2
    implicitHeight: MusicStyle.npToolbarButton
    topLeftRadius: first ? height / 2 : MusicStyle.npCoverSegInner
    bottomLeftRadius: topLeftRadius
    topRightRadius: first ? MusicStyle.npCoverSegInner : height / 2
    bottomRightRadius: topRightRadius
    color: selected ? root.pal.accent : segHover.hovered ? Qt.rgba(root.pal.surface.r, root.pal.surface.g, root.pal.surface.b, 0.78) : root.pal.glass
    Behavior on color {
        enabled: MusicStyle.animate
        ColorAnimation { duration: MusicStyle.motionFast.duration }
    }
    Accessible.role: Accessible.RadioButton
    Accessible.checked: selected
    Accessible.name: label
    Row {
        id: segRow
        anchors.centerIn: parent
        spacing: MusicStyle.gapSmall
        MusicIcon {
            anchors.verticalCenter: parent.verticalCenter
            symbol: root.symbol
            size: MusicStyle.iconSmall
            color: root.selected ? root.pal.accentInk : root.pal.ink
        }
        MusicText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            color: root.selected ? root.pal.accentInk : root.pal.ink
            font.pixelSize: MusicStyle.textBodySize + 1
            font.weight: Font.DemiBold
        }
    }
    HoverHandler { id: segHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: root.activated() }
}
