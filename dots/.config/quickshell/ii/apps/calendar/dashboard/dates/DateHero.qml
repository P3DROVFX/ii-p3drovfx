pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * The selected date on primary container: who or what it is, the days left in
 * the widest cut of the font, and a field of dots, one per week still to go.
 */
Rectangle {
    id: root

    required property var host
    property var item: null             // { entry, date, days, years }
    readonly property var dash: root.host.dash
    readonly property bool empty: root.item === null
    readonly property bool holiday: root.item?.entry.kind === "holiday"
    readonly property var contact: root.empty ? null : SpecialDates.contactOf(root.item.entry)
    readonly property string number: PhoneContactsService.phoneOf(root.contact)
    readonly property color fg: root.empty ? DashboardStyle.tx : DashboardStyle.onpc

    radius: DashboardStyle.radiusCard
    color: root.empty ? DashboardStyle.l1 : DashboardStyle.pc
    clip: true
    implicitHeight: column.implicitHeight + DashboardStyle.heroPadding * 2

    MaterialShape {
        visible: !root.empty
        x: root.width - width - 20
        y: 20
        width: 210
        height: 210
        implicitSize: 210
        shape: DashboardStyle.shapeDate(root.item?.entry.kind ?? "birthday")
        color: DashboardStyle.tint(DashboardStyle.onpc, 8)
        enabled: false
    }

    CardEmpty {
        anchors.fill: parent
        visible: root.empty
        shape: DashboardStyle.shapeDate("birthday")
        symbol: "cake"
        title: Translation.tr("No dates yet")
        body: Translation.tr("Birthdays, anniversaries and countdowns, linked to your phone's contacts.")
        actionLabel: Translation.tr("New date")
        onActionTriggered: root.host.openSheet("date", { mode: "new" })
    }

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: DashboardStyle.heroPadding
        visible: !root.empty
        spacing: 6

        Loader {
            active: !root.empty
            sourceComponent: DateBadge {
                size: 96
                entry: root.item.entry
                dash: root.dash
                color: DashboardStyle.onpc
                iconColor: DashboardStyle.pc
            }
        }

        Item {
            Layout.fillHeight: true
            Layout.minimumHeight: 12
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: -4
            Layout.bottomMargin: -14
            text: root.empty ? "" : root.item.days === 0 ? Translation.tr("Today") : String(root.item.days)
            color: root.fg
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 48
            font.family: Appearance.font.family.main
            font.pixelSize: 112
            font.variableAxes: ({ "wght": 900, "wdth": 151, "ROND": 100 })
        }

        DText {
            visible: (root.item?.days ?? 0) > 0
            text: root.item?.days === 1 ? Translation.tr("day to go") : Translation.tr("days to go")
            size: DashboardStyle.bodySize
            weight: DashboardStyle.weightSemi
            color: root.fg
            opacity: 0.8
        }

        DText {
            Layout.fillWidth: true
            Layout.topMargin: 10
            text: root.empty ? "" : root.dash.dateLabel(root.item)
            size: 28
            lineHeightPx: 32
            weight: DashboardStyle.weightTitle
            color: root.fg
            wrapMode: Text.Wrap
            maximumLineCount: 3
        }

        DText {
            Layout.fillWidth: true
            text: root.empty ? "" : DashboardFormat.longDay(root.item.date) + " · " + root.dash.dateKindName(root.item.entry.kind)
            size: 14
            weight: DashboardStyle.weightMedium
            color: root.fg
            opacity: 0.8
            wrapMode: Text.Wrap
            maximumLineCount: 2
        }

        DText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.item?.entry.notes ?? ""
            size: 14
            lineHeightPx: 19
            color: root.fg
            wrapMode: Text.Wrap
            maximumLineCount: 4
        }

        // One dot per week left.
        Flow {
            Layout.fillWidth: true
            Layout.topMargin: 10
            visible: (root.item?.days ?? 0) > 0
            spacing: 5

            Repeater {
                model: root.empty ? 0 : Math.min(53, Math.ceil(root.item.days / 7))

                Rectangle {
                    required property int index
                    width: 12
                    height: 12
                    radius: 6
                    color: index === 0 ? DashboardStyle.onpc : DashboardStyle.tint(DashboardStyle.onpc, 24)
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 14
            visible: !root.holiday
            spacing: 8

            DButton {
                Layout.fillWidth: true
                implicitHeight: 52
                variant: "custom"
                bg: DashboardStyle.onpc
                fg: DashboardStyle.pc
                symbol: root.number.length > 0 ? "call" : "edit"
                iconFill: 1
                fontSize: 16
                label: root.number.length > 0 ? Translation.tr("Call") : Translation.tr("Edit")
                onClicked: root.number.length > 0 ? PhoneContactsService.openDialer(root.number)
                    : root.host.openSheet("date", { mode: "edit", dateId: root.item.entry.id })
            }

            IconButton {
                visible: root.number.length > 0
                size: 52
                symbol: "chat"
                bg: DashboardStyle.tint(DashboardStyle.onpc, 14)
                fg: DashboardStyle.onpc
                tooltip: Translation.tr("Message")
                onClicked: PhoneContactsService.composeSms(root.number)
            }

            IconButton {
                visible: root.number.length > 0
                size: 52
                symbol: "edit"
                bg: DashboardStyle.tint(DashboardStyle.onpc, 14)
                fg: DashboardStyle.onpc
                tooltip: Translation.tr("Edit")
                onClicked: root.host.openSheet("date", { mode: "edit", dateId: root.item.entry.id })
            }
        }
    }
}
