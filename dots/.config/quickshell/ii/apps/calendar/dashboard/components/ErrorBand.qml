import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/** A short error line inside a card with a Retry button; never a full error screen. */
Rectangle {
    id: root

    property string text: ""
    signal retryRequested()

    implicitHeight: 44
    radius: DashboardStyle.radiusRow
    color: DashboardStyle.hst

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 4
        spacing: 8

        MaterialSymbol {
            text: "error"
            iconSize: 18
            color: DashboardStyle.er
        }

        DText {
            Layout.fillWidth: true
            text: root.text
            size: DashboardStyle.metaSize
            weight: DashboardStyle.weightMedium
            color: DashboardStyle.er
        }

        DButton {
            variant: "custom"
            fg: DashboardStyle.tx
            implicitHeight: 36
            label: Translation.tr("Try again")
            fontSize: DashboardStyle.metaSize
            leftPad: 14
            rightPad: 14
            onClicked: root.retryRequested()
        }
    }
}
