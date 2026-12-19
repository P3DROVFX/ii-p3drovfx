import QtQuick
import qs.modules.common.widgets
import qs.music

Item {
    id: root

    property string symbol: ""
    property string shape: "Cookie9Sided"
    property real size: MusicStyle.sheetHeaderShape
    property real iconSize: Math.round(root.size / 2)
    property color backgroundColor: MusicStyle.colPrimaryContainer
    property color iconColor: MusicStyle.colOnPrimaryContainer

    implicitWidth: root.size
    implicitHeight: root.size
    width: root.size
    height: root.size

    MaterialShape {
        id: shapeBg
        anchors.fill: parent
        implicitSize: root.size
        shape: shapeBg.getShape(root.shape)
        color: root.backgroundColor
        animation: MusicStyle.animate ? MusicStyle.motionSmall.numberAnimation.createObject(this) : null
    }

    MusicIcon {
        anchors.centerIn: parent
        visible: root.symbol.length > 0
        symbol: root.symbol
        size: root.iconSize
        color: root.iconColor
    }
}
