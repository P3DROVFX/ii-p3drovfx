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
    color: selected
        ? (segTap.pressed ? Qt.lighter(root.pal.accent, root.pal.dark ? 1.12 : 0.94)
            : segHover.hovered || activeFocus ? Qt.lighter(root.pal.accent, root.pal.dark ? 1.06 : 0.97)
            : root.pal.accent)
        : (segTap.pressed ? Qt.rgba(root.pal.surface.r, root.pal.surface.g, root.pal.surface.b, 0.88)
            : segHover.hovered || activeFocus ? Qt.rgba(root.pal.surface.r, root.pal.surface.g, root.pal.surface.b, 0.78)
            : root.pal.glass)
    opacity: segTap.pressed ? 0.92 : 1.0
    Behavior on color {
        enabled: MusicStyle.animate
        ColorAnimation { duration: MusicStyle.motionFast.duration }
    }
    Behavior on opacity {
        enabled: MusicStyle.animate
        NumberAnimation { duration: MusicStyle.motionFast.duration }
    }
    activeFocusOnTab: true
    Keys.onReturnPressed: root.activated()
    Keys.onSpacePressed: root.activated()
    Accessible.role: Accessible.RadioButton
    Accessible.checked: selected
    Accessible.name: label
    MusicFocusRing {
        target: root
        radiusValue: root.height / 2
        ringColor: root.pal.ink
    }
    Row {
        id: segRow
        anchors.centerIn: parent
        spacing: root.label.length > 0 ? MusicStyle.gapSmall : 0
        MusicIcon {
            anchors.verticalCenter: parent.verticalCenter
            symbol: root.symbol
            size: MusicStyle.iconSmall
            color: root.selected ? root.pal.accentInk : root.pal.ink
            Behavior on color {
                enabled: MusicStyle.animate
                ColorAnimation { duration: MusicStyle.motionFast.duration }
            }
        }
        MusicText {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.label.length > 0
            text: root.label
            color: root.selected ? root.pal.accentInk : root.pal.ink
            font.pixelSize: MusicStyle.textBodySize + 1
            font.weight: Font.DemiBold
            Behavior on color {
                enabled: MusicStyle.animate
                ColorAnimation { duration: MusicStyle.motionFast.duration }
            }
        }
    }
    HoverHandler { id: segHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: segTap; onTapped: root.activated() }
}
