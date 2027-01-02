import QtQuick
import qs.services

Row {
    id: root

    /// -1 when the focus is not here.
    property int focused: -1
    readonly property var entries: [
        { name: "home", icon: "home", text: HubText.tr("Home") },
        { name: "library", icon: "grid_view", text: HubText.tr("Library") },
        { name: "search", icon: "search", text: "" },
        { name: "settings", icon: "tune", text: "" },
        { name: "power", icon: "power_settings_new", text: "" }
    ]

    signal act(index: int)

    spacing: Math.round(8 * HubTheme.u)

    Repeater {
        model: root.entries

        HubButton {
            required property var modelData
            required property int index
            size: 60
            icon: modelData.icon
            text: modelData.text
            focused: root.focused === index
            selected: modelData.name === "search" ? HubState.searching : HubState.page === modelData.name && !HubState.searching
            onPressed: root.act(index)
        }
    }
}
