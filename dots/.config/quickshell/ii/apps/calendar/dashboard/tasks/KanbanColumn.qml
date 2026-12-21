pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * One board column: header (name 16/650, count, add), its cards in a
 * scrolling list, "More N" past 30 cards, and "+ Add card" on hover. While
 * a card is dragged over it, a dashed "Drop here" slot marks the index.
 */
Rectangle {
    id: column

    required property string columnId
    required property string title
    required property var tasks
    required property var dash
    property string selectedId: ""
    property string draggingId: ""
    property int dropIndex: -1
    property real dropHeight: 96
    property int limit: 30

    signal openRequested(string taskId)
    signal addRequested()
    signal cardDragStarted(var card)
    signal cardDragMoved(point scenePos)
    signal cardDragEnded(point scenePos)

    readonly property var shown: column.tasks.slice(0, column.limit)

    // Index the dragged card would take at a scene y.
    function indexAt(sceneY: real): int {
        const local = cards.mapFromItem(null, 0, sceneY).y;
        let index = 0;
        for (let i = 0; i < repeater.count; i++) {
            const item = repeater.itemAt(i);
            if (!item || !item.visible || item.task.id === column.draggingId)
                continue;
            if (local > item.y + item.height / 2)
                index++;
        }
        return index;
    }

    function containsScene(scenePos): bool {
        const p = column.mapFromItem(null, scenePos.x, scenePos.y);
        return p.x >= 0 && p.x <= column.width && p.y >= 0 && p.y <= column.height;
    }

    radius: DashboardStyle.radiusCard
    color: DashboardStyle.l1
    Accessible.role: Accessible.List
    Accessible.name: column.title + ", " + column.tasks.length

    HoverHandler {
        id: columnHover
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.preferredHeight: 40
            spacing: 8

            DText {
                text: column.title
                size: 16
                weight: DashboardStyle.weightTitle
                elide: Text.ElideNone
                Accessible.role: Accessible.Heading
            }

            Rectangle {
                implicitHeight: 24
                implicitWidth: Math.max(24, countText.implicitWidth + 14)
                radius: 12
                color: DashboardStyle.l2

                DText {
                    id: countText
                    anchors.centerIn: parent
                    text: String(column.tasks.length)
                    size: DashboardStyle.smallSize
                    weight: DashboardStyle.weightBold
                    color: DashboardStyle.sub
                    elide: Text.ElideNone
                }
            }

            Item {
                Layout.fillWidth: true
            }

            IconButton {
                size: 40
                iconSize: 20
                symbol: "add"
                bg: DashboardStyle.l2
                tooltip: Translation.tr("New task in %1").arg(column.title)
                onClicked: column.addRequested()
            }
        }

        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: cards.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            interactive: column.draggingId.length === 0
            clip: true

            ColumnLayout {
                id: cards
                width: flick.width
                spacing: 8

                Repeater {
                    id: repeater
                    model: column.shown

                    ColumnLayout {
                        id: slot
                        required property var modelData
                        required property int index
                        readonly property var task: slot.modelData
                        // Index among the cards that are not being dragged.
                        readonly property int place: slot.index - (column.shown.slice(0, slot.index).some(item => item.id === column.draggingId) ? 1 : 0)
                        readonly property bool lifted: slot.task.id === column.draggingId
                        Layout.fillWidth: true
                        // The lifted card stays in the tree (hiding it would end
                        // the drag); it only folds to nothing.
                        spacing: slot.lifted ? 0 : 8

                        DropSlot {
                            visible: column.dropIndex === slot.place && !slot.lifted
                            height: column.dropHeight
                        }

                        KanbanCard {
                            Layout.fillWidth: true
                            Layout.preferredHeight: slot.lifted ? 0 : implicitHeight
                            opacity: slot.lifted ? 0 : 1
                            full: true
                            task: slot.task
                            dash: column.dash
                            selected: column.selectedId === slot.task.id
                            onOpenRequested: id => column.openRequested(id)
                            onDragStarted: card => column.cardDragStarted(card)
                            onDragMoved: pos => column.cardDragMoved(pos)
                            onDragEnded: pos => column.cardDragEnded(pos)
                        }
                    }
                }

                DropSlot {
                    visible: column.dropIndex >= 0 && column.dropIndex >= column.shown.filter(item => item.id !== column.draggingId).length
                    height: column.dropHeight
                }

                RippleButton {
                    Layout.fillWidth: true
                    visible: column.tasks.length > column.limit
                    implicitHeight: 40
                    buttonRadius: 20
                    colBackground: DashboardStyle.l2
                    colBackgroundHover: DashboardStyle.l2Hover
                    colRipple: DashboardStyle.l2Active
                    onClicked: column.limit += 30

                    // The content lays itself out over the whole control (Button pads 8 px by default).
                    padding: 0
                    contentItem: Row {
                        anchors.centerIn: parent
                        spacing: 8

                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "expand_more"
                            iconSize: 20
                            color: DashboardStyle.sub
                        }

                        DText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("More %1").arg(column.tasks.length - column.limit)
                            size: 14
                            weight: DashboardStyle.weightSemi
                            color: DashboardStyle.sub
                            elide: Text.ElideNone
                        }
                    }
                }

                DButton {
                    Layout.fillWidth: true
                    variant: "dashed"
                    symbol: "add"
                    label: Translation.tr("Add card")
                    opacity: columnHover.hovered && column.draggingId.length === 0 ? 1 : 0
                    enabled: opacity > 0
                    onClicked: column.addRequested()
                    Behavior on opacity {
                        animation: DashboardStyle.motionFast.numberAnimation.createObject(this)
                    }
                }
            }
        }
    }

    component DropSlot: Item {
        Layout.fillWidth: true
        implicitHeight: height

        DashedBorder {
            anchors.fill: parent
            radius: DashboardStyle.radiusInner
            borderWidth: 1.5
            color: DashboardStyle.ol
        }

        DText {
            anchors.centerIn: parent
            text: Translation.tr("Drop here")
            size: DashboardStyle.metaSize
            weight: DashboardStyle.weightSemi
            color: DashboardStyle.sub
        }
    }
}
