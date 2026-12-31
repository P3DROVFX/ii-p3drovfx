import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.monitor
import qs.monitor.components

/// Says one thing in the middle of the space it is given: a shape, a title, a line, and what can be done.
ColumnLayout {
    id: root
    property string icon: ""
    property int shape: MaterialShape.Shape.Cookie9Sided
    property string tone: "secondary"
    property string title: ""
    property string body: ""
    property real shapeSize: 136
    property real titleSize: 24
    property real textWidth: 460
    default property alias actions: row.data

    spacing: 14

    ShapeIcon {
        Layout.alignment: Qt.AlignHCenter
        size: root.shapeSize
        iconSize: Math.round(root.shapeSize * 0.44)
        text: root.icon
        shape: root.shape
        tone: root.tone
    }
    MText {
        Layout.fillWidth: true
        Layout.maximumWidth: root.textWidth
        Layout.alignment: Qt.AlignHCenter
        visible: root.title !== ""
        horizontalAlignment: Text.AlignHCenter
        text: root.title
        size: root.titleSize
        leading: Math.round(root.titleSize * 1.14)
        wrapMode: Text.Wrap
        maximumLineCount: 3
        axes: root.titleSize >= 30 ? MonitorStyle.axesWide : MonitorStyle.axesStrong
    }
    MText {
        Layout.fillWidth: true
        Layout.maximumWidth: root.textWidth
        Layout.alignment: Qt.AlignHCenter
        visible: root.body !== ""
        horizontalAlignment: Text.AlignHCenter
        text: root.body
        size: 15
        leading: 22
        wrapMode: Text.Wrap
        color: MonitorStyle.sub
    }
    Flow {
        id: row
        readonly property real natural: {
            let w = -row.spacing;
            for (const c of row.visibleChildren)
                w += c.width + row.spacing;
            return w;
        }
        Layout.alignment: Qt.AlignHCenter
        Layout.maximumWidth: root.width
        Layout.preferredWidth: Math.min(root.width, row.natural)
        visible: row.visibleChildren.length > 0
        spacing: 8
    }
}
