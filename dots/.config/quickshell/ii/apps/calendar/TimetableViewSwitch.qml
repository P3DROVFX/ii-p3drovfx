import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick

Toolbar {
    id: root

    property bool animateIn: true
    property bool compact: false
    property bool showShortcutHints: false
    property string mode: "week"
    signal modeRequested(string mode)

    function cycleMode(delta = 1) {
        const cur = Math.max(0, root.modes.indexOf(root.mode));
        const next = (cur + delta + root.modes.length) % root.modes.length;
        root.modeRequested(root.modes[next]);
    }

    enableShadow: false
    opacity: root.animateIn ? 1 : 0
    transform: Translate {
        y: root.animateIn ? 0 : -20
    }

    Behavior on opacity {
        NumberAnimation {
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.OutCubic
        }
    }

    readonly property var modes: ["threeDay", "week", "month"]

    ToolbarTabBar {
        id: tabBar
        requestOnly: true
        showShortcutHints: root.showShortcutHints
        showShortcutNumbers: false
        currentIndex: Math.max(0, root.modes.indexOf(root.mode))
        tabButtonList: [
            {
                "icon": "view_column",
                "name": root.compact ? "" : Translation.tr("3 days"),
                "shortcut": "⇧3"
            },
            {
                "icon": "calendar_view_week",
                "name": root.compact ? "" : Translation.tr("Week"),
                "shortcut": "⇧W"
            },
            {
                "icon": "calendar_view_month",
                "name": root.compact ? "" : Translation.tr("Month"),
                "shortcut": "⇧M"
            }
        ]

        onIndexSelected: index => {
            root.modeRequested(root.modes[index]);
        }
    }
}
