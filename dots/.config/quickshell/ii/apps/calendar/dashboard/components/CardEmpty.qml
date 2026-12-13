import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/** Empty state inside a card: shape 72 + icon 34, title 18/650, text 13, tonal action. */
Item {
    id: root

    property var shape: MaterialShape.Shape.Circle
    property string symbol: ""
    property string title: ""
    property string body: ""
    property string actionLabel: ""
    property string actionSymbol: "add"
    signal actionTriggered()

    implicitHeight: column.implicitHeight

    ColumnLayout {
        id: column
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 360)
        spacing: 10

        ShapeIcon {
            Layout.alignment: Qt.AlignHCenter
            size: 72
            shape: root.shape
            color: DashboardStyle.sc
            symbol: root.symbol
            iconSize: 34
            iconColor: DashboardStyle.onsc
        }

        DText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: root.title
            size: DashboardStyle.cardTitleSize
            lineHeightPx: DashboardStyle.cardTitleLine
            weight: DashboardStyle.weightTitle
            wrapMode: Text.Wrap
        }

        DText {
            Layout.fillWidth: true
            visible: text.length > 0
            horizontalAlignment: Text.AlignHCenter
            text: root.body
            size: DashboardStyle.metaSize
            lineHeightPx: 18
            color: DashboardStyle.sub
            wrapMode: Text.Wrap
            elide: Text.ElideNone
        }

        DButton {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            visible: root.actionLabel.length > 0
            variant: "tonal"
            symbol: root.actionSymbol
            label: root.actionLabel
            onClicked: root.actionTriggered()
        }
    }
}
