pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * The AI agents at work, expanded: one of them at a time, what it is doing, for how long,
 * and the way to it. With several, they are slots to slide between; the first shown is
 * whichever needs you most.
 *
 * The rest of what is known (project, model, tokens) is in the portrait's tooltip: none of
 * it is something to act on.
 */
Item {
    id: root

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null
    readonly property var agents: root.sample ? root.sample.agents : AiStatusService.agents
    /** Chosen by hand; it stays until that agent is gone. */
    property string chosen: ""
    readonly property string leadId: root.agents.some(agent => agent.id === root.chosen) ? root.chosen : (root.agents[0]?.id ?? "")
    readonly property bool several: root.agents.length > 1
    readonly property string shownId: root.several ? picker.shown : root.leadId

    /** Held through the fold, when the last agent has already left the list. */
    property var agent: null
    function follow() {
        const found = root.agents.find(agent => agent.id === root.shownId) ?? root.agents[0];
        if (found)
            root.agent = found;
    }
    onAgentsChanged: {
        root.arrange();
        root.follow();
    }
    onShownIdChanged: root.follow()
    Component.onCompleted: {
        root.arrange();
        root.follow();
    }

    readonly property bool asking: root.agent?.requiresAttention === true
    readonly property bool resting: !root.asking && !AiStatusService.isBusy(root.agent)
    readonly property int seconds: AiStatusService.runtimeFor(root.agent)
    readonly property bool reachable: root.sample !== null || AiStatusService.canOpen(root.agent)
    readonly property string status: AiStatusService.statusLabel(root.agent)
    onStatusChanged: portrait.nudge()
    /** The mark the glance's own lands on (see AuxiliaryBubble's heroes). */
    readonly property var heroItems: [portrait]

    /**
     * The slots, in an order that does not follow the agents' urgency: they must not swap
     * places under the hand. Reassigned only when one really differs, since the picker
     * rebuilds its slots with it.
     */
    property var slots: []
    property string slotsKey: ""
    function arrange() {
        const list = Array.from(root.agents).sort((a, b) => String(a.id).localeCompare(String(b.id))).map(agent => ({
            key: agent.id, image: AiStatusService.iconFor(agent), label: AiStatusService.placeOf(agent),
            alert: agent.requiresAttention === true
        }));
        const key = JSON.stringify(list);
        if (key === root.slotsKey)
            return;
        root.slotsKey = key;
        root.slots = list;
    }

    // ── Geometry: declared, so the box answers to the content and not to the card ──
    readonly property real margin: 22
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real preferredExpandedHeight: root.margin + portrait.size + root.margin
        + (root.several ? 16 + picker.implicitHeight : 0) + (root.reachable ? 16 + go.height : 0)
    implicitHeight: root.preferredExpandedHeight
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin

    // ── The agent ────────────────────────────────────────────────────────────
    AgentPortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        agent: root.agent

        StyledToolTip {
            text: AiStatusService.detailsOf(root.agent)
        }
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: -2

        StyledText {
            id: doing
            width: parent.width
            text: root.status
            font.family: Appearance.font.family.title
            font.pixelSize: Appearance.font.pixelSize.large
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 700, wdth: 104 })
            color: root.asking ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
            elide: Text.ElideRight
            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(doing)
            }
        }
        RecordTimerText {
            id: clock
            value: AiStatusService.clockText(root.seconds)
            pixelSize: 40
            axes: ({ "wght": 760, "wdth": 108, "ROND": 100 })
            roll: 0.24
            colText: Appearance.colors.colOnLayer0
            opacity: root.resting ? 0.6 : 1
            animate: !Appearance.reducedMotion
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(clock)
            }
        }
    }

    // ── Which one ────────────────────────────────────────────────────────────
    SlideSelector {
        id: picker
        visible: root.several
        x: root.margin
        y: root.margin + portrait.size + 16
        width: root.inner
        // The button below is the card's one primary.
        tone: NeuralButton.Tone.Tonal
        modes: root.slots
        current: root.leadId
        onPicked: key => root.chosen = key
    }

    // ── The way to it ────────────────────────────────────────────────────────
    NeuralButton {
        id: go
        visible: root.reachable
        x: root.margin
        y: root.preferredExpandedHeight - root.margin - height
        width: root.inner
        height: 52
        tone: NeuralButton.Tone.Primary
        emphasized: root.asking
        materialIcon: root.agent?.source === "internal" ? "forum" : root.agent?.source === "desktop" ? "open_in_new" : "terminal"
        iconSize: 22
        iconMotion: NeuralButton.IconMotion.Lift
        mainText: AiStatusService.openLabel(root.agent)
        textSize: Appearance.font.pixelSize.large
        onClicked: {
            if (root.sample === null)
                AiStatusService.openAgent(root.agent);
        }
    }
}
