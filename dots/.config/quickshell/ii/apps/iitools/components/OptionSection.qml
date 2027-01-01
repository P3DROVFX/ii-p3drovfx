import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.iitools
import qs.monitor
import qs.monitor.components

/// One section of ToolsOptions under its title.
Column {
    id: root
    property string section: ""
    property alias surface: rows.surface
    readonly property var spec: ToolsOptions.section(root.section)
    visible: root.spec.rows.length > 0
    spacing: 12
    Row {
        x: 6
        spacing: 10
        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: root.spec.icon; iconSize: 22; color: MonitorStyle.p }
        MText { text: root.spec.title; size: 19; leading: 26; axes: MonitorStyle.axesStrong }
    }
    OptionRows {
        id: rows
        width: root.width
        rows: root.spec.rows
    }
}
