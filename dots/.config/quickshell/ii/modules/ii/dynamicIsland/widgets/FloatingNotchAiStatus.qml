pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators
import qs.modules.ii.dynamicIsland.activities.parts
import qs.modules.ii.dynamicIsland.core

/**
 * An AI agent in the island's centre.
 *
 * With something to say - it wants an answer, or its turn just ended - it is a strip like
 * the Bluetooth one: the mark, what happened, and the way to it (or one-click Allow/Deny
 * when a permission hook is waiting). Otherwise (the bubbles are off) it is a line at the
 * bar's own height. The agents' card is AgentExpanded.
 */
Item {
    id: root
    anchors.fill: parent

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null
    readonly property var agents: root.sample ? root.sample.agents : AiStatusService.agents
    readonly property bool speaking: root.sample === null && IslandPolicy.agentSpeaking

    /** Held through the fade-out, and so is the way it was drawn. */
    property var agent: null
    property bool strip: false
    function follow() {
        if (root.agents.length > 0)
            root.agent = root.agents[0];
        if (root.speaking)
            root.strip = true;
    }
    onAgentsChanged: root.follow()
    onSpeakingChanged: root.follow()
    Component.onCompleted: root.follow()

    readonly property bool asking: root.agent?.requiresAttention === true
    readonly property string time: AiStatusService.clockText(AiStatusService.runtimeFor(root.agent))
    readonly property var pendingRequest: root.sample !== null
        ? (root.agent?.pendingRequest ?? null)
        : AiStatusService.pendingRequestFor(root.agent)
    readonly property bool pendingPermission: root.pendingRequest?.kind === "permission"
    readonly property string detail: root.sample !== null
        ? String(root.agent?.toolDetail ?? "")
        : AiStatusService.toolDetailFor(root.agent)
    readonly property string subtitle: {
        if (root.pendingPermission && root.detail !== "")
            return (root.pendingRequest.tool ? root.pendingRequest.tool + "  ·  " : "") + root.detail;
        if (root.detail !== "")
            return root.detail + "  ·  " + root.time;
        return AiStatusService.placeOf(root.agent) + "  ·  " + root.time;
    }

    // ── How it arrives: the mark lands first, then the words, then the button ──
    property real arrival: Appearance.reducedMotion ? 1 : 0
    NumberAnimation {
        running: !Appearance.reducedMotion
        target: root
        property: "arrival"
        from: 0
        to: 1
        duration: Appearance.animation.elementMoveEnter.duration * 1.3
        easing.type: Easing.OutQuint
    }
    function entering(from) {
        return Math.max(0, Math.min(1, (root.arrival - from) / (1 - from)));
    }

    // ── Something to say ─────────────────────────────────────────────────────
    Item {
        anchors.fill: parent
        visible: root.strip

        MouseArea {
            anchors.fill: parent
            enabled: AiStatusService.canOpen(root.agent)
            cursorShape: Qt.PointingHandCursor
            onClicked: AiStatusService.openAgent(root.agent)
        }
        AgentPortrait {
            id: portrait
            x: 9
            anchors.verticalCenter: parent.verticalCenter
            size: 54
            agent: root.agent
            scale: 0.5 + 0.5 * root.arrival
        }
        Column {
            x: portrait.x + portrait.size + 13 + 14 * (1 - root.entering(0.15))
            anchors.verticalCenter: parent.verticalCenter
            readonly property real rightReserve: root.pendingPermission
                ? (quickActions.width + 24)
                : (go.visible ? go.width + 24 : 18)
            width: Math.max(60, root.width - x - rightReserve)
            opacity: root.entering(0.15)

            StyledText {
                width: parent.width
                text: AiStatusService.statusLabel(root.agent)
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.large
                font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 740, wdth: 104 })
                color: root.asking ? Appearance.colors.colPrimary : Appearance.colors.colOnSurface
                elide: Text.ElideRight
            }
            StyledText {
                width: parent.width
                text: root.subtitle
                font.pixelSize: Appearance.font.pixelSize.small
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colOnSurfaceVariant
                elide: Text.ElideRight
            }
        }
        Row {
            id: quickActions
            visible: root.pendingPermission
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            opacity: root.entering(0.3)

            NeuralButton {
                width: 44
                height: 44
                tone: NeuralButton.Tone.Tonal
                materialIcon: "close"
                iconSize: 20
                horizontalPadding: 0
                minimumWidth: 0
                onClicked: {
                    if (root.sample === null)
                        AiStatusService.respondToRequest(root.agent, "deny");
                }
                StyledToolTip { text: Translation.tr("Deny") }
            }
            NeuralButton {
                height: 44
                tone: NeuralButton.Tone.Primary
                emphasized: true
                materialIcon: "check"
                iconSize: 18
                textSize: Appearance.font.pixelSize.normal
                horizontalPadding: 14
                minimumWidth: 0
                mainText: Translation.tr("Allow")
                onClicked: {
                    if (root.sample === null)
                        AiStatusService.respondToRequest(root.agent, "allow");
                }
            }
        }
        NeuralButton {
            id: go
            visible: !root.pendingPermission && AiStatusService.canOpen(root.agent)
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            height: 46
            opacity: root.entering(0.3)
            tone: NeuralButton.Tone.Primary
            emphasized: root.asking
            textSize: Appearance.font.pixelSize.normal
            horizontalPadding: 18
            minimumWidth: 0
            textWidth: 108
            mainText: root.asking ? AiStatusService.openLabel(root.agent) : Translation.tr("Open")
            onClicked: AiStatusService.openAgent(root.agent)
        }
    }

    // ── A line in the bar ────────────────────────────────────────────────────
    Item {
        anchors.fill: parent
        visible: !root.strip

        AgentPortrait {
            id: marker
            x: 6
            anchors.verticalCenter: parent.verticalCenter
            size: Math.max(16, Math.min(28, root.height - 10))
            agent: root.agent
            lively: false
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            x: marker.x + marker.size + 8
            width: clock.x - x - 8
            text: root.agents.length > 1
                ? Translation.tr("%1 agents").arg(root.agents.length)
                : (root.detail !== "" ? root.detail : AiStatusService.statusLabel(root.agent))
            font.pixelSize: Appearance.font.pixelSize.small
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 620 })
            color: Appearance.colors.colOnSurface
            elide: Text.ElideRight
        }
        RecordTimerText {
            id: clock
            anchors.verticalCenter: parent.verticalCenter
            x: root.width - implicitWidth - 14
            value: root.time
            pixelSize: Appearance.font.pixelSize.small
            colText: Appearance.colors.colOnSurface
            animate: !Appearance.reducedMotion && !root.strip
        }
    }
}
