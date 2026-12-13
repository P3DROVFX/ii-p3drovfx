pragma ComponentBehavior: Bound

import QtQuick
import qs.calendar.dashboard

/** A row of FilterChips, one selected. model: [{ id, label, icon, count }]. */
Flickable {
    id: root

    property var model: []
    property string currentId: ""
    property real chipHeight: DashboardStyle.controlHeight
    property real fontSize: DashboardStyle.bodySize
    signal selected(string id)

    implicitHeight: root.chipHeight
    implicitWidth: row.implicitWidth
    contentWidth: row.implicitWidth
    contentHeight: height
    flickableDirection: Flickable.HorizontalFlick
    interactive: contentWidth > width
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    Row {
        id: row
        spacing: 8

        Repeater {
            model: root.model

            FilterChip {
                required property var modelData
                label: modelData.label
                symbol: modelData.icon ?? ""
                count: modelData.count !== undefined && modelData.count !== null ? String(modelData.count) : ""
                selected: root.currentId === modelData.id
                chipHeight: root.chipHeight
                fontSize: root.fontSize
                onClicked: root.selected(modelData.id)
            }
        }
    }
}
