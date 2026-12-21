pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.modes

Item {
    required property var host
    id: modeItem
    readonly property real preferredWidth: host.diameter
    readonly property var mode: Modes.activeMode
    readonly property string colorKey: modeItem.mode?.color ?? ""
    readonly property real shapeSize: Math.max(16, host.diameter - 8)
    readonly property var heroItems: [shape]

    MaterialShape {
        id: shape
        anchors.centerIn: parent
        implicitWidth: modeItem.shapeSize
        implicitHeight: modeItem.shapeSize
        shapeString: (modeItem.mode && modeItem.mode.shape) ? modeItem.mode.shape : "Cookie12Sided"
        color: ModeUi.container(modeItem.colorKey)

        MaterialSymbol {
            anchors.centerIn: parent
            text: modeItem.mode?.icon ?? "tune"
            iconSize: Math.round(shape.implicitHeight * 0.52)
            fill: 1
            color: ModeUi.onContainer(modeItem.colorKey)
        }
    }
}
