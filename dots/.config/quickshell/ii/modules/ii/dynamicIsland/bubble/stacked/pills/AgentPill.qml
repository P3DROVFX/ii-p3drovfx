pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators
import qs.modules.ii.dynamicIsland.activities.parts
import qs.modules.ii.dynamicIsland.bubble.glances

/**
 * The AI agents, as a pill: the leading one's mark and how long it has been at it, with how
 * many there are on the mark. The mark alone once they all rest, or behind another bubble.
 */
Item {
    id: pill
    required property var host

    readonly property var agent: AiStatusService.primaryAgent
    readonly property bool wide: !marker.resting && !pill.host.compact
    readonly property real markerInset: Math.max(3, Math.round(pill.host.diameter * 0.14))
    readonly property real markerSize: pill.host.diameter - 2 * pill.markerInset
    readonly property real wideWidth: Math.round(pill.markerInset + pill.markerSize + 6 + time.implicitWidth + pill.host.endPadding + 2)
    readonly property real preferredWidth: marker.resting ? pill.host.diameter : pill.wideWidth
    /** Weighed working: every turn's end would move another bubble across the island. */
    readonly property real balanceWidth: Math.max(Math.round(pill.host.diameter * 2.3), pill.wideWidth)
    readonly property var heroItems: [marker]

    AgentPortrait {
        id: marker
        x: pill.markerInset
        anchors.verticalCenter: parent.verticalCenter
        size: pill.markerSize
        agent: pill.agent
        // Always on screen: it changes form with what the agent does, not all the while.
        lively: false
    }
    CountBadge {
        visible: AiStatusService.agentCount > 1
        diameter: pill.host.diameter
        label: String(AiStatusService.agentCount)
    }
    RecordTimerText {
        id: time
        anchors.verticalCenter: parent.verticalCenter
        readonly property real from: pill.markerInset + pill.markerSize
        x: time.from + (pill.wideWidth - time.from - pill.markerInset - time.implicitWidth) / 2
        value: AiStatusService.clockText(AiStatusService.runtimeFor(pill.agent))
        pixelSize: Appearance.font.pixelSize.small
        colText: marker.asking ? Appearance.colors.colPrimary : pill.host.colText
        animate: !Appearance.reducedMotion && pill.wide
        opacity: pill.wide ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(time)
        }
    }
}
