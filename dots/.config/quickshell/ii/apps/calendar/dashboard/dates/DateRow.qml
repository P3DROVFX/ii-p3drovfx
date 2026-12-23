import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * One coming date (62 high, grouped corners): badge, what it is, the day it
 * falls on, and how far it is. The selected one, the hero's, is on pc.
 */
RippleButton {
    id: row

    required property var item          // { entry, date, days, years }
    required property var host
    property int position: 0
    property int count: 1
    property bool selected: false
    property bool compact: false
    readonly property var dash: row.host.dash
    readonly property bool holiday: row.item.entry.kind === "holiday"
    readonly property bool near: row.item.days <= 7
    readonly property color fg: row.selected ? DashboardStyle.onpc : DashboardStyle.tx
    signal selectRequested()

    function edit(): void {
        if (!row.holiday)
            row.host.openSheet("date", { mode: "edit", dateId: row.item.entry.id });
    }

    Layout.fillWidth: true
    implicitHeight: row.compact ? DashboardStyle.taskRowHeight : 62
    topLeftRadius: row.position === 0 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
    topRightRadius: topLeftRadius
    bottomLeftRadius: row.position === row.count - 1 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
    bottomRightRadius: bottomLeftRadius
    toggled: row.selected
    colBackground: row.compact ? DashboardStyle.l2 : DashboardStyle.l1
    colBackgroundHover: row.compact ? DashboardStyle.l2Hover : DashboardStyle.l1Hover
    colBackgroundToggled: DashboardStyle.pc
    colBackgroundToggledHover: DashboardStyle.pcHover
    colRipple: DashboardStyle.l1Active
    Accessible.name: row.dash.dateLabel(row.item) + ", " + row.dash.daysAway(row.item.days)
    onClicked: row.selectRequested()
    onDoubleClicked: row.edit()
    altAction: () => {
        if (row.holiday)
            return;
        row.host.menu.openAtItem(row, [[
            { icon: "edit", label: Translation.tr("Edit"), onClick: () => row.edit() },
            { icon: "calendar_month", label: Translation.tr("Show in calendar"), onClick: () => row.host.calendarRequested("openDate", { date: Qt.formatDate(row.item.date, "yyyy-MM-dd") }) }
        ]], { align: "right", width: 220 });
    }

    padding: 0
    contentItem: RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 14
        spacing: 12

        DateBadge {
            size: row.compact ? 36 : 42
            entry: row.item.entry
            dash: row.dash
            color: row.selected ? DashboardStyle.onpc : row.holiday ? DashboardStyle.hst : DashboardStyle.tc
            iconColor: row.selected ? DashboardStyle.pc : row.holiday ? DashboardStyle.sub : DashboardStyle.ontc
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            DText {
                Layout.fillWidth: true
                text: row.dash.dateLabel(row.item)
                size: row.compact ? 14 : DashboardStyle.bodySize
                lineHeightPx: 20
                weight: DashboardStyle.weightTitle
                color: row.fg
            }

            DText {
                Layout.fillWidth: true
                text: DashboardFormat.capitalize(DashboardFormat.shortDay(row.item.date)) + " · " + row.dash.dateKindName(row.item.entry.kind)
                size: row.compact ? DashboardStyle.smallSize : DashboardStyle.metaSize
                lineHeightPx: 17
                color: row.selected ? DashboardStyle.onpc : DashboardStyle.sub
            }
        }

        Rectangle {
            Layout.fillWidth: false
            implicitHeight: 28
            implicitWidth: away.implicitWidth + 20
            radius: 14
            color: row.near && !row.selected ? DashboardStyle.p : "transparent"

            DText {
                id: away
                anchors.centerIn: parent
                text: row.dash.daysAway(row.item.days)
                size: DashboardStyle.metaSize
                weight: DashboardStyle.weightBold
                color: row.selected ? DashboardStyle.onpc : row.near ? DashboardStyle.onp : DashboardStyle.sub
                elide: Text.ElideNone
            }
        }
    }
}
