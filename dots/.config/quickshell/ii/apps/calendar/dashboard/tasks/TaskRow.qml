pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * One task: check button, title, metadata line. Used by the Tasks card, the
 * List and the By date views. Corners follow its place in the group.
 * Space/Enter toggles done when the row has keyboard focus.
 */
RippleButton {
    id: row

    required property var task
    required property var dash
    property int position: 0
    property int count: 1
    property color surface: DashboardStyle.l2
    property int metaLimit: 2
    property bool selected: false

    signal openRequested(string taskId)

    readonly property var metaItems: row.dash.taskMetaItems(row.task, row.metaLimit)
    readonly property real topRadius: row.position === 0 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner
    readonly property real bottomRadius: row.position === row.count - 1 ? DashboardStyle.radiusGroupOuter : DashboardStyle.radiusGroupInner

    implicitHeight: Math.max(DashboardStyle.taskRowHeight, body.implicitHeight + 4)
    topLeftRadius: row.topRadius
    topRightRadius: row.topRadius
    bottomLeftRadius: row.bottomRadius
    bottomRightRadius: row.bottomRadius
    toggled: row.selected
    colBackground: row.surface
    colBackgroundHover: Qt.tint(row.surface, DashboardStyle.tint(DashboardStyle.tx, 5))
    colBackgroundToggled: DashboardStyle.sc
    colBackgroundToggledHover: DashboardStyle.scHover
    colRipple: DashboardStyle.tint(DashboardStyle.tx, 10)
    colRippleToggled: DashboardStyle.scActive
    focusPolicy: Qt.StrongFocus
    Accessible.role: Accessible.ListItem
    Accessible.name: row.task.content + (row.task.done ? ", " + Translation.tr("Done") : "") + (row.metaItems.length > 0 ? ", " + row.metaItems.map(item => item.text).join(", ") : "")
    onClicked: row.openRequested(row.task.id)
    Keys.onPressed: event => {
        if ((event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && event.modifiers === Qt.NoModifier) {
            if (event.key === Qt.Key_Space)
                row.dash.toggleDone(row.task.id);
            else
                row.openRequested(row.task.id);
            event.accepted = true;
        }
    }

    contentItem: RowLayout {
        id: body
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.rightMargin: 12
        anchors.topMargin: 2
        anchors.bottomMargin: 2
        spacing: 6

        RippleButton {
            id: check
            implicitWidth: DashboardStyle.controlHeight
            implicitHeight: DashboardStyle.controlHeight
            buttonRadius: DashboardStyle.controlHeight / 2
            colBackground: "transparent"
            colBackgroundHover: DashboardStyle.tint(DashboardStyle.tx, 8)
            colRipple: DashboardStyle.tint(DashboardStyle.p, 20)
            Accessible.role: Accessible.CheckBox
            Accessible.checkable: true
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
                    color: row.task.done ? DashboardStyle.p : DashboardStyle.hst
                    Behavior on color {
                        animation: DashboardStyle.motionFast.colorAnimation.createObject(this)
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        visible: row.task.done
                        text: "check"
                        iconSize: 18
                        color: DashboardStyle.onp
                    }
                }
            }

            StyledToolTip {
                extraVisibleCondition: check.hovered
                text: row.task.done ? Translation.tr("Reopen") : Translation.tr("Complete")
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0

            DText {
                Layout.fillWidth: true
                text: row.task.content
                size: DashboardStyle.bodySize
                lineHeightPx: 20
                weight: DashboardStyle.weightSemi
                color: row.task.done ? DashboardStyle.sub : DashboardStyle.tx
                font.strikeout: row.task.done
            }

            Row {
                Layout.fillWidth: true
                visible: row.metaItems.length > 0
                spacing: 10
                clip: true

                Repeater {
                    model: row.metaItems

                    MetaItem {
                        required property var modelData
                        symbol: modelData.icon
                        text: modelData.text
                        color: modelData.error ? DashboardStyle.er : DashboardStyle.sub
                    }
                }
            }
        }
    }
}
