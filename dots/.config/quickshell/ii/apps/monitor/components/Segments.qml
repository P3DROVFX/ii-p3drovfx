import QtQuick
import QtQuick.Layouts
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// Connected choices: the picked one is a pill and its neighbours round towards it.
RowLayout {
    id: root
    property var model: [] // [{id, label}]
    property var current
    property bool fill: false
    signal picked(var id)
    readonly property int index: root.model.findIndex(x => x.id === root.current)
    spacing: MonitorStyle.tight

    Repeater {
        model: root.model
        DynCard {
            id: seg
            required property var modelData
            required property int index
            readonly property bool on: seg.index === root.index
            Layout.fillWidth: root.fill
            Layout.fillHeight: false
            implicitHeight: 44
            implicitWidth: word.implicitWidth + 36
            radii: Shapes.rowRadii(seg.index, root.model.length, root.index)
            base: seg.on ? MonitorStyle.p : MonitorStyle.sc
            clickable: true
            label: seg.modelData.label
            onClicked: root.picked(seg.modelData.id)
            MText {
                id: word
                anchors.centerIn: parent
                text: seg.modelData.label
                size: 14
                tabular: false
                axes: MonitorStyle.axesStrong
                color: seg.on ? MonitorStyle.onp : MonitorStyle.onsc
            }
        }
    }
}
