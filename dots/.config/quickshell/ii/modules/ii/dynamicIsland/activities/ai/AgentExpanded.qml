pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * The AI agents at work, expanded: one of them at a time, what it is doing (including the
 * specific file/command), for how long, inline approve/deny or question choices when a hook
 * is waiting on you, and the way to its window. With several, they are slots to slide
 * between; the first shown is whichever needs you most.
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
    readonly property string detail: root.sample !== null
        ? String(root.agent?.toolDetail ?? "")
        : AiStatusService.toolDetailFor(root.agent)

    readonly property var pendingRequest: root.sample !== null
        ? (root.agent?.pendingRequest ?? null)
        : AiStatusService.pendingRequestFor(root.agent)
    readonly property bool pendingPermission: root.pendingRequest?.kind === "permission"
    readonly property bool pendingQuestion: root.pendingRequest?.kind === "question"
        && Array.isArray(root.pendingRequest?.questions) && root.pendingRequest.questions.length > 0
    readonly property var activeQuestion: root.pendingQuestion ? root.pendingRequest.questions[0] : null
    readonly property var questionOptions: root.activeQuestion && Array.isArray(root.activeQuestion.options)
        ? root.activeQuestion.options.slice(0, 4) : []
    readonly property bool isMultiSelect: root.activeQuestion?.multiSelect === true

    property var selectedOptions: ({})
    onPendingRequestChanged: root.selectedOptions = ({})

    function toggleOption(label) {
        const next = Object.assign({}, root.selectedOptions);
        if (next[label])
            delete next[label];
        else
            next[label] = true;
        root.selectedOptions = next;
    }

    function submitMultiSelect() {
        if (!root.activeQuestion)
            return;
        const picked = Object.keys(root.selectedOptions).filter(k => root.selectedOptions[k]);
        if (picked.length === 0)
            return;
        const answers = {};
        answers[root.activeQuestion.question] = picked.join(", ");
        AiStatusService.respondToRequest(root.agent, "answer", answers);
    }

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
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real pickerBlockHeight: root.several ? 16 + picker.implicitHeight : 0
    readonly property real permissionBlockHeight: root.pendingPermission ? 14 + permissionBox.implicitHeight : 0
    readonly property real questionBlockHeight: root.pendingQuestion ? 14 + questionBox.implicitHeight : 0
    readonly property real goHeight: (root.pendingPermission || root.pendingQuestion) ? 40 : 52
    readonly property real preferredExpandedHeight: root.margin + portrait.size
        + root.pickerBlockHeight
        + root.permissionBlockHeight
        + root.questionBlockHeight
        + (root.reachable ? 16 + root.goHeight : 0)
        + root.margin
    implicitHeight: root.preferredExpandedHeight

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
        spacing: root.detail !== "" && !root.pendingPermission && !root.pendingQuestion ? 1 : -2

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
        StyledText {
            id: detailText
            visible: root.detail !== "" && !root.pendingPermission && !root.pendingQuestion
            width: parent.width
            text: root.detail
            font.family: Appearance.font.family.monospace
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colOnSurfaceVariant
            elide: Text.ElideMiddle
            maximumLineCount: 1
        }
        RecordTimerText {
            id: clock
            value: AiStatusService.clockText(root.seconds)
            pixelSize: detailText.visible ? 32 : 40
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

    // ── Inline Permission Request (Allow / Deny) ─────────────────────────────
    Column {
        id: permissionBox
        visible: root.pendingPermission
        x: root.margin
        y: root.margin + portrait.size + root.pickerBlockHeight + 14
        width: root.inner
        spacing: 10

        Rectangle {
            width: parent.width
            height: permDetailCol.implicitHeight + 16
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1

            Column {
                id: permDetailCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 12
                spacing: 3

                StyledText {
                    width: parent.width
                    text: root.pendingRequest?.tool || Translation.tr("Tool")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colPrimary
                    elide: Text.ElideRight
                }
                StyledText {
                    width: parent.width
                    visible: (root.pendingRequest?.detail || "") !== ""
                    text: root.pendingRequest?.detail || ""
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnSurface
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }
        }

        Row {
            width: parent.width
            spacing: 10

            NeuralButton {
                width: (parent.width - 10) / 2
                height: 44
                tone: NeuralButton.Tone.Primary
                emphasized: true
                materialIcon: "check"
                iconSize: 20
                mainText: Translation.tr("Allow")
                textSize: Appearance.font.pixelSize.normal
                onClicked: {
                    if (root.sample === null)
                        AiStatusService.respondToRequest(root.agent, "allow");
                }
            }
            NeuralButton {
                width: (parent.width - 10) / 2
                height: 44
                tone: NeuralButton.Tone.Tonal
                materialIcon: "close"
                iconSize: 20
                mainText: Translation.tr("Deny")
                textSize: Appearance.font.pixelSize.normal
                onClicked: {
                    if (root.sample === null)
                        AiStatusService.respondToRequest(root.agent, "deny");
                }
            }
        }
    }

    // ── Inline AskUserQuestion (pick options directly) ───────────────────────
    Column {
        id: questionBox
        visible: root.pendingQuestion
        x: root.margin
        y: root.margin + portrait.size + root.pickerBlockHeight + 14
        width: root.inner
        spacing: 8

        StyledText {
            width: parent.width
            text: root.activeQuestion?.question || ""
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.Medium
            color: Appearance.colors.colOnSurface
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        Repeater {
            model: root.questionOptions
            delegate: NeuralButton {
                id: optBtn
                required property var modelData
                readonly property bool chosen: root.selectedOptions[modelData.label] === true
                width: questionBox.width
                height: 38
                tone: (root.isMultiSelect && optBtn.chosen) ? NeuralButton.Tone.Primary : NeuralButton.Tone.Tonal
                materialIcon: root.isMultiSelect ? (optBtn.chosen ? "check_box" : "check_box_outline_blank") : "arrow_forward"
                iconSize: 18
                mainText: modelData.label
                textSize: Appearance.font.pixelSize.small
                onClicked: {
                    if (root.sample !== null)
                        return;
                    if (root.isMultiSelect) {
                        root.toggleOption(modelData.label);
                    } else if (root.activeQuestion) {
                        const answers = {};
                        answers[root.activeQuestion.question] = modelData.label;
                        AiStatusService.respondToRequest(root.agent, "answer", answers);
                    }
                }
                StyledToolTip {
                    visible: (optBtn.modelData.description || "") !== "" && optBtn.hovered
                    text: optBtn.modelData.description || ""
                }
            }
        }

        NeuralButton {
            visible: root.isMultiSelect && Object.keys(root.selectedOptions).length > 0
            width: parent.width
            height: 40
            tone: NeuralButton.Tone.Primary
            emphasized: true
            materialIcon: "check"
            iconSize: 18
            mainText: Translation.tr("Confirm")
            textSize: Appearance.font.pixelSize.normal
            onClicked: {
                if (root.sample === null)
                    root.submitMultiSelect();
            }
        }
    }

    // ── The way to it ────────────────────────────────────────────────────────
    NeuralButton {
        id: go
        visible: root.reachable
        x: root.margin
        y: root.preferredExpandedHeight - root.margin - height
        width: root.inner
        height: root.goHeight
        tone: (root.pendingPermission || root.pendingQuestion) ? NeuralButton.Tone.Tonal : NeuralButton.Tone.Primary
        emphasized: root.asking && !root.pendingPermission && !root.pendingQuestion
        materialIcon: root.agent?.source === "internal" ? "forum" : root.agent?.source === "desktop" ? "open_in_new" : "terminal"
        iconSize: (root.pendingPermission || root.pendingQuestion) ? 18 : 22
        iconMotion: NeuralButton.IconMotion.Lift
        mainText: (root.pendingPermission || root.pendingQuestion)
            ? Translation.tr("Open in terminal")
            : AiStatusService.openLabel(root.agent)
        textSize: (root.pendingPermission || root.pendingQuestion)
            ? Appearance.font.pixelSize.small
            : Appearance.font.pixelSize.large
        onClicked: {
            if (root.sample !== null)
                return;
            if (root.pendingPermission || root.pendingQuestion) {
                AiStatusService.respondToRequest(root.agent, "terminal");
            } else {
                AiStatusService.openAgent(root.agent);
            }
        }
    }
}
