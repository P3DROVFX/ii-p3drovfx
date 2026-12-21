pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    id: update
    readonly property real preferredWidth: host.diameter
    // 0 is "unknown" (offline, rate-limited, not a GitHub remote), not "level".
    readonly property int behind: ShellUpdates.commitsBehind
    readonly property var heroItems: [updateIcon]

    MaterialSymbol {
        id: updateIcon
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: update.behind > 0 ? -2 : 0
        anchors.verticalCenterOffset: update.behind > 0 ? -2 : 0
        text: "deployed_code_update"
        iconSize: host.glyphSize(0.56)
        color: Appearance.colors.colPrimary
    }

    CountBadge {
        visible: update.behind > 0
        diameter: host.diameter
        label: update.behind > 99 ? "99+" : String(update.behind)
    }
}
