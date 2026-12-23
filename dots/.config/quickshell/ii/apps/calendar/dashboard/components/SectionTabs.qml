pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common.widgets

Toolbar {
    id: root

    // Also the view switcher of a section that has more than one.
    property var model: [
        { id: "calendar", icon: "calendar_month", name: Translation.tr("Calendar") },
        { id: "dashboard", icon: "space_dashboard", name: Translation.tr("Dashboard") },
        { id: "life", icon: "spa", name: Translation.tr("Life") }
    ]
    // Ctrl+1, Ctrl+2… reach the tabs.
    property bool numbered: true
    property string section: "calendar"
    property bool compact: false
    property bool showShortcutHints: false
    signal sectionRequested(string section)

    enableShadow: false
    Accessible.role: Accessible.PageTabList

    ToolbarTabBar {
        id: tabs
        requestOnly: true
        showShortcutHints: root.showShortcutHints
        currentIndex: Math.max(0, root.model.findIndex(item => item.id === root.section))
        tabButtonList: root.model
        delegate: ToolbarTabButton {
            required property int index
            required property var modelData
            current: index === tabs.currentIndex
            materialSymbol: modelData.icon
            text: root.compact ? "" : modelData.name
            shortcutIndex: index + 1
            showShortcut: tabs.showShortcutHints
            Accessible.role: Accessible.PageTab
            Accessible.name: modelData.name
            Accessible.checkable: true
            Accessible.checked: current
            onClicked: tabs.setCurrentIndex(index)

            StyledToolTip {
                extraVisibleCondition: parent.hovered && root.compact
                text: parent.modelData.name + (root.numbered ? " (Ctrl+" + parent.shortcutIndex + ")" : "")
            }
        }
        onIndexSelected: index => root.sectionRequested(root.model[index].id)
    }
}
