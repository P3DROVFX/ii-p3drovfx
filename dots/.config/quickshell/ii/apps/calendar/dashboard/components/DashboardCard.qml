import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * A bento card: colLayer1, radius 32, padding 20, gap 14. The header is a
 * CardHeader; content goes in the default slot and is clipped to the card.
 */
Rectangle {
    id: root

    property alias header: header
    property alias shape: header.shape
    property alias icon: header.icon
    property alias title: header.title
    property alias subtitle: header.subtitle
    property alias showOpen: header.showOpen
    property alias openTooltip: header.openTooltip
    property alias headerExtra: header.extra
    property real contentGap: DashboardStyle.cardGap
    default property alias content: body.data
    // Error band (study.json unreadable, khal failed): text + Retry.
    property string errorText: ""

    signal openRequested()
    signal retryRequested()

    radius: DashboardStyle.radiusCard
    color: DashboardStyle.l1
    clip: true
    implicitHeight: column.implicitHeight + DashboardStyle.cardPadding * 2

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: DashboardStyle.cardPadding
        spacing: root.contentGap

        CardHeader {
            id: header
            Layout.fillWidth: true
            onOpenRequested: root.openRequested()
        }

        ErrorBand {
            Layout.fillWidth: true
            visible: root.errorText.length > 0
            text: root.errorText
            onRetryRequested: root.retryRequested()
        }

        Item {
            id: body
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: childrenRect.height
        }
    }
}
