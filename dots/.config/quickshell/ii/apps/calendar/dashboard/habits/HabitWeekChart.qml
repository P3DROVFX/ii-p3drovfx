pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import "../DashboardLogic.js" as Logic

/** Habits › "This week": one bar per day, done over scheduled; today on pc. */
DashboardCard {
    id: card

    required property var host
    property var habits: []
    readonly property var dash: card.host.dash
    readonly property var week: Logic.weekCheckins(card.habits, Logic.weekStart(card.dash.today, card.dash.firstDay), card.dash.today)

    shape: MaterialShape.Shape.Cookie9Sided
    icon: "insights"
    title: Translation.tr("This week")
    subtitle: card.week.total === 0 ? Translation.tr("Nothing scheduled yet")
        : Translation.tr("%1 of %2 check-ins so far · %3%").arg(card.week.done).arg(card.week.total).arg(Math.round(card.week.done * 100 / card.week.total))
    showOpen: false
    contentGap: 12

    RowLayout {
        width: parent.width
        spacing: 10

        Repeater {
            model: card.week.perDay

            ColumnLayout {
                id: day
                required property var modelData
                required property int index
                readonly property var date: Logic.parseDateKey(day.modelData.key)
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                spacing: 6
                Accessible.role: Accessible.StaticText
                Accessible.name: DashboardFormat.weekdayShort(day.date) + ": " + day.modelData.done + "/" + day.modelData.total

                DText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredHeight: 16
                    text: day.modelData.future || day.modelData.total === 0 ? "" : day.modelData.done + "/" + day.modelData.total
                    size: 12
                    weight: DashboardStyle.weightBold
                    color: DashboardStyle.sub
                    elide: Text.ElideNone
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 72
                    radius: 12
                    color: DashboardStyle.l2

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: day.modelData.total > 0 ? parent.height * day.modelData.done / day.modelData.total : 0
                        radius: 12
                        color: day.modelData.today ? DashboardStyle.pc : DashboardStyle.p

                        Behavior on height {

                            enabled: !DashboardStyle.reducedMotion
                            animation: DashboardStyle.motionMove.numberAnimation.createObject(this)
                        }
                    }
                }

                DText {
                    Layout.alignment: Qt.AlignHCenter
                    text: day.modelData.today ? Translation.tr("Today") : DashboardFormat.weekdayNarrow(day.date)
                    size: 13
                    weight: day.modelData.today ? 800 : DashboardStyle.weightSemi
                    color: day.modelData.today ? DashboardStyle.tx : DashboardStyle.sub
                    elide: Text.ElideNone
                }
            }
        }
    }
}
