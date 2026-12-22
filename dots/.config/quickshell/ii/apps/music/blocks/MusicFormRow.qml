import QtQuick
import QtQuick.Layouts
import qs.music

// Form row (§7.3): min 76, l2 (on: sc), group radii 23/6, leading 40 shape, title + text,
// trailing control slot.
Rectangle {
    id: root
    property string symbol: ""
    property string title: ""
    property string description: ""
    property bool on: false
    property bool first: true
    property bool last: true
    default property alias trailing: trail.data

    implicitHeight: Math.max(MusicStyle.formRowMinHeight, row.implicitHeight + MusicStyle.formRowPad * 2)
    topLeftRadius: first ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
    topRightRadius: topLeftRadius
    bottomLeftRadius: last ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
    bottomRightRadius: bottomLeftRadius
    color: on ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.leftMargin: MusicStyle.formRowPad
        anchors.rightMargin: MusicStyle.formRowPad
        spacing: MusicStyle.formRowPad
        MusicShapeIcon {
            visible: root.symbol.length > 0
            size: MusicStyle.formRowShape
            iconSize: MusicStyle.iconSmall
            shape: root.on ? "Cookie9Sided" : "Circle"
            symbol: root.symbol
            backgroundColor: root.on ? MusicStyle.colOnSecondaryContainer : MusicStyle.colSurfaceHighest
            iconColor: root.on ? MusicStyle.colSecondaryContainer : MusicStyle.colSubtext
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            MusicText {
                Layout.fillWidth: true
                text: root.title
                wrapMode: Text.Wrap
                color: root.on ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textLabelWeight
            }
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.description
                wrapMode: Text.Wrap
                color: root.on ? MusicStyle.colOnSecondaryContainer : MusicStyle.colSubtext
                opacity: root.on ? 0.85 : 1
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
        RowLayout {
            id: trail
            Layout.fillWidth: false
            spacing: MusicStyle.gapSmall
        }
    }
}
