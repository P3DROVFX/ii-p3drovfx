pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links

/**
 * A task in Tasks › List (TasksList.png): check, title, link pills, due
 * (118, right-aligned) and space (92). Selected = sc. On hover the row
 * actions slide in from the right: link an event, start focus, more.
 */
RippleButton {
    id: row

    required property var task
    required property var host
    property int position: 0
    property int count: 1
    property bool selected: false
    readonly property var dash: row.host.dash
    readonly property var refs: StudyService.linksOf({ type: "task", id: row.task.id }).filter(ref => ref.type !== "space").slice(0, 2)
    readonly property var space: row.task.spaceId ? StudyService.spaceById(row.task.spaceId) : null
    readonly property real topR: row.position === 0 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
    readonly property real bottomR: row.position === row.count - 1 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
    readonly property color fg: row.selected ? DashboardStyle.onsc : DashboardStyle.tx
    readonly property bool showActions: (hover.hovered || row.activeFocus) && !row.selected

    implicitHeight: 56
    topLeftRadius: row.topR
    topRightRadius: row.topR
    bottomLeftRadius: row.bottomR
    bottomRightRadius: row.bottomR
    toggled: row.selected
    colBackground: DashboardStyle.l2
    colBackgroundHover: DashboardStyle.l2Hover
    colBackgroundToggled: DashboardStyle.sc
    colBackgroundToggledHover: DashboardStyle.scHover
    colRipple: DashboardStyle.l2Active
    colRippleToggled: DashboardStyle.scActive
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.ListItem
    Accessible.name: row.task.content + (row.task.done ? ", " + Translation.tr("Done") : "") + (dueText.text ? ", " + dueText.text : "")
    onClicked: row.host.openSheet("task", { taskId: row.task.id })
    Keys.onPressed: event => {
        if (event.modifiers !== Qt.NoModifier)
            return;
        if (event.key === Qt.Key_Space) {
            row.dash.toggleDone(row.task.id);
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            row.host.openSheet("task", { taskId: row.task.id });
            event.accepted = true;
        }
    }

    HoverHandler {
        id: hover
    }

    contentItem: RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.rightMargin: 14
        spacing: 8

        RippleButton {
            id: check
            implicitWidth: 44
            implicitHeight: 44
            buttonRadius: 22
            colBackground: "transparent"
            colBackgroundHover: DashboardStyle.tint(row.fg, 8)
            colRipple: DashboardStyle.tint(DashboardStyle.p, 20)
            Accessible.role: Accessible.CheckBox
            Accessible.checked: row.task.done
            Accessible.name: (row.task.done ? Translation.tr("Reopen") : Translation.tr("Complete")) + " " + row.task.content
            onClicked: row.dash.toggleDone(row.task.id)

            // The content lays itself out over the whole control (Button pads 8 px by default).
            padding: 0
            contentItem: Item {
                Rectangle {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    radius: 12
                    color: row.task.done ? DashboardStyle.p : row.selected ? DashboardStyle.tint(DashboardStyle.onsc, 22) : DashboardStyle.hst

                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: row.task.done
                        text: "check"
                        iconSize: 18
                        color: DashboardStyle.onp
                    }
                }
            }
        }

        DText {
            Layout.fillWidth: true
            text: row.task.content
            size: DashboardStyle.bodySize
            weight: DashboardStyle.weightSemi
            color: row.task.done ? DashboardStyle.sub : row.fg
            font.strikeout: row.task.done
        }

        // Link pills, replaced by the actions on hover.
        Item {
            implicitWidth: Math.max(pills.implicitWidth, actions.implicitWidth)
            implicitHeight: 44

            Row {
                id: pills
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                opacity: row.showActions ? 0 : 1
                Behavior on opacity {
                    animation: DashboardStyle.motionFast.numberAnimation.createObject(this)
                }

                Repeater {
                    model: row.refs

                    Pill {
                        required property var modelData
                        readonly property var info: LinkResolver.resolve(modelData)
                        pillHeight: 26
                        iconSize: 15
                        fontSize: DashboardStyle.smallSize
                        fontWeight: DashboardStyle.weightBold
                        maxLabelWidth: 140
                        symbol: info.icon
                        label: modelData.type === "event" && info.event ? info.title.split(" ")[0] + " " + DashboardFormat.time(info.event.startDate) : info.title
                        bg: modelData.type === "event" ? DashboardStyle.sc : DashboardStyle.l1
                        fg: modelData.type === "event" ? DashboardStyle.onsc : DashboardStyle.tx
                    }
                }

                DText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.selected
                    text: Translation.tr("Editing")
                    size: DashboardStyle.smallSize
                    weight: DashboardStyle.weightBold
                    color: DashboardStyle.onsc
                }
            }

            Row {
                id: actions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                visible: opacity > 0
                opacity: row.showActions ? 1 : 0
                transform: Translate {
                    x: row.showActions ? 0 : 16
                    Behavior on x {
                        enabled: !DashboardStyle.reducedMotion
                        animation: DashboardStyle.motionFast.numberAnimation.createObject(this)
                    }
                }
                Behavior on opacity {
                    animation: DashboardStyle.motionFast.numberAnimation.createObject(this)
                }

                IconButton {
                    size: 40
                    iconSize: 20
                    symbol: "event"
                    tooltip: Translation.tr("Link event")
                    onClicked: row.host.openLinkPicker({ source: { type: "task", id: row.task.id }, sourceTitle: row.task.content, typeFilter: "event" })
                }

                IconButton {
                    size: 40
                    iconSize: 20
                    symbol: "timer"
                    tooltip: Translation.tr("Start focus")
                    onClicked: row.host.startFocus(row.task.content, row.task.focus?.durationMin ?? 50, { type: "task", id: row.task.id })
                }

                IconButton {
                    size: 40
                    iconSize: 20
                    symbol: "more_vert"
                    tooltip: Translation.tr("More")
                    onClicked: row.host.taskMenu(row.task, this)
                }
            }
        }

        DText {
            id: dueText
            Layout.preferredWidth: 118
            horizontalAlignment: Text.AlignRight
            text: row.task.due ? (row.task.overdue ? DashboardFormat.relativeDay(row.task.due, row.dash.now)
                : DashboardFormat.relativeDay(row.task.due, row.dash.now) + (row.task.hasTime ? " · " + DashboardFormat.time(row.task.due) : ""))
                : Translation.tr("No date")
            size: DashboardStyle.metaSize
            weight: DashboardStyle.weightBold
            color: row.task.overdue ? DashboardStyle.er : row.task.dueKey === row.dash.todayKey && row.task.hasTime ? row.fg : DashboardStyle.sub
        }

        DText {
            Layout.preferredWidth: 92
            text: row.space?.name ?? ""
            size: DashboardStyle.metaSize
            weight: DashboardStyle.weightSemi
            color: row.fg
            opacity: 0.8
        }
    }
}
