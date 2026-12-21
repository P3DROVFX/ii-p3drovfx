pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.calendar.dashboard

ColumnLayout {
    id: root
    property var selectedIds: []
    property var inheritedIds: []
    property bool showButton: true
    property bool expanded: false
    property bool series: false
    Layout.minimumWidth: 0
    signal edited(var ids)
    spacing: 6

    DButton {
        visible: root.showButton
        constrainLabel: true
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        symbol: "tune"
        variant: "tonal"
        label: Translation.tr("Modes") + " · " + (SpacesService.modes.filter(m => root.selectedIds.includes(m.id) || root.inheritedIds.includes(m.id)).map(m => m.name).join(", ") || Translation.tr("Choose modes"))
        onClicked: root.expanded = !root.expanded
    }
    DText {
        Layout.fillWidth: true
        visible: root.expanded || (!SpacesService.modesEnabled && (root.selectedIds.length > 0 || root.inheritedIds.length > 0))
        size: 13
        color: DashboardStyle.sub
        wrapMode: Text.Wrap
        text: [root.series ? Translation.tr("Applies to the whole series.") : "",
            root.inheritedIds.length ? Translation.tr("Space modes apply automatically. Select to also keep a mode on this event.") : "",
            SpacesService.modesEnabled ? "" : Translation.tr("Enable Modes & Routines and dashboard automations to start modes.")].filter(Boolean).join(" ") || Translation.tr("Runs during linked events.")
    }
    Flow {
        Layout.fillWidth: true
        visible: root.expanded
        spacing: 5
        Repeater {
            model: SpacesService.modes
            FilterChip {
                required property var modelData
                selected: root.selectedIds.includes(modelData.id)
                symbol: modelData.icon
                label: modelData.name + (root.inheritedIds.includes(modelData.id) ? " · " + Translation.tr("Space") : "")
                chipHeight: 34
                fontSize: 13
                onClicked: root.edited(selected ? root.selectedIds.filter(id => id !== modelData.id) : root.selectedIds.concat([modelData.id]))
            }
        }
    }
}
