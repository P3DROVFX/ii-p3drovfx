pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.core
import qs.modules.ii.dynamicIsland.bubble.stacked
import "../../../ii/dynamicIsland/bubble/stacked/StackOrder.js" as StackOrder

/**
 * The stacked bubbles to try out: the island's own engine and glances, with a full house
 * of activities whatever is really running. Only opening a card is left to the island.
 */
Rectangle {
    id: stage

    property var piles: ({
        right: ["media", "recording", "timer"],
        left: ["mode", "ai", "update", "shelf", "easyEffects"]
    })
    function put(side, ids) {
        const next = Object.assign({}, stage.piles);
        next[side] = ids;
        stage.piles = next;
    }

    readonly property real diameter: IslandMotion.pillHeight - 6
    /** Out a beat after the page is there, so they are seen coming out. */
    property bool out: false

    implicitHeight: 96
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer2
    clip: true

    Timer {
        running: stage.visible && !stage.out
        interval: 350
        onTriggered: stage.out = true
    }

    /** Turning the announcements on shows one. */
    property var news: null
    readonly property bool announces: IslandPolicy.bubbleNews
    onAnnouncesChanged: {
        stage.news = stage.announces && stage.out
            ? { id: "timer", text: Translation.tr("Timer finished"), icon: "alarm", failed: false } : null;
        newsTimer.restart();
    }
    Timer {
        id: newsTimer
        interval: 3200
        onTriggered: stage.news = null
    }

    Item {
        id: scene
        anchors.fill: parent

        Repeater {
            model: ["right", "left"]
            BubbleStack {
                id: pile
                required property string modelData
                anchors.fill: parent
                side: pile.modelData
                ids: StackOrder.focus(stage.piles[pile.modelData], stage.news?.id ?? "")
                out: stage.out
                expandedBubbleId: ""
                news: stage.news
                mayExpand: false
                maxVisible: IslandPolicy.bubbleStackSize
                fans: IslandPolicy.bubbleStackFan
                liquidity: IslandPolicy.bubbleLiquidity
                diameter: stage.diameter
                gap: Math.max(8, Appearance.sizes.hyprlandGapsOut)
                centerY: scene.height / 2
                bodyCenterX: body.x + body.width / 2
                bodyTop: body.y
                bodyWidth: body.width
                bodyHeight: body.height
                bodyRadius: body.radius
                reservedEdge: pile.edge
                surfaceColor: body.color
                shadowEnabled: false
                onFocusRequested: id => stage.put(pile.modelData, StackOrder.focus(pile.ids, id))
                onMoveRequested: (id, index) => stage.put(pile.modelData, StackOrder.moveTo(pile.ids, id, index))
                onCycleRequested: step => stage.put(pile.modelData, StackOrder.cycle(pile.ids, step))
            }
        }

        Rectangle {
            id: body
            anchors.centerIn: parent
            width: Math.min(150, stage.width * 0.28)
            height: stage.diameter
            radius: height / 2
            color: Appearance.m3colors.m3surfaceContainerLowest

            StyledText {
                anchors.centerIn: parent
                text: DateTime.time
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnLayer0
            }
        }
    }
}
