import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * Shape 44 + icon 22, title 18/24 650, subtitle 13/18 sub, an `extra` slot for
 * chips and buttons, and the ↗ that opens the card's page.
 */
RowLayout {
    id: root

    property var shape: MaterialShape.Shape.Circle
    property string icon: ""
    property string title: ""
    property string subtitle: ""
    property bool showOpen: true
    property string openTooltip: Translation.tr("Open")
    property color shapeColor: DashboardStyle.sc
    property color iconColor: DashboardStyle.onsc
    property color openBg: DashboardStyle.l2
    default property alias extra: extraRow.data

    signal openRequested()

    spacing: 12

    ShapeIcon {
        shape: root.shape
        size: DashboardStyle.headerShape
        symbol: root.icon
        iconSize: 22
        color: root.shapeColor
        iconColor: root.iconColor
    }

    MouseArea {
        Layout.fillWidth: true
        Layout.minimumWidth: 60
        implicitHeight: titles.implicitHeight
        cursorShape: root.showOpen ? Qt.PointingHandCursor : Qt.ArrowCursor
        enabled: root.showOpen
        onClicked: root.openRequested()

        Column {
            id: titles
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter

            DText {
                width: parent.width
                text: root.title
                size: DashboardStyle.cardTitleSize
                lineHeightPx: DashboardStyle.cardTitleLine
                weight: DashboardStyle.weightTitle
            }

            DText {
                width: parent.width
                visible: text.length > 0
                text: root.subtitle
                size: DashboardStyle.metaSize
                lineHeightPx: 18
                color: DashboardStyle.sub
            }
        }
    }

    RowLayout {
        id: extraRow
        Layout.fillWidth: false
        spacing: 6
        visible: children.length > 0
    }

    IconButton {
        visible: root.showOpen
        symbol: "arrow_outward"
        bg: root.openBg
        tooltip: root.openTooltip
        onClicked: root.openRequested()
    }
}
