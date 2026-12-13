import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/** "CAPTION / value" on hst, radius 12, padding 10 14. Clicking opens its editor. */
RippleButton {
    id: root

    property string caption: ""
    property string value: ""
    property color valueColor: DashboardStyle.tx

    implicitHeight: column.implicitHeight + 20
    buttonRadius: DashboardStyle.radiusField
    colBackground: DashboardStyle.hst
    colBackgroundHover: DashboardStyle.hstHover
    colRipple: DashboardStyle.hstActive
    Accessible.name: root.caption + ": " + root.value

    contentItem: ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        anchors.topMargin: 10
        anchors.bottomMargin: 10
        spacing: 2

        DText {
            Layout.fillWidth: true
            text: root.caption.toUpperCase()
            size: DashboardStyle.captionSize
            lineHeightPx: 16
            weight: DashboardStyle.weightBold
            tracking: 0.2
            color: DashboardStyle.sub
        }

        DText {
            Layout.fillWidth: true
            text: root.value
            size: DashboardStyle.bodySize
            lineHeightPx: 22
            weight: DashboardStyle.weightBold
            color: root.valueColor
        }
    }
}
