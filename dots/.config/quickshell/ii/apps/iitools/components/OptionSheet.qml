import QtQuick
import qs.iitools
import qs.monitor

/// Every option of one page (ToolsOptions.sheets).
Sheet {
    id: root
    property string page: ""
    spacing: 22
    Repeater {
        model: ToolsOptions.sheets[root.page] ?? []
        OptionSection {
            required property string modelData
            width: root.scroller.width
            surface: MonitorStyle.hst
            section: modelData
        }
    }
}
