pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * A Kanban card coloured by its column (To do l2 · Doing sc · Review tc ·
 * Done l2); selected or dragged it turns pc. `full` is the board's card
 * (labels, progress "3/5", subtasks of the selected card, rich metadata);
 * otherwise the overview's mini card.
 */
RippleButton {
    id: card

    required property var task
    required property var dash
    property bool full: false
    property bool selected: false
    property bool dragging: false
    readonly property var info: card.dash.cardInfo(card.task, card.full)
    readonly property bool accent: card.selected || card.dragging
    readonly property var colors: card.accent ? [DashboardStyle.pc, DashboardStyle.onpc] : DashboardStyle.columnColors(card.task.status)
    readonly property color fg: card.colors[1]
    readonly property var subtasks: card.task.subtasks ?? []
    readonly property int subtasksDone: card.subtasks.filter(step => step.done).length

    signal openRequested(string taskId)
    signal dragStarted(var card)
    signal dragMoved(point scenePos)
    signal dragEnded(point scenePos)

    implicitHeight: column.implicitHeight + (card.full ? 28 : 24)
    buttonRadius: DashboardStyle.radiusInner
    toggled: card.selected
    colBackground: card.colors[0]
    colBackgroundHover: Qt.tint(card.colors[0], DashboardStyle.tint(card.fg, 6))
    colBackgroundToggled: card.colors[0]
    colBackgroundToggledHover: Qt.tint(card.colors[0], DashboardStyle.tint(card.fg, 6))
    colRipple: DashboardStyle.tint(card.fg, 14)
    colRippleToggled: DashboardStyle.tint(card.fg, 18)
    focusPolicy: Qt.StrongFocus
    scale: card.dragging ? 1.02 : 1
    Accessible.role: Accessible.ListItem
    Accessible.name: card.task.content + ", " + DashboardFormat.statusName(card.task.status)
    Accessible.description: Translation.tr("Ctrl+Left and Ctrl+Right move the card between columns")
    onClicked: card.openRequested(card.task.id)

    Behavior on scale {

        enabled: !DashboardStyle.reducedMotion
        animation: DashboardStyle.motionFast.numberAnimation.createObject(this)
    }

    // Long-press-free drag: the handler takes over past the drag threshold,
    // so a plain click still reaches the button.
    DragHandler {
        id: drag
        enabled: card.full
        target: null
        dragThreshold: 8
        onActiveChanged: {
            const pos = drag.centroid.scenePosition;
            if (drag.active)
                card.dragStarted(card);
            else
                card.dragEnded(Qt.point(pos.x, pos.y));
        }
        onCentroidChanged: {
            if (drag.active)
                card.dragMoved(Qt.point(drag.centroid.scenePosition.x, drag.centroid.scenePosition.y));
        }
    }

    contentItem: ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: card.full ? 14 : 12
        spacing: card.full ? 10 : 8

        Flow {
            Layout.fillWidth: true
            visible: card.info.labels.length > 0
            spacing: 6

            Repeater {
                model: card.full ? card.info.labels : card.info.labels.slice(0, 1)

                Rectangle {
                    required property string modelData
                    implicitHeight: card.full ? 24 : 22
                    implicitWidth: labelText.implicitWidth + (card.full ? 18 : 16)
                    radius: height / 2
                    color: DashboardStyle.tint(card.fg, 12)

                    DText {
                        id: labelText
                        anchors.centerIn: parent
                        text: parent.modelData
                        size: DashboardStyle.smallSize
                        weight: DashboardStyle.weightBold
                        color: card.fg
                        elide: Text.ElideNone
                    }
                }
            }
        }

        DText {
            Layout.fillWidth: true
            text: card.task.content
            size: card.full ? 16 : 14
            lineHeightPx: card.full ? 21 : 18
            weight: DashboardStyle.weightTitle
            color: card.fg
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        // Subtasks, only on the selected card.
        ColumnLayout {
            Layout.fillWidth: true
            visible: card.full && card.selected && card.subtasks.length > 0
            spacing: 6

            Repeater {
                model: card.selected ? card.subtasks : []

                RowLayout {
                    id: step
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    spacing: 8
                    opacity: step.modelData.done ? 0.75 : 1

                    Rectangle {
                        implicitWidth: 18
                        implicitHeight: 18
                        radius: 9
                        color: step.modelData.done ? card.fg : DashboardStyle.tint(card.fg, 22)

                        MaterialSymbol {
                            anchors.centerIn: parent
                            visible: step.modelData.done
                            text: "check"
                            iconSize: 14
                            color: card.colors[0]
                        }

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: card.dash.toggleSubtask(card.task.id, step.index)
                        }
                    }

                    DText {
                        Layout.fillWidth: true
                        text: step.modelData.text
                        size: DashboardStyle.metaSize
                        weight: DashboardStyle.weightMedium
                        color: card.fg
                        font.strikeout: step.modelData.done
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: card.full ? (card.subtasks.length > 0 || card.task.status === "done") : true
            spacing: 5

            RowLayout {
                Layout.fillWidth: true
                visible: card.full && card.subtasks.length > 0

                DText {
                    Layout.fillWidth: true
                    text: Translation.tr("Progress")
                    size: DashboardStyle.smallSize
                    weight: DashboardStyle.weightBold
                    color: card.fg
                }

                DText {
                    text: card.subtasksDone + "/" + card.subtasks.length
                    size: DashboardStyle.smallSize
                    weight: DashboardStyle.weightBold
                    color: card.fg
                    elide: Text.ElideNone
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 6
                radius: 3
                color: DashboardStyle.tint(card.fg, card.full ? 16 : 14)

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, card.info.progress))
                    height: parent.height
                    radius: 3
                    color: card.fg
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            visible: card.info.meta.length > 0
            spacing: card.full ? 10 : 8
            opacity: 0.85

            Repeater {
                model: card.info.meta

                MetaItem {
                    required property var modelData
                    symbol: modelData.icon
                    text: modelData.text
                    weight: DashboardStyle.weightSemi
                    maxTextWidth: card.full ? 180 : 90
                    color: modelData.error && !card.accent ? DashboardStyle.er : card.fg
                }
            }
        }
    }
}
