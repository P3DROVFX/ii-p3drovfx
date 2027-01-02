import QtQuick
import qs.services

Row {
    id: root

    /// -1 when the focus is not here.
    property int focused: -1
    readonly property var looks: ({
            home: { icon: "home", text: HubText.tr("Home") },
            library: { icon: "grid_view", text: HubText.tr("Library") },
            programs: { icon: "apps", text: HubText.tr("Programs") },
            search: { icon: "search", text: "" },
            settings: { icon: "tune", text: "" },
            power: { icon: "power_settings_new", text: "" }
        })

    signal act(index: int)

    spacing: Math.round(8 * HubTheme.u)

    Repeater {
        model: HubState.entries

        HubButton {
            required property string modelData
            required property int index
            size: 60
            face: root.looks[modelData].icon
            label: root.looks[modelData].text
            focused: root.focused === index
            selected: modelData === "search" ? HubState.searching : HubState.page === modelData && !HubState.searching
            onActivated: root.act(index)
        }
    }
}
