pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    id: ai
    readonly property real preferredWidth: host.diameter
    readonly property var agent: AiStatusService.primaryAgent
    readonly property int agentCount: AiStatusService.agentCount
    // Resting sessions sort last, so the first one resting means they all are.
    readonly property bool resting: (ai.agent?.startedAtEpoch ?? 0) <= 0
        && ai.agent?.requiresAttention !== true
    readonly property var heroItems: [aiIcon]

    CustomIcon {
        id: aiIcon
        anchors.centerIn: parent
        // Up and left a touch while the count is there, so it covers less of it.
        anchors.horizontalCenterOffset: ai.agentCount > 1 ? -2 : 0
        anchors.verticalCenterOffset: ai.agentCount > 1 ? -2 : 0
        width: Math.round(host.diameter * 0.5)
        height: width
        source: {
            let name = ai.agent?.icon || "google-gemini-symbolic.svg";
            return name.endsWith(".svg") ? name : name + ".svg";
        }
        colorize: true
        color: ai.resting ? Appearance.colors.colOnSurfaceVariant : Appearance.colors.colPrimary
    }

    // More than one agent at work: how many, in the corner.
    CountBadge {
        visible: ai.agentCount > 1
        diameter: host.diameter
        label: String(ai.agentCount)
    }
}
