pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common.widgets

Toolbar {
    id: root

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
        currentIndex: root.section === "dashboard" ? 1 : 0
        tabButtonList: [
            { icon: "calendar_month", name: Translation.tr("Calendar") },
            { icon: "space_dashboard", name: Translation.tr("Dashboard") }
        ]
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
                text: parent.modelData.name + " (Ctrl+" + parent.shortcutIndex + ")"
            }
        }
        onIndexSelected: index => root.sectionRequested(index === 1 ? "dashboard" : "calendar")
    }
}
