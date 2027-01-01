import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.gallery
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// The panel at the side: details and options, never a place of its own.
ClippingRectangle {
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
    contentUnderBorder: true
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
    ClippingRectangle {
        id: scrollMask
        anchors {
            top: head.bottom; topMargin: 14
            left: parent.left; leftMargin: 16
            right: parent.right; rightMargin: 16
            bottom: foot.top; bottomMargin: foot.children.length ? 10 : 12
        }
        radius: 20
        color: "transparent"
        contentUnderBorder: true

        Scroller {
            id: body
            anchors.fill: parent
            spacing: 12
            end: 20
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && (contentY > 1 || contentY + height < contentHeight - 1)
            layer.effect: EdgeFadeMask {
                readonly property real h: Math.max(1, body.height)
                startClear: 0
                startSolid: body.contentY > 1 ? Math.min(0.08, 20 / h) : 0
                endSolid: body.contentY + body.height < body.contentHeight - 1 ? Math.max(0.90, 1 - 24 / h) : 1
                endClear: 1
            }
        }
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
