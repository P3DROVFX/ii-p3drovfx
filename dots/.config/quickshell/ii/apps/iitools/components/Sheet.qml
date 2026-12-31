import QtQuick
import QtQuick.Layouts
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// The panel at the side: details and options, never a place of its own.
Rectangle {
    id: root
    property string title: ""
    property string line: ""
    /// Something pinned under what scrolls, e.g. the sheet's one action.
    property alias footer: foot.data
    property alias actions: buttons.data
    property alias spacing: body.spacing
    property alias scroller: body
    default property alias items: body.items

    radius: MonitorStyle.radiusCard
    color: MonitorStyle.hi
    clip: true
    focus: true
    Keys.onEscapePressed: ToolsStore.sheet = ""

    RowLayout {
        id: head
        x: 22
        y: 20
        width: parent.width - 36
        spacing: 8
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            MText {
                Layout.fillWidth: true
                text: root.title
                size: 22
                leading: 26
                axes: MonitorStyle.axesStrong
            }
            MText {
                Layout.fillWidth: true
                visible: root.line !== ""
                text: root.line
                size: 13
                leading: 18
                tabular: false
                color: MonitorStyle.sub
            }
        }
        Row {
            id: buttons
            Layout.alignment: Qt.AlignTop
        }
        RoundButton {
            Layout.alignment: Qt.AlignTop
            quiet: true
            icon: "close"
            text: Translation.tr("Close panel")
            onClicked: ToolsStore.sheet = ""
        }
    }
    Scroller {
        id: body
        anchors {
            top: head.bottom; topMargin: 16
            left: parent.left; leftMargin: 16
            right: parent.right; rightMargin: 16
            bottom: foot.top; bottomMargin: foot.children.length ? 10 : 0
        }
        spacing: 12
        end: 20
    }
    Item {
        id: foot
        x: 16
        width: parent.width - 32
        height: children.length ? childrenRect.height : 0
        anchors.bottom: parent.bottom
        anchors.bottomMargin: children.length ? 16 : 0
    }
}
