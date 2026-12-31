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
    spacing: 10
    Row {
        x: 6
        spacing: 9
        MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: root.spec.icon; iconSize: 20; color: MonitorStyle.p }
        MText { text: root.spec.title; size: 18; leading: 24; axes: MonitorStyle.axesStrong }
    }
    OptionRows {
        id: rows
        width: root.width
        rows: root.spec.rows
    }
}
